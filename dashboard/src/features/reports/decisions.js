import { LISTING_REASONS, MAX_NOTE, plural } from '../moderation/moderation'
import { REASONS as BADGE_REASONS } from '../vendors/verification'

const NOTE_NEEDED = {
  warned: 'Write the warning to send.',
  other: 'Write what was done.',
}

const SUPPORT_EMAIL = 'support@savespoon.com'
export const WARNING_TITLE = 'Account warning'

export function noteLabel(mode, outcome, kind) {
  if (mode === 'dismiss') return 'Why it is dismissed (for recordkeeping)'
  if (outcome === 'warned') return `Warning the ${kind === 'stall' ? 'stall' : 'customer'} will see`
  if (outcome === 'other') return 'What was done (for recordkeeping)'
  return 'Note for recordkeeping (optional)'
}

// What resolving with an outcome also does, from the report's resolveWith: the reasons to choose
// from and what the dialog says. Null when the outcome only records.
export function actionFor(outcome, option) {
  if (!option?.needed) return null
  if (outcome === 'listing_removed') {
    return { reasons: LISTING_REASONS, legend: 'Reason the vendor will see', confirm: 'Remove Listing and Resolve', activeOrders: option.activeOrders ?? 0 }
  }
  if (outcome === 'badge_removed') {
    return { reasons: BADGE_REASONS, legend: 'Reason the vendor will see', confirm: 'Remove Badge and Resolve' }
  }
  if (outcome === 'account_suspended') {
    const scheduled = (option.activeOrders ?? 0) > 0
    return {
      reasons: option.reasons ?? [],
      legend: 'Reason they will see',
      confirm: scheduled ? 'Schedule Suspension and Resolve' : 'Suspend and Resolve',
      role: option.role,
      counts: { activeOrders: option.activeOrders ?? 0, lastPickupEnd: option.lastPickupEnd ?? null },
    }
  }
  return null
}

// The same checks as the server, so a mistake shows before anything is sent.
export function decisionError(mode, outcome, note = '', action = null, actionReason = '', actionNote = '') {
  const text = note.trim()
  if (mode === 'resolve' && !outcome) return 'Choose an outcome.'
  if (mode === 'dismiss' && !text) return 'Write why the report is dismissed.'
  if (mode === 'resolve' && NOTE_NEEDED[outcome] && !text) return NOTE_NEEDED[outcome]
  if (text.length > MAX_NOTE) return `Keep the note to ${MAX_NOTE} characters.`
  if (action) {
    if (!actionReason) return 'Choose a reason.'
    if (actionReason === 'other' && !actionNote.trim()) return 'Write the reason.'
    if (actionNote.trim().length > MAX_NOTE) return `Keep the reason to ${MAX_NOTE} characters.`
  }
  return ''
}

// The warning as the account will see it in the app, a paragraph at a time.
export function warningPreview(note) {
  const reason = note.trim().replace(/[.!]+$/, '')
  return [
    `Reason: ${reason || '…'}.`,
    "Please follow SaveSpoon's rules. If this happens again, your account may be suspended.",
    `If you think this is a mistake, email ${SUPPORT_EMAIL} to appeal.`,
  ]
}

export function closeOthersLabel(count, kind) {
  return `Also close the ${count === 1 ? 'other open report' : `${plural(count, 'other open report')}`} about this ${kind === 'stall' ? 'stall' : 'customer'}`
}

// The Act on It buttons: each opens Resolve with its outcome chosen.
export function actionsFor(data) {
  const { report, stall, customer } = data
  const options = data.resolveWith ?? {}
  const canWarn = stall ? !stall.deleted && Boolean(stall.ownerId) : Boolean(customer) && !customer.deleted
  const buttons = []
  if (canWarn) buttons.push({ outcome: 'warned', label: stall ? 'Warn Stall Owner' : 'Warn Customer', icon: 'info', danger: false })
  if (options.listing_removed?.needed) buttons.push({ outcome: 'listing_removed', label: 'Remove Listing', icon: 'tag', danger: true })
  if (options.badge_removed?.needed) buttons.push({ outcome: 'badge_removed', label: 'Remove Badge', icon: 'seal', danger: true })
  if (options.account_suspended?.needed) {
    buttons.push({ outcome: 'account_suspended', label: stall ? 'Suspend Stall Owner' : 'Suspend Customer', icon: 'gavel', danger: true })
  }
  return { open: report.status === 'open', buttons }
}
