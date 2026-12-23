const TIME_ZONE = 'Asia/Kuala_Lumpur'
const day = new Intl.DateTimeFormat('en-GB', { day: 'numeric', month: 'short', timeZone: TIME_ZONE })
const time = new Intl.DateTimeFormat('en-GB', { hour: 'numeric', minute: '2-digit', hour12: true, timeZone: TIME_ZONE })

// "14 Dec, 5:00 pm–7:00 pm" in Malaysia time.
export function pickupWindow(listing) {
  if (!listing?.pickupStart || !listing?.pickupEnd) return ''
  const start = new Date(listing.pickupStart)
  const end = new Date(listing.pickupEnd)
  return `${day.format(start)}, ${time.format(start)}–${time.format(end)}`
}

// Listing states that look like a problem get the red chip; the rest are plain.
export const STATE_STYLES = {
  on_sale: 'is-verified',
  removed: 'is-rejected',
  stall_suspended: 'is-rejected',
  turned_off: 'is-muted',
  sold_out: 'is-muted',
  pickup_ended: 'is-muted',
  cancelled: 'is-muted',
}

const allergenLabel = (code) => `${code.charAt(0).toUpperCase()}${code.slice(1)}`

export function allergenText(listing) {
  const names = [...(listing.allergens ?? []).map(allergenLabel), ...(listing.otherAllergens ?? [])]
  return names.length ? names.join(', ') : 'None declared'
}
