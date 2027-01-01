import { useCallback, useEffect, useRef, useState } from 'react'
import { apiRequest } from '../../core/api/client'
import { useAuth } from '../../core/auth/authContext'
import useReloadWhenOnline from '../server/useReloadWhenOnline'
import useLiveRefresh, { FULL_REFRESH_MS } from '../vendors/useLiveRefresh'
import { listPath } from './moderation'

const SEARCH_WAIT_MS = 300

function useSettled(value, waitMs) {
  const [settled, setSettled] = useState(value)
  useEffect(() => {
    const timer = setTimeout(() => setSettled(value), waitMs)
    return () => clearTimeout(timer)
  }, [value, waitMs])
  return settled
}

// One searchable, filtered list read 30 at a time from the server. The search waits until typing
// pauses; the shown pages refresh quietly every 15 s, like the Vendors page.
export default function useModerationList(base, itemsKey, { q, ...filters }) {
  const { token } = useAuth()
  const search = useSettled(q, SEARCH_WAIT_MS)
  const queryKey = JSON.stringify({ ...filters, q: search })
  const [state, setState] = useState({ rows: null, total: 0, hasMore: false, pages: 1, key: queryKey, error: '', offline: false, loading: true })
  const [reloadKey, setReloadKey] = useState(0)
  const shownKey = useRef(queryKey)

  const reload = useCallback(() => {
    setState((current) => ({ ...current, loading: true }))
    setReloadKey((key) => key + 1)
  }, [])

  useReloadWhenOnline(state.offline, reload)

  useEffect(() => {
    shownKey.current = queryKey
    let active = true
    apiRequest(listPath(base, JSON.parse(queryKey)), { token })
      .then((found) => active && setState({
        rows: found[itemsKey], total: found.total, hasMore: found.hasMore, pages: 1, key: queryKey, error: '', offline: false, loading: false,
      }))
      .catch((err) => active && setState((current) => ({
        ...current,
        // Rows of another search or filter are not shown as this one's.
        ...(current.key === queryKey ? {} : { rows: null, total: 0, hasMore: false, pages: 1, key: queryKey, loadingMore: false }),
        error: err.message,
        offline: err.status === 0,
        loading: false,
      })))
    return () => {
      active = false
    }
  }, [token, base, itemsKey, queryKey, reloadKey])

  const loadMore = useCallback(() => {
    const requestedKey = shownKey.current
    const page = state.pages + 1
    setState((current) => ({ ...current, loadingMore: true }))
    apiRequest(listPath(base, { ...JSON.parse(requestedKey), page }), { token })
      .then((found) => {
        if (shownKey.current !== requestedKey) return
        setState((current) => {
          if (!current.rows) return current
          const seen = new Set(current.rows.map((row) => row.id))
          return {
            ...current,
            rows: [...current.rows, ...found[itemsKey].filter((row) => !seen.has(row.id))],
            total: found.total,
            hasMore: found.hasMore,
            pages: page,
            loadingMore: false,
            error: '',
          }
        })
      })
      .catch((err) => setState((current) => ({ ...current, loadingMore: false, error: err.message })))
  }, [base, itemsKey, token, state.pages])

  // Every page shown is read again, so the list keeps its length.
  const refreshQuietly = useCallback(() => {
    const requestedKey = shownKey.current
    const pages = Array.from({ length: state.pages }, (_, index) => index + 1)
    Promise.all(pages.map((page) => apiRequest(listPath(base, { ...JSON.parse(requestedKey), page }), { token })))
      .then((results) => {
        if (shownKey.current !== requestedKey) return
        const last = results.at(-1)
        const rows = results.flatMap((found) => found[itemsKey])
        setState((current) => {
          if (current.loading) return current
          // Load More may have added a page since this check began: its rows stay.
          const added = current.pages > pages.length && last.hasMore
          const seen = new Set(rows.map((row) => row.id))
          return {
            ...current,
            rows: added ? [...rows, ...current.rows.slice(rows.length).filter((row) => !seen.has(row.id))] : rows,
            total: last.total,
            hasMore: added ? current.hasMore : last.hasMore,
            error: '',
          }
        })
      })
      .catch(() => {})
  }, [base, itemsKey, token, state.pages])

  useLiveRefresh(refreshQuietly, { intervalMs: FULL_REFRESH_MS })

  // A new search or filter shows as loading until its first page arrives.
  const loading = state.loading || state.key !== queryKey
  // A new filter shows a fresh list; a new search only folds rows in and out of the one shown.
  const filterKey = JSON.stringify({ ...JSON.parse(state.key), q: undefined })
  return { ...state, loading, filterKey, stale: state.key !== queryKey, searching: q !== search, reload, loadMore, refreshQuietly }
}
