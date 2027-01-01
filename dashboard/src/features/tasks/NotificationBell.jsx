import { useEffect, useRef, useState } from 'react'
import { Link } from 'react-router-dom'
import Icon from '../../core/components/Icon'
import { NOTHING_TO_REVIEW, badgeText, bellLabel, taskLines } from './tasks'
import { useTasks } from './tasksContext'
import './tasks.css'

const SWAP_MS = 150
const CLOSE_MS = 300

// A count badge that never jumps: it grows in, fades its old number out before showing the new
// one, and shrinks away (still showing the last number) when the count reaches 0, unless showZero.
export function CountBadge({ count, showZero = false, className, ...rest }) {
  const text = showZero ? String(count ?? 0) : badgeText(count)
  const [badge, setBadge] = useState({ text, phase: text ? 'shown' : 'gone' })
  const target = useRef(text)

  if (text && badge.phase === 'gone') setBadge({ text, phase: 'shown' })
  else if (text && badge.phase === 'leaving') setBadge({ text: badge.text, phase: text === badge.text ? 'shown' : 'out' })
  else if (text && badge.phase === 'shown' && text !== badge.text) setBadge({ text: badge.text, phase: 'out' })
  else if (!text && (badge.phase === 'shown' || badge.phase === 'out')) setBadge({ text: badge.text, phase: 'leaving' })

  useEffect(() => {
    target.current = text
  }, [text])

  useEffect(() => {
    if (badge.phase === 'out') {
      const timer = setTimeout(() => setBadge((current) => (current.phase === 'out' ? { text: target.current || current.text, phase: target.current ? 'shown' : 'leaving' } : current)), SWAP_MS)
      return () => clearTimeout(timer)
    }
    if (badge.phase === 'leaving') {
      const timer = setTimeout(() => setBadge((current) => (current.phase === 'leaving' ? { text: '', phase: 'gone' } : current)), CLOSE_MS)
      return () => clearTimeout(timer)
    }
    return undefined
  }, [badge.phase])

  if (badge.phase === 'gone') return null
  return (
    <span className={`${className} count-badge${badge.phase === 'leaving' ? ' is-leaving' : ''}`} {...rest}>
      <span key={badge.text} className={`count-badge-number${badge.phase === 'out' ? ' is-out' : ''}`}>{badge.text}</span>
    </span>
  )
}

export default function NotificationBell() {
  const { tasks, error, refresh } = useTasks()
  const [open, setOpen] = useState(false)
  const box = useRef(null)
  const lines = taskLines(tasks)
  const total = tasks?.total ?? 0

  useEffect(() => {
    if (!open) return undefined
    function handlePointer(event) {
      if (!box.current?.contains(event.target)) setOpen(false)
    }
    function handleKey(event) {
      if (event.key === 'Escape') setOpen(false)
    }
    document.addEventListener('pointerdown', handlePointer)
    document.addEventListener('keydown', handleKey)
    return () => {
      document.removeEventListener('pointerdown', handlePointer)
      document.removeEventListener('keydown', handleKey)
    }
  }, [open])

  function toggle() {
    if (!open) refresh()
    setOpen((shown) => !shown)
  }

  return (
    <div className="bell" ref={box}>
      <button type="button" className="icon-btn bell-btn" onClick={toggle} aria-expanded={open} aria-haspopup="true" aria-label={tasks ? bellLabel(total) : 'Notifications'}>
        <Icon name="bell" />
        <CountBadge count={total} className="bell-badge" aria-hidden="true" />
      </button>

      {open && (
        <div className="bell-menu topbar-popover fade-in">
          <p className="bell-title">To Review</p>
          {!tasks ? (
            <p className="bell-empty">{error ? `Couldn't check for tasks: ${error}` : 'Checking for tasks…'}</p>
          ) : lines.length === 0 ? (
            <p className="bell-empty">
              <Icon name="check" />
              {NOTHING_TO_REVIEW}
            </p>
          ) : (
            <ul className="bell-list">
              {lines.map((line) => (
                <li key={line.type}>
                  <Link to={line.to} className="bell-item" onClick={() => setOpen(false)}>
                    <Icon name="store" />
                    <span>{line.text}</span>
                    <Icon name="chevron" />
                  </Link>
                </li>
              ))}
            </ul>
          )}
        </div>
      )}
    </div>
  )
}
