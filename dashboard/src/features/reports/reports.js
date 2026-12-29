import { filterValue, paramsOf } from '../moderation/moderation'
import { formatDate, formatDateTime } from '../vendors/verification'

export const REPORT_STATUS_FILTERS = [['open', 'Open'], ['resolved', 'Resolved'], ['dismissed', 'Dismissed'], ['all', 'All']]
export const REPORT_TYPE_FILTERS = [['all', 'All'], ['listing', 'Listings'], ['listing_photo', 'Photos'], ['vendor', 'Stalls'], ['user', 'Customers']]
export const DEFAULT_STATUS = 'open'

export const STATUS_CHIPS = {
  open: ['Open', 'is-waiting'],
  resolved: ['Resolved', 'is-verified'],
  dismissed: ['Dismissed', 'is-muted'],
}

const EMPTY_TEXT = {
  open: 'No open reports. All caught up.',
  resolved: 'No resolved reports yet.',
  dismissed: 'No dismissed reports yet.',
  all: 'No reports yet.',
}

// Open reports show by default, so the address only names another status.
export function statusOf(value) {
  if (!value) return DEFAULT_STATUS
  return value === 'all' ? 'all' : filterValue(REPORT_STATUS_FILTERS, value)
}

export const MAX_TRAIL = 5

// The reports opened before this one, newest first, from the address.
export function trailOf(value) {
  return (value ?? '').split(',').filter((id) => /^[a-f\d]{24}$/i.test(id)).slice(0, MAX_TRAIL)
}

export function reportParams({ status, ...rest }) {
  const params = paramsOf(rest)
  if (status !== DEFAULT_STATUS) params.status = status
  return params
}

// The empty message follows the filters of the rows on screen, not the ones still loading.
export function emptyText({ status = 'all', q = '' } = {}) {
  return q.trim() ? `No reports match "${q.trim()}".` : EMPTY_TEXT[status] ?? EMPTY_TEXT.all
}

export function shownFilters(key) {
  try {
    return JSON.parse(key) ?? {}
  } catch {
    return {}
  }
}

// "Listing · Nasi Lemak" or "Stall · Warung Siti".
export function subjectLine(report) {
  return [report.typeLabel, report.subject].filter(Boolean).join(' · ')
}

// Something to tell same-name stalls or customers apart: the stall's address or the customer's
// email, and when they joined.
export function targetLine(target) {
  if (!target) return ''
  if (target.deleted) return 'Deleted account'
  const parts = [target.kind === 'stall' ? target.address : target.email]
  if (target.joinedAt) parts.push(`Joined ${formatDate(target.joinedAt)}`)
  return parts.filter(Boolean).join(' · ')
}

const ROLE_NAMES = { customer: 'customer', vendor: 'vendor' }

// What was reported, named with its kind and something to tell same names apart:
// "Reported: Mee Tarik (listing) at Kafe Cendana, Cafeteria B".
export function reportedLine(report) {
  const target = report.target ?? {}
  const gone = target.deleted ? ' · deleted account' : ''
  if (report.type === 'user') return `Reported: ${target.name ?? 'A customer'} (customer)${target.email ? ` · ${target.email}` : ''}${gone}`
  const where = [target.name, target.address].filter(Boolean).join(', ')
  if (report.type === 'vendor') return `Reported: ${where || 'A stall'} (stall)${gone}`
  const kind = report.type === 'listing_photo' ? 'listing photo' : 'listing'
  const deleted = report.listingState === 'deleted' ? ', now deleted' : ''
  return `Reported: ${report.subject ?? 'A listing'} (${kind}${deleted})${where ? ` at ${where}` : ''}${gone}`
}

export function reportedByLine(report) {
  const role = ROLE_NAMES[report.reporterRole] ? ` (${ROLE_NAMES[report.reporterRole]})` : ''
  const gone = report.reporterDeleted ? ', deleted account' : ''
  return `Reported by: ${report.reporterName}${role}${gone} · ${formatDate(report.createdAt)}`
}

// One line for a report in a list of reports about the same stall or customer:
// "Mee Rebus (listing) · by Customer One · 15 Dec 2026".
export function otherLine(report) {
  const kind = report.type === 'listing_photo' ? 'listing photo' : 'listing'
  const what = report.type === 'vendor' ? 'The stall'
    : report.type === 'user' ? null
      : `${report.subject ?? 'A listing'} (${kind}${report.listingState === 'deleted' ? ', now deleted' : ''})`
  return [what, `Reported by ${report.reporterName}`, formatDate(report.createdAt)].filter(Boolean).join(' · ')
}

// The reporter in the panel: "Aina (customer) · has ordered here".
export function reporterLine(report, reporter) {
  const role = ROLE_NAMES[reporter?.role] ? ` (${ROLE_NAMES[reporter.role]})` : ''
  const gone = reporter?.deleted ? ', deleted account' : ''
  const ordered = report.hasOrdered ? (reporter?.role === 'vendor' ? ' · about their own order' : ' · has ordered here') : ''
  return `${report.reporterName}${role}${gone}${ordered}`
}

export function closedLine(report) {
  if (report.status === 'open' || !report.resolvedAt) return ''
  const verb = report.status === 'resolved' ? 'Resolved' : 'Dismissed'
  const by = report.resolvedByName ? ` by ${report.resolvedByName}` : ''
  return `${verb}${by} on ${formatDateTime(report.resolvedAt)}`
}

export const ORDER_STATUS_LABELS = {
  awaiting_payment: 'Awaiting payment',
  pending: 'Pending',
  confirmed: 'Confirmed',
  completed: 'Collected',
  cancelled: 'Cancelled',
}
