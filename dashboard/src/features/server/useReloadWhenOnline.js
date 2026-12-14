import { useEffect, useRef } from 'react'
import { reloadDelay } from './serverWake'
import { useServerWakeState } from './serverWakeContext'

// Runs `reload` once the server answers again, while `needed` is true.
export default function useReloadWhenOnline(needed, reload) {
  const { stage } = useServerWakeState()
  const lastReloadAt = useRef(null)

  useEffect(() => {
    if (!needed || stage !== 'awake') return undefined
    const timer = setTimeout(() => {
      lastReloadAt.current = Date.now()
      reload()
    }, reloadDelay(lastReloadAt.current))
    return () => clearTimeout(timer)
  }, [needed, stage, reload])
}
