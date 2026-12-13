import { useEffect, useRef } from 'react'
import { useServerWakeState } from '../server/serverWakeContext'

// How often the Vendors page asks whether any vendor changed (a tiny request), and how often it
// fetches everything anyway, for the order and listing figures.
export const LIVE_REFRESH_MS = 2000
export const FULL_REFRESH_MS = 15000

// Calls `refresh` every 2 s while the tab is visible and the server is Online, like the server
// pill's own check. `paused` stops it, for example while a decision is being confirmed.
export default function useLiveRefresh(refresh, { paused = false, intervalMs = LIVE_REFRESH_MS } = {}) {
  const { stage } = useServerWakeState()
  const stageRef = useRef(stage)

  useEffect(() => {
    stageRef.current = stage
  }, [stage])

  useEffect(() => {
    if (paused) return undefined
    const timer = setInterval(() => {
      if (document.visibilityState === 'visible' && stageRef.current === 'awake') refresh()
    }, intervalMs)
    return () => clearInterval(timer)
  }, [refresh, paused, intervalMs])
}
