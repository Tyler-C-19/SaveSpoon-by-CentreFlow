import { useLayoutEffect, useRef, useState } from 'react'
import Icon from '../../core/components/Icon'
import StatusChip from './StatusChip'
import { EMPTY_KEY, firstShown, nextShown, sinceText } from './verification'

const plural = (count, word) => `${count} ${word}${count === 1 ? '' : 's'}`

const DURATION_MS = 300
const EASE = 'cubic-bezier(0.65, 0, 0.35, 1)'
const reducedMotion = () => window.matchMedia?.('(prefers-reduced-motion: reduce)').matches
const durationOf = (ms) => (reducedMotion() ? 0 : ms)

function currentLook(element) {
  return { height: element.getBoundingClientRect().height, opacity: Number(getComputedStyle(element).opacity) }
}

function stopAnimations(element) {
  element.getAnimations().forEach((animation) => animation.cancel())
}

// Grows the element to its own height while it fades in, from nothing or from where it is now.
// It is visible early, so the room it opens is never seen empty.
function grow(element, from = { height: 0, opacity: 0 }) {
  stopAnimations(element)
  const height = element.getBoundingClientRect().height
  element.style.overflow = 'hidden'
  const animation = element.animate(
    [{ height: `${from.height}px`, opacity: from.opacity }, { opacity: 1, offset: 0.6 }, { height: `${height}px`, opacity: 1 }],
    { duration: durationOf(DURATION_MS), easing: EASE },
  )
  animation.onfinish = () => {
    element.style.overflow = ''
  }
}

// Closes the element to no height while it fades out, still showing what it last said.
function shrink(element) {
  const from = currentLook(element)
  stopAnimations(element)
  element.style.overflow = 'hidden'
  return element.animate(
    [{ height: `${from.height}px`, opacity: from.opacity }, { height: '0px', opacity: 0 }],
    { duration: durationOf(DURATION_MS), easing: EASE, fill: 'forwards' },
  )
}

function AnimatedItem({ as = 'li', phase, onGone, className, children }) {
  const Tag = as
  const ref = useRef(null)
  const before = useRef(null)
  const gone = useRef(onGone)

  useLayoutEffect(() => {
    gone.current = onGone
  })

  useLayoutEffect(() => {
    const element = ref.current
    const previous = before.current
    before.current = phase
    if (phase === 'leave') {
      shrink(element).onfinish = () => gone.current?.()
    } else if (phase === 'enter' && previous === null) {
      grow(element)
    } else if (phase === 'enter' && previous === 'leave') {
      grow(element, currentLook(element))
    } else if (phase === 'shown' && previous !== null) {
      stopAnimations(element)
      element.style.overflow = ''
    }
  }, [phase])

  return (
    <Tag ref={ref} className={className} inert={phase === 'leave' || undefined}>
      {children}
    </Tag>
  )
}

// A list whose rows grow in and close where they were, so nothing below jumps. The empty message
// closes before the first row opens, and the last row closes before it opens. A new resetKey
// (another tab) shows the new rows at once.
export function AnimatedList({ as = 'ul', values, keyOf, resetKey, renderItem, renderEmpty, className, itemClassName }) {
  const Tag = as
  const hasEmpty = Boolean(renderEmpty)
  const [state, setState] = useState(() => ({ resetKey, values, shown: firstShown(values, keyOf, hasEmpty) }))

  if (state.resetKey !== resetKey) {
    setState({ resetKey, values, shown: firstShown(values, keyOf, hasEmpty) })
  } else if (state.values !== values) {
    setState({ ...state, values, shown: nextShown(state.shown, values, keyOf, hasEmpty) })
  }

  const gone = (key) => setState((current) => ({
    ...current,
    shown: nextShown(current.shown.filter((item) => item.key !== key), current.values, keyOf, hasEmpty),
  }))

  return (
    <Tag className={className}>
      {state.shown.map((item) => (
        <AnimatedItem key={item.key} phase={item.phase} onGone={() => gone(item.key)}>
          <div className={itemClassName}>{item.key === EMPTY_KEY ? renderEmpty() : renderItem(item.value)}</div>
        </AnimatedItem>
      ))}
    </Tag>
  )
}

// Shows its content only `when` true: it grows in, and closes still showing what it last said.
export function Reveal({ when, children, className }) {
  const [shown, setShown] = useState(when ? { content: children, phase: 'shown' } : null)

  if (when && (!shown || shown.phase === 'leave')) {
    setShown({ content: children, phase: 'enter' })
  } else if (when && shown.content !== children) {
    setShown({ ...shown, content: children })
  } else if (!when && shown && shown.phase !== 'leave') {
    setShown({ ...shown, phase: 'leave' })
  }

  if (!shown) return null
  return (
    <AnimatedItem as="div" phase={shown.phase} className="reveal" onGone={() => setShown((current) => (current?.phase === 'leave' ? null : current))}>
      <div className={className}>{shown.content}</div>
    </AnimatedItem>
  )
}

// When swapKey changes, the old content fades out, then the new one fades in while the height
// moves from the old size to the new one. Other changes show at once.
export function Swap({ as = 'div', swapKey, className, children }) {
  const Tag = as
  const ref = useRef(null)
  const latest = useRef({ key: swapKey, content: children })
  const fromHeight = useRef(0)
  const [state, setState] = useState({ key: swapKey, content: children, phase: 'shown' })

  useLayoutEffect(() => {
    latest.current = { key: swapKey, content: children }
  })

  if (state.phase === 'shown' && state.key !== swapKey) {
    setState({ ...state, phase: 'out' })
  } else if (state.phase === 'shown' && state.content !== children) {
    setState({ ...state, content: children })
  }

  useLayoutEffect(() => {
    const element = ref.current
    if (state.phase === 'out') {
      fromHeight.current = element.getBoundingClientRect().height
      const animation = element.animate([{ opacity: 1 }, { opacity: 0 }], { duration: durationOf(DURATION_MS / 2), easing: EASE, fill: 'forwards' })
      animation.onfinish = () => setState({ ...latest.current, phase: 'in' })
    } else if (state.phase === 'in') {
      stopAnimations(element)
      const height = element.getBoundingClientRect().height
      element.style.overflow = 'hidden'
      const animation = element.animate(
        [{ height: `${fromHeight.current}px`, opacity: 0 }, { height: `${height}px`, opacity: 1 }],
        { duration: durationOf(DURATION_MS / 2), easing: EASE },
      )
      animation.onfinish = () => {
        element.style.overflow = ''
        setState((current) => ({ ...current, phase: 'shown' }))
      }
    }
  }, [state.phase])

  return <Tag ref={ref} className={className}>{state.content}</Tag>
}

const vendorKey = (vendor) => vendor.id

export default function VendorList({ vendors, openId, onOpen, resetKey, emptyText }) {
  return (
    <AnimatedList
      className="stall-list motion-list"
      itemClassName="stall-list-item"
      values={vendors}
      keyOf={vendorKey}
      resetKey={resetKey}
      renderEmpty={() => (
        <div className="card vendors-empty">
          <p>{emptyText}</p>
        </div>
      )}
      renderItem={(vendor) => (
        <button
          type="button"
          className={`vendor-row${vendor.id === openId ? ' is-open' : ''}`}
          onClick={() => onOpen(vendor.id)}
          aria-current={vendor.id === openId ? 'true' : undefined}
        >
          <span className="vendor-row-main">
            <span className="vendor-row-name">{vendor.stallName}</span>
            <span className="vendor-row-meta">
              {[vendor.ownerName, vendor.address].filter(Boolean).join(' · ')}
            </span>
          </span>
          <span className="vendor-row-figures caption">
            {plural(vendor.listingsOnSale, 'listing')} on sale · {plural(vendor.orders, 'order')}
          </span>
          <Swap as="span" className="vendor-row-status" swapKey={vendor.status}>
            <StatusChip status={vendor.status} />
            <span className="caption">{sinceText(vendor.status, vendor.statusSince)}</span>
          </Swap>
          <Icon name="chevron" />
        </button>
      )}
    />
  )
}
