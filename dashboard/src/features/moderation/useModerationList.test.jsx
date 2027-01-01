import { afterEach, beforeEach, expect, test, vi } from 'vitest'
import { draw, fakeServer } from '../../testing/page'
import { act, useEffect } from 'react'
import { AuthContext } from '../../core/auth/authContext'
import { ServerWakeContext } from '../server/serverWakeContext'
import { FULL_REFRESH_MS } from '../vendors/useLiveRefresh'
import useModerationList from './useModerationList'

const BASE = '/api/admin/users'
const AUTH = { token: 'token' }
const AWAKE = { stage: 'awake' }
const rows = (from, to) => Array.from({ length: to - from + 1 }, (_, index) => ({ id: from + index }))
const ids = (list) => list.rows.map((row) => row.id)

let server
let page
let list
const seen = (next) => { list = next }

function Probe({ filters, onList }) {
  const found = useModerationList(BASE, 'users', filters)
  useEffect(() => onList(found))
  return null
}

const probe = (filters) => (
  <ServerWakeContext.Provider value={AWAKE}>
    <AuthContext.Provider value={AUTH}>
      <Probe filters={filters} onList={seen} />
    </AuthContext.Provider>
  </ServerWakeContext.Provider>
)

beforeEach(async () => {
  vi.useFakeTimers({ toFake: ['setTimeout', 'clearTimeout', 'setInterval', 'clearInterval'] })
  server = fakeServer()
  page = await draw(probe({ role: 'all', q: '' }))
  await server.answer(BASE, { users: rows(1, 30), total: 70, hasMore: true })
})

afterEach(async () => {
  await page.remove()
  vi.useRealTimers()
})

test('a filter that fails to load ends as an error that Refresh can retry, without the old rows', async () => {
  await page.redraw(probe({ role: 'vendor', q: '' }))
  expect(list.loading).toBe(true)
  await server.answer(`${BASE}?role=vendor`, { error: 'Too many requests.' }, 429)
  expect(list).toMatchObject({ rows: null, loading: false, stale: false, error: 'Too many requests.' })

  await act(async () => list.reload())
  await server.answer(`${BASE}?role=vendor`, { users: rows(5, 6), total: 2, hasMore: false })
  expect(ids(list)).toEqual([5, 6])
  expect(list.error).toBe('')
})

test('a failed refresh of the same filter keeps its rows', async () => {
  await act(async () => list.reload())
  await server.answer(BASE, { error: 'Something went wrong.' }, 500)
  expect(ids(list)).toHaveLength(30)
  expect(list).toMatchObject({ loading: false, error: 'Something went wrong.' })
})

test('a Load More reply for a filter that has since failed is ignored', async () => {
  await act(async () => list.loadMore())
  await page.redraw(probe({ role: 'vendor', q: '' }))
  await server.answer(`${BASE}?role=vendor`, { error: 'Something went wrong.' }, 500)
  await page.redraw(probe({ role: 'all', q: '' }))
  await server.answer(BASE, { error: 'Something went wrong.' }, 500)
  await server.answer(`${BASE}?page=2`, { users: rows(31, 60), total: 70, hasMore: true })
  expect(list).toMatchObject({ rows: null, error: 'Something went wrong.' })
})

test('a quiet refresh that ends after Load More keeps the added rows and updates the first ones', async () => {
  await act(async () => vi.advanceTimersByTime(FULL_REFRESH_MS))
  await act(async () => list.loadMore())
  await server.answer(`${BASE}?page=2`, { users: rows(31, 60), total: 70, hasMore: true })
  expect(ids(list)).toHaveLength(60)

  // Row 1 has left the list, so row 31 moved up to the first page.
  await server.answer(BASE, { users: rows(2, 31), total: 69, hasMore: true })
  expect(ids(list)).toEqual(rows(2, 60).map((row) => row.id))
  expect(list).toMatchObject({ total: 69, hasMore: true })
})
