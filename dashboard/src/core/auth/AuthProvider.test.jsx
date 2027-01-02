import { afterEach, beforeEach, expect, test } from 'vitest'
import { click, draw, fakeServer, pageText } from '../../testing/page'
import { apiRequest } from '../api/client'
import { useAuth } from './authContext'
import AuthProvider from './AuthProvider'

let server
let page

function Session() {
  const { token, notice, login, logout } = useAuth()
  return (
    <>
      <p>{`Token: ${token}. ${notice}`}</p>
      <button type="button" onClick={() => login('admin@example.com', 'secret')}>Log In</button>
      <button type="button" onClick={() => logout()}>Log Out</button>
      <button type="button" onClick={() => apiRequest('/data', { token }).catch(() => {})}>Load</button>
    </>
  )
}

async function logIn(token) {
  await click('Log In')
  await server.answer('/api/admin/login', { token, admin: { name: 'Admin One' }, expiresIn: 3600 }, 200, 'POST')
}

beforeEach(async () => {
  server = fakeServer()
  page = await draw(<AuthProvider><Session /></AuthProvider>)
  await logIn('old')
  await click('Load')
})

afterEach(() => page.remove())

test('a refused token ends its own session', async () => {
  await server.answer('/data', { error: 'Log in again.' }, 401)
  expect(pageText()).toContain('Token: null. Your session has expired. Log in again.')
})

test('a late refusal of an old token leaves a newer log-in alone', async () => {
  await click('Log Out')
  await logIn('new')
  await server.answer('/data', { error: 'Log in again.' }, 401)
  expect(pageText()).toContain('Token: new. ')
})
