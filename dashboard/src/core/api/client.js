export const API_URL = (import.meta.env.VITE_API_URL || 'http://localhost:5000').replace(/\/+$/, '')
export const REQUEST_TIMEOUT_MS = 75000

export class ApiError extends Error {
  constructor(message, status, code, data = null) {
    super(message)
    this.status = status
    this.code = code
    this.data = data
  }
}

const NETWORK_ERROR = "Couldn't reach the server. Check your connection and try again."
const TIMEOUT_ERROR = 'The server took too long to respond. Try again.'

let unauthorizedHandler = null

export function onUnauthorized(handler) {
  unauthorizedHandler = handler
}

const connectionListeners = new Set()

// Tells listeners whether each request reached the server.
export function onConnection(listener) {
  connectionListeners.add(listener)
  return () => connectionListeners.delete(listener)
}

function reportConnection(reached) {
  connectionListeners.forEach((listener) => listener(reached))
}

// timeoutMs: most requests allow 75 s so a sleeping server can wake; quick checks pass less.
export async function apiRequest(path, { method = 'GET', body, token, fetcher = fetch, timeoutMs = REQUEST_TIMEOUT_MS } = {}) {
  const headers = {}
  if (body !== undefined) headers['Content-Type'] = 'application/json'
  if (token) headers.Authorization = `Bearer ${token}`

  let response
  try {
    response = await fetcher(`${API_URL}${path}`, {
      method,
      headers,
      body: body === undefined ? undefined : JSON.stringify(body),
      signal: AbortSignal.timeout(timeoutMs),
    })
  } catch (err) {
    reportConnection(false)
    throw new ApiError(err?.name === 'TimeoutError' ? TIMEOUT_ERROR : NETWORK_ERROR, 0)
  }
  reportConnection(true)

  const data = await response.json().catch(() => null)

  if (!response.ok) {
    if (response.status === 401 && token && unauthorizedHandler) unauthorizedHandler(token)
    throw new ApiError(data?.error || 'Something went wrong. Try again.', response.status, data?.code, data)
  }
  return data
}
