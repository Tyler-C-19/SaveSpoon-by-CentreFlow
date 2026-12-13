const KEY = 'savespoon-admin-session'

function storage() {
  try {
    return window.sessionStorage
  } catch {
    return null
  }
}

export function saveSession({ token, admin, expiresIn }, now = Date.now()) {
  const session = { token, admin, expiresAt: now + expiresIn * 1000 }
  try {
    storage()?.setItem(KEY, JSON.stringify(session))
  } catch {
    // The session still works for this page when storage is blocked.
  }
  return session
}

export function loadSession(now = Date.now()) {
  try {
    const session = JSON.parse(storage()?.getItem(KEY) ?? 'null')
    if (!session?.token || !(session.expiresAt > now)) {
      clearSession()
      return null
    }
    return session
  } catch {
    return null
  }
}

export function clearSession() {
  try {
    storage()?.removeItem(KEY)
  } catch {
    // Nothing to clear when storage is blocked.
  }
}
