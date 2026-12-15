import { useCallback, useEffect, useMemo, useRef, useState } from 'react'
import { apiRequest } from '../../core/api/client'
import { useAuth } from '../../core/auth/authContext'
import Icon from '../../core/components/Icon'
import LoadError from '../../core/components/LoadError'
import DecisionDialog from './DecisionDialog'
import StatusChip from './StatusChip'
import { AnimatedList, Reveal, Swap } from './VendorList'
import { VENDOR_GONE, actionText, actionsFor, formatDate, formatDateTime, historyText, isGone, mapsUrl, sinceText } from './verification'

const plural = (count, word) => `${count} ${word}${count === 1 ? '' : 's'}`

const HISTORY_SHOWN = 3

const historyKey = (entry) => entry.id

function HistoryEntry({ entry }) {
  const text = historyText(entry)
  return (
    <div className={`history-item is-${entry.to}`}>
      <p className="history-title">{text.title}</p>
      <p className="caption">{text.by} · {formatDateTime(entry.at)}</p>
      {text.reason && <p className="history-reason">{text.reason}</p>}
      {text.changes.length > 0 && (
        <ul className="history-changes">
          {text.changes.map((change) => (
            <li key={change.field}>
              <span className="history-change-label">{change.label}:</span> {change.text}
              {change.href && (
                <>
                  {' · '}
                  <a href={change.href} target="_blank" rel="noreferrer">View new pin</a>
                </>
              )}
            </li>
          ))}
        </ul>
      )}
    </div>
  )
}

// New entries grow in at the top; with only the latest shown, the oldest one closes as it drops off.
function History({ history }) {
  const [all, setAll] = useState(false)
  const shown = useMemo(() => (all ? history : history.slice(0, HISTORY_SHOWN)), [all, history])
  return (
    <>
      <AnimatedList
        as="ol"
        className="history"
        values={shown}
        keyOf={historyKey}
        renderItem={(entry) => <HistoryEntry entry={entry} />}
        renderEmpty={() => <p className="caption history-empty">No decisions yet.</p>}
      />
      <Reveal when={history.length > HISTORY_SHOWN}>
        <button
          type="button"
          className="btn btn-outline btn-small history-more"
          onClick={() => setAll((shownAll) => !shownAll)}
          aria-expanded={all}
        >
          {all ? 'Show Less' : `View All History (${history.length})`}
        </button>
      </Reveal>
    </>
  )
}

// The panel eases out before it goes: on narrow screens, where it covers the list, it slides back
// out; on wide ones, beside the list, it fades. With reduced motion it closes at once.
const REDUCED_MOTION = '(prefers-reduced-motion: reduce)'
const CLOSE_FALLBACK_MS = 400
const matches = (query) => typeof window !== 'undefined' && window.matchMedia?.(query).matches

// liveTick: the Vendors page's 15 s check, so the details and the list refresh together.
// onSeen: called with each fresh copy, so the page can catch its list up at once.
export default function VendorPanel({ id, onClose, onDecided, liveTick = 0, onSeen }) {
  const { token } = useAuth()
  const [{ data, error, loading }, setState] = useState({ data: null, error: '', loading: true })
  const [reloadKey, setReloadKey] = useState(0)
  const [action, setAction] = useState(null)
  const [notice, setNotice] = useState('')
  const [closing, setClosing] = useState(false)
  // The vendor deleted their account while the panel was open (or before it opened). The panel
  // stays, so it doesn't vanish while someone reads it, but there is nothing left to decide.
  const [gone, setGone] = useState(false)

  const close = useCallback(() => {
    if (!matches(REDUCED_MOTION)) setClosing(true)
    else onClose()
  }, [onClose])

  // Closes even if the slide-out never reports its end (a background tab, for one).
  useEffect(() => {
    if (!closing) return undefined
    const timer = setTimeout(onClose, CLOSE_FALLBACK_MS)
    return () => clearTimeout(timer)
  }, [closing, onClose])

  const load = useCallback(() => {
    setState((current) => ({ ...current, loading: true }))
    setReloadKey((key) => key + 1)
  }, [])

  useEffect(() => {
    let active = true
    apiRequest(`/api/admin/vendors/${encodeURIComponent(id)}`, { token })
      .then((found) => active && setState({ data: found, error: '', loading: false }))
      .catch((err) => {
        if (!active) return
        if (isGone(err)) setGone(true)
        setState((current) => ({ data: isGone(err) ? current.data : null, error: err.message, loading: false }))
      })
    return () => {
      active = false
    }
  }, [token, id, reloadKey])

  // The vendor may edit their stall while it's open: shown on the page's next check, quietly.
  const refreshQuietly = useCallback(() => {
    apiRequest(`/api/admin/vendors/${encodeURIComponent(id)}`, { token })
      .then((found) => setState((current) => (current.loading ? current : { data: found, error: '', loading: false })))
      // Other failures stay quiet (the server pill reports those); a deleted vendor is said at once.
      .catch((err) => {
        if (isGone(err)) setGone(true)
      })
  }, [token, id])

  // Each check of the page also checks this stall, unless a decision is being confirmed.
  const lastTick = useRef(liveTick)
  useEffect(() => {
    if (liveTick === lastTick.current) return
    lastTick.current = liveTick
    if (!action && !closing && !gone) refreshQuietly()
  }, [liveTick, action, closing, gone, refreshQuietly])

  const vendor = data?.vendor
  useEffect(() => {
    if (vendor) onSeen?.(vendor)
  }, [vendor, onSeen])

  useEffect(() => {
    function handleKey(event) {
      if (event.key === 'Escape' && !action) close()
    }
    document.addEventListener('keydown', handleKey)
    return () => document.removeEventListener('keydown', handleKey)
  }, [action, close])

  function finished(result) {
    setAction(null)
    setState({ data: { vendor: result.vendor, history: result.history }, error: '', loading: false })
    setNotice(result.changed ? '' : 'Nothing changed: another admin had already made this decision.')
    onDecided()
  }

  // A decision that found the vendor gone closes its dialog and shows the same note.
  const stale = useCallback((err) => {
    if (isGone(err)) {
      setAction(null)
      setGone(true)
    } else {
      load()
    }
  }, [load])

  const pin = mapsUrl(vendor?.location)

  const goneNote = (
    <p className="vendor-gone" role="status">
      <Icon name="info" />
      <span>
        <strong>{VENDOR_GONE}</strong>
        Their stall and listings were removed, so there is nothing left to decide.
      </span>
    </p>
  )

  return (
    <aside
      className={`vendor-panel${closing ? ' is-closing' : ''}`}
      aria-label="Vendor details"
      onAnimationEnd={(event) => {
        if (closing && event.target === event.currentTarget) onClose()
      }}
    >
      <div className="vendor-panel-inner">
        <div className="vendor-panel-top">
          <button type="button" className="btn btn-outline btn-small" onClick={close}>
            <Icon name="back" />
            Back to List
          </button>
        </div>

        {!data && loading && <div className="skeleton vendor-panel-skeleton" aria-hidden="true" />}
        {!data && !loading && gone && <div className="fade-in">{goneNote}</div>}
        {!data && !loading && error && !gone && <LoadError title="Couldn't load this vendor" message={error} onRetry={load} />}

        {vendor && (
          <div className={`vendor-details fade-in${gone ? ' is-gone' : ''}`}>
            <Reveal when={gone} className="reveal-gap">{goneNote}</Reveal>
            <div className="vendor-title">
              <h2>{vendor.stallName}</h2>
              <Swap as="span" className="swap-inline" swapKey={vendor.status}>
                <StatusChip status={vendor.status} />
              </Swap>
            </div>
            <Swap swapKey={vendor.status}>
              <p className="caption">{sinceText(vendor.status, vendor.statusSince)} · Joined {formatDate(vendor.joinedAt)}</p>
            </Swap>
            <Reveal when={Boolean(vendor.reason)} className="reveal-gap">
              <p className="vendor-reason">
                <strong>Reason shown to the vendor:</strong> {vendor.reason}
              </p>
            </Reveal>
            <Reveal when={Boolean(notice) && !gone} className="reveal-gap">
              <p className="vendor-notice" role="status">{notice}</p>
            </Reveal>

            <Reveal when={!gone} className="reveal-gap">
              <Swap swapKey={vendor.status} className="swap-block">
                <div className="vendor-actions">
                  {actionsFor(vendor.status).map((key) => (
                    <button
                      key={key}
                      type="button"
                      className={`btn btn-small ${key === 'verify' ? 'btn-primary' : 'btn-outline btn-danger'}`}
                      onClick={() => setAction(key)}
                    >
                      <Icon name={key === 'verify' ? 'seal' : 'close'} />
                      {actionText(key, vendor.status).button}
                    </button>
                  ))}
                </div>
              </Swap>
            </Reveal>

            <dl className="vendor-facts">
              <div>
                <dt>Owner</dt>
                <dd>{vendor.ownerName ?? 'Unknown'}</dd>
              </div>
              <div>
                <dt>Email</dt>
                <dd>{vendor.email ? <a href={`mailto:${vendor.email}`}><Icon name="mail" />{vendor.email}</a> : 'None'}</dd>
              </div>
              <div>
                <dt>Phone</dt>
                <dd>{vendor.phone ? <a href={`tel:${vendor.phone.replace(/[^\d+]/g, '')}`}><Icon name="phone" />{vendor.phone}</a> : 'None'}</dd>
              </div>
              <div>
                <dt>Pickup address</dt>
                <dd>
                  {vendor.address ?? 'None'}
                  {pin && (
                    <a className="vendor-map" href={pin} target="_blank" rel="noreferrer">
                      <Icon name="pin" />
                      View on Maps
                    </a>
                  )}
                </dd>
              </div>
              <Reveal when={Boolean(vendor.description)} className="reveal-gap">
                <dt>About</dt>
                <dd>{vendor.description}</dd>
              </Reveal>
              <div>
                <dt>Activity</dt>
                <dd>{plural(vendor.listingsOnSale, 'listing')} on sale · {plural(vendor.orders, 'order')} in total</dd>
              </div>
            </dl>

            <section className="vendor-history" aria-labelledby="history-title">
              <h3 id="history-title">
                <Icon name="history" />
                History
              </h3>
              <History history={data.history} />
            </section>
          </div>
        )}
      </div>

      {action && vendor && !gone && (
        <DecisionDialog action={action} vendor={vendor} onCancel={() => setAction(null)} onDone={finished} onStale={stale} />
      )}
    </aside>
  )
}
