import { describe, expect, it } from 'vitest'
import { changeText, noShowDates, noShowText, summaryIntro, summaryMeta, summaryPath } from './insights'

const latest = { generatedAt: '2026-12-16T13:05:00Z', generatedBy: 'Admin One', basis: { reports: 2, openReports: 2, noShows: 3 } }

describe('AI summary and no-shows', () => {
  it('reads a summary by ID, never by name', () => {
    expect(summaryPath({ kind: 'customer', id: 'c1' })).toBe('/api/admin/report-summary?customer=c1')
    expect(summaryPath({ kind: 'stall', id: 's 1' })).toBe('/api/admin/report-summary?stall=s%201')
  })

  it('counts no-shows with the last 30 days and the latest dates', () => {
    expect(noShowText({ total: 0 })).toBe('None')
    expect(noShowText(null)).toBe('None')
    expect(noShowText({ total: 3, lastDays: 2, days: 30 })).toBe('3 orders not collected · 2 in the last 30 days')
    expect(noShowDates({ total: 3, dates: [{ date: '2026-12-14', count: 2 }, { date: '2026-12-01', count: 1 }] })).toBe('14 Dec (2), 1 Dec')
    expect(noShowDates({ total: 12, dates: [{ date: '2026-12-14', count: 1 }] })).toBe('Latest: 14 Dec')
    expect(noShowDates({ total: 0, dates: [] })).toBe('')
  })

  it('says when the summary was made and from what, like the Overview', () => {
    const now = new Date('2026-12-16T15:00:00Z')
    expect(summaryMeta(latest, now)).toBe('Generated today at 21:05 from 2 reports and 3 no-shows. AI can make mistakes, so check the reports before acting on it.')
    expect(summaryMeta({ ...latest, basis: { reports: 1, openReports: 1, noShows: 0 } }, now)).toMatch(/ from 1 report\. AI can/)
    expect(summaryIntro('stall')).toMatch(/^Select Generate for a short summary of every report about this stall, .+ never names, emails or phone numbers\.$/)
  })

  it('says what changed since the summary was made', () => {
    expect(changeText(latest, latest.basis)).toBe('')
    expect(changeText(latest, { reports: 3, openReports: 3, noShows: 3 })).toBe('Since then: 1 new report. Generate again to include the changes.')
    expect(changeText(latest, { reports: 2, openReports: 0, noShows: 4 })).toBe('Since then: reports were closed, 1 new no-show. Generate again to include the changes.')
    expect(changeText(latest, { reports: 2, openReports: 2, noShows: 2 })).toBe('Since then: no-shows were collected after all. Generate again to include the changes.')
    expect(changeText(null, latest.basis)).toBe('')
  })
})
