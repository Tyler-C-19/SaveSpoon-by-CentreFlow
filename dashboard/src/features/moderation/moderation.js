// Account suspension and listing removal. Account reasons come from the server for each account,
// since customers and vendors have different ones; keep the listing reasons in step with moderationOptions.js.
export const MAX_NOTE = 200

export const LISTING_REASONS = [
  ['food_safety', 'Food safety concern'],
  ['misleading', 'Misleading title, photo or price'],
  ['not_allowed', 'Not allowed on SaveSpoon'],
  ['inappropriate', 'Inappropriate content'],
  ['duplicate', 'Duplicate listing'],
  ['other', 'Other'],
]

export const ROLE_FILTERS = [['all', 'All'], ['customer', 'Customers'], ['vendor', 'Vendors']]
export const USER_STATUS_FILTERS = [['all', 'All'], ['active', 'Active'], ['suspended', 'Suspended']]
export const LISTING_FILTERS = [
  ['all', 'All'], ['on_sale', 'On Sale'], ['off_sale', 'Not on Sale'], ['removed', 'Removed'], ['suspended', 'Stall Suspended'],
]

export const ROLE_LABELS = { customer: 'Customer', vendor: 'Vendor', admin: 'Admin' }

export const LISTING_STATES = {
  on_sale: 'On Sale',
  removed: 'Removed',
  stall_suspended: 'Stall Suspended',
  pickup_ended: 'Pickup Ended',
  turned_off: 'Turned Off',
  sold_out: 'Sold Out',
  cancelled: 'Cancelled',
}

export function reasonError(code, note = '') {
  if (!code) return 'Choose a reason.'
  const text = note.trim()
  if (code === 'other' && !text) return 'Write the reason.'
  if (text.length > MAX_NOTE) return `Keep the reason to ${MAX_NOTE} characters.`
  return ''
}

// Only known filter values are used; anything else means All.
export function filterValue(options, value) {
  return options.some(([key]) => key === value) ? value : 'all'
}

// The address keeps the filters, the search and the open item, leaving out the defaults.
export function paramsOf(values) {
  const params = {}
  for (const [key, value] of Object.entries(values)) {
    if (value && value !== 'all') params[key] = value
  }
  return params
}

// The list request for one page.
export function listPath(base, { page = 1, q = '', ...filters }) {
  const params = new URLSearchParams()
  for (const [key, value] of Object.entries(filters)) {
    if (value && value !== 'all') params.set(key, value)
  }
  if (q.trim()) params.set('q', q.trim())
  if (page > 1) params.set('page', String(page))
  const query = params.toString()
  return query ? `${base}?${query}` : base
}

const HISTORY_TITLES = {
  suspend: 'Account suspended',
  unsuspend: 'Suspension lifted',
  schedule_suspension: 'Suspension scheduled for after current orders',
  cancel_suspension: 'Scheduled suspension cancelled',
  remove_listing: 'Listing removed',
  restore_listing: 'Listing restored',
  warn: 'Warning sent',
}

export function moderationHistoryText(entry) {
  return {
    title: HISTORY_TITLES[entry.action] ?? 'Changed',
    by: `By ${entry.adminName ?? 'an admin'}`,
    reason: entry.reason ?? '',
  }
}

const TIME_ZONE = 'Asia/Kuala_Lumpur'
const time = new Intl.DateTimeFormat('en-GB', { hour: 'numeric', minute: '2-digit', hour12: true, timeZone: TIME_ZONE })
const dayTime = new Intl.DateTimeFormat('en-GB', {
  day: 'numeric', month: 'short', hour: 'numeric', minute: '2-digit', hour12: true, timeZone: TIME_ZONE,
})
const dayKey = new Intl.DateTimeFormat('en-CA', { timeZone: TIME_ZONE })

// "3:30 pm" today, "15 Dec, 3:30 pm" on another day (Malaysia time).
export function pickupTime(value, now = new Date()) {
  const date = new Date(value)
  return dayKey.format(date) === dayKey.format(now) ? time.format(date) : dayTime.format(date)
}

// The server's refusal for an account with active orders, with when the last pickup ends.
export function activeOrdersText(err, now = new Date()) {
  const last = err?.data?.lastPickupEnd
  return last ? `${err.message} The last pickup ends at ${pickupTime(last, now)}.` : err?.message ?? ''
}

// A vendor's orders are the ones their stall received; a customer's are the ones they placed.
export function orderCountsText(role, counts) {
  const active = plural(counts.activeOrders, 'active order')
  return role === 'vendor'
    ? `${plural(counts.orders, 'order')} received · ${counts.ordersCompleted} collected · ${active}`
    : `${plural(counts.orders, 'order')} placed · ${counts.ordersCompleted} collected · ${counts.ordersCancelled ?? 0} cancelled · ${active}`
}

// Shown before a suspension that waits for the account's active orders, one paragraph per point:
// why it waits and until when, then what happens meanwhile.
export function scheduledSuspensionNote(role, counts, now = new Date()) {
  if (!counts?.activeOrders) return []
  const last = counts.lastPickupEnd ? ` The last pickup ends at ${pickupTime(counts.lastPickupEnd, now)}.` : ''
  const meanwhile = role === 'vendor'
    ? "Meanwhile their stall's listings are hidden, so no new orders come in, and they can still complete their existing orders."
    : "Meanwhile they can't place new orders, and can still collect their existing orders."
  return [
    `${plural(counts.activeOrders, 'active order')} must finish first, so the suspension starts when the last one is collected, cancelled or past pickup.${last}`,
    meanwhile,
  ]
}

export const money = (value) => `RM ${Number(value ?? 0).toFixed(2)}`

export const plural = (count, word) => `${count} ${word}${count === 1 ? '' : 's'}`

// "1 active order stays as it is." for the Remove dialog.
export function activeOrdersWarning(count, cancel = false) {
  if (!count) return ''
  if (cancel) {
    return count === 1
      ? '1 active order will be cancelled: the customer is told why, and a card payment is refunded.'
      : `${count} active orders will be cancelled: the customers are told why, and card payments are refunded.`
  }
  return count === 1
    ? '1 active order stays as it is: the vendor still prepares it and the customer still collects it.'
    : `${count} active orders stay as they are: the vendor still prepares them and the customers still collect them.`
}

// Removing a listing for these reasons always cancels its orders; keep in step with moderationService.js.
export const ALWAYS_CANCEL_REASONS = ['food_safety']

// How a dialog's checkbox looks for the chosen reason: ticked and locked for a reason in
// option.lockedFor, otherwise as the admin left it.
export function optionState(option, reason, ticked) {
  if (!option) return { shown: false, locked: false, checked: false }
  const locked = Boolean(option.lockedFor?.includes(reason))
  return { shown: true, locked, checked: locked || ticked }
}
