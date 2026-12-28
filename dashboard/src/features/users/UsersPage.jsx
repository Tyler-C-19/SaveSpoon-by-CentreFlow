import { useState } from 'react'
import { useSearchParams } from 'react-router-dom'
import Icon from '../../core/components/Icon'
import LoadError from '../../core/components/LoadError'
import RefreshIcon from '../../core/components/RefreshIcon'
import ExportDialog, { ExportButton } from '../export/ExportDialog'
import FilterSwitch from '../moderation/FilterSwitch'
import { ROLE_FILTERS, ROLE_LABELS, USER_STATUS_FILTERS, filterValue, paramsOf, plural } from '../moderation/moderation'
import { Avatar } from '../moderation/Pictures'
import useModerationList from '../moderation/useModerationList'
import { AnimatedList, Swap } from '../vendors/VendorList'
import { formatDate } from '../vendors/verification'
import UserPanel from './UserPanel'
import UserStatus from './UserStatus'
import '../vendors/vendors.css'
import '../moderation/moderation.css'

const userKey = (user) => user.id

export default function UsersPage() {
  const [params, setParams] = useSearchParams()
  const role = filterValue(ROLE_FILTERS, params.get('role'))
  const status = filterValue(USER_STATUS_FILTERS, params.get('status'))
  const q = params.get('q') ?? ''
  const openId = params.get('user')
  const list = useModerationList('/api/admin/users', 'users', { role, status, q })
  const [exporting, setExporting] = useState(false)

  const update = (changes, replace = true) => setParams(paramsOf({ role, status, q, user: openId, ...changes }), { replace })
  const emptyText = q.trim()
    ? `No accounts match "${q.trim()}".`
    : status === 'suspended' ? 'No accounts are suspended.' : 'No accounts yet.'

  return (
    <div className={`vendors-page${openId ? ' has-panel' : ''}`}>
      <div className="vendors-main">
        <header className="page-head">
          <div>
            <h1>Users</h1>
            <p className="caption">Find any customer or vendor account. Suspend one that breaks the rules; they see the reason when they try to sign in.</p>
          </div>
          <div className="page-actions">
            <ExportButton onClick={() => setExporting(true)} />
            <button type="button" className="icon-btn" onClick={list.reload} disabled={list.loading} aria-label="Refresh users">
              <RefreshIcon busy={list.loading} />
            </button>
          </div>
        </header>

        <div className="vendors-tools moderation-tools">
          <FilterSwitch label="Show accounts by role" options={ROLE_FILTERS} value={role} onChange={(next) => update({ role: next })} />
          <FilterSwitch label="Show accounts by status" options={USER_STATUS_FILTERS} value={status} onChange={(next) => update({ status: next })} />
          <label className="vendor-search">
            <Icon name="search" />
            <span className="visually-hidden">Search users</span>
            <input
              type="search"
              value={q}
              placeholder="Search by name, email, phone or stall"
              maxLength={50}
              onChange={(event) => update({ q: event.target.value })}
              enterKeyHint="search"
            />
          </label>
        </div>

        {!list.rows && list.loading && <div className="stall-list" aria-hidden="true">{[0, 1, 2, 3, 4].map((key) => <div key={key} className="skeleton vendor-skeleton" />)}</div>}
        {!list.rows && !list.loading && list.error && <LoadError title="Couldn't load the users" message={list.error} onRetry={list.reload} />}

        {list.rows && (
          <div key={list.filterKey} className="fade-in" aria-busy={list.loading}>
            {list.error && <p className="message-error vendors-error" role="alert">Couldn&apos;t refresh: {list.error}</p>}
            <p className="caption moderation-count">{list.stale ? 'Searching…' : `${plural(list.total, 'account')}`}</p>
            <AnimatedList
              className="stall-list motion-list"
              itemClassName="stall-list-item"
              values={list.rows}
              keyOf={userKey}
              resetKey={list.filterKey}
              renderEmpty={() => <div className="card vendors-empty"><p>{emptyText}</p></div>}
              renderItem={(user) => (
                <button
                  type="button"
                  className={`vendor-row${user.id === openId ? ' is-open' : ''}`}
                  onClick={() => update({ user: user.id }, false)}
                  aria-current={user.id === openId ? 'true' : undefined}
                >
                  <span className="listing-row-head">
                    <Avatar src={user.photoUrl} name={user.name} />
                    <span className="vendor-row-main">
                      <span className="vendor-row-name">{user.name}</span>
                      <span className="vendor-row-meta">{[user.email, user.stallName].filter(Boolean).join(' · ')}</span>
                    </span>
                  </span>
                  <span className="vendor-row-figures caption">{ROLE_LABELS[user.role]} · Joined {formatDate(user.joinedAt)}</span>
                  <Swap as="span" className="vendor-row-status" swapKey={`${user.role}-${user.status}`}>
                    <UserStatus user={user} />
                  </Swap>
                  <Icon name="chevron" />
                </button>
              )}
            />
            {list.hasMore && (
              <button type="button" className="btn btn-outline btn-small moderation-more" onClick={list.loadMore} disabled={list.loadingMore}>
                {list.loadingMore ? 'Loading…' : 'Load More'}
              </button>
            )}
          </div>
        )}
      </div>

      {exporting && <ExportDialog page="users" initial={{ role, status }} onClose={() => setExporting(false)} />}

      {openId && (
        <UserPanel key={openId} id={openId} onClose={() => update({ user: null }, false)} onChanged={list.refreshQuietly} />
      )}
    </div>
  )
}
