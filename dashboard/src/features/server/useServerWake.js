import { useCallback, useEffect, useRef, useState } from 'react'
import { onConnection } from '../../core/api/client'
import {
  HEARTBEAT_MS, HEARTBEAT_TIMEOUT_MS, RECHECK_MS, isIdle, pingHealth, shouldHeartbeat, waitForServer, wakeStage,
} from './serverWake'

export default function useServerWake() {
  const [attempt, setAttempt] = useState(0)
  const [result, setResult] = useState(null)
  const [elapsedMs, setElapsedMs] = useState(0)
  const lastAwakeAt = useRef(null)
  const current = useRef(null)

  useEffect(() => {
    current.current = result
  }, [result])

  const retry = useCallback(() => {
    setResult(null)
    setElapsedMs(0)
    setAttempt((count) => count + 1)
  }, [])

  const markAwake = useCallback(() => {
    lastAwakeAt.current = Date.now()
    setResult('awake')
  }, [])

  useEffect(() => {
    let cancelled = false
    const started = Date.now()
    const timer = setInterval(() => setElapsedMs(Date.now() - started), 1000)

    waitForServer().then((awake) => {
      if (cancelled) return
      clearInterval(timer)
      if (awake) markAwake()
      else setResult((now) => (now === 'awake' ? now : 'failed'))
    })

    return () => {
      cancelled = true
      clearInterval(timer)
    }
  }, [attempt, markAwake])

  // Every request says whether the server answered, so the status changes without a reload.
  useEffect(() => onConnection((reached) => {
    if (reached) {
      if (current.current !== 'awake') markAwake()
      else lastAwakeAt.current = Date.now()
    } else if (current.current === 'awake') {
      retry()
    }
  }), [markAwake, retry])

  // After the wait gives up, keep checking quietly and switch to Online once it answers.
  useEffect(() => {
    if (result !== 'failed') return undefined
    const timer = setInterval(() => {
      pingHealth(RECHECK_MS / 2).then((ok) => ok && markAwake()).catch(() => {})
    }, RECHECK_MS)
    return () => clearInterval(timer)
  }, [result, markAwake])

  // While Online, check on a timer and whenever the window or tab comes back into view.
  useEffect(() => {
    if (result !== 'awake') return undefined
    let pinging = false
    const lost = () => {
      if (current.current === 'awake') retry()
    }
    const check = () => {
      const visible = document.visibilityState === 'visible'
      if (pinging || !shouldHeartbeat({ visible, stage: current.current, lastAwakeAt: lastAwakeAt.current })) return
      pinging = true
      pingHealth(HEARTBEAT_TIMEOUT_MS)
        .then((ok) => {
          if (ok) lastAwakeAt.current = Date.now()
          else lost()
        })
        .catch(lost)
        .finally(() => {
          pinging = false
        })
    }
    const timer = setInterval(check, HEARTBEAT_MS)
    window.addEventListener('focus', check)
    document.addEventListener('visibilitychange', check)
    return () => {
      clearInterval(timer)
      window.removeEventListener('focus', check)
      document.removeEventListener('visibilitychange', check)
    }
  }, [result, retry])

  // The server sleeps after a while with no requests, so check again when the tab comes back.
  useEffect(() => {
    function handleVisible() {
      if (document.visibilityState === 'visible' && isIdle(lastAwakeAt.current)) retry()
    }
    document.addEventListener('visibilitychange', handleVisible)
    return () => document.removeEventListener('visibilitychange', handleVisible)
  }, [retry])

  return {
    stage: wakeStage({ result, elapsedMs }),
    seconds: Math.floor(elapsedMs / 1000),
    retry,
  }
}
