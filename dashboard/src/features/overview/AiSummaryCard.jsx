import { useCallback, useEffect, useState } from 'react'
import { apiRequest } from '../../core/api/client'
import { useAuth } from '../../core/auth/authContext'
import Icon from '../../core/components/Icon'
import useReloadWhenOnline from '../server/useReloadWhenOnline'
import { formatWhen, rangeText, summaryPoints } from './format'
import './ai.css'

function SummaryText({ text }) {
  const points = summaryPoints(text)
  if (points.length === 1 && !points[0].label) return <p className="ai-text">{points[0].text}</p>
  return (
    <ul className="ai-points">
      {points.map((point, index) => (
        <li key={index}>
          {point.label && <span className="ai-label">{point.label}</span>}
          <span>{point.text}</span>
        </li>
      ))}
    </ul>
  )
}

function generatedText(latest) {
  const by = latest.generatedBy ? ` by ${latest.generatedBy}` : ''
  return `Generated ${formatWhen(latest.generatedAt)}${by} · ${rangeText(latest.range).title}`
}

export default function AiSummaryCard({ range }) {
  const { token } = useAuth()
  const [latest, setLatest] = useState(null)
  const [error, setError] = useState('')
  const [busy, setBusy] = useState(false)
  const [offline, setOffline] = useState(false)
  const [reloadKey, setReloadKey] = useState(0)

  const reload = useCallback(() => {
    setOffline(false)
    setError('')
    setReloadKey((key) => key + 1)
  }, [])
  useReloadWhenOnline(offline && !busy, reload)

  useEffect(() => {
    let active = true
    apiRequest('/api/admin/summary', { token })
      .then((data) => active && setLatest((current) => current ?? data.latest))
      .catch((err) => active && setOffline(err.status === 0))
    return () => {
      active = false
    }
  }, [token, reloadKey])

  async function generate() {
    setBusy(true)
    setError('')
    try {
      const data = await apiRequest('/api/admin/summary', { method: 'POST', token, body: { range } })
      setLatest(data.latest)
    } catch (err) {
      setError(err.message)
      setOffline(err.status === 0)
    } finally {
      setBusy(false)
    }
  }

  return (
    <section className="ai-box" aria-labelledby="ai-title" aria-busy={busy}>
      <div className="ai-head">
        <div className="ai-title">
          <Icon name="sparkle" />
          <h2 id="ai-title">AI Summary</h2>
        </div>
        <button type="button" className="btn btn-light btn-small" onClick={generate} disabled={busy}>
          {busy && <span className="spinner" aria-hidden="true" />}
          {latest ? 'Generate Again' : 'Generate'}
        </button>
      </div>

      {busy && (
        <div className="ai-loading" aria-hidden="true">
          <span className="ai-line" />
          <span className="ai-line" />
          <span className="ai-line" />
        </div>
      )}

      {!busy && error && <p className="ai-error fade-in" role="alert">{error}</p>}

      {!busy && latest && (
        <div className="fade-in" key={latest.generatedAt}>
          <SummaryText text={latest.summary} />
          <p className="ai-meta">{generatedText(latest)}. AI can make mistakes, so check the figures before acting on it.</p>
        </div>
      )}

      {!busy && !latest && !error && (
        <p className="ai-meta">
          Select Generate for a short trend, risk and next step for {rangeText(range).period}. Only totals are sent, never names or order details.
        </p>
      )}
    </section>
  )
}
