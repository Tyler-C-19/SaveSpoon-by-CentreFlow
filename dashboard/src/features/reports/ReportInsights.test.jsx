import { afterEach, beforeEach, expect, test } from 'vitest'
import { click, draw, fakeServer, isOff, pageText } from '../../testing/page'
import { AuthContext } from '../../core/auth/authContext'
import ReportInsights from './ReportInsights'
import UserNoShows from './UserNoShows'
import { SUMMARY_PATH } from './insights'

const AUTH = { token: 'token' }
const PATH = `${SUMMARY_PATH}?customer=c1`
const DATA = { report: { status: 'open', target: { kind: 'customer', id: 'c1' } }, openOthers: 0, others: [] }
const FAILED = { error: 'Too many requests.' }
const FOUND = { latest: null, changed: false, basis: null, noShows: { total: 0, dates: [], days: 30, lastDays: 0 } }
const signedIn = (children) => <AuthContext.Provider value={AUTH}>{children}</AuthContext.Provider>

let server
let page

beforeEach(() => { server = fakeServer() })
afterEach(() => page.remove())

test('a summary that fails to load says why, and Generate still works', async () => {
  page = await draw(signedIn(<ReportInsights data={DATA} />))
  expect(isOff('Generate')).toBe(true)
  await server.answer(PATH, FAILED, 429)
  expect(pageText()).toContain('Too many requests.')
  expect(isOff('Generate')).toBe(false)

  await click('Generate')
  await server.answer(SUMMARY_PATH, FOUND, 200, 'POST')
  expect(pageText()).not.toContain('Too many requests.')
  expect(pageText()).toContain('No-shows: None')
})

test('no-shows that fail to load say so instead of still checking', async () => {
  page = await draw(signedIn(<UserNoShows customerId="c1" />))
  expect(pageText()).toContain('Checking…')
  await server.answer(PATH, FAILED, 429)
  expect(pageText()).toBe("No-showsCouldn't check for no-shows: Too many requests.")
})
