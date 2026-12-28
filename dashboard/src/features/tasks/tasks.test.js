import { describe, expect, it } from 'vitest'
import { badgeText, bellLabel, taskLines } from './tasks'

describe('admin tasks', () => {
  it('lists waiting vendors with a link to the Waiting filter', () => {
    expect(taskLines({ total: 3, items: [{ type: 'vendors_waiting', count: 3 }] })).toEqual([
      { type: 'vendors_waiting', count: 3, text: '3 vendors waiting for verification', to: '/vendors?status=waiting' },
    ])
    expect(taskLines({ items: [{ type: 'vendors_waiting', count: 1 }] })[0].text).toBe('1 vendor waiting for verification')
  })

  it('lists open reports with a link to the Reports page', () => {
    expect(taskLines({ total: 5, items: [{ type: 'vendors_waiting', count: 0 }, { type: 'reports_open', count: 1 }] })).toEqual([
      { type: 'reports_open', count: 1, text: '1 open report to review', to: '/reports' },
    ])
  })

  it('leaves out empty and unknown items', () => {
    expect(taskLines({ total: 0, items: [{ type: 'vendors_waiting', count: 0 }] })).toEqual([])
    expect(taskLines({ items: [{ type: 'reports_new', count: 2 }] })).toEqual([])
    expect(taskLines(null)).toEqual([])
  })

  it('shows no badge at 0 and caps it at 99+', () => {
    expect(badgeText(0)).toBe('')
    expect(badgeText(undefined)).toBe('')
    expect(badgeText(7)).toBe('7')
    expect(badgeText(120)).toBe('99+')
    expect(bellLabel(0)).toBe('Notifications, nothing to review')
    expect(bellLabel(4)).toBe('Notifications, 4 to review')
  })
})
