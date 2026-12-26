import { useCallback, useEffect, useState } from 'react'
import { Link } from 'react-router-dom'
import { apiRequest } from '../../core/api/client'
import { useAuth } from '../../core/auth/authContext'
import Icon from '../../core/components/Icon'
import LoadError from '../../core/components/LoadError'
import ModerationDialog from '../moderation/ModerationDialog'
import ModerationHistory from '../moderation/ModerationHistory'
import { Avatar } from '../moderation/Pictures'
import { ROLE_LABELS, activeOrdersText, orderCountsText, plural, scheduledSuspensionNote } from '../moderation/moderation'
import usePanelScrollLock from '../moderation/usePanelScrollLock'
import UserNoShows from '../reports/UserNoShows'
import useLiveRefresh, { FULL_REFRESH_MS } from '../vendors/useLiveRefresh'
import { Swap } from '../vendors/VendorList'
import { formatDate, formatDateTime } from '../vendors/verification'
import UserStatus from './UserStatus'

const REDUCED_MOTION = '(prefers-reduced-motion: reduce)'
const CLOSE_FALLBACK_MS = 400
const SIGN_IN = { password: 'Email and password', google: 'Google' }

export default function UserPanel({ id, onClose, onChanged }) {
  const { token } = useAuth()
  const [{ data, error, loading }, setState] = useState({ data: null, error: '', loading: true })
  const [reloadKey, setReloadKey] = useState(0)
  const [action, setAction] = useState(null)
  const [closing, setClosing] = useState(false)
  // Set when this admin just suspended the account, so the gavel comes down once.
  const [struck, setStruck] = useState(false)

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
    apiRequest(`/api/admin/users/${encodeURIComponent(id)}`, { token })
      .then((found) => active && setState({ data: found, error: '', loading: false }))
      .catch((err) => active && setState({ data: null, error: err.message, loading: false }))
    return () => {
      active = false
    }
  }, [token, id, reloadKey])

  // Orders, listings and other admins change things while the panel is open: it reads them again
  // every 15 s, and once more just before a dialog opens, so a decision never uses old figures.
  const refreshQuietly = useCallback(() => {
    apiRequest(`/api/admin/users/${encodeURIComponent(id)}`, { token })
      .then((found) => setState((current) => (current.loading ? current : { data: found, error: '', loading: false })))
      .catch(() => {})
  }, [token, id])

  useLiveRefresh(refreshQuietly, { intervalMs: FULL_REFRESH_MS, paused: Boolean(action) || closing })

  const [opening, setOpening] = useState(null)
  const openAction = useCallback((kind) => {
    setOpening(kind)
    apiRequest(`/api/admin/users/${encodeURIComponent(id)}`, { token })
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
    setStruck(result.user.status === 'suspended')
    setAction(null)
    setState({ data: result, error: '', loading: false })
    onChanged()
  }

  const user = data?.user
  const stall = data?.stall
  const counts = data?.counts
  const suspended = user?.status === 'suspended'
  const scheduled = user?.status === 'suspension_scheduled'

  return (
    <aside
      className={`vendor-panel${closing ? ' is-closing' : ''}`}
      aria-label="Account details"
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
        {!data && !loading && error && <LoadError title="Couldn't load this account" message={error} onRetry={load} />}

        {user && (
          <div className="vendor-details fade-in">
            <div className="vendor-title">
              <span className="moderation-title">
                <Avatar src={user.photoUrl} name={user.name} size="large" />
                <h2>{user.name}</h2>
              </span>
              <Swap as="span" className="swap-inline" swapKey={user.status}>
                <UserStatus user={user} struck={struck && suspended} />
              </Swap>
            </div>
            <p className="caption">{ROLE_LABELS[user.role]} · Joined {formatDate(user.joinedAt)}</p>

            {user.role !== 'admin' && (
              <Swap swapKey={user.status} className="swap-block">
                <div className="moderation-state">
                  {suspended && (
                    <p className="vendor-reason">
                      <strong>Reason shown to them:</strong> {user.suspendedReason}
                      {user.suspendedAt && (
                        <span className="caption moderation-by">
                          Suspended {formatDateTime(user.suspendedAt)}{user.suspendedBy ? ` by ${user.suspendedBy}` : ''}
                        </span>
                      )}
                    </p>
                  )}
                  {scheduled && (
                    <div className="vendor-notice moderation-paragraphs">
                      <p><strong>Suspends once current orders are completed.</strong></p>
                      <p>{plural(counts.activeOrders, 'active order')} left.</p>
                      <p>Reason they will see: {user.suspendedReason}</p>
                      {user.suspensionScheduledAt && (
                        <p className="caption moderation-by">
                          Scheduled {formatDateTime(user.suspensionScheduledAt)}{user.suspendedBy ? ` by ${user.suspendedBy}` : ''}
                        </p>
                      )}
                    </div>
                  )}
                  <div className="vendor-actions">
                    {suspended || scheduled ? (
                      <button type="button" className="btn btn-small btn-primary" onClick={() => openAction('unsuspend')} disabled={Boolean(opening)}>
                        <Icon name="seal" />
                        {scheduled ? 'Cancel Suspension' : 'Unsuspend'}
                      </button>
                    ) : (
                      <button type="button" className="btn btn-small btn-outline btn-danger" onClick={() => openAction('suspend')} disabled={Boolean(opening)}>
                        <Icon name="gavel" />
                        Suspend Account
                      </button>
                    )}
                  </div>
                </div>
              </Swap>
            )}

            <dl className="vendor-facts">
              <div>
                <dt>Email</dt>
                <dd><a href={`mailto:${user.email}`}><Icon name="mail" />{user.email}</a></dd>
              </div>
              <div>
                <dt>Phone</dt>
                <dd>{user.phone ? <a href={`tel:${user.phone.replace(/[^\d+]/g, '')}`}><Icon name="phone" />{user.phone}</a> : 'None'}</dd>
              </div>
              <div>
                <dt>Signs in with</dt>
                <dd>{user.signIn.length ? user.signIn.map((method) => SIGN_IN[method]).join(' and ') : 'None'}{user.emailVerified ? '' : ' · Email not verified'}</dd>
              </div>
              {stall && (
                <div>
                  <dt>Stall</dt>
                  <dd className="is-inline">
                    <Link to={`/vendors?vendor=${encodeURIComponent(stall.id)}`}>{stall.stallName}</Link>
                    {' · '}
                    <Link to={`/listings?stall=${encodeURIComponent(stall.id)}`}>{plural(counts.listings, 'listing')}</Link>
                    {`, ${counts.listingsOnSale} on sale`}
                  </dd>
                </div>
              )}
              {user.role !== 'admin' && (
                <div>
                  <dt>Orders</dt>
                  <dd>{orderCountsText(user.role, counts)}</dd>
                </div>
              )}
              {user.role === 'customer' && <UserNoShows customerId={user.id} />}
            </dl>

            <ModerationHistory history={data.history} emptyText="No suspensions yet." />
          </div>
        )}
      </div>

      {action === 'suspend' && user && (
        <ModerationDialog
          title={`Suspend ${user.name}?`}
          body={`They can't sign in until you unsuspend them${user.role === 'vendor' ? ', and their stall\'s listings are hidden from customers' : ''}. They see the reason you choose, and get an email.`}
          warning={scheduledSuspensionNote(user.role, counts)}
          extraBody={counts.activeOrders > 0 ? { whenOrdersEnd: true } : undefined}
          reasons={data.reasons}
          noteLabel="Write the reason they will see"
          confirmLabel={counts.activeOrders > 0 ? 'Schedule Suspension' : 'Suspend Account'}
          path={`/api/admin/users/${encodeURIComponent(user.id)}/suspend`}
          onCancel={() => setAction(null)}
          onDone={finished}
          errorText={(err) => activeOrdersText(err)}
          onRefused={(err) => {
            // An order came in after the dialog opened: it turns into Schedule Suspension.
            if (err.code !== 'ACTIVE_ORDERS' || !err.data) return false
            setState((current) => ({
              ...current,
              data: {
                ...current.data,
                counts: { ...current.data.counts, activeOrders: err.data.activeOrderCount, lastPickupEnd: err.data.lastPickupEnd },
              },
            }))
            return true
          }}
        />
      )}
      {action === 'unsuspend' && user && (
        <ModerationDialog
          title={scheduled ? `Cancel ${user.name}'s suspension?` : `Unsuspend ${user.name}?`}
          body={scheduled
            ? `It won't start${user.role === 'vendor' ? ', and their stall\'s listings come back as they were' : ', and they can order again'}.`
            : `They can sign in again${user.role === 'vendor' ? ', and their stall\'s listings come back as they were' : ''}. They get an email.`}
          noteLabel="Note for the history (optional)"
          confirmLabel={scheduled ? 'Cancel Suspension' : 'Unsuspend'}
          danger={false}
          path={`/api/admin/users/${encodeURIComponent(user.id)}/unsuspend`}
          onCancel={() => setAction(null)}
          onDone={finished}
        />
      )}
    </aside>
  )
}
