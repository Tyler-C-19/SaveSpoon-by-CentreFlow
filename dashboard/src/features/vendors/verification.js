const TIME_ZONE = 'Asia/Kuala_Lumpur'
const DAY_MS = 24 * 60 * 60 * 1000

export const FILTERS = ['all', 'waiting', 'verified', 'rejected']
export const DEFAULT_FILTER = 'all'

export const STATUS_LABELS = { all: 'All', waiting: 'Waiting', verified: 'Verified', rejected: 'Rejected' }

// The same list as backend/src/models/verificationOptions.js. Keep them in step.
export const REASONS = [
  ['incomplete_details', 'Stall details incomplete'],
  ['cannot_confirm_stall', "Can't confirm the stall at this address"],
  ['wrong_pin', 'Pickup pin is wrong'],
  ['phone_not_working', "Contact number doesn't work"],
  ['not_campus_vendor', 'Not a campus food vendor'],
  ['other', 'Other'],
]
export const MAX_NOTE = 200

export function filterOf(value) {
  return FILTERS.includes(value) ? value : DEFAULT_FILTER
}

export function reasonError(code, note = '') {
  if (!REASONS.some(([key]) => key === code)) return 'Choose a reason.'
  if (code === 'other' && !note.trim()) return 'Write the reason.'
  if (note.trim().length > MAX_NOTE) return `Keep the reason to ${MAX_NOTE} characters.`
  return ''
}

// What an admin can do from each status.
export function actionsFor(status) {
  if (status === 'waiting') return ['verify', 'reject']
  if (status === 'rejected') return ['verify']
  if (status === 'verified') return ['unverify']
  return []
}

export const ACTIONS = {
  verify: {
    button: 'Verify',
    title: (name) => `Verify ${name}?`,
    body: 'Customers will see the green Verified Vendor badge next to this stall. The vendor gets a notification.',
    confirm: 'Verify Stall',
    needsReason: false,
  },
  reject: {
    button: 'Reject',
    title: (name) => `Reject ${name}?`,
    body: 'The stall keeps selling, without a badge. The vendor sees the reason and gets a notification.',
    confirm: 'Reject Stall',
    needsReason: true,
  },
  unverify: {
    button: 'Remove Badge',
    title: (name) => `Remove the badge from ${name}?`,
    body: 'Customers stop seeing the Verified badge. The vendor sees the reason and gets a notification.',
    confirm: 'Remove Badge',
    needsReason: true,
  },
}

// Verifying a stall that was rejected before reads as Re-verify; it's the same decision.
const REVERIFY = {
  ...ACTIONS.verify,
  button: 'Re-verify',
  title: (name) => `Re-verify ${name}?`,
  confirm: 'Re-verify Stall',
}

export function actionText(action, status) {
  return action === 'verify' && status === 'rejected' ? REVERIFY : ACTIONS[action]
}

const HISTORY_TITLES = {
  verify: 'Verified',
  reject: 'Rejected',
  unverify: 'Badge removed',
  details_changed: 'Stall details changed',
  reverify_requested: 'Asked to be re-verified',
}

// The changes the vendor makes themselves, which put the stall back in the queue.
const VENDOR_ACTIONS = ['details_changed', 'reverify_requested']

const CHANGE_LABELS = {
  stallName: 'Stall name',
  phone: 'Contact number',
  address: 'Pickup address',
  pin: 'Map pin',
}

// A stored pin is "lat, lng".
function pinLink(text) {
  const [lat, lng] = (text ?? '').split(',').map((part) => Number(part.trim()))
  return Number.isFinite(lat) && Number.isFinite(lng) ? mapsUrl({ lat, lng }) : null
}

// What a vendor's edit changed, old to new, so the admin knows what to check. A moved pin links
// to where it is now.
function changeLines(changes = []) {
  return changes.map((change) => change.field === 'pin'
    ? { field: change.field, label: CHANGE_LABELS.pin, text: 'Moved', href: pinLink(change.to) }
    : { field: change.field, label: CHANGE_LABELS[change.field] ?? change.field, text: `${change.from || 'None'} → ${change.to || 'None'}`, href: null })
}

function byText(entry) {
  if (!VENDOR_ACTIONS.includes(entry.action)) return `By ${entry.adminName ?? 'an admin'}`
  // An edit while already waiting keeps the stall's place in the queue.
  return entry.from === 'waiting' ? 'By the vendor, while waiting.' : 'By the vendor. Back to waiting.'
}

// One line of the vendor's history: what happened, who did it, and what changed.
export function historyText(entry) {
  return {
    title: HISTORY_TITLES[entry.action] ?? 'Changed',
    by: byText(entry),
    reason: entry.reason ?? '',
    changes: changeLines(entry.changes),
  }
}

// The stall a history line is about. A vendor who deleted their account keeps their stall name
// in the history, marked as a deleted account.
export function historyStallName(entry) {
  const name = entry.stallName || 'Unknown stall'
  return entry.vendorDeleted ? `${name} (deleted account)` : name
}

// Search by stall name, owner, address or email; case and extra spaces don't matter.
export function matchesSearch(vendor, query) {
  const words = query.trim().toLowerCase().split(/\s+/).filter(Boolean)
  if (words.length === 0) return true
  const text = [vendor.stallName, vendor.ownerName, vendor.address, vendor.email].filter(Boolean).join(' ').toLowerCase()
  return words.every((word) => text.includes(word))
}

const dayKey = new Intl.DateTimeFormat('en-CA', { timeZone: TIME_ZONE })
const shortDate = new Intl.DateTimeFormat('en-GB', { day: 'numeric', month: 'short', year: 'numeric', timeZone: TIME_ZONE })
const dateTime = new Intl.DateTimeFormat('en-GB', {
  day: 'numeric', month: 'short', year: 'numeric', hour: '2-digit', minute: '2-digit', timeZone: TIME_ZONE,
})

export const formatDate = (value) => shortDate.format(new Date(value))
export const formatDateTime = (value) => dateTime.format(new Date(value))

// Whole days between two dates, counted in Malaysia time.
function daysBetween(from, to) {
  const start = Date.parse(dayKey.format(new Date(from)))
  const end = Date.parse(dayKey.format(new Date(to)))
  return Math.round((end - start) / DAY_MS)
}

// "Waiting since today", "Waiting 3 days", "Verified 12 Nov 2026".
export function sinceText(status, since, now = new Date()) {
  if (status !== 'waiting') return `${STATUS_LABELS[status]} ${formatDate(since)}`
  const days = daysBetween(since, now)
  if (days <= 0) return 'Waiting since today'
  return `Waiting ${days} day${days === 1 ? '' : 's'}`
}

export function mapsUrl(location) {
  if (!location) return null
  return `https://www.google.com/maps/search/?api=1&query=${location.lat},${location.lng}`
}

// The server answers 404 for a stall whose vendor deleted their account (or that never existed).
export const VENDOR_GONE = 'This vendor deleted their account.'
export const isGone = (err) => err?.status === 404

// The address bar keeps the filter and the open vendor, so a refresh or a link shows the same thing.
export function paramsFor(filter, vendorId, search = '') {
  const params = {}
  if (filter !== DEFAULT_FILTER) params.status = filter
  if (search) params.q = search
  if (vendorId) params.vendor = vendorId
  return params
}

// What an animated list shows while it changes. Each item is { key, value, phase } with phase
// 'shown', 'enter' (growing in) or 'leave' (closing where it was until it reports it's gone).
// The empty message is an item of its own, and it never shows together with rows.
export const EMPTY_KEY = 'empty'

export function firstShown(values, keyOf, hasEmpty = true) {
  if (values.length === 0) return hasEmpty ? [{ key: EMPTY_KEY, value: null, phase: 'shown' }] : []
  return values.map((value) => ({ key: keyOf(value), value, phase: 'shown' }))
}

export function nextShown(shown, values, keyOf, hasEmpty = true) {
  const rows = shown.filter((item) => item.key !== EMPTY_KEY)
  const empty = shown.find((item) => item.key === EMPTY_KEY)

  // The empty message and the rows swap at the same time: one grows while the other closes.
  if (values.length === 0) {
    const message = !hasEmpty ? []
      : empty ? [{ ...empty, phase: empty.phase === 'leave' ? 'enter' : empty.phase }]
        : [{ key: EMPTY_KEY, value: null, phase: 'enter' }]
    return [...message, ...rows.map((item) => ({ ...item, phase: 'leave' }))]
  }
  const closing = empty ? [{ ...empty, phase: 'leave' }] : []

  const wanted = new Set(values.map(keyOf))
  const before = new Map(rows.map((item) => [item.key, item]))
  const next = values.map((value) => {
    const key = keyOf(value)
    const old = before.get(key)
    if (!old) return { key, value, phase: 'enter' }
    return { key, value, phase: old.phase === 'leave' ? 'enter' : old.phase }
  })
  // A row that left stays just after the row that was above it.
  rows.forEach((item, index) => {
    if (wanted.has(item.key)) return
    let at = 0
    for (let above = index - 1; above >= 0; above -= 1) {
      const found = next.findIndex((row) => row.key === rows[above].key)
      if (found !== -1) {
        at = found + 1
        break
      }
    }
    next.splice(at, 0, { ...item, phase: 'leave' })
  })
  return [...closing, ...next]
}
