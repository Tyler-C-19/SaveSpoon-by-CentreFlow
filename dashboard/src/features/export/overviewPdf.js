import {
  STATUS_LABELS, cancellationRows, changeFrom, chartPoints, formatHour, formatMoney, formatNumber,
  rangeText, shareOf, summaryPoints,
} from '../overview/format'
import { COLORS, areaChart, barChart, card, coverDetails, createReport, findingsCard, meter, sectionTitle, setText, stampText, TIME_ZONE_TEXT } from './pdfKit'
import { overviewPoints } from './summaries'

const GAP = 4
const UNIT_TEXT = { hour: 'by hour', day: 'by day', week: 'by week (from Monday)', month: 'by month' }
const STATUS_COLORS = { pending: COLORS.amber, confirmed: COLORS.lime, completed: COLORS.primary, cancelled: COLORS.grey }
const CANCEL_COLORS = {
  changed_mind: COLORS.primary, ordered_by_mistake: COLORS.lime, cannot_make_pickup: COLORS.amber, other: COLORS.grey, not_given: COLORS.grey, vendor: COLORS.plum,
}

export function changeText(change, previousText) {
  if (!change) return null
  if (change.direction === 'same') return `No change vs ${previousText}`
  if (change.percent === null) return `Up from 0 in the ${previousText}`
  return `${change.percent}% vs ${previousText}`
}

function changeNote(doc, { x, y, change, previousText, light }) {
  const text = changeText(change, previousText)
  if (!text) return false
  const up = change.direction === 'up'
  const down = change.direction === 'down'
  const color = light ? (down ? [255, 196, 160] : COLORS.mint) : (down ? COLORS.amber : up ? COLORS.primary : COLORS.muted)
  doc.setFillColor(...color)
  if (up) doc.triangle(x, y, x + 2.2, y, x + 1.1, y - 1.9, 'F')
  else if (down) doc.triangle(x, y - 1.9, x + 2.2, y - 1.9, x + 1.1, y, 'F')
  else doc.circle(x + 1.1, y - 0.95, 0.6, 'F')
  setText(doc, { size: 7.5, color })
  doc.text(text, x + 3.4, y)
  return true
}

function hero(report, data, text) {
  const { doc, left, width } = report
  const height = 50
  report.ensure(height)
  report.mark('Impact and Key Figures')
  const y = report.y
  card(doc, { x: left, y, w: width, h: height, fill: COLORS.ink, stroke: null })
  setText(doc, { size: 7, style: 'bold', color: COLORS.mint })
  doc.text(`IMPACT · ${text.title.toUpperCase()}`, left + 6, y + 8)

  const previous = data.previous
  const figures = [
    ['Meals Saved', formatNumber(data.impact.mealsSaved), previous && changeFrom(data.impact.mealsSaved, previous.mealsSaved), 'From completed orders'],
    ['Completed Order Value', formatMoney(data.impact.completedValue), previous && changeFrom(data.impact.completedValue, previous.completedValue), 'Completed orders only'],
  ]
  figures.forEach(([label, value, change, note], index) => {
    const fx = left + 6 + index * 46
    setText(doc, { size: 8, color: COLORS.inkSoft })
    doc.text(label, fx, y + 17)
    setText(doc, { size: 19, style: 'bold', color: COLORS.white })
    doc.text(value, fx, y + 27)
    if (!changeNote(doc, { x: fx, y: y + 33, change, previousText: text.previous, light: true })) {
      setText(doc, { size: 7.5, color: COLORS.inkSoft })
      doc.text(note, fx, y + 33)
    }
  })

  const chartX = left + 104
  const chartW = width - 110
  setText(doc, { size: 8, color: COLORS.inkSoft })
  doc.text(`Meals saved ${UNIT_TEXT[data.orders.unit].replace(' (from Monday)', '')}`, chartX, y + 17)
  if (data.impact.mealsSaved === 0) {
    setText(doc, { size: 8, color: COLORS.inkSoft })
    doc.text(`No meals saved ${text.inPeriod} yet.`, chartX, y + 30)
  } else {
    areaChart(doc, { x: chartX, y: y + 21, w: chartW, h: 18, values: data.orders.series.map((bucket) => bucket.meals) })
    const points = chartPoints(data.orders.series, data.orders.unit)
    setText(doc, { size: 7, color: COLORS.inkSoft })
    doc.text(points[0].label, chartX, y + 44)
    doc.text(points[points.length - 1].label, chartX + chartW, y + 44, { align: 'right' })
  }
  report.y += height + GAP
}

function tiles(report, data, text) {
  const { doc, left, width } = report
  const previous = data.previous
  const items = [
    ['Customers', data.users.customers, 'All accounts'],
    ['Vendors', data.users.vendors, 'All accounts'],
    ['New Sign-ups', data.users.newInRange, text.title, previous && changeFrom(data.users.newInRange, previous.newUsers)],
    ['Listings on Sale', data.listings.onSaleNow, 'Right now'],
    ['Orders Today', data.orders.today, 'Since midnight'],
    ['Orders', data.orders.inRange, text.title, previous && changeFrom(data.orders.inRange, previous.orders)],
  ]
  const w = (width - GAP * 2) / 3
  const h = 25
  report.ensure(h * 2 + GAP)
  items.forEach(([label, value, note, change], index) => {
    const x = left + (index % 3) * (w + GAP)
    const y = report.y + Math.floor(index / 3) * (h + GAP)
    card(doc, { x, y, w, h })
    setText(doc, { size: 8, color: COLORS.muted })
    doc.text(label, x + 5, y + 7)
    setText(doc, { size: 17, style: 'bold' })
    doc.text(formatNumber(value), x + 5, y + 16)
    setText(doc, { size: 7.5, color: COLORS.muted })
    doc.text(note, x + 5, y + 21.5)
    if (change) changeNote(doc, { x: x + 5 + doc.getTextWidth(note) + 3, y: y + 21.5, change, previousText: 'previous' })
  })
  report.y += h * 2 + GAP * 2
}

function insights(report, data, text) {
  const { doc, left, width } = report
  const rows = [
    ['Average order value', formatMoney(data.insights.averageOrderValue), 'Excluding cancelled orders'],
    ['Items per order', data.insights.itemsPerOrder.toFixed(1), 'Excluding cancelled orders'],
    ['Cancellation rate', `${data.insights.cancellationRate}%`, 'Of all orders'],
    ['Busiest pickup hour', formatHour(data.insights.busiestPickupHour), 'Most pickups start then'],
  ]
  const height = 38
  report.ensure(height)
  const y = report.y
  card(doc, { x: left, y, w: width, h: height })
  sectionTitle(doc, { x: left + 5, y: y + 3, eyebrow: 'Insights', title: 'Order Insights', caption: text.title })
  const w = (width - 10) / 4
  rows.forEach(([label, value, note], index) => {
    const x = left + 5 + index * w
    setText(doc, { size: 7.5, color: COLORS.muted })
    doc.text(label, x, y + 25)
    setText(doc, { size: 11, style: 'bold' })
    doc.text(value, x, y + 30.5)
    setText(doc, { size: 7, color: COLORS.muted })
    doc.text(note, x, y + 34.5)
  })
  report.y += height + GAP
}

function aiSummary(report, summary) {
  if (!summary) return
  const { doc, left, width } = report
  const points = summaryPoints(summary.summary)
  const textW = width - 12
  setText(doc, { size: 8.5 })
  const blocks = points.map((point) => ({ label: point.label, lines: doc.splitTextToSize(point.text, point.label ? textW - 20 : textW) }))
  const meta = `Generated ${stampText(new Date(summary.generatedAt))}${summary.generatedBy ? ` by ${summary.generatedBy}` : ''} · ${rangeText(summary.range).title}. AI can make mistakes, so check the figures before acting on it.`
  setText(doc, { size: 7.5 })
  const metaLines = doc.splitTextToSize(meta, textW)
  const height = 16 + blocks.reduce((sum, block) => sum + block.lines.length * 4 + 2.5, 0) + metaLines.length * 3.4 + 3
  report.ensure(height)
  report.mark('AI Summary')
  const y = report.y
  card(doc, { x: left, y, w: width, h: height, fill: COLORS.white })
  sectionTitle(doc, { x: left + 6, y: y + 3, eyebrow: 'AI Summary', title: 'Trend, Watch and Next Step' })
  let lineY = y + 19
  for (const block of blocks) {
    if (block.label) {
      setText(doc, { size: 8, style: 'bold', color: COLORS.deep })
      doc.text(block.label, left + 6, lineY)
    }
    setText(doc, { size: 8.5 })
    doc.text(block.lines, left + 6 + (block.label ? 20 : 0), lineY, { lineHeightFactor: 1.35 })
    lineY += block.lines.length * 4 + 2.5
  }
  setText(doc, { size: 7.5, color: COLORS.muted })
  doc.text(metaLines, left + 6, lineY + 1, { lineHeightFactor: 1.3 })
  report.y += height + GAP
}

function ordersChart(report, data, text) {
  const { doc, left, width } = report
  const height = 78
  report.ensure(height)
  report.mark('Orders Over Time')
  const y = report.y
  const total = data.orders.inRange
  card(doc, { x: left, y, w: width, h: height })
  sectionTitle(doc, {
    x: left + 5, y: y + 3, eyebrow: 'Orders', title: 'Orders Over Time',
    caption: `${formatNumber(total)} ${total === 1 ? 'order' : 'orders'} ${text.inPeriod}, ${UNIT_TEXT[data.orders.unit]}, ${TIME_ZONE_TEXT}`,
  })
  if (total === 0) {
    setText(doc, { size: 9, color: COLORS.muted })
    doc.text(data.range === 'all' ? 'No orders yet.' : `No orders ${text.inPeriod}.`, left + 5, y + 30)
  } else {
    const points = chartPoints(data.orders.series, data.orders.unit).map((point) => ({ label: point.label, value: point.count }))
    barChart(doc, { x: left + 4, y: y + 24, w: width - 9, h: height - 28, points })
  }
  report.y += height + GAP
}

function legendRows(doc, { x, y, w, rows, total }) {
  rows.forEach((row, index) => {
    const rowY = y + index * 6.2
    doc.setFillColor(...row.color)
    doc.roundedRect(x, rowY - 2.6, 2.8, 2.8, 0.6, 0.6, 'F')
    setText(doc, { size: 8.5 })
    doc.text(row.label, x + 5, rowY)
    setText(doc, { size: 8.5, color: COLORS.muted })
    doc.text(`${shareOf(row.count, total)}%`, x + w - 14, rowY, { align: 'right' })
    setText(doc, { size: 8.5, style: 'bold' })
    doc.text(formatNumber(row.count), x + w, rowY, { align: 'right' })
  })
}

function statusCard(doc, { x, y, w, h }, data, text) {
  const total = data.orders.inRange
  card(doc, { x, y, w, h })
  sectionTitle(doc, { x: x + 5, y: y + 3, eyebrow: 'Orders', title: 'Orders by Status', caption: `${formatNumber(total)} ${total === 1 ? 'order' : 'orders'} ${text.inPeriod}` })
  const rows = Object.entries(STATUS_LABELS).map(([key, label]) => ({ key, label, count: data.orders.byStatus[key] ?? 0, color: STATUS_COLORS[key] }))
  const barX = x + 5
  const barW = w - 10
  doc.saveGraphicsState()
  doc.roundedRect(barX, y + 23, barW, 4, 2, 2, null)
  doc.clip()
  doc.discardPath()
  doc.setFillColor(...COLORS.track)
  doc.rect(barX, y + 23, barW, 4, 'F')
  if (total > 0) {
    let at = barX
    for (const row of rows.filter((item) => item.count > 0)) {
      const segment = (row.count / total) * barW
      doc.setFillColor(...row.color)
      doc.rect(at, y + 23, segment, 4, 'F')
      at += segment
    }
  }
  doc.restoreGraphicsState()
  legendRows(doc, { x: x + 5, y: y + 35, w: w - 10, rows, total })
}

function cancelCard(doc, { x, y, w, h }, data, text) {
  const { cancellations } = data
  card(doc, { x, y, w, h })
  sectionTitle(doc, { x: x + 5, y: y + 3, eyebrow: 'Cancellations', title: 'Cancellations by Reason', caption: `${formatNumber(cancellations.total)} cancelled ${text.inPeriod}` })
  if (cancellations.total === 0) {
    setText(doc, { size: 8.5, color: COLORS.muted })
    doc.text(data.range === 'all' ? 'No cancelled orders yet.' : `No cancelled orders ${text.inPeriod}.`, x + 5, y + 26)
    return
  }
  const rows = cancellationRows(cancellations)
  const largest = Math.max(1, ...rows.map((row) => row.count))
  rows.forEach((row, index) => {
    const rowY = y + 25 + index * 8
    setText(doc, { size: 8 })
    doc.text(row.label, x + 5, rowY)
    setText(doc, { size: 8, style: 'bold' })
    doc.text(formatNumber(row.count), x + w - 5, rowY, { align: 'right' })
    meter(doc, { x: x + 5, y: rowY + 1.6, w: w - 10, share: row.count / largest, color: CANCEL_COLORS[row.key] })
  })
}

function breakdowns(report, data, text) {
  const { doc, left, width } = report
  const rows = cancellationRows(data.cancellations).length
  const height = Math.max(62, 30 + rows * 8)
  report.ensure(height)
  report.mark('Orders by Status and Cancellations')
  const w = (width - GAP) / 2
  statusCard(doc, { x: left, y: report.y, w, h: height }, data, text)
  cancelCard(doc, { x: left + w + GAP, y: report.y, w, h: height }, data, text)
  report.y += height + GAP
}

function topVendors(report, data, text) {
  const { doc, left, width } = report
  const vendors = data.topVendors
  const height = vendors.length ? 22 + vendors.length * 13 : 32
  report.ensure(height)
  report.mark('Top Vendors')
  const y = report.y
  card(doc, { x: left, y, w: width, h: height })
  sectionTitle(doc, { x: left + 5, y: y + 3, eyebrow: 'Vendors', title: 'Top Vendors', caption: `Most orders ${text.inPeriod}` })
  if (!vendors.length) {
    setText(doc, { size: 8.5, color: COLORS.muted })
    doc.text(data.range === 'all' ? 'No orders yet.' : `No orders ${text.inPeriod}.`, left + 5, y + 26)
  }
  const largest = Math.max(1, ...vendors.map((vendor) => vendor.orders))
  vendors.forEach((vendor, index) => {
    const rowY = y + 25 + index * 13
    doc.setFillColor(...COLORS.pale)
    doc.circle(left + 8, rowY - 1, 2.8, 'F')
    setText(doc, { size: 8, style: 'bold', color: COLORS.deep })
    doc.text(String(index + 1), left + 8, rowY + 0.4, { align: 'center' })
    setText(doc, { size: 9, style: 'bold' })
    doc.text(vendor.stallName, left + 14, rowY)
    doc.text(`${formatNumber(vendor.orders)} ${vendor.orders === 1 ? 'order' : 'orders'}`, left + width - 5, rowY, { align: 'right' })
    meter(doc, { x: left + 14, y: rowY + 1.8, w: width - 19, share: vendor.orders / largest, color: COLORS.primary })
    setText(doc, { size: 7.5, color: COLORS.muted })
    doc.text(`${formatNumber(vendor.completed)} completed · ${formatMoney(vendor.completedValue)}`, left + 14, rowY + 7)
  })
  report.y += height + GAP
}

export function overviewScope(range) {
  return [`Period: ${rangeText(range).title}`, `Times in ${TIME_ZONE_TEXT}`]
}

export function buildOverviewPdf({ data, summary, preparedBy, generatedAt, logo, font }) {
  const text = rangeText(data.range)
  const scope = overviewScope(data.range)
  const report = createReport({
    title: 'Overview Report', scope, generatedAt, logo, font,
    cover: { details: coverDetails({ preparedBy, generatedAt, scope }) },
  })
  report.mark('Executive Summary')
  findingsCard(report, { points: overviewPoints(data) })
  aiSummary(report, summary)
  hero(report, data, text)
  tiles(report, data, text)
  insights(report, data, text)
  ordersChart(report, data, text)
  breakdowns(report, data, text)
  topVendors(report, data, text)
  return report.finish()
}
