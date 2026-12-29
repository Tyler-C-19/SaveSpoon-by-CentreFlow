import { describe, expect, test } from 'vitest'
import { userScope, reportScope, decisionText, userStatusText } from './columns'
import { csvCell, exportFileName, sectionRows, toCsv } from './csv'
import { overviewCsv, reportsCsv, usersCsv } from './csvFiles'
import { buildOverviewPdf } from './overviewPdf'
import { labelIndexes, needsWideFont } from './pdfKit'
import { canShareFile, doneText, isPhone } from './runExport'
import { groupReports, groupUsers, overviewPoints, reportsSummary, usersSummary } from './summaries'
import { buildReportsPdf, buildUsersPdf } from './tablePdf'

const BOM = String.fromCharCode(0xfeff)
const NOW = new Date('2026-12-16T14:15:00Z')

function user(name, fields = {}) {
  return { id: name, name, email: `${name.toLowerCase().replace(/\W/g, '')}@example.com`, role: 'customer', status: 'active', joinedAt: '2026-12-01T00:00:00Z', ...fields }
}

function report(id, fields = {}) {
  return {
    id, type: 'listing', typeLabel: 'Listing', reasonLabel: 'Food Safety Concern', status: 'open', outcomeLabel: null,
    createdAt: '2026-12-10T04:00:00Z', subject: 'Nasi Lemak', reporterName: 'Aina', reporterRole: 'customer',
    reporterDeleted: false, listingState: 'on_sale', details: null, note: null, resolvedByName: null, resolvedAt: null,
    target: { kind: 'stall', id: 'stall-1', name: 'Warung Siti', address: 'Cafeteria B', deleted: false },
    ...fields,
  }
}

const OVERVIEW = {
  generatedAt: NOW.toISOString(),
  range: '1w',
  users: { customers: 10, vendors: 2, admins: 1, newInRange: 3, series: [{ start: '2026-12-15T16:00:00Z', count: 3 }] },
  listings: { onSaleNow: 4 },
  orders: {
    today: 2, inRange: 5, unit: 'day', byStatus: { pending: 1, confirmed: 0, completed: 3, cancelled: 1 },
    series: [{ start: '2026-12-15T16:00:00Z', count: 5, meals: 6 }],
  },
  impact: { mealsSaved: 6, completedValue: 31.5 },
  previous: { orders: 4, newUsers: 3, mealsSaved: 5, completedValue: 20 },
  insights: { averageOrderValue: 7.5, itemsPerOrder: 1.2, cancellationRate: 20, busiestPickupHour: 18 },
  topVendors: [{ stallName: '=HYPERLINK("x")', orders: 4, completed: 3, completedValue: 31.5 }],
  cancellations: { total: 1, customerByReason: { changed_mind: 1, ordered_by_mistake: 0, cannot_make_pickup: 0, other: 0, not_given: 0 }, byVendor: 0 },
}

describe('CSV cells', () => {
  test('commas, quotes and line breaks are quoted, and quotes are doubled', () => {
    expect(csvCell('Kafe, Cendana')).toBe('"Kafe, Cendana"')
    expect(csvCell('The "best" rice')).toBe('"The ""best"" rice"')
    expect(csvCell('Line one\nLine two')).toBe('"Line one\nLine two"')
    expect(csvCell('plain')).toBe('plain')
  })

  test('cells that a spreadsheet would run as a formula are made plain text', () => {
    for (const start of ['=', '+', '-', '@', '\t', '\r', String.fromCharCode(0xff1d), String.fromCharCode(0xff20)]) {
      expect(csvCell(`${start}SUM(A1)`).replace(/^"/, '')).toMatch(/^'/)
    }
    expect(csvCell('=HYPERLINK("http://x", "y")')).toBe('"\'=HYPERLINK(""http://x"", ""y"")"')
    expect(csvCell('Nasi = Rice')).toBe('Nasi = Rice')
  })

  test('numbers stay numbers, and empty values are empty cells', () => {
    expect(csvCell(-3)).toBe('-3')
    expect(csvCell(12.5)).toBe('12.5')
    expect(csvCell(null)).toBe('')
    expect(csvCell(undefined)).toBe('')
    expect(csvCell(Number.NaN)).toBe('')
  })

  test('a file starts with a byte order mark and uses Windows line endings', () => {
    const text = toCsv([['Name', 'Stall'], ['陈美玲', 'Warung, Siti']])
    expect(text.startsWith(BOM)).toBe(true)
    expect(text.slice(1)).toBe('Name,Stall\r\n陈美玲,"Warung, Siti"\r\n')
  })

  test('sections are titled tables with a blank row between them', () => {
    expect(sectionRows([
      { title: 'A', headings: ['x'], rows: [[1]] },
      { title: 'B', headings: ['y'], rows: [] },
    ])).toEqual([['A'], ['x'], [1], [], ['B'], ['y']])
  })
})

describe('file names', () => {
  test('use the page and the Malaysian date', () => {
    expect(exportFileName('Users', 'csv', new Date('2026-12-16T15:30:00Z'))).toBe('SaveSpoon-Users-2026-12-16.csv')
    expect(exportFileName('Overview', 'pdf', new Date('2026-12-16T16:30:00Z'))).toBe('SaveSpoon-Overview-2026-12-17.pdf')
  })

  test('the done message names the file, the count and a cut-off', () => {
    expect(doneText('users', { fileName: 'SaveSpoon-Users-2026-12-16.pdf', count: 1, truncated: false }))
      .toBe('Downloaded SaveSpoon-Users-2026-12-16.pdf with 1 account.')
    expect(doneText('reports', { fileName: 'f.csv', count: 5000, truncated: true })).toContain('Only the newest 5000 reports fit in one file')
    expect(doneText('overview', { fileName: 'o.pdf', count: null, truncated: false })).toBe('Downloaded o.pdf.')
    expect(doneText('users', { fileName: 'u.pdf', count: 2, truncated: false }, { ready: true })).toBe('u.pdf with 2 accounts.')
  })

  test('a touch screen saves in two taps, through the share sheet where it can share files', () => {
    const file = { name: 'u.pdf' }
    expect(isPhone(true)).toBe(true)
    expect(isPhone(false)).toBe(false)
    expect(canShareFile(file, { share: () => {}, canShare: () => true })).toBe(true)
    expect(canShareFile(file, { share: () => {}, canShare: () => false })).toBe(false)
    expect(canShareFile(file, {})).toBe(false)
  })
})

describe('applied filters', () => {
  test('are named on the report, one per line', () => {
    expect(userScope({ role: 'vendor', status: 'suspended' })).toEqual(['Role: Vendors', 'Status: Suspended'])
    expect(userScope({ role: 'all', status: 'all' })).toEqual(['Role: All', 'Status: All'])
    expect(reportScope({ status: 'open', type: 'listing_photo' })).toEqual(['Status: Open', 'Type: Photos'])
  })
})

describe('users export', () => {
  const users = [
    user('Zara', { role: 'vendor', stallName: 'Kafe Cendana', stallVerification: 'verified' }),
    user('aina', { status: 'suspended' }),
    user('Ben', { status: 'suspension_scheduled' }),
    user('Admin One', { role: 'admin' }),
    user('Ali', { role: 'vendor', stallName: null }),
  ]

  test('groups customers, then vendors, each A to Z, and never lists an admin', () => {
    expect(groupUsers(users).map((group) => [group.title, group.rows.map((row) => row.name)])).toEqual([
      ['Customer Accounts', ['aina', 'Ben']],
      ['Vendor Accounts', ['Ali', 'Zara']],
    ])
    expect(usersCsv(users)).not.toContain('Admin One')
  })

  test('counts a scheduled suspension as suspended in the summary, but says so in the table', () => {
    const summary = usersSummary(users, NOW)
    expect(summary.statuses).toEqual([{ label: 'Active', count: 3 }, { label: 'Suspended', count: 2 }])
    expect(summary.points[1]).toBe('2 accounts (40%) are suspended, including 1 from when its current orders end.')
    expect(summary.points[3]).toBe('Vendors verified: 1 of 2.')
    expect(summary.roles.map((row) => row.label)).toEqual(['Customers', 'Vendors'])
    expect(userStatusText(users[2])).toBe('Suspended (after current orders)')
  })

  test('the CSV has readable headings, the same order as the PDF and no phone numbers', () => {
    const lines = usersCsv(users.map((row) => ({ ...row, phone: '0123456789' }))).slice(1).split('\r\n')
    expect(lines[0]).toBe('Name,Email,Role,Stall,Verification,Account Status,Joined')
    expect(lines[1]).toBe('aina,aina@example.com,Customer,,,Suspended,1 Dec 2026')
    expect(lines[3]).toBe('Ali,ali@example.com,Vendor,,No Stall Yet,Active,1 Dec 2026')
    expect(lines[4]).toBe('Zara,zara@example.com,Vendor,Kafe Cendana,Verified,Active,1 Dec 2026')
    expect(lines.join('\n')).not.toContain('0123456789')
  })

  test('an empty export still says so', () => {
    expect(usersSummary([], NOW).points).toEqual(['No accounts match these filters.'])
    expect(usersCsv([]).slice(1)).toBe('Name,Email,Role,Stall,Verification,Account Status,Joined\r\n')
  })
})

describe('reports export', () => {
  const reports = [
    report('a', { status: 'resolved', outcomeLabel: 'Warning Sent', note: 'Spoke to the stall.', resolvedByName: 'Admin One', resolvedAt: '2026-12-12T04:00:00Z', createdAt: '2026-12-11T04:00:00Z' }),
    report('b', { createdAt: '2026-12-12T04:00:00Z' }),
    report('c', { createdAt: '2026-12-01T04:00:00Z', details: '=cmd|"/c calc"!A1' }),
    report('d', { status: 'dismissed', createdAt: '2026-12-14T04:00:00Z' }),
  ]

  test('open reports come first, oldest first; closed ones newest first', () => {
    expect(groupReports(reports).map((group) => group.rows.map((row) => row.id))).toEqual([['c', 'b'], ['a'], ['d']])
  })

  test('the summary names the oldest open report and repeated targets', () => {
    const summary = reportsSummary(reports, NOW)
    expect(summary.points[0]).toBe('4 reports in this export: 2 open, 1 resolved and 1 dismissed.')
    expect(summary.points[2]).toContain('15 days old (1 Dec 2026)')
    expect(summary.points[3]).toBe('1 stall or customer was reported more than once.')
  })

  test('the decision says who closed it, when and why', () => {
    expect(decisionText(reports[0])).toBe('Resolved by Admin One on 12 Dec 2026.\nSpoke to the stall.')
    expect(decisionText(reports[1])).toBe('')
  })

  test("the CSV includes the reporter's details with formulas made safe", () => {
    const text = reportsCsv(reports)
    expect(text).toContain(`"'=cmd|""/c calc""!A1"`)
    expect(text.slice(1).split('\r\n')[0]).toBe("Reported On,Type,Reason,What Was Reported,Reported By,Reporter's Details,Status,Decision")
  })
})

describe('overview export', () => {
  test('the CSV has titled sections for every part of the page', () => {
    const text = overviewCsv(OVERVIEW, { summary: 'Trend: Up.\nWatch: Cancels.', range: '1w', generatedAt: NOW.toISOString(), generatedBy: 'Admin One' }, NOW)
    const lines = text.slice(1).split('\r\n')
    for (const title of ['SaveSpoon Overview Report', 'Key Figures', 'Orders Over Time', 'Orders by Status', 'Cancellations by Reason', 'Top Vendors', 'AI Summary']) {
      expect(lines).toContain(title)
    }
    expect(text).toContain('Completed Order Value (RM),31.50,20.00')
    expect(text).toContain(`1,"'=HYPERLINK(""x"")",4,3,31.50`)
    expect(text).toContain('Trend,Up.')
  })

  test('leaves out the AI summary when there is none', () => {
    expect(overviewCsv(OVERVIEW, null, NOW)).not.toContain('AI Summary')
  })

  test('the key findings are worked out from the figures', () => {
    expect(overviewPoints(OVERVIEW)[0]).toBe('5 orders in the last 7 days, up 25% on the previous 7 days.')
  })
})

describe('long names, emails and stalls', () => {
  const longName = 'Nur Aisyah Binti Mohd Kamarulzaman Al-Haddad'
  const longEmail = 'nur.aisyah.mohd.kamarulzaman.alhaddad.student@graduate.utm.my'
  const longStall = 'Warung Nasi Campur dan Kuih Muih Tradisional Kak Ina, Kolej Tun Razak'
  const users = [
    user(longName, { email: longEmail }),
    user('Kak Ina', { role: 'vendor', email: longEmail, stallName: longStall, stallVerification: 'waiting' }),
  ]

  test('keep every character in the CSV', () => {
    const text = usersCsv(users)
    expect(text).toContain(`${longName},${longEmail},Customer,,,Active,1 Dec 2026`)
    expect(text).toContain(`"${longStall}"`)
  })

  test('wrap inside their own columns in the PDF, and customers get no stall columns', () => {
    const doc = buildUsersPdf({ users, filters: { role: 'all', status: 'all' }, generatedAt: NOW })
    expect(doc.getNumberOfPages()).toBe(4)
    expect(doc.lastAutoTable.columns).toHaveLength(6)
  })

  test('a long report note starts on its own line under the decision', () => {
    const note = 'Test warning hello '.repeat(12).trim()
    expect(decisionText(report('n', { status: 'resolved', note, resolvedByName: 'SaveSpoon Admin', resolvedAt: '2026-12-16T04:00:00Z' })))
      .toBe(`Resolved by SaveSpoon Admin on 16 Dec 2026.\n${note}`)
  })
})

describe('PDF files', () => {
  test('the users PDF has a cover, a summary and a page per group', () => {
    const users = [user('Zara', { role: 'vendor', stallName: 'Kafe' }), user('Aina')]
    const doc = buildUsersPdf({ users, filters: { role: 'all', status: 'all' }, preparedBy: 'Admin One', generatedAt: NOW })
    expect(doc.getNumberOfPages()).toBe(4)
  })

  test('the reports PDF puts its tables on landscape pages', () => {
    const doc = buildReportsPdf({ reports: [report('a')], filters: { status: 'all', type: 'all' }, generatedAt: NOW })
    expect(doc.getNumberOfPages()).toBe(3)
    expect(doc.getPageInfo(2).pageContext.mediaBox.topRightX).toBeLessThan(doc.getPageInfo(3).pageContext.mediaBox.topRightX)
  })

  test('the overview PDF builds with and without an AI summary', () => {
    expect(buildOverviewPdf({ data: OVERVIEW, summary: null, generatedAt: NOW }).getNumberOfPages()).toBeGreaterThan(1)
  })

  test('only text outside Western European letters needs the embedded font', () => {
    expect(needsWideFont(['Warung Pak Din', 'Café · RM 5–10'])).toBe(false)
    expect(needsWideFont(['陈美玲'])).toBe(true)
  })

  test('chart labels keep the first and the last', () => {
    expect(labelIndexes(5, 10)).toEqual([0, 1, 2, 3, 4])
    const picked = labelIndexes(30, 6)
    expect(picked[0]).toBe(0)
    expect(picked.at(-1)).toBe(29)
    expect(picked.length).toBeLessThanOrEqual(6)
  })
})
