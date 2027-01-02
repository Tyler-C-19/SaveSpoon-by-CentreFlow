import { afterEach, beforeEach, expect, test } from 'vitest'
import { click, draw, fakeServer, pageText, submit } from '../../testing/page'
import { AuthContext } from '../../core/auth/authContext'
import VendorPanel from './VendorPanel'

const AUTH = { token: 'token' }
const PATH = '/api/admin/vendors/v1'
const CHANGED = "The vendor changed this stall's details."
const details = (fields = {}) => ({
  vendor: {
    id: 'v1', detailsVersion: 'first', stallName: 'Warung Test', ownerName: 'Owner', address: 'Cafeteria A', location: { lat: 1.5, lng: 103.6 },
    joinedAt: '2026-12-01T00:00:00Z', statusSince: '2026-12-01T00:00:00Z', status: 'waiting', reason: null, listingsOnSale: 0, orders: 0, ...fields,
  },
  history: [],
})
const panel = (liveTick) => (
  <AuthContext.Provider value={AUTH}>
    <VendorPanel id="v1" onClose={() => {}} onDecided={() => {}} liveTick={liveTick} />
  </AuthContext.Provider>
)

let server
let page

beforeEach(async () => {
  server = fakeServer()
  page = await draw(panel(0))
  await server.answer(PATH, details())
})

afterEach(() => page.remove())

test('a decision says which details it was made on', async () => {
  await click('Verify')
  await submit()
  const verify = await server.answer(`${PATH}/verify`, { changed: true, ...details({ status: 'verified' }) }, 200, 'POST')
  expect(verify.body).toEqual({ detailsVersion: 'first' })
})

test('details that arrive while the dialog is open are not the ones the admin checked', async () => {
  await page.redraw(panel(1))
  await click('Verify')
  await server.answer(PATH, details({ detailsVersion: 'second', address: 'Arked Meranti' }))
  await submit()
  const verify = await server.answer(`${PATH}/verify`, { error: CHANGED }, 409, 'POST')
  expect(verify.body).toEqual({ detailsVersion: 'first' })
})

test('changed details show the message, reload the stall, and can be decided on after another look', async () => {
  await click('Verify')
  await submit()
  await server.answer(`${PATH}/verify`, { error: CHANGED }, 409, 'POST')
  expect(pageText()).toContain(CHANGED)
  await server.answer(PATH, details({ detailsVersion: 'second', address: 'Arked Meranti' }))
  expect(pageText()).toContain('Arked Meranti')
  expect(pageText()).toContain(CHANGED)

  await click('Cancel')
  await click('Verify')
  await submit()
  const [verify] = server.waiting(`${PATH}/verify`)
  expect(verify.body).toEqual({ detailsVersion: 'second' })
})
