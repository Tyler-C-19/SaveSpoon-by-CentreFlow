import { plural } from '../moderation/moderation'
import { formatWhen } from '../overview/format'

const day = new Intl.DateTimeFormat('en-GB', { day: 'numeric', month: 'short', timeZone: 'UTC' })

export const SUMMARY_PATH = '/api/admin/report-summary'

// Summaries and no-shows are read by ID only, never by name.
export function summaryPath(target) {
  return `${SUMMARY_PATH}?${target.kind}=${encodeURIComponent(target.id)}`
}

export function noShowText(noShows) {
  if (!noShows?.total) return 'None'
  return `${plural(noShows.total, 'order')} not collected · ${noShows.lastDays} in the last ${noShows.days} days`
}

export const NO_SHOW_NOTE = 'Counted from orders still uncollected after their pickup day ended, not from reports.'

// The server sends the latest Malaysian days as "2026-12-14", each with how many: "14 Dec (2), 1 Dec".
export function noShowDates(noShows) {
  if (!noShows?.dates?.length) return ''
  const shown = noShows.dates.map(({ date, count }) => `${day.format(new Date(`${date}T00:00:00Z`))}${count > 1 ? ` (${count})` : ''}`)
  const covered = noShows.dates.reduce((sum, { count }) => sum + count, 0)
  return `${noShows.total > covered ? 'Latest: ' : ''}${shown.join(', ')}`
}

export const SUGGESTION_STYLES = {
  no_action: 'is-muted',
  dismiss: 'is-muted',
  warn: 'is-waiting',
  remove_listing: 'is-rejected',
  remove_badge: 'is-rejected',
  suspend: 'is-rejected',
}

// Worded like the Overview's AI summary.
export function summaryMeta(latest, now = new Date()) {
  const from = [plural(latest.basis.reports, 'report')]
  if (latest.basis.noShows) from.push(plural(latest.basis.noShows, 'no-show'))
  return `Generated ${formatWhen(latest.generatedAt, now)} from ${from.join(' and ')}. AI can make mistakes, so check the reports before acting on it.`
}

export function summaryIntro(kind) {
  const about = kind === 'stall' ? 'this stall' : 'this customer and their no-shows'
  return `Select Generate for a short summary of every report about ${about}, with a suggested next step. `
    + 'Only reasons, dates, counts and report text are sent, never names, emails or phone numbers.'
}

// What changed since the stored summary was made, or '' when nothing has.
export function changeText(latest, basis) {
  if (!latest || !basis) return ''
  const changes = []
  const more = basis.reports - latest.basis.reports
  if (more > 0) changes.push(`${plural(more, 'new report')}`)
  if (basis.openReports !== latest.basis.openReports && more <= 0) changes.push('reports were closed')
  const noShows = basis.noShows - latest.basis.noShows
  if (noShows > 0) changes.push(`${plural(noShows, 'new no-show')}`)
  if (noShows < 0) changes.push('no-shows were collected after all')
  if (!changes.length) return ''
  return `Since then: ${changes.join(', ')}. Generate again to include the changes.`
}
