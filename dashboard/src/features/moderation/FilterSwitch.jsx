import { useCallback, useLayoutEffect, useRef, useState } from 'react'

// More choices than fit across a phone scroll sideways instead of wrapping.
const MAX_FITTING = 4

// A row of choices with a dark pill that slides under the chosen one, like the Vendors filter.
export default function FilterSwitch({ options, value, onChange, label }) {
  const groupRef = useRef(null)
  const trackRef = useRef(null)
  const [pill, setPill] = useState(null)
  const [ready, setReady] = useState(false)
  // Which ends of a sideways-scrolling filter have more choices past them, for the edge fades.
  const [hidden, setHidden] = useState({ start: false, end: false })

  const measureEdges = useCallback(() => {
    const track = trackRef.current
    if (!track) return
    const start = track.scrollLeft > 1
    const end = track.scrollLeft + track.clientWidth < track.scrollWidth - 1
    setHidden((current) => (current.start === start && current.end === end ? current : { start, end }))
  }, [])

  useLayoutEffect(() => {
    const group = groupRef.current
    if (!group) return undefined
    const place = () => {
      const button = group.querySelector(`[data-value="${value}"]`)
      if (button) {
        setPill({ left: button.offsetLeft, top: button.offsetTop, width: button.offsetWidth, height: button.offsetHeight })
      }
    }
    place()
    group.querySelector(`[data-value="${value}"]`)?.scrollIntoView?.({ block: 'nearest', inline: 'nearest' })
    measureEdges()
    const observer = typeof ResizeObserver === 'undefined' ? null : new ResizeObserver(() => {
      place()
      measureEdges()
    })
    observer?.observe(group)
    if (trackRef.current) observer?.observe(trackRef.current)
    group.querySelectorAll('button').forEach((button) => observer?.observe(button))
    return () => observer?.disconnect()
  }, [value, measureEdges])

  useLayoutEffect(() => {
    if (!pill || ready) return undefined
    const frame = requestAnimationFrame(() => setReady(true))
    return () => cancelAnimationFrame(frame)
  }, [pill, ready])

  function handleKey(event, index) {
    const step = { ArrowRight: 1, ArrowDown: 1, ArrowLeft: -1, ArrowUp: -1 }[event.key]
    if (!step) return
    event.preventDefault()
    const [next] = options[(index + step + options.length) % options.length]
    onChange(next)
    event.currentTarget.parentElement.querySelector(`[data-value="${next}"]`)?.focus()
  }

  // The buttons sit on a track inside the rounded bar. A long filter scrolls and fades only that
  // track on phones, so the bar's outline stays whole; elsewhere the track takes no part in layout.
  return (
    <div
      ref={groupRef}
      className={['status-filter', options.length > MAX_FITTING ? 'is-scroll' : 'is-fit', ready && 'is-ready'].filter(Boolean).join(' ')}
      style={{ '--options': options.length }}
      role="radiogroup"
      aria-label={label}
    >
      <div
        ref={trackRef}
        className={['status-filter-track', hidden.start && 'has-more-before', hidden.end && 'has-more-after'].filter(Boolean).join(' ')}
        onScroll={measureEdges}
      >
        {pill && (
          <span
            className="status-pill"
            aria-hidden="true"
            style={{ transform: `translate(${pill.left}px, ${pill.top}px)`, width: pill.width, height: pill.height }}
          />
        )}
        {options.map(([key, text], index) => {
          const selected = key === value
          return (
            <button
              key={key}
              type="button"
              role="radio"
              data-value={key}
              aria-checked={selected}
              tabIndex={selected ? 0 : -1}
              className={selected ? 'is-selected' : ''}
              onClick={() => onChange(key)}
              onKeyDown={(event) => handleKey(event, index)}
            >
              <span>{text}</span>
            </button>
          )
        })}
      </div>
    </div>
  )
}
