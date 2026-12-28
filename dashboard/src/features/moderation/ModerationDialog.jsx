import { useCallback, useEffect, useRef, useState } from 'react'
import { createPortal } from 'react-dom'
import { apiRequest } from '../../core/api/client'
import { useAuth } from '../../core/auth/authContext'
import { MAX_NOTE, optionState, reasonError } from './moderation'

const LEAVE_MS = 200
const REDUCED_MOTION = '(prefers-reduced-motion: reduce)'

// Confirms a suspension, removal or undo. With `reasons`, a reason is required and the person it
// is about sees it; without, an optional note goes in the history only.
// errorText turns a refusal into the words shown (for example, when the last pickup ends).
// blocked: it can't be done yet; the warning says why and only Cancel works.
// onRefused: given a refusal first; returning true means the page dealt with it, so no error shows.
// option: a checkbox sent as option.field, ticked and locked for the reasons in option.lockedFor.
// warning may be a function of { reason, checked } when it depends on them.
export default function ModerationDialog({
  title, body, warning, reasons, noteLabel, confirmLabel, danger = true, path, onCancel, onDone, errorText, blocked = false,
  extraBody, onRefused, option,
}) {
  const { token } = useAuth()
  const [reason, setReason] = useState('')
  const [optionTicked, setOptionTicked] = useState(false)
  const { shown: optionShown, locked: optionLocked, checked } = optionState(option, reason, optionTicked)
  const shownWarning = typeof warning === 'function' ? warning({ reason, checked }) : warning
  const [note, setNote] = useState('')
  const [error, setError] = useState('')
  const [sending, setSending] = useState(false)
  const [leaving, setLeaving] = useState(null)
  const first = useRef(null)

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
    if (blocked) return
    if (reasons) {
      const invalid = reasonError(reason, note)
      if (invalid) {
        setError(invalid)
        return
      }
    } else if (note.trim().length > MAX_NOTE) {
      setError(`Keep the note to ${MAX_NOTE} characters.`)
      return
    }
    setSending(true)
    setError('')
    try {
      const sent = reasons
        ? { ...extraBody, ...(option ? { [option.field]: checked } : {}), reason, note: reason === 'other' ? note.trim() : undefined }
        : { ...extraBody, note: note.trim() || undefined }
      const result = await apiRequest(path, { method: 'POST', token, body: sent })
      leave(() => onDone(result))
    } catch (err) {
      setSending(false)
      if (onRefused?.(err)) return
      setError(errorText ? errorText(err) : err.message)
    }
  }

  const showNote = !blocked && (reasons ? reason === 'other' : true)

  return createPortal(
    <div
      className={`dialog-backdrop ${leaving ? 'is-leaving' : 'fade-in'}`}
      onAnimationEnd={(event) => {
        if (leaving && event.target === event.currentTarget) leaving()
      }}
    >
      <form className="dialog" role="dialog" aria-modal="true" aria-labelledby="moderation-title" onSubmit={confirm}>
        <h2 id="moderation-title">{title}</h2>
        <p className="caption">{body}</p>
        {/* A warning is one line of text or a list of paragraphs. */}
        {shownWarning?.length > 0 && (
          <div className="moderation-warning" role="note">
            {(Array.isArray(shownWarning) ? shownWarning : [shownWarning]).map((line) => <p key={line}>{line}</p>)}
          </div>
        )}

        {reasons && !blocked && (
          <fieldset className="reason-list">
            <legend>Reason</legend>
            {reasons.map(([code, label], index) => (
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
          </fieldset>
        )}
        {optionShown && !blocked && (
          <label className={`moderation-option${optionLocked ? ' is-locked' : ''}`}>
            <input
              type="checkbox"
              checked={checked}
              disabled={optionLocked}
              onChange={(event) => setOptionTicked(event.target.checked)}
            />
            <span>
              {option.label}
              {optionLocked && <span className="caption moderation-option-why">{option.lockedNote}</span>}
            </span>
          </label>
        )}
        {showNote && (
          <div className="field">
            <label htmlFor="moderation-note">{noteLabel}</label>
            <textarea
              id="moderation-note"
              rows="3"
              maxLength={MAX_NOTE}
              value={note}
              onChange={(event) => setNote(event.target.value)}
            />
            <p className="caption reason-count">{note.trim().length}/{MAX_NOTE}</p>
          </div>
        )}

        {error && <p className="message-error" role="alert">{error}</p>}

        <div className="dialog-actions">
          <button ref={blocked || !reasons ? first : undefined} type="button" className="btn btn-outline" onClick={cancel} disabled={sending || Boolean(leaving)}>
            {blocked ? 'Close' : 'Cancel'}
          </button>
          <button type="submit" className={`btn ${danger ? 'btn-danger-solid' : 'btn-primary'}`} disabled={sending || blocked}>
            {sending ? 'Saving…' : confirmLabel}
          </button>
        </div>
      </form>
    </div>,
    document.body,
  )
}
