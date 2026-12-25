import { describe, expect, it } from 'vitest'
import { moderationHistoryText } from '../moderation/moderation'
import { closedLine, emptyText, otherLine, reportParams, reportedByLine, reportedLine, reporterLine, shownFilters, statusOf, subjectLine, targetLine, trailOf } from './reports'

describe('reports page', () => {
  it('shows open reports unless the address names another status', () => {
    expect(statusOf(null)).toBe('open')
    expect(statusOf('resolved')).toBe('resolved')
    expect(statusOf('all')).toBe('all')
    expect(statusOf('nonsense')).toBe('all')
    expect(reportParams({ status: 'open', type: 'all', q: '', report: null })).toEqual({})
    expect(reportParams({ status: 'all', type: 'user', q: 'ali', report: 'r1' })).toEqual({ status: 'all', type: 'user', q: 'ali', report: 'r1' })
  })

  it('tells same-name stalls and customers apart', () => {
    expect(targetLine({ kind: 'stall', address: 'Arked Meranti', joinedAt: '2026-11-01T04:00:00Z' })).toBe('Arked Meranti · Joined 1 Nov 2026')
    expect(targetLine({ kind: 'customer', email: 'ali@example.com', joinedAt: '2026-11-01T04:00:00Z' })).toBe('ali@example.com · Joined 1 Nov 2026')
    expect(targetLine({ kind: 'customer', deleted: true })).toBe('Deleted account')
    expect(targetLine(null)).toBe('')
  })

  it('names what was reported, who reported it and who closed it', () => {
    expect(subjectLine({ typeLabel: 'Listing', subject: 'Nasi Lemak' })).toBe('Listing · Nasi Lemak')
    expect(subjectLine({ typeLabel: 'Stall', subject: null })).toBe('Stall')
    const report = { reporterName: 'Aina', createdAt: '2026-12-14T09:00:00Z', hasOrdered: true }
    expect(reporterLine(report, { role: 'customer' })).toBe('Aina (customer) · has ordered here')
    expect(reporterLine(report, { role: 'vendor', deleted: true })).toBe('Aina (vendor), deleted account · about their own order')
    expect(closedLine({ status: 'open' })).toBe('')
    expect(closedLine({ status: 'dismissed', resolvedByName: 'Admin One', resolvedAt: '2026-12-14T09:00:00Z' })).toMatch(/^Dismissed by Admin One on /)
  })

  it('has an empty message for every status and for a search', () => {
    expect(emptyText({ status: 'open' })).toBe('No open reports. All caught up.')
    expect(emptyText({ status: 'all', q: ' nasi ' })).toBe('No reports match "nasi".')
  })

  it('words the empty list for the rows on screen, not the filter still loading', () => {
    expect(emptyText(shownFilters(JSON.stringify({ status: 'dismissed', type: 'all', q: '' })))).toBe('No dismissed reports yet.')
    expect(shownFilters('not json')).toEqual({})
  })

  it('labels what was reported and who reported it', () => {
    const stall = { kind: 'stall', name: 'Kafe Cendana', address: 'Cafeteria B' }
    expect(reportedLine({ type: 'listing', subject: 'Mee Tarik', target: stall })).toBe('Reported: Mee Tarik (listing) at Kafe Cendana, Cafeteria B')
    expect(reportedLine({ type: 'listing_photo', subject: 'Mee Tarik', listingState: 'deleted', target: stall })).toBe('Reported: Mee Tarik (listing photo, now deleted) at Kafe Cendana, Cafeteria B')
    expect(reportedLine({ type: 'vendor', target: stall })).toBe('Reported: Kafe Cendana, Cafeteria B (stall)')
    expect(reportedLine({ type: 'user', target: { kind: 'customer', name: 'Customer One', email: 'c1@example.com', deleted: true } }))
      .toBe('Reported: Customer One (customer) · c1@example.com · deleted account')
    expect(reportedByLine({ reporterName: 'Pak Din', reporterRole: 'vendor', createdAt: '2026-12-14T04:00:00Z' })).toBe('Reported by: Pak Din (vendor) · 14 Dec 2026')
    expect(reportedByLine({ reporterName: 'Aina', reporterRole: 'customer', reporterDeleted: true, createdAt: '2026-12-14T04:00:00Z' }))
      .toBe('Reported by: Aina (customer), deleted account · 14 Dec 2026')
  })

  it('sums up a report in a list about the same stall or customer on one line', () => {
    const base = { reporterName: 'Customer One', createdAt: '2026-12-15T04:00:00Z' }
    expect(otherLine({ ...base, type: 'listing', subject: 'Mee Rebus' })).toBe('Mee Rebus (listing) · Reported by Customer One · 15 Dec 2026')
    expect(otherLine({ ...base, type: 'vendor' })).toBe('The stall · Reported by Customer One · 15 Dec 2026')
    expect(otherLine({ ...base, type: 'user', reporterName: 'Pak Din' })).toBe('Reported by Pak Din · 15 Dec 2026')
  })

  it('keeps the trail of reports opened from each other', () => {
    expect(trailOf('6b2201ff5e5ce88aca40428d,nope,6b0dac6f16c08029fce09edb')).toEqual(['6b2201ff5e5ce88aca40428d', '6b0dac6f16c08029fce09edb'])
    expect(trailOf(null)).toEqual([])
    expect(reportParams({ status: 'open', report: 'r2', from: 'r1' })).toEqual({ report: 'r2', from: 'r1' })
  })

  it('names a warning in the history', () => {
    expect(moderationHistoryText({ action: 'warn', adminName: 'Admin One', reason: 'Closed at pickup' }).title).toBe('Warning sent')
  })
})
