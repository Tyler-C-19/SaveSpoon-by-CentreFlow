import { describe, expect, it } from 'vitest'
import { LISTING_STATES } from '../moderation/moderation'
import { STATE_STYLES, allergenText, pickupWindow } from './listings'

describe('listings page', () => {
  it('shows the pickup window in Malaysia time', () => {
    expect(pickupWindow({ pickupStart: '2026-12-14T09:00:00Z', pickupEnd: '2026-12-14T11:00:00Z' })).toBe('14 Dec, 5:00 pm–7:00 pm')
    expect(pickupWindow({})).toBe('')
  })

  it('lists allergens like the app does', () => {
    expect(allergenText({ allergens: ['egg', 'peanut'], otherAllergens: ['Kiwi'] })).toBe('Egg, Peanut, Kiwi')
    expect(allergenText({ allergens: [] })).toBe('None declared')
  })

  it('has a label and a chip style for every state the server sends', () => {
    for (const state of ['on_sale', 'removed', 'stall_suspended', 'pickup_ended', 'turned_off', 'sold_out', 'cancelled']) {
      expect(LISTING_STATES[state]).toBeTruthy()
      expect(STATE_STYLES[state]).toBeTruthy()
    }
  })
})
