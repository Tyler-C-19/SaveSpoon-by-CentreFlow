import { useLayoutEffect, useRef, useState } from 'react'
import { afterFirstReport, holdStill } from '../../core/components/pillMotion'
import { RANGES } from './format'

export default function RangeSwitch({ value, onChange, disabled = false }) {
  const groupRef = useRef(null)
  // The dark pill slides under the selected range, like the Terms / Privacy switch on the site.
  const [pill, setPill] = useState(null)
  const [ready, setReady] = useState(false)

  useLayoutEffect(() => {
    const group = groupRef.current
    if (!group) return undefined
    const place = () => {
      const button = group.querySelector(`[data-range="${value}"]`)
      if (button) setPill({ left: button.offsetLeft, width: button.offsetWidth })
    }
    place()
    // Button widths change when the font loads and at phone widths.
    const observer = typeof ResizeObserver === 'undefined' ? null : new ResizeObserver(afterFirstReport(() => {
      holdStill(group)
      place()
    }))
    observer?.observe(group)
    return () => observer?.disconnect()
  }, [value])

  // Slide only after the first placement, so the pill doesn't fly in when the page opens.
  useLayoutEffect(() => {
    if (!pill || ready) return undefined
    const frame = requestAnimationFrame(() => setReady(true))
    return () => cancelAnimationFrame(frame)
  }, [pill, ready])

  function handleKey(event, index) {
    const step = { ArrowRight: 1, ArrowDown: 1, ArrowLeft: -1, ArrowUp: -1 }[event.key]
    if (!step) return
    event.preventDefault()
    const next = RANGES[(index + step + RANGES.length) % RANGES.length]
    onChange(next.value)
    event.currentTarget.parentElement.querySelector(`[data-range="${next.value}"]`)?.focus()
  }

  return (
    <div ref={groupRef} className={`range-switch${ready ? ' is-ready' : ''}`} role="radiogroup" aria-label="Time range">
      {pill && (
        <span className="range-pill" aria-hidden="true" style={{ transform: `translateX(${pill.left}px)`, width: pill.width }} />
      )}
      {RANGES.map((range, index) => {
        const selected = range.value === value
        return (
          <button
            key={range.value}
            type="button"
            role="radio"
            data-range={range.value}
            aria-checked={selected}
            aria-label={range.period}
            tabIndex={selected ? 0 : -1}
            className={selected ? 'is-selected' : ''}
            disabled={disabled}
            onClick={() => onChange(range.value)}
            onKeyDown={(event) => handleKey(event, index)}
          >
            {range.label}
          </button>
        )
      })}
    </div>
  )
}
