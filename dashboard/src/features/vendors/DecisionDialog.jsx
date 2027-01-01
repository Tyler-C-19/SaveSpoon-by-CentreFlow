import { useCallback, useEffect, useRef, useState } from 'react'
import { createPortal } from 'react-dom'
import { apiRequest } from '../../core/api/client'
import { useAuth } from '../../core/auth/authContext'
import { MAX_NOTE, REASONS, actionText, reasonError } from './verification'

// How long the dialog takes to fade out; it closes after this even if the animation never ends.
const LEAVE_MS = 200
const REDUCED_MOTION = '(prefers-reduced-motion: reduce)'

// The confirm step before a decision. Reject and Remove Badge also ask for the reason the vendor will see.
export default function DecisionDialog({ action, vendor, onCancel, onDone, onStale }) {
  const { token } = useAuth()
  const text = actionText(action, vendor.status)
  // The details as they were when the dialog opened: what the admin checked.
  const [detailsVersion] = useState(vendor.detailsVersion)
  const [reason, setReason] = useState('')
  const [note, setNote] = useState('')
  const [error, setError] = useState('')
  const [sending, setSending] = useState(false)
  // Set while the dialog fades out: what to do once it has gone.
  const [leaving, setLeaving] = useState(null)
  const first = useRef(null)

  // Closes the dialog the way it opened: it fades and shrinks a little, then `then` runs.
  const leave = useCallback((then) => {
    if (window.matchMedia?.(REDUCED_MOTION).matches) then()
    else setLeaving(() => then)
  }, [])

  useEffect(() => {
    if (!leaving) return undefined
    const timer = setTimeout(leaving, LEAVE_MS + 50)
    return () => clearTimeout(timer)
  }, [leaving])

  const cancel = useCallback(() => leave(onCancel), [leave, onCancel])

  // The page behind stays still while the dialog is open (phones would otherwise scroll it).
  useEffect(() => {
    const root = document.documentElement
    const before = root.style.overflow
    root.style.overflow = 'hidden'
    return () => {
      root.style.overflow = before
    }
  }, [])

  useEffect(() => {
    first.current?.focus()
    function handleKey(event) {
      if (event.key === 'Escape' && !sending && !leaving) cancel()
    }
    document.addEventListener('keydown', handleKey)
    return () => document.removeEventListener('keydown', handleKey)
  }, [cancel, sending, leaving])

  async function confirm(event) {
    event.preventDefault()
    if (text.needsReason) {
      const invalid = reasonError(reason, note)
      if (invalid) {
        setError(invalid)
        return
      }
    }
    setSending(true)
    setError('')
    try {
      const body = text.needsReason ? { detailsVersion, reason, note: reason === 'other' ? note.trim() : undefined } : { detailsVersion }
      const result = await apiRequest(`/api/admin/vendors/${encodeURIComponent(vendor.id)}/${action}`, { method: 'POST', token, body })
      leave(() => onDone(result))
    } catch (err) {
      setSending(false)
      setError(err.message)
      // Someone else changed the stall first: show its current details behind the dialog. If the
      // vendor deleted their account, the panel closes this dialog and says so.
      if (err.status === 409 || err.status === 404) onStale(err)
    }
  }

  // Rendered on the page itself, so nothing the panel does (its slide, its scrolling) can hold it.
  return createPortal(
    <div
      className={`dialog-backdrop ${leaving ? 'is-leaving' : 'fade-in'}`}
      onAnimationEnd={(event) => {
        if (leaving && event.target === event.currentTarget) leaving()
      }}
    >
      <form className="dialog" role="dialog" aria-modal="true" aria-labelledby="decision-title" onSubmit={confirm}>
        <h2 id="decision-title">{text.title(vendor.stallName)}</h2>
        <p className="caption">{text.body}</p>

        {text.needsReason && (
          <fieldset className="reason-list">
            <legend>Reason</legend>
            {REASONS.map(([code, label], index) => (
              <label key={code} className={`reason-option${reason === code ? ' is-selected' : ''}`}>
                <input
                  ref={index === 0 ? first : undefined}
                  type="radio"
                  name="reason"
                  value={code}
                  checked={reason === code}
                  onChange={() => setReason(code)}
                />
                {label}
              </label>
            ))}
            {reason === 'other' && (
              <div className="field">
                <label htmlFor="reason-note">Write the reason the vendor will see</label>
                <textarea id="reason-note" rows="3" maxLength={MAX_NOTE} value={note} onChange={(event) => setNote(event.target.value)} />
                <p className="caption reason-count">{note.trim().length}/{MAX_NOTE}</p>
              </div>
            )}
          </fieldset>
        )}

        {error && <p className="message-error" role="alert">{error}</p>}

        <div className="dialog-actions">
          <button ref={text.needsReason ? undefined : first} type="button" className="btn btn-outline" onClick={cancel} disabled={sending || Boolean(leaving)}>
            Cancel
          </button>
          <button type="submit" className={`btn ${action === 'verify' ? 'btn-primary' : 'btn-danger-solid'}`} disabled={sending}>
            {sending ? 'Saving…' : text.confirm}
          </button>
        </div>
      </form>
    </div>,
    document.body,
  )
}
