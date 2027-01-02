import { useCallback, useEffect, useRef, useState } from 'react'
import { Link } from 'react-router-dom'
import { apiRequest } from '../../core/api/client'
import { useAuth } from '../../core/auth/authContext'
import Icon from '../../core/components/Icon'
import LoadError from '../../core/components/LoadError'
import ListingState from '../listings/ListingState'
import { pickupWindow } from '../listings/listings'
import ModerationHistory from '../moderation/ModerationHistory'
import { ListingPicture } from '../moderation/Pictures'
import { money } from '../moderation/moderation'
import usePanelScrollLock from '../moderation/usePanelScrollLock'
import useLiveRefresh, { FULL_REFRESH_MS } from '../vendors/useLiveRefresh'
import { AnimatedList, Reveal, Swap } from '../vendors/VendorList'
import { formatDateTime } from '../vendors/verification'
import ReportStatus from './ReportStatus'
import SectionGuard from './SectionGuard'
import { ORDER_STATUS_LABELS, closedLine, otherLine, reporterLine, targetLine } from './reports'

const REDUCED_MOTION = '(prefers-reduced-motion: reduce)'
const CLOSE_FALLBACK_MS = 400
const OTHERS_SHOWN = 5
const reportKey = (report) => report.id

function Target({ data }) {
  const { stall, customer, report } = data
  if (stall) {
    return (
      <div>
        <dt>Reported stall</dt>
        <dd className="is-inline">
          {stall.deleted ? stall.name : <Link to={`/vendors?vendor=${encodeURIComponent(stall.id)}`}>{stall.name}</Link>}
          {stall.ownerId && (
            <>
              {' · '}
              <Link to={`/users?user=${encodeURIComponent(stall.ownerId)}`}>{stall.ownerName ?? 'Owner'}</Link>
            </>
          )}
          {stall.ownerStatus === 'suspended' && ' · Owner suspended'}
          {stall.ownerStatus === 'suspension_scheduled' && ' · Suspension scheduled'}
          <span className="caption report-fact-line">{targetLine(report.target)}</span>
        </dd>
      </div>
    )
  }
  if (!customer) return null
  return (
    <div>
      <dt>Reported customer</dt>
      <dd className="is-inline">
        {customer.deleted ? customer.name : <Link to={`/users?user=${encodeURIComponent(customer.id)}`}>{customer.name}</Link>}
        {customer.status === 'suspended' && ' · Suspended'}
        {customer.status === 'suspension_scheduled' && ' · Suspension scheduled'}
        <span className="caption report-fact-line">{targetLine(report.target)}</span>
      </dd>
    </div>
  )
}

function OtherReports({ data, onOpen }) {
  const [all, setAll] = useState(false)
  const { others, openOthers, report } = data
  const shown = all ? others : others.slice(0, OTHERS_SHOWN)
  const about = report.target.kind === 'stall' ? 'this stall' : 'this customer'
  return (
    <section className="report-others" aria-labelledby="report-others-title">
      <h3 id="report-others-title">
        <Icon name="history" />
        Other Reports About {report.target.kind === 'stall' ? 'This Stall' : 'This Customer'}
      </h3>
      <p className="caption">{others.length ? `${openOthers} still open.` : `No other reports about ${about}.`}</p>
      <AnimatedList
        className="report-others-list"
        values={shown}
        keyOf={reportKey}
        renderItem={(other) => (
          <button type="button" className="report-other" onClick={() => onOpen(other.id)}>
            <span className="report-other-body">
              <span className="report-other-head">
                <span className="report-other-reason">{other.reasonLabel}</span>
                <ReportStatus status={other.status} outcomeLabel={other.outcomeLabel} />
              </span>
              <span className="caption">{otherLine(other)}</span>
            </span>
            <Icon name="chevron" />
          </button>
        )}
      />
      <Reveal when={others.length > OTHERS_SHOWN}>
        <button type="button" className="btn btn-outline btn-small history-more" onClick={() => setAll((shownAll) => !shownAll)} aria-expanded={all}>
          {all ? 'Show Less' : `View All (${others.length})`}
        </button>
      </Reveal>
    </section>
  )
}

// toReport: Back goes to the report this one was opened from, so the panel stays and only its
// content changes; Back to List slides the panel away.
export default function ReportPanel({ id, onClose, toReport = false, onOpen, onChanged, Actions, Insights }) {
  const { token } = useAuth()
  const [{ data: loaded, error, errorId }, setState] = useState({ data: null, error: '', errorId: null })
  const [reloadKey, setReloadKey] = useState(0)
  const [busy, setBusy] = useState(false)
  const [closing, setClosing] = useState(false)
  const panel = useRef(null)
  const data = loaded?.report?.id === id ? loaded : null
  const loading = !data && errorId !== id

  usePanelScrollLock()

  useEffect(() => {
    panel.current?.scrollTo?.({ top: 0 })
  }, [id])

  const close = useCallback(() => {
    if (toReport || window.matchMedia?.(REDUCED_MOTION).matches) onClose()
    else setClosing(true)
  }, [onClose, toReport])

  useEffect(() => {
    if (!closing) return undefined
    const timer = setTimeout(onClose, CLOSE_FALLBACK_MS)
    return () => clearTimeout(timer)
  }, [closing, onClose])

  const load = useCallback(() => {
    setState((current) => ({ ...current, errorId: null }))
    setReloadKey((key) => key + 1)
  }, [])

  useEffect(() => {
    let active = true
    apiRequest(`/api/admin/reports/${encodeURIComponent(id)}`, { token })
      .then((found) => active && setState({ data: found, error: '', errorId: null }))
      .catch((err) => active && setState({ data: null, error: err.message, errorId: id }))
    return () => {
      active = false
    }
  }, [token, id, reloadKey])

  const refreshQuietly = useCallback(() => apiRequest(`/api/admin/reports/${encodeURIComponent(id)}`, { token })
    .then((found) => {
      setState((current) => (current.data?.report?.id === id ? { data: found, error: '', errorId: null } : current))
      return found
    })
    .catch(() => null), [token, id])

  useLiveRefresh(refreshQuietly, { intervalMs: FULL_REFRESH_MS, paused: busy || closing })

  useEffect(() => {
    function handleKey(event) {
      if (event.key === 'Escape' && !busy) close()
    }
    document.addEventListener('keydown', handleKey)
    return () => document.removeEventListener('keydown', handleKey)
  }, [busy, close])

  const changed = useCallback((found) => {
    // A late reply for another report must not replace the one now open.
    if (found) setState((current) => (current.data?.report?.id === found.report.id ? { data: found, error: '', errorId: null } : current))
    onChanged()
  }, [onChanged])

  const report = data?.report
  const listing = data?.listing
  const order = data?.order

  return (
    <aside
      ref={panel}
      className={`vendor-panel${closing ? ' is-closing' : ''}`}
      aria-label="Report details"
      onAnimationEnd={(event) => {
        if (closing && event.target === event.currentTarget) onClose()
      }}
    >
      <div className="vendor-panel-inner">
        <div className="vendor-panel-top">
          <button type="button" className="btn btn-outline btn-small" onClick={close}>
            <Icon name="back" />
            {toReport ? 'Back to Report' : 'Back to List'}
          </button>
        </div>

        {!data && loading && <div className="skeleton vendor-panel-skeleton" aria-hidden="true" />}
        {!data && !loading && error && <LoadError title="Couldn't load this report" message={error} onRetry={load} />}

        {report && (
          <div key={id} className="vendor-details fade-in">
            <div className="vendor-title">
              <h2>{report.reasonLabel}</h2>
              <Swap as="span" className="swap-inline" swapKey={`${report.status}-${report.outcome ?? ''}`}>
                <ReportStatus status={report.status} outcomeLabel={report.outcomeLabel} />
              </Swap>
            </div>
            <p className="caption">{report.typeLabel} Report · {formatDateTime(report.createdAt)}</p>

            {report.details && <blockquote className="report-details">{report.details}</blockquote>}
            {report.type === 'listing_photo' && (
              <figure className="report-evidence">
                <ListingPicture className="listing-photo" src={report.evidenceUrl ?? report.snapshot.photoUrl} alt={`Reported photo of ${report.subject ?? 'the listing'}`} />
                <figcaption className="caption">The photo as it was reported</figcaption>
              </figure>
            )}

            <Swap swapKey={report.status} className="swap-block">
              {report.status === 'open' ? <div /> : (
                <p className="vendor-reason report-closed">
                  <strong>{report.outcomeLabel ? `Outcome: ${report.outcomeLabel}` : 'Dismissed'}</strong>
                  {report.note && <span className="report-note">{report.note}</span>}
                  <span className="caption moderation-by">{closedLine(report)}</span>
                </p>
              )}
            </Swap>

            {Actions && (
              <SectionGuard name="decision tools">
                <Actions data={data} onBusy={setBusy} onChanged={changed} refresh={refreshQuietly} />
              </SectionGuard>
            )}

            <dl className="vendor-facts">
              <Target data={data} />
              {listing && (
                <div>
                  <dt>Reported listing</dt>
                  <dd className="is-inline">
                    {listing.state === 'deleted'
                      ? <span>{listing.title}</span>
                      : <Link to={`/listings?listing=${encodeURIComponent(listing.id)}`}>{listing.title}</Link>}
                    {' '}
                    {listing.state === 'deleted'
                      ? <span className="status-chip is-muted">Listing Deleted</span>
                      : <ListingState state={listing.state} />}
                    {listing.removedReason && <span className="caption report-fact-line">Removed: {listing.removedReason}</span>}
                  </dd>
                </div>
              )}
              {order && (
                <div>
                  <dt>Order</dt>
                  <dd>
                    {order.quantity} × {order.itemName} · {money(order.totalPrice)} · {ORDER_STATUS_LABELS[order.status] ?? order.status}
                    <span className="caption report-fact-line">Pickup {pickupWindow(order)}</span>
                  </dd>
                </div>
              )}
              <div>
                <dt>Reported by</dt>
                <dd>
                  {reporterLine(report, data.reporter)}
                  {data.reporter.email && <span className="caption report-fact-line">{data.reporter.email}</span>}
                </dd>
              </div>
            </dl>

            {Insights && (
              <SectionGuard name="AI summary">
                <Insights data={data} />
              </SectionGuard>
            )}

            <OtherReports data={data} onOpen={onOpen} />
            <ModerationHistory history={data.actions} emptyText="No actions taken from this report yet." />
          </div>
        )}
      </div>
    </aside>
  )
}
