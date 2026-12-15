import { useCallback, useEffect, useMemo, useRef, useState } from 'react'
import { useSearchParams } from 'react-router-dom'
import { apiRequest } from '../../core/api/client'
import { useAuth } from '../../core/auth/authContext'
import Icon from '../../core/components/Icon'
import LoadError from '../../core/components/LoadError'
import RefreshIcon from '../../core/components/RefreshIcon'
import useReloadWhenOnline from '../server/useReloadWhenOnline'
import { useTasks } from '../tasks/tasksContext'
import StatusFilter from './StatusFilter'
import VendorList from './VendorList'
import VendorPanel from './VendorPanel'
import useLiveRefresh, { FULL_REFRESH_MS, LIVE_REFRESH_MS } from './useLiveRefresh'
import { filterOf, matchesSearch, paramsFor } from './verification'
import './vendors.css'

const EMPTY_TEXT = {
  all: 'No vendors have signed up yet.',
  waiting: 'No stalls are waiting for verification.',
  verified: 'No stalls are verified yet.',
  rejected: 'No stalls are rejected.',
}

function ListSkeleton() {
  return (
    <div className="stall-list" aria-hidden="true">
      {Array.from({ length: 5 }, (_, index) => <div key={index} className="skeleton vendor-skeleton" />)}
    </div>
  )
}

export default function VendorsPage() {
  const { token } = useAuth()
  const { refresh: refreshTasks } = useTasks()
  const [params, setParams] = useSearchParams()
  const filter = filterOf(params.get('status'))
  const openId = params.get('vendor')
  const search = params.get('q') ?? ''
  const [{ data, dataFilter, error, offline, loading }, setState] = useState({ data: null, dataFilter: filter, error: '', offline: false, loading: true })
  const [reloadKey, setReloadKey] = useState(0)
  const shownFilter = useRef(filter)

  const load = useCallback(() => {
    setState((current) => ({ ...current, loading: true }))
    setReloadKey((key) => key + 1)
  }, [])

  useReloadWhenOnline(offline, load)

  useEffect(() => {
    shownFilter.current = filter
    let active = true
    apiRequest(`/api/admin/vendors?status=${filter}`, { token })
      .then((list) => active && setState({ data: list, dataFilter: filter, error: '', offline: false, loading: false }))
      .catch((err) => active && setState((current) => ({ ...current, error: err.message, offline: err.status === 0, loading: false })))
    return () => {
      active = false
    }
  }, [token, filter, reloadKey])

  // Vendors' own changes (a new stall, edited details) show within about 15 s, without a spinner.
  // A failed quiet check stays quiet; the server pill already says when the server can't be reached.
  const refreshListQuietly = useCallback(() => {
    const requested = filter
    apiRequest(`/api/admin/vendors?status=${requested}`, { token })
      .then((list) => {
        if (shownFilter.current !== requested) return
        setState((current) => (current.loading ? current : { ...current, data: list, error: '' }))
      })
      .catch(() => {})
  }, [token, filter])

  // One check for the list, the bell and the open stall, so they change together.
  const [liveTick, setLiveTick] = useState(0)
  const refreshQuietly = useCallback(() => {
    refreshListQuietly()
    refreshTasks()
    setLiveTick((tick) => tick + 1)
  }, [refreshListQuietly, refreshTasks])

  // Every 2 s: has any vendor changed? Only then (or every 15 s) is everything fetched again, so a
  // vendor's Re-verify or edit shows within about 2 s.
  const lastVersion = useRef(null)
  const lastFullAt = useRef(0)
  const checkForChanges = useCallback(() => {
    const fullRefreshDue = () => {
      if (Date.now() - lastFullAt.current < FULL_REFRESH_MS) return
      lastFullAt.current = Date.now()
      refreshQuietly()
    }
    apiRequest('/api/admin/vendors/version', { token, timeoutMs: 8000 })
      .then(({ version }) => {
        const changed = lastVersion.current !== null && version !== lastVersion.current
        lastVersion.current = version
        if (!changed) return fullRefreshDue()
        lastFullAt.current = Date.now()
        return refreshQuietly()
      })
      // A backend without the check (not restarted yet) still refreshes every 15 s.
      .catch(fullRefreshDue)
  }, [token, refreshQuietly])

  useLiveRefresh(checkForChanges, { intervalMs: LIVE_REFRESH_MS })

  // The open stall was fetched fresh (opened, or a check found a change): if its row in the list
  // says something else, the list catches up at once instead of on the next check.
  const rows = data?.vendors
  const seen = useCallback((vendor) => {
    const row = rows?.find((item) => item.id === vendor.id)
    if (row && (row.status !== vendor.status || row.statusSince !== vendor.statusSince || row.stallName !== vendor.stallName)) {
      refreshListQuietly()
      refreshTasks()
    }
  }, [rows, refreshListQuietly, refreshTasks])

  function changeFilter(next) {
    if (next === filter) return
    setState((current) => ({ ...current, loading: true }))
    setParams(paramsFor(next, openId, search), { replace: true })
  }

  function changeSearch(next) {
    setParams(paramsFor(filter, openId, next), { replace: true })
  }

  const open = (id) => setParams(paramsFor(filter, id, search))
  const close = () => setParams(paramsFor(filter, null, search))

  // After a decision the list, its counts, the bell and the Overview card all reload.
  const decided = useCallback(() => {
    load()
    refreshTasks()
  }, [load, refreshTasks])

  const vendors = useMemo(() => (data?.vendors ?? []).filter((vendor) => matchesSearch(vendor, search)), [data, search])

  return (
    <div className={`vendors-page${openId ? ' has-panel' : ''}`}>
      <div className="vendors-main">
        <header className="page-head">
          <div>
            <h1>Vendors</h1>
            <p className="caption">Check each stall&apos;s details, then verify it or say why not. Every status can still sell.</p>
          </div>
          <div className="page-actions">
            <button type="button" className="icon-btn" onClick={load} disabled={loading} aria-label="Refresh vendors">
              <RefreshIcon busy={loading} />
            </button>
          </div>
        </header>

        <div className="vendors-tools">
          <StatusFilter value={filter} counts={data?.counts} onChange={changeFilter} />
          <label className="vendor-search">
            <Icon name="search" />
            <span className="visually-hidden">Search vendors</span>
            <input
              type="search"
              value={search}
              placeholder="Search by stall, owner or address"
              onChange={(event) => changeSearch(event.target.value)}
              enterKeyHint="search"
            />
          </label>
        </div>

        {!data && loading && <ListSkeleton />}
        {!data && !loading && error && <LoadError title="Couldn't load the vendors" message={error} onRetry={load} />}

        {data && (
          <div key={dataFilter} className="fade-in" aria-busy={loading}>
            {error && <p className="message-error vendors-error" role="alert">Couldn&apos;t refresh: {error}</p>}
            <VendorList
              vendors={vendors}
              openId={openId}
              onOpen={open}
              resetKey={dataFilter}
              emptyText={search.trim() ? `No stalls match "${search.trim()}".` : EMPTY_TEXT[dataFilter]}
            />
          </div>
        )}
      </div>

      {openId && (
        <VendorPanel key={openId} id={openId} onClose={close} onDecided={decided} liveTick={liveTick} onSeen={seen} />
      )}
    </div>
  )
}
