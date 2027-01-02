import { useCallback, useEffect, useRef, useState } from 'react'
import { createPortal } from 'react-dom'
import { useAuth } from '../../core/auth/authContext'
import Icon from '../../core/components/Icon'
import FilterSwitch from '../moderation/FilterSwitch'
import { ROLE_FILTERS, USER_STATUS_FILTERS } from '../moderation/moderation'
import { RANGES } from '../overview/format'
import { REPORT_STATUS_FILTERS, REPORT_TYPE_FILTERS } from '../reports/reports'
import { Reveal } from '../vendors/VendorList'
import { doneText, isPhone, makeExport, saveFile, saveOnPhone } from './runExport'
import '../vendors/vendors.css'
import '../moderation/moderation.css'
import './export.css'

const LEAVE_MS = 200
const REDUCED_MOTION = '(prefers-reduced-motion: reduce)'
const FORMATS = [['pdf', 'PDF Report'], ['csv', 'CSV Spreadsheet']]

const CHOICES = {
  overview: [['range', 'Period', RANGES.map((range) => [range.value, range.label])]],
  users: [['role', 'Role', ROLE_FILTERS], ['status', 'Status', USER_STATUS_FILTERS]],
  reports: [['status', 'Status', REPORT_STATUS_FILTERS], ['type', 'Type', REPORT_TYPE_FILTERS]],
}

const TITLES = { overview: 'Export Overview', users: 'Export Users', reports: 'Export Reports' }
// Starts from the filters on the page; changing them here doesn't change the page.
export default function ExportDialog({ page, initial, onClose }) {
  const { token, admin } = useAuth()
  const [filters, setFilters] = useState(initial)
  const [format, setFormat] = useState('pdf')
  const [busy, setBusy] = useState(false)
  const [error, setError] = useState('')
  const [done, setDone] = useState('')
  const [ready, setReady] = useState(null)
  const [leaving, setLeaving] = useState(null)
  const first = useRef(null)
  const running = useRef(false)

  const close = useCallback(() => {
    if (window.matchMedia?.(REDUCED_MOTION).matches) onClose()
    else setLeaving(() => onClose)
  }, [onClose])

  useEffect(() => {
    if (!leaving) return undefined
    const timer = setTimeout(leaving, LEAVE_MS + 50)
    return () => clearTimeout(timer)
  }, [leaving])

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
      if (event.key === 'Escape' && !running.current && !leaving) close()
    }
    document.addEventListener('keydown', handleKey)
    return () => document.removeEventListener('keydown', handleKey)
  }, [close, leaving])

  function change(update) {
    setDone('')
    setReady(null)
    setError('')
    update()
  }

  async function download(event) {
    event.preventDefault()
    if (running.current) return
    running.current = true
    setBusy(true)
    setError('')
    setDone('')
    try {
      const result = await makeExport({ page, format, filters, token, preparedBy: admin?.name })
      if (isPhone()) {
        setReady(result.file)
        setDone(doneText(page, result, { ready: true }))
      } else {
        saveFile(result.file)
        setDone(doneText(page, result))
      }
    } catch (err) {
      setError(err.message || 'Couldn\'t make the file. Try again.')
    } finally {
      running.current = false
      setBusy(false)
    }
  }

  return createPortal(
    <div
      className={`dialog-backdrop ${leaving ? 'is-leaving' : 'fade-in'}`}
      onAnimationEnd={(event) => {
        if (leaving && event.target === event.currentTarget) leaving()
      }}
    >
      <form className="dialog export-dialog" role="dialog" aria-modal="true" aria-labelledby="export-title" aria-busy={busy} onSubmit={download}>
        <h2 id="export-title">{TITLES[page]}</h2>
        <p className="caption">Starts with {page === 'overview' ? "what's on the page" : 'the filters on the page, not the search'}. Changes here don&apos;t change the page.</p>

        {CHOICES[page].map(([key, label, options]) => (
          <div key={key} className="export-choice">
            <p className="export-label">{label}</p>
            <FilterSwitch label={`${label} to export`} options={options} value={filters[key]} onChange={(next) => change(() => setFilters((current) => ({ ...current, [key]: next })))} />
          </div>
        ))}
        <div className="export-choice">
          <p className="export-label">Format</p>
          <FilterSwitch label="File format" options={FORMATS} value={format} onChange={(next) => change(() => setFormat(next))} />
        </div>

        <Reveal when={Boolean(done) && !ready}>
          <p className="export-done" role="status">{done}</p>
        </Reveal>
        <Reveal when={Boolean(ready)}>
          <div className="export-ready" role="status">
            <p className="export-ready-title">Your file is ready</p>
            <p className="export-ready-text">{done}</p>
            <button type="button" className="btn btn-primary export-save" onClick={() => saveOnPhone(ready).catch((err) => setError(err.message))}>
              <Icon name="download" />
              Save File
            </button>
          </div>
        </Reveal>
        <Reveal when={Boolean(error)}>
          <p className="message-error" role="alert">{error}</p>
        </Reveal>

        <div className="dialog-actions">
          <button ref={first} type="button" className="btn btn-outline" onClick={close} disabled={busy || Boolean(leaving)}>
            {done ? 'Close' : 'Cancel'}
          </button>
          {!ready && (
            <button type="submit" className="btn btn-primary" disabled={busy}>
              {busy ? <span className="spinner" aria-hidden="true" /> : <Icon name="download" />}
              {busy ? 'Preparing…' : done ? 'Download Again' : 'Download'}
            </button>
          )}
        </div>
      </form>
    </div>,
    document.body,
  )
}

export function ExportButton({ onClick, disabled }) {
  return (
    <button type="button" className="btn btn-outline btn-small export-button" onClick={onClick} disabled={disabled} aria-label="Export">
      <Icon name="download" />
      <span className="export-button-text">Export</span>
    </button>
  )
}
