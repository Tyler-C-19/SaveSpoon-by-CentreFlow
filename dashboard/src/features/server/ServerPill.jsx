import { useCallback, useEffect, useRef, useState } from 'react'
import ServerStatusPanel from './ServerStatusPanel'
import { useServerWakeState } from './serverWakeContext'
import './server.css'

const CLOSE_MS = 180

const LABELS = {
  checking: 'Connecting',
  awake: 'Online',
}

export default function ServerPill({ withDetails = false }) {
  const { stage, seconds, retry } = useServerWakeState()
  const [open, setOpen] = useState(false)
  // The details fade and lift away before they are removed.
  const [closing, setClosing] = useState(false)
  const box = useRef(null)

  const close = useCallback(() => {
    if (window.matchMedia?.('(prefers-reduced-motion: reduce)').matches) setOpen(false)
    else setClosing(true)
  }, [])

  useEffect(() => {
    if (!closing) return undefined
    const timer = setTimeout(() => {
      setOpen(false)
      setClosing(false)
    }, CLOSE_MS + 50)
    return () => clearTimeout(timer)
  }, [closing])

  useEffect(() => {
    if (!open) return undefined
    function handlePointer(event) {
      if (!box.current?.contains(event.target)) close()
    }
    function handleKey(event) {
      if (event.key === 'Escape') close()
    }
    document.addEventListener('pointerdown', handlePointer)
    document.addEventListener('keydown', handleKey)
    return () => {
      document.removeEventListener('pointerdown', handlePointer)
      document.removeEventListener('keydown', handleKey)
    }
  }, [open, close])

  let content
  if (stage === 'waking') {
    content = (
      <>
        <span className="pill-spinner" aria-hidden="true" />
        <span className="pill-long">Waking up the server. This can take up to a minute.</span>
        <span className="pill-short">Waking up</span>
        <span className="pill-seconds">{seconds} s</span>
      </>
    )
  } else if (stage === 'failed') {
    content = (
      <>
        <span className="pill-dot" aria-hidden="true" />
        <span className="pill-long">The server didn&apos;t respond.</span>
        <span className="pill-short">Not responding</span>
      </>
    )
  } else {
    content = (
      <>
        <span className="pill-dot" aria-hidden="true" />
        <span>{LABELS[stage]}</span>
      </>
    )
  }

  const className = `server-pill is-${stage}`
  // The details open in every state and stay open when the state changes, so a failed check
  // is reported in the panel instead of the panel closing.
  const canOpen = withDetails

  return (
    <div className="server-pill-box" ref={box}>
      <div role="status" aria-live="polite" className="server-pill-row">
        {canOpen ? (
          <button
            type="button"
            className={className}
            aria-expanded={open}
            aria-haspopup="dialog"
            onClick={() => {
              if (open && !closing) close()
              else {
                setClosing(false)
                setOpen(true)
              }
            }}
          >
            {content}
          </button>
        ) : (
          <span className={className}>{content}</span>
        )}
        {stage === 'failed' && (
          <button type="button" className="btn btn-small pill-retry" onClick={retry}>
            Try Again
          </button>
        )}
      </div>

      {canOpen && open && (
        <div className={`server-popover${closing ? ' is-closing' : ''}`} role="dialog" aria-label="Server status">
          <ServerStatusPanel />
        </div>
      )}
    </div>
  )
}
