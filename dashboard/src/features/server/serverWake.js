import { API_URL } from '../../core/api/client'

export const WAKE_NOTICE_MS = 6000
export const WAKE_LIMIT_MS = 75000
export const RETRY_MS = 5000
export const IDLE_MS = 14 * 60 * 1000
export const RECHECK_MS = 10000
export const RELOAD_GAP_MS = 5000
const RELOAD_SETTLE_MS = 500
// While Online, a quiet check every 10 s notices a server that stopped. A hidden tab doesn't
// check, so only a visible tab keeps the hosted server awake. After a long idle spell the
// tab's return starts a full wake check instead.
export const HEARTBEAT_MS = 10000
export const HEARTBEAT_TIMEOUT_MS = 8000

export function shouldHeartbeat({ visible, stage, lastAwakeAt, now = Date.now() }) {
  return visible && stage === 'awake' && !isIdle(lastAwakeAt, now)
}

export function wakeStage({ result, elapsedMs }) {
  if (result === 'awake' || result === 'failed') return result
  return elapsedMs >= WAKE_NOTICE_MS ? 'waking' : 'checking'
}

export async function pingHealth(timeoutMs, fetcher = fetch) {
  const response = await fetcher(`${API_URL}/api/health`, {
    cache: 'no-store',
    signal: AbortSignal.timeout(timeoutMs),
  })
  return response.ok
}

const wait = (ms) => new Promise((resolve) => setTimeout(resolve, ms))

// Pings until the server answers or the time limit passes. Quick failures are retried.
export async function waitForServer({ ping = pingHealth, now = Date.now, sleep = wait, limitMs = WAKE_LIMIT_MS, retryMs = RETRY_MS } = {}) {
  const started = now()
  const remaining = () => limitMs - (now() - started)

  while (remaining() > 0) {
    try {
      if (await ping(remaining())) return true
    } catch {
      // Asleep, starting up or offline: try again below.
    }
    if (remaining() <= 0) break
    await sleep(Math.min(retryMs, remaining()))
  }
  return false
}

// How long to wait before an automatic reload, keeping them at least RELOAD_GAP_MS apart.
export function reloadDelay(lastReloadAt, now = Date.now()) {
  if (lastReloadAt === null) return RELOAD_SETTLE_MS
  return Math.max(RELOAD_SETTLE_MS, RELOAD_GAP_MS - (now - lastReloadAt))
}

export function isIdle(lastAwakeAt, now = Date.now()) {
  return lastAwakeAt !== null && now - lastAwakeAt >= IDLE_MS
}
