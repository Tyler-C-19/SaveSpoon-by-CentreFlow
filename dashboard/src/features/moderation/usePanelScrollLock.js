import { useEffect } from 'react'

const NARROW = '(max-width: 1100px)'

// On narrow screens the details panel covers the list, so the list behind it must not scroll,
// even when the panel is too short to scroll itself (phones would otherwise move the page).
export default function usePanelScrollLock() {
  useEffect(() => {
    if (!window.matchMedia?.(NARROW).matches) return undefined
    const root = document.documentElement
    const before = root.style.overflow
    root.style.overflow = 'hidden'
    return () => {
      root.style.overflow = before
    }
  }, [])
}
