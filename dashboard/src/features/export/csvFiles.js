import {
  STATUS_LABELS, bucketLabel, cancellationRows, formatHour, rangeText, shareOf, summaryPoints,
} from '../overview/format'
import { REPORT_COLUMNS, USER_COLUMNS } from './columns'
import { sectionRows, tableRows, toCsv } from './csv'
import { groupReports, groupUsers } from './summaries'

const money = (value) => (value ?? 0).toFixed(2)
const stamp = new Intl.DateTimeFormat('en-GB', {
  day: 'numeric', month: 'short', year: 'numeric', hour: '2-digit', minute: '2-digit', hourCycle: 'h23', timeZone: 'Asia/Kuala_Lumpur',
})
const when = (date) => `${stamp.format(new Date(date))} MYT (GMT+8)`

// The same order as the PDF: users by role and name, reports with open ones first.
export function usersCsv(users) {
  return toCsv(tableRows(USER_COLUMNS, groupUsers(users).flatMap((group) => group.rows)))
}

export function reportsCsv(reports) {
  return toCsv(tableRows(REPORT_COLUMNS, groupReports(reports).flatMap((group) => group.rows)))
}

export function overviewCsv(data, summary, generatedAt) {
  const text = rangeText(data.range)
  const previous = data.previous
  const before = (key) => (previous ? previous[key] : '')
  const sections = [
    {
      title: 'SaveSpoon Overview Report',
      headings: ['Field', 'Value'],
      rows: [
        ['Period', text.title],
        ['Times in', 'MYT (GMT+8)'],
        ['Generated', when(generatedAt)],
        ['Classification', 'Confidential, Internal Use Only'],
      ],
    },
    {
      title: 'Key Figures',
      headings: ['Figure', text.title, text.previous ? `Previous Period (${text.previous})` : 'Previous Period'],
      rows: [
        ['Meals Saved', data.impact.mealsSaved, before('mealsSaved')],
        ['Completed Order Value (RM)', money(data.impact.completedValue), previous ? money(previous.completedValue) : ''],
        ['Orders', data.orders.inRange, before('orders')],
        ['New Sign-ups', data.users.newInRange, before('newUsers')],
        ['Average Order Value (RM)', money(data.insights.averageOrderValue), ''],
        ['Items per Order', data.insights.itemsPerOrder, ''],
        ['Cancellation Rate (%)', data.insights.cancellationRate, ''],
        ['Busiest Pickup Hour', formatHour(data.insights.busiestPickupHour), ''],
        ['Customers (All Accounts)', data.users.customers, ''],
        ['Vendors (All Accounts)', data.users.vendors, ''],
        ['Listings on Sale (Right Now)', data.listings.onSaleNow, ''],
        ['Orders Today (Since Midnight)', data.orders.today, ''],
      ],
    },
    {
      title: 'Orders Over Time',
      headings: ['Period (MYT)', 'Orders', 'Meals Saved', 'New Sign-ups'],
      rows: data.orders.series.map((bucket, index) => [
        bucketLabel(bucket.start, data.orders.unit, { long: true }),
        bucket.count,
        bucket.meals,
        data.users.series[index]?.count ?? 0,
      ]),
    },
    {
      title: 'Orders by Status',
      headings: ['Status', 'Orders', 'Share (%)'],
      rows: Object.entries(STATUS_LABELS).map(([key, label]) => {
        const count = data.orders.byStatus[key] ?? 0
        return [label, count, shareOf(count, data.orders.inRange)]
      }),
    },
    {
      title: 'Cancellations by Reason',
      headings: ['Reason', 'Orders'],
      rows: cancellationRows(data.cancellations).map((row) => [row.label, row.count]),
    },
    {
      title: 'Top Vendors',
      headings: ['Rank', 'Stall', 'Orders', 'Completed', 'Completed Value (RM)'],
      rows: data.topVendors.map((vendor, index) => [index + 1, vendor.stallName, vendor.orders, vendor.completed, money(vendor.completedValue)]),
    },
  ]
  if (summary) {
    sections.push({
      title: 'AI Summary',
      headings: ['Point', 'Text'],
      rows: [
        ...summaryPoints(summary.summary).map((point) => [point.label ?? 'Summary', point.text]),
        ['Generated', `${when(summary.generatedAt)}${summary.generatedBy ? ` by ${summary.generatedBy}` : ''}, for ${rangeText(summary.range).title}`],
      ],
    })
  }
  return toCsv(sectionRows(sections))
}
