import { useCallback, useEffect, useRef, useState } from 'react'
import { apiRequest } from '../../core/api/client'
import { useAuth } from '../../core/auth/authContext'
import RefreshIcon from '../../core/components/RefreshIcon'
import { Swap } from '../vendors/VendorList'
import { useServerWakeState } from './serverWakeContext'
import { databaseText, formatClock, formatDuration } from './statusFormat'

// A stopped or frozen server should be reported within seconds, not after the 75 s wake limit.
const CHECK_TIMEOUT_MS = 10000
const UNREACHABLE = "Can't reach the server right now. It may be stopped, restarting or offline."

export default function ServerStatusPanel() {
  const { token } = useAuth()
  const { stage } = useServerWakeState()
  const [{ status, error, loading }, setState] = useState({ status: null, error: '', loading: true })
  const [checkKey, setCheckKey] = useState(0)
  const lastCheck = useRef(0)

  const refresh = useCallback(() => {
    setState((current) => ({ ...current, loading: true }))
    setCheckKey((key) => key + 1)
  }, [])

  useEffect(() => {
    let active = true
    const started = performance.now()
    lastCheck.current = Date.now()
    apiRequest('/api/admin/health', { token, timeoutMs: CHECK_TIMEOUT_MS })
      .then((health) => {
        if (!active) return
        const roundTripMs = Math.round(performance.now() - started)
        setState({ status: { ...health, roundTripMs, checkedAt: Date.now() }, error: '', loading: false })
      })
      .catch((err) => {
        if (!active) return
        const message = err.status === 0 ? UNREACHABLE : err.message
        setState((current) => ({ ...current, error: message, loading: false }))
      })
    return () => {
      active = false
    }
  }, [token, checkKey])

  // When the pill sees the server answer again, check again so the panel doesn't keep an old error.
  const wasAwake = useRef(stage === 'awake')
  useEffect(() => {
    const awake = stage === 'awake'
    if (awake && !wasAwake.current) refresh()
    wasAwake.current = awake
  }, [stage, refresh])

  useEffect(() => {
    // Focus and visibility often fire together, so checks less than 2 s apart are skipped.
    function handleVisible() {
      if (document.visibilityState === 'visible' && Date.now() - lastCheck.current > 2000) refresh()
    }
    document.addEventListener('visibilitychange', handleVisible)
    window.addEventListener('focus', handleVisible)
    return () => {
      document.removeEventListener('visibilitychange', handleVisible)
      window.removeEventListener('focus', handleVisible)
    }
  }, [refresh])

  const rows = status && [
    ['Awake for', `${formatDuration(status.uptimeSeconds)} (since ${formatClock(status.startedAt)})`],
    ['Database', databaseText(status.database)],
    ['Memory used', `${status.memory.usedMb} MB`],
    ['Response time', `${status.roundTripMs} ms`],
    ['Deployed version', status.commit ?? 'Local server'],
    ['Last checked', formatClock(status.checkedAt)],
  ]

  return (
    <div className="status-panel">
      <div className="status-panel-head">
        <div>
          <p className="eyebrow">Server</p>
          <h2>Server Status</h2>
        </div>
        <button type="button" className="icon-btn" onClick={refresh} disabled={loading} aria-label="Refresh server status">
          <RefreshIcon busy={loading} />
        </button>
      </div>

      {error && <p className="message-error fade-in">{error}</p>}

      {/* The figures replace "Checking" by fading in while the panel grows to fit them. */}
      <Swap swapKey={status ? 'figures' : 'checking'}>
        {status ? (
          <dl className="status-list">
            {rows.map(([label, value]) => (
              <div key={label} className="status-row">
                <dt>{label}</dt>
                <dd>{value}</dd>
              </div>
            ))}
          </dl>
        ) : (
          !error && <p className="caption">Checking the server…</p>
        )}
      </Swap>
    </div>
  )
}
