import { plural } from '../moderation/moderation'
import { formatDate } from '../vendors/verification'
import { changeFrom, formatMoney, formatNumber, rangeText, shareOf } from '../overview/format'

const DAY_MS = 24 * 60 * 60 * 1000
const byName = (a, b) => (a.name ?? '').localeCompare(b.name ?? '', 'en', { sensitivity: 'base' })
const oldestFirst = (a, b) => new Date(a.createdAt) - new Date(b.createdAt)
const newestFirst = (a, b) => new Date(b.createdAt) - new Date(a.createdAt)

function countBy(rows, keyOf) {
  const counts = new Map()
  for (const row of rows) counts.set(keyOf(row), (counts.get(keyOf(row)) ?? 0) + 1)
  return counts
}

// Admin accounts are staff, not people using SaveSpoon, so they are never exported.
const USER_GROUPS = [['customer', 'Customer Accounts'], ['vendor', 'Vendor Accounts']]
const ROLE_NAMES = { customer: 'Customers', vendor: 'Vendors' }

// Customers, then vendors, as in the Users filter; each A to Z by name.
export function groupUsers(users) {
  return USER_GROUPS
    .map(([role, title]) => ({ role, title, rows: users.filter((user) => user.role === role).sort(byName) }))
    .filter((group) => group.rows.length)
}

const REPORT_GROUPS = [
  ['open', 'Open: oldest first, to review next', oldestFirst, 'Open Reports'],
  ['resolved', 'Resolved: newest first', newestFirst, 'Resolved Reports'],
  ['dismissed', 'Dismissed: newest first', newestFirst, 'Dismissed Reports'],
]

export function groupReports(reports) {
  return REPORT_GROUPS
    .map(([status, title, order, mark]) => ({ title, mark, rows: reports.filter((report) => report.status === status).sort(order) }))
    .filter((group) => group.rows.length)
}

const isSuspended = (user) => user.status === 'suspended' || user.status === 'suspension_scheduled'

export function usersSummary(users, now = new Date()) {
  const roles = countBy(users, (user) => user.role)
  const suspended = users.filter(isSuspended).length
  const scheduled = users.filter((user) => user.status === 'suspension_scheduled').length
  const recent = users.filter((user) => now - new Date(user.joinedAt) <= 30 * DAY_MS).length
  const vendors = roles.get('vendor') ?? 0
  const verified = users.filter((user) => user.role === 'vendor' && user.stallVerification === 'verified').length
  const waiting = users.filter((user) => user.role === 'vendor' && user.stallVerification === 'waiting').length
  const newest = [...users].sort((a, b) => new Date(b.joinedAt) - new Date(a.joinedAt))[0]

  const points = []
  if (!users.length) return { tiles: [], points: ['No accounts match these filters.'], roles: [], statuses: [] }
  points.push(`${plural(users.length, 'account')} in this export: ${formatNumber(roles.get('customer') ?? 0)} customers and ${formatNumber(vendors)} vendors.`)
  const later = scheduled ? `, including ${scheduled} from when ${scheduled === 1 ? 'its' : 'their'} current orders end` : ''
  points.push(suspended
    ? `${plural(suspended, 'account')} (${shareOf(suspended, users.length)}%) ${suspended === 1 ? 'is' : 'are'} suspended${later}.`
    : 'No accounts are suspended.')
  points.push(`${plural(recent, 'account')} joined in the last 30 days; the newest joined on ${formatDate(newest.joinedAt)}.`)
  if (vendors) points.push(`Vendors verified: ${formatNumber(verified)} of ${formatNumber(vendors)}${waiting ? `, with ${waiting} waiting for review` : ''}.`)

  return {
    tiles: [
      ['Accounts', formatNumber(users.length), 'In this export'],
      ['Active', formatNumber(users.length - suspended), 'Can sign in'],
      ['Suspended', formatNumber(suspended), scheduled ? `${scheduled} after current orders` : 'Blocked from signing in'],
      ['New in 30 Days', formatNumber(recent), 'Joined recently'],
    ],
    points,
    roles: USER_GROUPS.map(([role]) => ({ label: ROLE_NAMES[role], count: roles.get(role) ?? 0 })),
    statuses: [
      { label: 'Active', count: users.length - suspended },
      { label: 'Suspended', count: suspended },
    ],
  }
}

export function reportsSummary(reports, now = new Date()) {
  if (!reports.length) return { tiles: [], points: ['No reports match these filters.'], statuses: [], types: [], reasons: [] }
  const statuses = countBy(reports, (report) => report.status)
  const types = countBy(reports, (report) => report.typeLabel)
  const reasons = [...countBy(reports, (report) => report.reasonLabel)].sort((a, b) => b[1] - a[1])
  const open = reports.filter((report) => report.status === 'open').sort(oldestFirst)
  const oldestDays = open.length ? Math.floor((now - new Date(open[0].createdAt)) / DAY_MS) : 0
  const targets = [...countBy(reports, (report) => `${report.target?.kind}:${report.target?.id ?? report.target?.name}`)]
  const repeated = targets.filter(([, count]) => count > 1).length

  const points = [
    `${plural(reports.length, 'report')} in this export: ${formatNumber(open.length)} open, ${formatNumber(statuses.get('resolved') ?? 0)} resolved and ${formatNumber(statuses.get('dismissed') ?? 0)} dismissed.`,
    `Most common reason: ${reasons[0][0]} (${plural(reasons[0][1], 'report')}, ${shareOf(reasons[0][1], reports.length)}%).`,
  ]
  if (open.length) points.push(`The oldest open report is ${plural(oldestDays, 'day')} old (${formatDate(open[0].createdAt)}); open reports are listed oldest first.`)
  else points.push('No reports are waiting for a decision.')
  if (repeated) points.push(`${repeated} ${repeated === 1 ? 'stall or customer was' : 'stalls or customers were'} reported more than once.`)

  return {
    tiles: [
      ['Reports', formatNumber(reports.length), 'In this export'],
      ['Open', formatNumber(open.length), open.length ? `Oldest ${plural(oldestDays, 'day')}` : 'All caught up'],
      ['Resolved', formatNumber(statuses.get('resolved') ?? 0), 'Action taken'],
      ['Dismissed', formatNumber(statuses.get('dismissed') ?? 0), 'No action needed'],
    ],
    points,
    types: [...types].sort((a, b) => b[1] - a[1]).map(([label, count]) => ({ label, count })),
    reasons: reasons.slice(0, 6).map(([label, count]) => ({ label, count })),
  }
}

export function overviewPoints(data) {
  const text = rangeText(data.range)
  const points = []
  const orders = data.orders.inRange
  const change = data.previous ? changeFrom(orders, data.previous.orders) : null
  const trend = !change ? '' : change.direction === 'same' ? `, the same as the ${text.previous}`
    : change.percent === null ? `, up from none in the ${text.previous}`
      : `, ${change.direction} ${change.percent}% on the ${text.previous}`
  points.push(`${plural(orders, 'order')} ${text.inPeriod}${trend}.`)
  points.push(`${formatNumber(data.impact.mealsSaved)} meals saved from completed orders, worth ${formatMoney(data.impact.completedValue)}.`)
  if (orders) {
    points.push(`${shareOf(data.orders.byStatus.completed ?? 0, orders)}% of orders were completed and ${data.insights.cancellationRate}% were cancelled.`)
  }
  const [top] = data.topVendors
  if (top && orders) points.push(`${top.stallName} had the most orders (${formatNumber(top.orders)}, ${shareOf(top.orders, orders)}% of all orders).`)
  points.push(`${formatNumber(data.users.newInRange)} new sign-ups; ${formatNumber(data.listings.onSaleNow)} listings on sale right now.`)
  return points
}
