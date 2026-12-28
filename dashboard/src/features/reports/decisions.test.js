import { describe, expect, it } from 'vitest'
import { actionFor, actionsFor, closeOthersLabel, decisionError, noteLabel, warningPreview } from './decisions'

const open = { status: 'open', target: { kind: 'stall' } }

describe('resolving and dismissing reports', () => {
  it('checks the outcome and note like the server', () => {
    expect(decisionError('resolve', '', '')).toBe('Choose an outcome.')
    expect(decisionError('resolve', 'warned', ' ')).toBe('Write the warning to send.')
    expect(decisionError('resolve', 'other', '')).toBe('Write what was done.')
    expect(decisionError('resolve', 'account_suspended', '')).toBe('')
    expect(decisionError('dismiss', '', '')).toBe('Write why the report is dismissed.')
    expect(decisionError('dismiss', '', 'x'.repeat(201))).toBe('Keep the note to 200 characters.')
  })

  it('labels the note for what it is used for', () => {
    expect(noteLabel('resolve', 'warned', 'stall')).toBe('Warning the stall will see')
    expect(noteLabel('resolve', 'warned', 'customer')).toBe('Warning the customer will see')
    expect(noteLabel('resolve', 'listing_removed', 'stall')).toBe('Note for recordkeeping (optional)')
    expect(noteLabel('dismiss', '', 'stall')).toBe('Why it is dismissed (for recordkeeping)')
  })

  it('previews the warning as the app shows it, ending with the appeal line', () => {
    expect(warningPreview('Stall was closed at pickup.')).toEqual([
      'Reason: Stall was closed at pickup.',
      "Please follow SaveSpoon's rules. If this happens again, your account may be suspended.",
      'If you think this is a mistake, email support@savespoon.com to appeal.',
    ])
  })

  it('offers to close the other open reports', () => {
    expect(closeOthersLabel(1, 'stall')).toBe('Also close the other open report about this stall')
    expect(closeOthersLabel(3, 'customer')).toBe('Also close the 3 other open reports about this customer')
  })

  it('asks for the reason the stall or customer sees when resolving also does the action', () => {
    const listing = actionFor('listing_removed', { needed: true, activeOrders: 2 })
    expect(listing.confirm).toBe('Remove Listing and Resolve')
    expect(listing.activeOrders).toBe(2)
    expect(actionFor('badge_removed', { needed: true }).confirm).toBe('Remove Badge and Resolve')
    expect(actionFor('account_suspended', { needed: true, role: 'customer', reasons: [['no_shows', 'Repeated no-shows']], activeOrders: 0 }).confirm).toBe('Suspend and Resolve')
    expect(actionFor('account_suspended', { needed: true, role: 'customer', reasons: [], activeOrders: 1 }).confirm).toBe('Schedule Suspension and Resolve')
    expect(actionFor('listing_removed', { done: 'This listing is already removed.' })).toBeNull()
    expect(actionFor('warned', undefined)).toBeNull()

    expect(decisionError('resolve', 'listing_removed', '', listing, '')).toBe('Choose a reason.')
    expect(decisionError('resolve', 'listing_removed', '', listing, 'other', ' ')).toBe('Write the reason.')
    expect(decisionError('resolve', 'listing_removed', '', listing, 'food_safety')).toBe('')
  })

  it('offers an Act on It button for each action still to do', () => {
    const stall = { id: 's1', ownerId: 'u1', deleted: false }
    const all = { listing_removed: { needed: true }, badge_removed: { needed: true }, account_suspended: { needed: true } }
    expect(actionsFor({ report: open, stall, resolveWith: all }).buttons.map((button) => button.label))
      .toEqual(['Warn Stall Owner', 'Remove Listing', 'Remove Badge', 'Suspend Stall Owner'])
    const done = { listing_removed: { done: 'x' }, badge_removed: { done: 'x' }, account_suspended: { done: 'x' } }
    expect(actionsFor({ report: open, stall, resolveWith: done }).buttons.map((button) => button.label)).toEqual(['Warn Stall Owner'])

    const customer = { id: 'c1', deleted: false }
    expect(actionsFor({ report: { ...open, status: 'resolved' }, customer, resolveWith: {} }).open).toBe(false)
    expect(actionsFor({ report: open, customer, resolveWith: { account_suspended: { needed: true } } }).buttons.map((button) => button.label))
      .toEqual(['Warn Customer', 'Suspend Customer'])
    expect(actionsFor({ report: open, customer: { ...customer, deleted: true }, resolveWith: { account_suspended: { unavailable: 'x' } } }).buttons).toEqual([])
  })
})
