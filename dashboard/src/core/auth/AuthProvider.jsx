import { useCallback, useEffect, useMemo, useState } from 'react'
import { apiRequest, onUnauthorized } from '../api/client'
import { AuthContext } from './authContext'
import { clearSession, loadSession, saveSession } from './session'

const EXPIRED = 'Your session has expired. Log in again.'

export default function AuthProvider({ children }) {
  const [session, setSession] = useState(() => loadSession())
  const [notice, setNotice] = useState('')

  const logout = useCallback((message = '') => {
    clearSession()
    setSession(null)
    setNotice(message)
  }, [])

  const login = useCallback(async (email, password) => {
    const data = await apiRequest('/api/admin/login', { method: 'POST', body: { email, password } })
    setNotice('')
    setSession(saveSession(data))
  }, [])

  useEffect(() => {
    // A late refusal of an older log-in's token must not end the current one.
    onUnauthorized((token) => {
      if (token === session?.token) logout(EXPIRED)
    })
    return () => onUnauthorized(null)
  }, [session, logout])

  useEffect(() => {
    if (!session) return undefined
    const timer = setTimeout(() => logout(EXPIRED), Math.max(0, session.expiresAt - Date.now()))
    return () => clearTimeout(timer)
  }, [session, logout])

  const value = useMemo(() => ({
    token: session?.token ?? null,
    admin: session?.admin ?? null,
    notice,
    login,
    logout,
  }), [session, notice, login, logout])

  return <AuthContext.Provider value={value}>{children}</AuthContext.Provider>
}
