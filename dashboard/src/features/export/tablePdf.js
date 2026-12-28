import { autoTable } from 'jspdf-autotable'
import { plural } from '../moderation/moderation'
import { REPORT_COLUMNS, USER_TABLE_COLUMNS, reportScope, userScope } from './columns'
import { COLORS, MARGIN, TOP, BOTTOM, countsRow, coverDetails, createReport, figureTiles, findingsCard, needsWideFont, setText } from './pdfKit'
import { groupReports, groupUsers, reportsSummary, usersSummary } from './summaries'

function groupBar(report, y, text) {
  const { doc } = report
  doc.setFillColor(...COLORS.pale)
  doc.roundedRect(report.left, y, report.width, 8, 1.5, 1.5, 'F')
  setText(doc, { size: 9, style: 'bold', color: COLORS.deep })
  doc.text(text, report.left + 4, y + 5.4)
}

// Every page of a group starts with its name, so a loose page still says whose rows it holds.
function groupTable(report, { title, rows, columns }) {
  const { doc } = report
  const firstPage = doc.getNumberOfPages()
  groupBar(report, report.y, `${title} (${rows.length})`)
  const total = columns.reduce((sum, column) => sum + column.width, 0)
  autoTable(doc, {
    startY: report.y + 10,
    margin: { top: TOP + 10, bottom: BOTTOM, left: MARGIN, right: MARGIN },
    willDrawPage: (data) => {
      if (data.pageNumber > 1 || doc.getNumberOfPages() > firstPage) groupBar(report, TOP, `${title} (continued)`)
    },
    head: [columns.map((column) => column.heading)],
    body: rows.map((row) => columns.map((column) => column.value(row) ?? '')),
    showHead: 'everyPage',
    rowPageBreak: 'avoid',
    styles: {
      font: 'helvetica', fontSize: 7.8, textColor: COLORS.text, cellPadding: { top: 2, bottom: 2, left: 2.2, right: 2.2 },
      lineColor: COLORS.border, lineWidth: { bottom: 0.2 }, overflow: 'linebreak', valign: 'middle',
    },
    headStyles: { fontStyle: 'bold', fillColor: COLORS.deep, textColor: COLORS.white, lineWidth: 0, valign: 'middle' },
    alternateRowStyles: { fillColor: COLORS.stripe },
    columnStyles: Object.fromEntries(columns.map((column, index) => [index, { cellWidth: (column.width / total) * report.width }])),
    didParseCell: (cell) => {
      if (columns[cell.column.index]?.align) cell.cell.styles.halign = columns[cell.column.index].align
      if (doc.wideFont && needsWideFont(cell.cell.text)) cell.cell.styles.font = doc.wideFont
    },
  })
  report.y = doc.lastAutoTable.finalY + 8
}

// Cover, executive summary, then each group as a table that runs over as many pages as it needs,
// with the heading row on each page.
export function buildTablePdf({ title, scope, columns, groups, summary, breakdowns, cover, generatedAt, logo, font, landscape = false }) {
  const report = createReport({ title, scope, generatedAt, logo, font, cover })
  report.mark('Executive Summary')
  if (summary.tiles.length) figureTiles(report, summary.tiles)
  findingsCard(report, { points: summary.points })
  if (breakdowns.length) countsRow(report, breakdowns)
  for (const group of groups) {
    report.newPage(landscape)
    report.mark(group.mark ?? group.title)
    groupTable(report, { columns, ...group })
  }
  return report.finish()
}

export function buildUsersPdf({ users, filters, preparedBy, generatedAt, logo, font }) {
  const scope = userScope(filters)
  const summary = usersSummary(users, generatedAt)
  return buildTablePdf({
    title: 'Users Report',
    scope,
    groups: groupUsers(users).map((group) => ({ ...group, columns: USER_TABLE_COLUMNS[group.role] })),
    summary,
    breakdowns: users.length ? [
      { eyebrow: 'Accounts', title: 'By Role', rows: summary.roles, total: users.length },
      { eyebrow: 'Accounts', title: 'By Status', rows: summary.statuses.map((row, index) => ({ ...row, color: [COLORS.primary, COLORS.error][index] })), total: users.length },
    ] : [],
    cover: {
      details: coverDetails({ preparedBy, generatedAt, scope, records: plural(users.length, 'account'), order: 'Customers, then vendors; A to Z by name' }),
    },
    generatedAt,
    logo,
    font,
  })
}

export function buildReportsPdf({ reports, filters, preparedBy, generatedAt, logo, font }) {
  const scope = reportScope(filters)
  const summary = reportsSummary(reports, generatedAt)
  return buildTablePdf({
    title: 'Reports Summary',
    scope,
    columns: REPORT_COLUMNS,
    groups: groupReports(reports),
    summary,
    breakdowns: reports.length ? [
      { eyebrow: 'Reports', title: 'By Type', rows: summary.types, total: reports.length },
      { eyebrow: 'Reports', title: 'Most Common Reasons', rows: summary.reasons.map((row) => ({ ...row, color: COLORS.amber })), total: reports.length },
    ] : [],
    cover: {
      details: coverDetails({ preparedBy, generatedAt, scope, records: plural(reports.length, 'report'), order: 'Open reports first, oldest first; then resolved and dismissed, newest first' }),
    },
    generatedAt,
    logo,
    font,
    landscape: true,
  })
}
