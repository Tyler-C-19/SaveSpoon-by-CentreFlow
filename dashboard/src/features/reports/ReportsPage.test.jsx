import { afterEach, beforeEach, expect, test, vi } from 'vitest'
import { choose, click, draw, fakeServer, pageText, submit } from '../../testing/page'
import { act } from 'react'
import { MemoryRouter, useNavigate } from 'react-router-dom'
import { AuthContext } from '../../core/auth/authContext'
import { ServerWakeContext } from '../server/serverWakeContext'
import { TasksContext } from '../tasks/tasksContext'
import { FULL_REFRESH_MS } from '../vendors/useLiveRefresh'
import ReportActions from './ReportActions'
import ReportsPage from './ReportsPage'

vi.mock('../moderation/FilterSwitch', () => ({ default: () => null }))

const A = 'a'.repeat(24)
const B = 'b'.repeat(24)
const AUTH = { token: 'token' }
const AWAKE = { stage: 'awake' }
const LIST = '/api/admin/reports'
const report = (id, name, fields = {}) => ({
  id, type: 'vendor', typeLabel: 'Stall', reasonLabel: `${name} reason`, status: 'open', outcome: null, outcomeLabel: null,
  createdAt: '2026-12-10T04:00:00Z', subject: null, reporterName: 'Aina', reporterRole: 'customer', details: null, note: null,
  target: { kind: 'stall', id: 'stall', name: 'Warung Siti', address: 'Cafeteria B' }, snapshot: {}, ...fields,
})
const details = (id, name, fields) => ({
  report: report(id, name, fields), reporter: { role: 'customer' }, others: [], openOthers: 0, actions: [],
  outcomes: [['no_action', 'No Action Needed']], resolveWith: {}, stall: null, customer: null,
})

const refreshTasks = vi.fn()
const TASKS = { tasks: null, error: '', refresh: refreshTasks }
let server
let page

function OpenB() {
  const navigate = useNavigate()
  return <button type="button" onClick={() => navigate(`/reports?report=${B}`)}>Open B</button>
}

beforeEach(async () => {
  vi.useFakeTimers({ toFake: ['setTimeout', 'clearTimeout', 'setInterval', 'clearInterval'] })
  refreshTasks.mockClear()
  server = fakeServer()
  page = await draw(
    <ServerWakeContext.Provider value={AWAKE}>
      <AuthContext.Provider value={AUTH}>
        <TasksContext.Provider value={TASKS}>
          <MemoryRouter initialEntries={[`/reports?report=${A}`]}>
            <OpenB />
            <ReportsPage Actions={ReportActions} />
          </MemoryRouter>
        </TasksContext.Provider>
      </AuthContext.Provider>
    </ServerWakeContext.Provider>,
  )
  await server.answer(`${LIST}?status=open`, { reports: [], total: 0, hasMore: false })
  await server.answer(`${LIST}/${A}`, details(A, 'First'))
})

afterEach(async () => {
  await page.remove()
  vi.useRealTimers()
})

test('a late reply for the report just left does not replace the one now open or stop its refresh', async () => {
  await click('Resolve')
  await click('Open B')
  await server.answer(`${LIST}/${B}`, details(B, 'Second'))
  await server.answer(`${LIST}/${A}`, details(A, 'First'))
  expect(pageText()).toContain('Second reason')
  expect(pageText()).not.toContain('First reason')

  await act(async () => vi.advanceTimersByTime(FULL_REFRESH_MS))
  expect(server.waiting(`${LIST}/${B}`)).toHaveLength(1)
})

test('a decision refreshes the count of open reports', async () => {
  await click('Resolve')
  await server.answer(`${LIST}/${A}`, details(A, 'First'))
  refreshTasks.mockClear()
  await choose('no_action')
  await submit()
  await server.answer(`${LIST}/${A}/resolve`, { ...details(A, 'First', { status: 'resolved' }), closed: 1, done: 'Report resolved.' }, 200, 'POST')
  expect(refreshTasks).toHaveBeenCalledTimes(1)
})

test('the export dialog says the search is left out', async () => {
  await click('Export')
  expect(pageText()).toContain("Starts with the filters on the page, not the search. Changes here don't change the page.")
})
