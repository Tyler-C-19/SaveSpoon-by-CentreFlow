import { ROLE_FILTERS, ROLE_LABELS, USER_STATUS_FILTERS } from '../moderation/moderation'
import { REPORT_STATUS_FILTERS, REPORT_TYPE_FILTERS, reportedLine, reportedByLine } from '../reports/reports'
import { formatDate } from '../vendors/verification'

const USER_STATUS = { suspended: 'Suspended', suspension_scheduled: 'Suspended (after current orders)' }
const REPORT_STATUS = { open: 'Open', resolved: 'Resolved', dismissed: 'Dismissed' }
const VERIFICATION = { verified: 'Verified', waiting: 'Waiting for Review', rejected: 'Rejected' }

const labelOf = (options, value) => options.find(([key]) => key === value)?.[1] ?? 'All'
const after = (prefix, text) => text.replace(prefix, '')

export function userStatusText(user) {
  return USER_STATUS[user.status] ?? 'Active'
}

// A vendor's stall check, as on the Vendors page; customers have none.
export function verificationText(user) {
  if (user.role !== 'vendor') return ''
  return VERIFICATION[user.stallVerification] ?? 'No Stall Yet'
}

export const USER_COLUMNS = [
  { heading: 'Name', value: (user) => user.name, width: 32 },
  { heading: 'Email', value: (user) => user.email, width: 42 },
  { heading: 'Role', value: (user) => ROLE_LABELS[user.role] ?? user.role, width: 16, align: 'center' },
  { heading: 'Stall', value: (user) => user.stallName ?? '', width: 28 },
  { heading: 'Verification', value: verificationText, width: 22, align: 'center' },
  { heading: 'Account Status', value: userStatusText, width: 28, align: 'center' },
  { heading: 'Joined', value: (user) => formatDate(user.joinedAt), width: 22, align: 'center' },
]

// Each [heading, width]; widths are shares of the page, with room for a whole email on one line.
const userColumns = (...picked) => picked.map(([heading, width]) => ({ ...USER_COLUMNS.find((column) => column.heading === heading), width }))

// In the PDF each role gets only the columns that apply to it.
export const USER_TABLE_COLUMNS = {
  customer: userColumns(['Name', 46], ['Email', 64], ['Account Status', 40], ['Joined', 32]),
  vendor: userColumns(['Name', 26], ['Email', 54], ['Stall', 32], ['Verification', 24], ['Account Status', 24], ['Joined', 22]),
}

export function decisionText(report) {
  if (report.status === 'open') return ''
  const when = report.resolvedAt ? ` on ${formatDate(report.resolvedAt)}` : ''
  const by = report.resolvedByName ? ` by ${report.resolvedByName}` : ''
  return [`${REPORT_STATUS[report.status]}${by}${when}.`, report.note].filter(Boolean).join('\n')
}

export const REPORT_COLUMNS = [
  { heading: 'Reported On', value: (report) => formatDate(report.createdAt), width: 20, align: 'center' },
  { heading: 'Type', value: (report) => report.typeLabel, width: 15, align: 'center' },
  { heading: 'Reason', value: (report) => report.reasonLabel, width: 24 },
  { heading: 'What Was Reported', value: (report) => after('Reported: ', reportedLine(report)), width: 46 },
  { heading: 'Reported By', value: (report) => after('Reported by: ', reportedByLine(report)).replace(/ · [^·]+$/, ''), width: 30 },
  { heading: "Reporter's Details", value: (report) => report.details ?? '', width: 46 },
  { heading: 'Status', value: (report) => [REPORT_STATUS[report.status], report.outcomeLabel].filter(Boolean).join(': '), width: 24, align: 'center' },
  { heading: 'Decision', value: decisionText, width: 46 },
]

export function userScope({ role, status }) {
  return [`Role: ${labelOf(ROLE_FILTERS, role)}`, `Status: ${labelOf(USER_STATUS_FILTERS, status)}`]
}

export function reportScope({ status, type }) {
  return [`Status: ${labelOf(REPORT_STATUS_FILTERS, status)}`, `Type: ${labelOf(REPORT_TYPE_FILTERS, type)}`]
}
