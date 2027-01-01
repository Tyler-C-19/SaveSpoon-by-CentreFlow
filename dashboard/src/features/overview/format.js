const TIME_ZONE = 'Asia/Kuala_Lumpur'

const numberFormat = new Intl.NumberFormat('en-MY')
const moneyFormat = new Intl.NumberFormat('en-MY', { minimumFractionDigits: 2, maximumFractionDigits: 2 })

const dayMonth = new Intl.DateTimeFormat('en-GB', { day: 'numeric', month: 'numeric', timeZone: TIME_ZONE })

// Day/month without leading zeros, such as 7/12, to keep axis labels short.
const shortDate = {
  format(date) {
    const parts = Object.fromEntries(dayMonth.formatToParts(date).map((part) => [part.type, part.value]))
    return `${Number(parts.day)}/${Number(parts.month)}`
  },
}

const SHORT_LABELS = {
  hour: new Intl.DateTimeFormat('en-GB', { hour: '2-digit', minute: '2-digit', timeZone: TIME_ZONE }),
  day: shortDate,
  week: shortDate,
  month: new Intl.DateTimeFormat('en-GB', { month: 'short', year: '2-digit', timeZone: TIME_ZONE }),
}

const LONG_LABELS = {
  hour: new Intl.DateTimeFormat('en-GB', { weekday: 'short', day: 'numeric', month: 'short', hour: '2-digit', minute: '2-digit', timeZone: TIME_ZONE }),
  day: new Intl.DateTimeFormat('en-GB', { weekday: 'short', day: 'numeric', month: 'short', timeZone: TIME_ZONE }),
  week: new Intl.DateTimeFormat('en-GB', { day: 'numeric', month: 'short', timeZone: TIME_ZONE }),
  month: new Intl.DateTimeFormat('en-GB', { month: 'long', year: 'numeric', timeZone: TIME_ZONE }),
}

// period: "Showing ...", inPeriod: after a count, title: on its own, previous: for comparisons.
export const RANGES = [
  { value: '1d', label: '1D', period: 'the last 24 hours', inPeriod: 'in the last 24 hours', title: 'Last 24 hours', previous: 'previous 24 hours' },
  { value: '1w', label: '1W', period: 'the last 7 days', inPeriod: 'in the last 7 days', title: 'Last 7 days', previous: 'previous 7 days' },
  { value: '1m', label: '1M', period: 'the last 30 days', inPeriod: 'in the last 30 days', title: 'Last 30 days', previous: 'previous 30 days' },
  { value: '6m', label: '6M', period: 'the last 6 months', inPeriod: 'in the last 6 months', title: 'Last 6 months', previous: 'previous 6 months' },
  { value: 'all', label: 'All', period: 'all time', inPeriod: 'in total', title: 'All time', previous: null },
]
export const DEFAULT_RANGE = '1w'

export const REASON_LABELS = {
  changed_mind: 'Changed My Mind',
  ordered_by_mistake: 'Ordered by Mistake',
  cannot_make_pickup: "Can't Make the Pickup Time",
  other: 'Other',
  not_given: 'No Reason Given',
}

export const STATUS_LABELS = {
  pending: 'Pending',
  confirmed: 'Confirmed',
  completed: 'Completed',
  cancelled: 'Cancelled',
}

export function isRange(value) {
  return RANGES.some((range) => range.value === value)
}

export function rangeText(value) {
  return RANGES.find((range) => range.value === value) ?? RANGES[1]
}

const dayOf = new Intl.DateTimeFormat('en-GB', { weekday: 'short', day: 'numeric', month: 'short', timeZone: TIME_ZONE })
const timeOf = new Intl.DateTimeFormat('en-GB', { hour: '2-digit', minute: '2-digit', timeZone: TIME_ZONE })

// "today at 01:11" or "Sat 21 Nov at 23:58", in Malaysian time.
export function formatWhen(value, now = new Date()) {
  const date = new Date(value)
  const day = dayOf.format(date) === dayOf.format(now) ? 'today' : dayOf.format(date)
  return `${day} at ${timeOf.format(date)}`
}

const POINT_LABEL = /^(Trend|Watch|Next step):\s*/

// The AI summary's lines; summaries saved before 28 Nov are one paragraph with no label.
export function summaryPoints(text) {
  return text
    .split('\n')
    .map((line) => line.trim())
    .filter(Boolean)
    .map((line) => {
      const match = line.match(POINT_LABEL)
      return match ? { label: match[1], text: line.slice(match[0].length) } : { label: null, text: line }
    })
}

// Change against the previous period, or null when there is nothing to compare with.
export function changeFrom(current, previous) {
  if (previous === null || previous === undefined) return null
  if (previous === 0) return current === 0 ? { direction: 'same', percent: 0 } : { direction: 'up', percent: null }
  const percent = Math.round(((current - previous) / previous) * 100)
  return { direction: percent > 0 ? 'up' : percent < 0 ? 'down' : 'same', percent: Math.abs(percent) }
}

export function formatNumber(value) {
  return numberFormat.format(Math.round(value ?? 0))
}

export function formatMoney(value) {
  return `RM ${moneyFormat.format(value ?? 0)}`
}

export function bucketLabel(start, unit, { long = false } = {}) {
  const date = new Date(start)
  if (long && unit === 'week') return `Week of ${LONG_LABELS.week.format(date)}`
  return (long ? LONG_LABELS : SHORT_LABELS)[unit].format(date)
}

export function chartPoints(series, unit) {
  return series.map((bucket) => ({
    ...bucket,
    label: bucketLabel(bucket.start, unit),
    fullLabel: bucketLabel(bucket.start, unit, { long: true }),
  }))
}

export function cancellationRows(cancellations) {
  const rows = Object.entries(REASON_LABELS)
    .map(([key, label]) => ({ key, label, count: cancellations.customerByReason[key] ?? 0 }))
    .filter((row) => row.key !== 'not_given' || row.count > 0)
  rows.push({ key: 'vendor', label: 'Cancelled by Vendor', count: cancellations.byVendor })
  if (cancellations.bySaveSpoon > 0) {
    rows.push({ key: 'savespoon', label: 'Cancelled by SaveSpoon', count: cancellations.bySaveSpoon })
  }
  return rows.sort((a, b) => b.count - a.count)
}

export function shareOf(count, total) {
  return total > 0 ? Math.round((count / total) * 100) : 0
}

// 12 -> "12:00–13:00"; no data -> "None yet".
export function formatHour(hour) {
  if (hour === null || hour === undefined) return 'None yet'
  const pad = (value) => String(value % 24).padStart(2, '0')
  return `${pad(hour)}:00–${pad(hour + 1)}:00`
}
