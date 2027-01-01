import { useCallback, useEffect, useState } from 'react'
import { apiRequest } from '../../core/api/client'
import { useAuth } from '../../core/auth/authContext'
import Icon from '../../core/components/Icon'
import useReloadWhenOnline from '../server/useReloadWhenOnline'
import { Reveal, Swap } from '../vendors/VendorList'
import { NO_SHOW_NOTE, SUGGESTION_STYLES, SUMMARY_PATH, changeText, noShowDates, noShowText, summaryIntro, summaryMeta, summaryPath } from './insights'
import './insights.css'

export function NoShows({ noShows }) {
  if (!noShows) return null
  const dates = noShowDates(noShows)
  return (
    <div className="report-noshows">
      <p><strong>No-shows:</strong> {noShowText(noShows)}</p>
      {dates && <p className="caption">{dates}</p>}
      <p className="caption">{NO_SHOW_NOTE}</p>
    </div>
  )
}

function SummaryBody({ latest, changed, basis }) {
  const change = changed ? changeText(latest, basis) : ''
  return (
    <div className="report-ai-body">
      <ul className="report-ai-lines">
        {latest.lines.map((line) => <li key={line}>{line}</li>)}
      </ul>
      <p className="report-ai-suggestion">
        <span className={`status-chip ${SUGGESTION_STYLES[latest.suggestion] ?? 'is-muted'}`}>Suggested: {latest.suggestionLabel}</span>
        <span>{latest.suggestionReason}</span>
      </p>
      <p className="caption">{summaryMeta(latest)}</p>
      <Reveal when={Boolean(change)} className="reveal-gap">
        <p className="vendor-notice" role="status">{change}</p>
      </Reveal>
    </div>
  )
}

// The AI summary of every report about this stall or customer, and the customer's no-shows. The
// latest summary is kept on the server; Generate makes a new one in its place.
export default function ReportInsights({ data }) {
  const { token } = useAuth()
  const { target } = data.report
  const [found, setFound] = useState(null)
  const [error, setError] = useState('')
  const [loadError, setLoadError] = useState('')
  const [busy, setBusy] = useState(false)
  const [offline, setOffline] = useState(false)
  const [reloadKey, setReloadKey] = useState(0)
  const changesKey = `${data.report.status}-${data.openOthers}-${data.others.length}`
  const path = target.deleted || !target.id ? null : summaryPath(target)

  const reload = useCallback(() => {
    setOffline(false)
    setReloadKey((key) => key + 1)
  }, [])
  useReloadWhenOnline(offline && !busy, reload)

  useEffect(() => {
    if (!path) return undefined
    let active = true
    apiRequest(path, { token })
      .then((result) => {
        if (!active) return
        setFound(result)
        setLoadError('')
      })
      .catch((err) => {
        if (!active) return
        setLoadError(err.message)
        setOffline(err.status === 0)
      })
    return () => {
      active = false
    }
  }, [token, path, changesKey, reloadKey])

  async function generate() {
    setBusy(true)
    setError('')
    try {
      setFound(await apiRequest(SUMMARY_PATH, { method: 'POST', token, body: { [target.kind]: target.id } }))
    } catch (err) {
      setError(err.message)
      setOffline(err.status === 0)
    } finally {
      setBusy(false)
    }
  }

  if (!path) {
    return <p className="caption report-ai-off">This account was deleted, so there is no AI summary.</p>
  }

  const latest = found?.latest
  const shownError = error || (found ? '' : loadError)
  return (
    <section className="report-ai" aria-labelledby="report-ai-title" aria-busy={busy}>
      <NoShows noShows={found?.noShows} />

      <div className="report-ai-head">
        <h3 id="report-ai-title">
          <Icon name="sparkle" />
          AI Summary of {target.kind === 'stall' ? 'This Stall' : 'This Customer'}
        </h3>
        <button type="button" className="btn btn-outline btn-small" onClick={generate} disabled={busy || (!found && !loadError)}>
          {busy && <span className="spinner" aria-hidden="true" />}
          {latest ? 'Generate Again' : 'Generate'}
        </button>
      </div>

      <Swap swapKey={busy ? 'busy' : `${latest?.generatedAt ?? 'none'}-${shownError}`} className="swap-block">
        {busy ? (
          <div className="report-ai-loading" aria-hidden="true">
            <span className="skeleton" />
            <span className="skeleton" />
            <span className="skeleton" />
          </div>
        ) : (
          <div>
            {shownError && <p className="message-error" role="alert">{shownError}</p>}
            {latest
              ? <SummaryBody latest={latest} changed={found.changed} basis={found.basis} />
              : <p className="caption">{summaryIntro(target.kind)}</p>}
          </div>
        )}
      </Swap>
    </section>
  )
}
