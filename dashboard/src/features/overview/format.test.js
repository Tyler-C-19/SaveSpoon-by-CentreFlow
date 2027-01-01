import { describe, expect, test } from 'vitest'
import {
  bucketLabel, cancellationRows, changeFrom, chartPoints, formatHour, formatMoney, formatNumber, formatWhen, isRange, rangeText,
  shareOf, summaryPoints,
} from './format'

const CANCELS = {
  total: 6,
  customerByReason: { changed_mind: 3, ordered_by_mistake: 1, cannot_make_pickup: 0, other: 1, not_given: 0 },
  byVendor: 1,
}

describe('overview figures', () => {
  test('numbers and money are formatted for Malaysia', () => {
    expect(formatNumber(12345)).toBe('12,345')
    expect(formatNumber(41.6)).toBe('42')
    expect(formatNumber(undefined)).toBe('0')
    expect(formatMoney(1234.5)).toBe('RM 1,234.50')
    expect(formatMoney(0)).toBe('RM 0.00')
  })

  test('only the five ranges are known', () => {
    expect(['1d', '1w', '1m', '6m', 'all'].every(isRange)).toBe(true)
    expect(isRange('2w')).toBe(false)
  })

  test('range wording reads naturally, including all time', () => {
    expect(`${formatNumber(40)} orders ${rangeText('1w').inPeriod}`).toBe('40 orders in the last 7 days')
    expect(`${formatNumber(59)} orders ${rangeText('all').inPeriod}`).toBe('59 orders in total')
    expect(`Showing ${rangeText('all').period}`).toBe('Showing all time')
    expect(`Showing ${rangeText('1m').period}`).toBe('Showing the last 30 days')
    expect(rangeText('all').previous).toBe(null)
  })

  test('update times say today or the day, in Malaysian time', () => {
    const now = new Date('2026-12-07T04:00:00Z')
    expect(formatWhen('2026-12-07T03:11:00Z', now)).toBe('today at 11:11')
    expect(formatWhen('2026-12-05T15:58:00Z', now)).toBe('Sat 5 Dec at 23:58')
  })

  test('changes compare with the previous period', () => {
    expect(changeFrom(12, 10)).toEqual({ direction: 'up', percent: 20 })
    expect(changeFrom(5, 10)).toEqual({ direction: 'down', percent: 50 })
    expect(changeFrom(3, 3)).toEqual({ direction: 'same', percent: 0 })
    expect(changeFrom(4, 0)).toEqual({ direction: 'up', percent: null })
    expect(changeFrom(0, 0)).toEqual({ direction: 'same', percent: 0 })
    expect(changeFrom(4, null)).toBe(null)
  })

  test('pickup hours show as a one-hour window', () => {
    expect(formatHour(12)).toBe('12:00–13:00')
    expect(formatHour(23)).toBe('23:00–00:00')
    expect(formatHour(null)).toBe('None yet')
  })

  test('chart labels are short on the axis and full in the tooltip, in Malaysian time', () => {
    const hour = '2026-12-07T06:00:00.000Z'
    expect(bucketLabel(hour, 'hour')).toBe('14:00')
    expect(bucketLabel(hour, 'hour', { long: true })).toBe('Mon 7 Dec, 14:00')

    const day = '2026-12-06T16:00:00.000Z'
    expect(bucketLabel(day, 'day')).toBe('7/12')
    expect(bucketLabel(day, 'day', { long: true })).toBe('Mon 7 Dec')
    expect(bucketLabel(day, 'week', { long: true })).toBe('Week of 7 Dec')

    const month = '2026-11-30T16:00:00.000Z'
    expect(bucketLabel(month, 'month')).toBe('Dec 26')
    expect(bucketLabel(month, 'month', { long: true })).toBe('December 2026')

    expect(chartPoints([{ start: day, count: 2 }], 'day')).toEqual([
      { start: day, count: 2, label: '7/12', fullLabel: 'Mon 7 Dec' },
    ])
  })

  test('cancellations list every reason plus vendor cancels, most first, ties in the usual order', () => {
    const rows = cancellationRows(CANCELS)
    expect(rows.map((row) => row.label)).toEqual([
      'Changed My Mind', 'Ordered by Mistake', 'Other', 'Cancelled by Vendor', "Can't Make the Pickup Time",
    ])
    expect(rows.map((row) => row.count)).toEqual([3, 1, 1, 1, 0])
  })

  test('vendor cancels move up when they are the biggest group', () => {
    const rows = cancellationRows({ ...CANCELS, byVendor: 5 })
    expect(rows[0]).toMatchObject({ key: 'vendor', count: 5 })
  })

  test('orders with no reason only show when there are some', () => {
    const rows = cancellationRows({ ...CANCELS, customerByReason: { ...CANCELS.customerByReason, not_given: 2 } })
    expect(rows.find((row) => row.key === 'not_given')).toMatchObject({ label: 'No Reason Given', count: 2 })
  })

  test('orders cancelled by SaveSpoon only show when there are some', () => {
    const rows = cancellationRows({ ...CANCELS, bySaveSpoon: 2 })
    expect(rows.find((row) => row.key === 'savespoon')).toMatchObject({ label: 'Cancelled by SaveSpoon', count: 2 })
    expect(cancellationRows(CANCELS).some((row) => row.key === 'savespoon')).toBe(false)
  })

  test('shares are whole percentages and safe with no orders', () => {
    expect(shareOf(1, 3)).toBe(33)
    expect(shareOf(0, 0)).toBe(0)
  })

  test('a summary splits into labelled points, and an older paragraph stays one point', () => {
    expect(summaryPoints('Trend: Orders rose 12%.\nWatch: Cancels up.\nNext step: Call Roti House.')).toEqual([
      { label: 'Trend', text: 'Orders rose 12%.' },
      { label: 'Watch', text: 'Cancels up.' },
      { label: 'Next step', text: 'Call Roti House.' },
    ])
    expect(summaryPoints('Orders rose this week: 12 more than last.')).toEqual([
      { label: null, text: 'Orders rose this week: 12 more than last.' },
    ])
  })
})
