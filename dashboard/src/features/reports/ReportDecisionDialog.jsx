import { useCallback, useEffect, useRef, useState } from 'react'
import { createPortal } from 'react-dom'
import { apiRequest } from '../../core/api/client'
import { useAuth } from '../../core/auth/authContext'
import { ALWAYS_CANCEL_REASONS, MAX_NOTE, activeOrdersWarning, optionState, scheduledSuspensionNote } from '../moderation/moderation'
import { Reveal } from '../vendors/VendorList'
import InfoTip from './InfoTip'
import { WARNING_TITLE, actionFor, closeOthersLabel, decisionError, noteLabel, warningPreview } from './decisions'
import { otherLine } from './reports'

const LEAVE_MS = 200
const REDUCED_MOTION = '(prefers-reduced-motion: reduce)'

// Resolves the report with an outcome, or dismisses it with a note. The reporter is told it was
// reviewed. A warning, listing removal, badge removal or suspension is also carried out, with a reason
// the stall or customer sees.
export default function ReportDecisionDialog({ mode, data, initialOutcome = '', onCancel, onDone }) {
  const { token } = useAuth()
  const { report, openOthers } = data
  const kind = report.target.kind
  const options = data.resolveWith ?? {}
  const blocked = (code) => options[code]?.unavailable ?? options[code]?.done
  const [outcome, setOutcome] = useState(blocked(initialOutcome) ? '' : initialOutcome)
  const [note, setNote] = useState('')
  const [actionReason, setActionReason] = useState('')
  const [actionNote, setActionNote] = useState('')
  const [ticked, setTicked] = useState(false)
  const [closeOthers, setCloseOthers] = useState(false)
  const [showOthers, setShowOthers] = useState(false)
  const openList = data.others.filter((other) => other.status === 'open')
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
    const invalid = decisionError(mode, outcome, note, action, actionReason, actionNote)
    if (invalid) {
      setError(invalid)
      return
    }
    setSending(true)
    setError('')
    try {
      const body = { note: note.trim() || undefined, closeOthers: openOthers > 0 && closeOthers }
      if (mode === 'resolve') body.outcome = outcome
      if (action) {
        body.action = { reason: actionReason, note: actionReason === 'other' ? actionNote.trim() : undefined, cancelOrders: cancelState.checked }
      }
      const result = await apiRequest(`/api/admin/reports/${encodeURIComponent(report.id)}/${mode}`, { method: 'POST', token, body })
      leave(() => onDone(result))
    } catch (err) {
      setSending(false)
      setError(err.message)
    }
  }

  const resolving = mode === 'resolve'
  const warning = resolving && outcome === 'warned'
  const action = resolving ? actionFor(outcome, options[outcome]) : null
  const cancelOption = action?.activeOrders > 0 ? { lockedFor: ALWAYS_CANCEL_REASONS } : null
  const cancelState = optionState(cancelOption, actionReason, ticked)
  const actionWarning = outcome === 'listing_removed' ? activeOrdersWarning(action?.activeOrders, cancelState.checked)
    : outcome === 'account_suspended' && action ? scheduledSuspensionNote(action.role, action.counts) : []
  const confirmLabel = action?.confirm ?? (warning ? 'Send Warning and Resolve' : 'Resolve Report')

  function choose(code) {
    setOutcome(code)
    setActionReason('')
    setActionNote('')
    setTicked(false)
  }

  return createPortal(
    <div
      className={`dialog-backdrop ${leaving ? 'is-leaving' : 'fade-in'}`}
      onAnimationEnd={(event) => {
        if (leaving && event.target === event.currentTarget) leaving()
      }}
    >
      <form className="dialog" role="dialog" aria-modal="true" aria-labelledby="decision-title" onSubmit={confirm}>
        <h2 id="decision-title">{resolving ? 'Resolve this report?' : 'Dismiss this report?'}</h2>
        <p className="caption">
          {resolving
            ? 'Choose what was done about it. The reporter is told it was reviewed and acted on, without any details.'
            : 'Use this when nothing needs doing. The reporter is told it was reviewed and no problem was found.'}
        </p>

        {resolving && (
          <fieldset className="reason-list">
            <legend>Outcome</legend>
            {data.outcomes.map(([code, label], index) => {
              const hint = blocked(code)
              return (
                <label key={code} className={`reason-option${outcome === code ? ' is-selected' : ''}${hint ? ' is-disabled' : ''}`}>
                  <input
                    ref={index === 0 ? first : undefined}
                    type="radio"
                    name="outcome"
                    value={code}
                    checked={outcome === code}
                    disabled={Boolean(hint)}
                    onChange={() => choose(code)}
                  />
                  <span className="decision-outcome">
                    {label}
                    {hint && <InfoTip text={hint} />}
                  </span>
                </label>
              )
            })}
          </fieldset>
        )}

        <Reveal when={Boolean(action)} className="reveal-gap">
          {action && (
            <div className="decision-action">
              <fieldset className="reason-list">
                <legend>{action.legend}</legend>
                {action.reasons.map(([code, label]) => (
                  <label key={code} className={`reason-option${actionReason === code ? ' is-selected' : ''}`}>
                    <input type="radio" name="action-reason" value={code} checked={actionReason === code} onChange={() => setActionReason(code)} />
                    {label}
                  </label>
                ))}
              </fieldset>
              <Reveal when={actionReason === 'other'}>
                <div className="field">
                  <label htmlFor="action-note">Write the reason they will see</label>
                  <textarea id="action-note" rows="2" maxLength={MAX_NOTE} value={actionNote} onChange={(event) => setActionNote(event.target.value)} />
                </div>
              </Reveal>
              {cancelState.shown && (
                <label className={`moderation-option${cancelState.locked ? ' is-locked' : ''}`}>
                  <input type="checkbox" checked={cancelState.checked} disabled={cancelState.locked} onChange={(event) => setTicked(event.target.checked)} />
                  <span>
                    Also cancel its active orders
                    {cancelState.locked && <span className="caption moderation-option-why">Always done for a food safety concern, so no one collects the food.</span>}
                  </span>
                </label>
              )}
              {actionWarning?.length > 0 && (
                <div className="moderation-warning" role="note">
                  {(Array.isArray(actionWarning) ? actionWarning : [actionWarning]).map((line) => <p key={line}>{line}</p>)}
                </div>
              )}
            </div>
          )}
        </Reveal>

        <div className="field">
          <label htmlFor="decision-note">{noteLabel(mode, outcome, kind)}</label>
          <textarea
            id="decision-note"
            rows="3"
            maxLength={MAX_NOTE}
            value={note}
            onChange={(event) => setNote(event.target.value)}
          />
          <p className="caption reason-count">{note.trim().length}/{MAX_NOTE}</p>
        </div>

        <Reveal when={warning} className="reveal-gap">
          <div className="moderation-warning decision-preview" role="note">
            <p className="decision-preview-title">What they see in the app: {WARNING_TITLE}</p>
            {warningPreview(note).map((line) => <p key={line}>{line}</p>)}
          </div>
        </Reveal>

        {openOthers > 0 && (
          <div className="decision-others">
            <label className="moderation-option">
              <input type="checkbox" checked={closeOthers} onChange={(event) => setCloseOthers(event.target.checked)} />
              <span>
                {closeOthersLabel(openOthers, kind)}
                <span className="caption moderation-option-why">They get the same {resolving ? 'outcome' : 'note'}, and each reporter is told.</span>
              </span>
            </label>
            <button type="button" className="btn btn-outline btn-small" onClick={() => setShowOthers((shown) => !shown)} aria-expanded={showOthers}>
              {showOthers ? 'Hide Reports' : `View All Reports (${openOthers})`}
            </button>
            <Reveal when={showOthers}>
              <ul className="decision-others-list">
                {openList.map((other) => (
                  <li key={other.id}>
                    <strong>{other.reasonLabel}</strong>
                    <span className="caption">{otherLine(other)}</span>
                  </li>
                ))}
                {openList.length < openOthers && <li className="caption">And {openOthers - openList.length} older ones.</li>}
              </ul>
            </Reveal>
          </div>
        )}

        {error && <p className="message-error" role="alert">{error}</p>}

        <div className="dialog-actions">
          <button ref={resolving ? undefined : first} type="button" className="btn btn-outline" onClick={cancel} disabled={sending || Boolean(leaving)}>
            Cancel
          </button>
          <button type="submit" className={`btn ${action ? 'btn-danger-solid' : 'btn-primary'}`} disabled={sending}>
            {sending ? 'Saving…' : resolving ? confirmLabel : 'Dismiss Report'}
          </button>
        </div>
      </form>
    </div>,
    document.body,
  )
}
