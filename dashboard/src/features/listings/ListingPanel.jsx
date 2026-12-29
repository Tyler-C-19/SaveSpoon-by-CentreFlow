import { useCallback, useEffect, useState } from 'react'
import { Link } from 'react-router-dom'
import { apiRequest } from '../../core/api/client'
import { useAuth } from '../../core/auth/authContext'
import Icon from '../../core/components/Icon'
import LoadError from '../../core/components/LoadError'
import ModerationDialog from '../moderation/ModerationDialog'
import ModerationHistory from '../moderation/ModerationHistory'
import { ListingPicture } from '../moderation/Pictures'
import { ALWAYS_CANCEL_REASONS, LISTING_REASONS, activeOrdersWarning, money, plural } from '../moderation/moderation'
import usePanelScrollLock from '../moderation/usePanelScrollLock'
import useLiveRefresh, { FULL_REFRESH_MS } from '../vendors/useLiveRefresh'
import { Reveal, Swap } from '../vendors/VendorList'
import { formatDateTime } from '../vendors/verification'
import ListingState from './ListingState'
import { allergenText, pickupWindow } from './listings'

const REDUCED_MOTION = '(prefers-reduced-motion: reduce)'
const CLOSE_FALLBACK_MS = 400

export default function ListingPanel({ id, onClose, onChanged }) {
  const { token } = useAuth()
  const [{ data, error, loading }, setState] = useState({ data: null, error: '', loading: true })
  const [reloadKey, setReloadKey] = useState(0)
  const [action, setAction] = useState(null)
  const [closing, setClosing] = useState(false)
  const [cancelledNote, setCancelledNote] = useState('')

  usePanelScrollLock()

  const close = useCallback(() => {
    if (window.matchMedia?.(REDUCED_MOTION).matches) onClose()
    else setClosing(true)
  }, [onClose])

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
    apiRequest(`/api/admin/listings/${encodeURIComponent(id)}`, { token })
      .then((found) => active && setState({ data: found, error: '', loading: false }))
      .catch((err) => active && setState({ data: null, error: err.message, loading: false }))
    return () => {
      active = false
    }
  }, [token, id, reloadKey])

  // Orders, listings and other admins change things while the panel is open: it reads them again
  // every 15 s, and once more just before a dialog opens, so a decision never uses old figures.
  const refreshQuietly = useCallback(() => {
    apiRequest(`/api/admin/listings/${encodeURIComponent(id)}`, { token })
      .then((found) => setState((current) => (current.loading ? current : { data: found, error: '', loading: false })))
      .catch(() => {})
  }, [token, id])

  useLiveRefresh(refreshQuietly, { intervalMs: FULL_REFRESH_MS, paused: Boolean(action) || closing })

  const [opening, setOpening] = useState(null)
  const openAction = useCallback((kind) => {
    setOpening(kind)
    apiRequest(`/api/admin/listings/${encodeURIComponent(id)}`, { token })
      .then((found) => setState({ data: found, error: '', loading: false }))
      .catch(() => {})
      .finally(() => {
        setOpening(null)
        setAction(kind)
      })
  }, [token, id])

  useEffect(() => {
    function handleKey(event) {
      if (event.key === 'Escape' && !action) close()
    }
    document.addEventListener('keydown', handleKey)
    return () => document.removeEventListener('keydown', handleKey)
  }, [action, close])

  function finished(result) {
    setCancelledNote(result.cancelledOrders
      ? `${plural(result.cancelledOrders, 'active order')} ${result.cancelledOrders === 1 ? 'was' : 'were'} cancelled, and the customers were told.`
      : '')
    setAction(null)
    setState({ data: result, error: '', loading: false })
    onChanged()
  }

  const listing = data?.listing
  const stall = data?.stall
  const removed = listing?.state === 'removed'

  return (
    <aside
      className={`vendor-panel${closing ? ' is-closing' : ''}`}
      aria-label="Listing details"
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
        {!data && !loading && error && <LoadError title="Couldn't load this listing" message={error} onRetry={load} />}

        {listing && (
          <div className="vendor-details fade-in">
            <ListingPicture className="listing-photo" src={listing.imageUrl ?? listing.imageThumbUrl} alt={listing.title} />
            <div className="vendor-title">
              <h2>{listing.title}</h2>
              <Swap as="span" className="swap-inline" swapKey={listing.state}>
                <ListingState state={listing.state} />
              </Swap>
            </div>
            <p className="caption listing-price">
              {money(listing.discountedPrice)}
              <s>{money(listing.originalPrice)}</s>
            </p>

            <Reveal when={Boolean(cancelledNote) && removed} className="reveal-gap">
              <p className="vendor-notice" role="status">{cancelledNote}</p>
            </Reveal>
            <Swap swapKey={removed ? 'removed' : 'listed'} className="swap-block">
              <div className="moderation-state">
                {removed && (
                  <p className="vendor-reason">
                    <strong>Reason shown to the vendor:</strong> {listing.removedReason}
                    {listing.removedAt && (
                      <span className="caption moderation-by">
                        Removed {formatDateTime(listing.removedAt)}{listing.removedBy ? ` by ${listing.removedBy}` : ''}
                      </span>
                    )}
                  </p>
                )}
                <div className="vendor-actions">
                  {removed ? (
                    <button type="button" className="btn btn-small btn-primary" onClick={() => openAction('restore')} disabled={Boolean(opening)}>
                      <Icon name="seal" />
                      Restore Listing
                    </button>
                  ) : (
                    <button type="button" className="btn btn-small btn-outline btn-danger" onClick={() => openAction('remove')} disabled={Boolean(opening)}>
                      <Icon name="close" />
                      Remove Listing
                    </button>
                  )}
                </div>
              </div>
            </Swap>

            <dl className="vendor-facts">
              {stall && (
                <div>
                  <dt>Stall</dt>
                  <dd className="is-inline">
                    <Link to={`/vendors?vendor=${encodeURIComponent(stall.id)}`}>{stall.stallName}</Link>
                    {stall.ownerId && (
                      <>
                        {' · '}
                        <Link to={`/users?user=${encodeURIComponent(stall.ownerId)}`}>{stall.ownerName ?? 'Owner'}</Link>
                      </>
                    )}
                    {stall.ownerSuspended && ' · Owner suspended'}
                  </dd>
                </div>
              )}
              <div>
                <dt>Pickup</dt>
                <dd>{pickupWindow(listing)}</dd>
              </div>
              <div>
                <dt>Stock</dt>
                <dd>{listing.quantityAvailable} left · {listing.soldCount} sold · {plural(data.activeOrders, 'active order')}</dd>
              </div>
              <div>
                <dt>Category</dt>
                <dd>{listing.category}{listing.isHalal ? ' · Halal' : ''}</dd>
              </div>
              <div>
                <dt>Allergens</dt>
                <dd>{allergenText(listing)}</dd>
              </div>
              {listing.description && (
                <div>
                  <dt>Description</dt>
                  <dd>{listing.description}</dd>
                </div>
              )}
            </dl>

            <ModerationHistory history={data.history} emptyText="No removals yet." />
          </div>
        )}
      </div>

      {action === 'remove' && listing && (
        <ModerationDialog
          title={`Remove ${listing.title}?`}
          body="Customers no longer see it or can order it, and the vendor can't change or relist it. The vendor sees the reason you choose."
          warning={({ checked }) => activeOrdersWarning(data.activeOrders, checked)}
          option={data.activeOrders > 0 ? {
            field: 'cancelOrders',
            label: 'Also cancel its active orders',
            lockedFor: ALWAYS_CANCEL_REASONS,
            lockedNote: 'Always done for a food safety concern, so no one collects the food.',
          } : undefined}
          reasons={LISTING_REASONS}
          noteLabel="Write the reason the vendor will see"
          confirmLabel="Remove Listing"
          path={`/api/admin/listings/${encodeURIComponent(listing.id)}/remove`}
          onCancel={() => setAction(null)}
          onDone={finished}
        />
      )}
      {action === 'restore' && listing && (
        <ModerationDialog
          title={`Restore ${listing.title}?`}
          body="It goes back to how it was before it was removed, and the vendor is told."
          noteLabel="Note for the history (optional)"
          confirmLabel="Restore Listing"
          danger={false}
          path={`/api/admin/listings/${encodeURIComponent(listing.id)}/restore`}
          onCancel={() => setAction(null)}
          onDone={finished}
        />
      )}
    </aside>
  )
}
