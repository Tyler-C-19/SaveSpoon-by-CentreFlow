import { useLayoutEffect, useRef, useState } from 'react'
import { afterFirstReport, holdStill } from '../../core/components/pillMotion'
import { CountBadge } from '../tasks/NotificationBell'
import { FILTERS, STATUS_LABELS } from './verification'

// The dark pill slides under the chosen status, like the Overview's range switch.
export default function StatusFilter({ value, counts, onChange }) {
  const groupRef = useRef(null)
  const placedValue = useRef(value)
  const [pill, setPill] = useState(null)
  const [ready, setReady] = useState(false)

  useLayoutEffect(() => {
    const group = groupRef.current
    if (!group) return undefined
    const place = () => {
      const button = group.querySelector(`[data-status="${value}"]`)
      if (button) {
        setPill({ left: button.offsetLeft, top: button.offsetTop, width: button.offsetWidth, height: button.offsetHeight })
      }
    }
    if (placedValue.current === value) holdStill(group)
    placedValue.current = value
    place()
    // Button sizes change when the font loads, when the counts arrive and at phone widths.
    const observer = typeof ResizeObserver === 'undefined' ? null : new ResizeObserver(afterFirstReport(() => {
      holdStill(group)
      place()
    }))
    observer?.observe(group)
    group.querySelectorAll('button').forEach((button) => observer?.observe(button))
    return () => observer?.disconnect()
  }, [value, counts])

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
    const next = FILTERS[(index + step + FILTERS.length) % FILTERS.length]
    onChange(next)
    event.currentTarget.parentElement.querySelector(`[data-status="${next}"]`)?.focus()
  }

  return (
    <div ref={groupRef} className={`status-filter${ready ? ' is-ready' : ''}`} role="radiogroup" aria-label="Show vendors">
      {pill && (
        <span
          className="status-pill"
          aria-hidden="true"
          style={{ transform: `translate(${pill.left}px, ${pill.top}px)`, width: pill.width, height: pill.height }}
        />
      )}
      {FILTERS.map((filter, index) => {
        const selected = filter === value
        return (
          <button
            key={filter}
            type="button"
            role="radio"
            data-status={filter}
            aria-checked={selected}
            tabIndex={selected ? 0 : -1}
            className={selected ? 'is-selected' : ''}
            onClick={() => onChange(filter)}
            onKeyDown={(event) => handleKey(event, index)}
          >
            <span>{STATUS_LABELS[filter]}</span>
            {counts && <CountBadge count={counts[filter]} showZero className="status-filter-count" />}
          </button>
        )
      })}
    </div>
  )
}
