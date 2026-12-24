import { describe, expect, it } from 'vitest'
import {
  ALWAYS_CANCEL_REASONS, LISTING_FILTERS, LISTING_REASONS, ROLE_FILTERS, activeOrdersText, activeOrdersWarning, filterValue,
  listPath, moderationHistoryText, money, optionState, orderCountsText, paramsOf, pickupTime, reasonError, scheduledSuspensionNote,
} from './moderation'

describe('user and listing moderation', () => {
  it('needs a reason, and a written one for Other', () => {
    expect(reasonError('')).toBe('Choose a reason.')
    expect(reasonError('other', '  ')).toBe('Write the reason.')
    expect(reasonError('other', 'x'.repeat(201))).toBe('Keep the reason to 200 characters.')
    expect(reasonError('no_shows')).toBe('')
    expect(LISTING_REASONS.at(-1)[0]).toBe('other')
  })

  it('keeps only known filters, defaulting to All', () => {
    expect(filterValue(ROLE_FILTERS, 'vendor')).toBe('vendor')
    expect(filterValue(ROLE_FILTERS, 'admin')).toBe('all')
    expect(filterValue(LISTING_FILTERS, null)).toBe('all')
  })

  it('keeps filters, search and the open item in the address, leaving out the defaults', () => {
    expect(paramsOf({ role: 'all', status: 'suspended', q: '', user: null })).toEqual({ status: 'suspended' })
    expect(paramsOf({ status: 'removed', q: 'nasi', listing: 'l1' })).toEqual({ status: 'removed', q: 'nasi', listing: 'l1' })
  })

  it('asks the server for one page with the filters and trimmed search', () => {
    expect(listPath('/api/admin/users', { role: 'all', status: 'all', q: '' })).toBe('/api/admin/users')
    expect(listPath('/api/admin/users', { role: 'vendor', status: 'all', q: ' Siti Aminah ', page: 2 }))
      .toBe('/api/admin/users?role=vendor&q=Siti+Aminah&page=2')
    expect(listPath('/api/admin/listings', { status: 'removed', stall: 's1', q: '' })).toBe('/api/admin/listings?status=removed&stall=s1')
  })

  it('names each history entry and who made it', () => {
    expect(moderationHistoryText({ action: 'suspend', adminName: 'Admin One', reason: 'Repeated no-shows' }))
      .toEqual({ title: 'Account suspended', by: 'By Admin One', reason: 'Repeated no-shows' })
    expect(moderationHistoryText({ action: 'restore_listing' })).toEqual({ title: 'Listing restored', by: 'By an admin', reason: '' })
  })

  it('says when the last active pickup ends, in Malaysia time', () => {
    const now = new Date('2026-12-14T02:00:00Z')
    expect(pickupTime('2026-12-14T07:30:00Z', now)).toBe('3:30 pm')
    expect(pickupTime('2026-12-15T07:30:00Z', now)).toBe('15 Dec, 3:30 pm')
    const err = { message: 'This account has 2 active orders. You can suspend it once pickup has ended for all of them.', data: { lastPickupEnd: '2026-12-14T07:30:00Z' } }
    expect(activeOrdersText(err, now)).toBe(`${err.message} The last pickup ends at 3:30 pm.`)
    expect(activeOrdersText({ message: 'Choose a reason.' }, now)).toBe('Choose a reason.')
  })

  it('warns that active orders stay when a listing is removed', () => {
    expect(activeOrdersWarning(0)).toBe('')
    expect(activeOrdersWarning(1)).toMatch(/^1 active order stays as it is/)
    expect(activeOrdersWarning(3)).toMatch(/^3 active orders stay as they are/)
    expect(activeOrdersWarning(1, true)).toMatch(/^1 active order will be cancelled: the customer is told why/)
    expect(activeOrdersWarning(2, true)).toMatch(/^2 active orders will be cancelled/)
  })

  it('counts a vendor\'s received orders and a customer\'s placed ones', () => {
    const counts = { orders: 3, ordersCompleted: 2, activeOrders: 1 }
    expect(orderCountsText('vendor', counts)).toBe('3 orders received · 2 collected · 1 active order')
    expect(orderCountsText('customer', { ...counts, orders: 1, ordersCancelled: 3 }))
      .toBe('1 order placed · 2 collected · 3 cancelled · 1 active order')
  })

  it('says a suspension waits for active orders, when the last pickup ends and what happens meanwhile', () => {
    const now = new Date('2026-12-14T02:00:00Z')
    const counts = { activeOrders: 1, lastPickupEnd: '2026-12-14T07:30:00Z' }
    expect(scheduledSuspensionNote('customer', { activeOrders: 0 }, now)).toEqual([])
    const [why, meanwhile] = scheduledSuspensionNote('customer', counts, now)
    expect(why).toMatch(/^1 active order must finish first/)
    expect(why).toMatch(/The last pickup ends at 3:30 pm\.$/)
    expect(meanwhile).toMatch(/^Meanwhile they can't place new orders/)
    expect(scheduledSuspensionNote('vendor', counts, now)[1]).toMatch(/listings are hidden/)
  })

  it('names scheduled and cancelled suspensions in the history', () => {
    expect(moderationHistoryText({ action: 'schedule_suspension' }).title).toBe('Suspension scheduled for after current orders')
    expect(moderationHistoryText({ action: 'cancel_suspension' }).title).toBe('Scheduled suspension cancelled')
  })

  it('locks "Also cancel its active orders" on for food safety and leaves other reasons to the admin', () => {
    const option = { lockedFor: ALWAYS_CANCEL_REASONS }
    expect(optionState(option, 'food_safety', false)).toEqual({ shown: true, locked: true, checked: true })
    expect(optionState(option, 'duplicate', false)).toEqual({ shown: true, locked: false, checked: false })
    expect(optionState(option, 'duplicate', true)).toEqual({ shown: true, locked: false, checked: true })
    expect(optionState(option, '', false)).toEqual({ shown: true, locked: false, checked: false })
  })

  it('has no checkbox when the listing has no active orders', () => {
    expect(optionState(undefined, 'food_safety', true)).toEqual({ shown: false, locked: false, checked: false })
  })

  it('shows prices in ringgit', () => {
    expect(money(4.5)).toBe('RM 4.50')
  })
})
