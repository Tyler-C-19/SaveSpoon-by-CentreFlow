import { useEffect, useRef, useState } from 'react'

const DURATION_MS = 700

function prefersReducedMotion() {
  return typeof window !== 'undefined' && window.matchMedia?.('(prefers-reduced-motion: reduce)').matches
}

// Counts up from 0 on first show, then from the number on screen to the new one.
export default function useCountUp(target) {
  const [value, setValue] = useState(0)
  const shown = useRef(0)

  useEffect(() => {
    const start = shown.current
    if (start === target) return undefined

    let frame
    const began = performance.now()
    function step(time) {
      const progress = prefersReducedMotion() ? 1 : Math.min(1, (time - began) / DURATION_MS)
      const eased = 1 - (1 - progress) ** 3
      shown.current = start + (target - start) * eased
      setValue(shown.current)
      if (progress < 1) frame = requestAnimationFrame(step)
    }
    frame = requestAnimationFrame(step)
    return () => cancelAnimationFrame(frame)
  }, [target])

  return value
}
