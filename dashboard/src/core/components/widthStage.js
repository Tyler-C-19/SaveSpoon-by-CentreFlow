const STAGES = [['phone', '(max-width: 600px)'], ['tablet', '(max-width: 760px)']]
// Only a mouse-driven window resize animates; phones and tablets just switch, so taps never wait.
const ANIMATE = '(hover: hover) and (pointer: fine) and (prefers-reduced-motion: no-preference)'
// The header and filter pieces that move to a new row or place when the window changes width.
const GLIDING = '.page-head h1, .page-head .caption, .page-head .page-actions, .vendors-tools > *'
// Smaller moves happen as the window is dragged and need no help.
const JUMP = 12
const GLIDE = { duration: 320, easing: 'cubic-bezier(0.2, 0.8, 0.2, 1)' }

export function widthStage(matches = (query) => window.matchMedia(query).matches) {
  return STAGES.find(([, query]) => matches(query))?.[0] ?? 'wide'
}

// Where an element sits in the page, leaving out any glide still running on it.
function placeOf(element) {
  const box = element.getBoundingClientRect()
  const shift = new DOMMatrixReadOnly(getComputedStyle(element).transform)
  return { x: box.left - shift.m41 + window.scrollX, y: box.top - shift.m42 + window.scrollY }
}

// When a resize moves a piece to a new row or place, it glides there from where it was instead
// of jumping. The stage lives on <html> so the page header can change shape at each width.
export function watchWidthStage(root = document.documentElement) {
  const places = new WeakMap()
  let frame = 0
  let noted = 0

  const remember = () => {
    noted = 0
    document.querySelectorAll(GLIDING).forEach((element) => places.set(element, placeOf(element)))
  }
  // Pages and filters come and go; their places are noted once per frame, not on every change.
  const rememberSoon = () => {
    if (!noted) noted = requestAnimationFrame(remember)
  }

  const glide = () => {
    frame = 0
    root.dataset.width = widthStage()
    const animate = window.matchMedia(ANIMATE).matches
    document.querySelectorAll(GLIDING).forEach((element) => {
      const before = places.get(element)
      const after = placeOf(element)
      places.set(element, after)
      if (!animate || !before) return
      const dx = before.x - after.x
      const dy = before.y - after.y
      if (Math.abs(dx) < JUMP && Math.abs(dy) < JUMP) return
      const current = new DOMMatrixReadOnly(getComputedStyle(element).transform)
      element.getAnimations().forEach((running) => running.cancel())
      element.animate([{ transform: `translate(${dx + current.m41}px, ${dy + current.m42}px)` }, { transform: 'none' }], GLIDE)
    })
  }

  const onResize = () => {
    if (!frame) frame = requestAnimationFrame(glide)
  }

  root.dataset.width = widthStage()
  remember()
  window.addEventListener('resize', onResize)
  const observer = new MutationObserver(rememberSoon)
  observer.observe(document.body, { childList: true, subtree: true })
  return () => {
    cancelAnimationFrame(frame)
    cancelAnimationFrame(noted)
    window.removeEventListener('resize', onResize)
    observer.disconnect()
  }
}

if (typeof window !== 'undefined' && window.matchMedia) document.documentElement.dataset.width = widthStage()
