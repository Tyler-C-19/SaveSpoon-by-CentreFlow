import { useCallback, useEffect, useMemo, useRef, useState } from 'react'
import { apiRequest } from '../../core/api/client'
import { useAuth } from '../../core/auth/authContext'
import useReloadWhenOnline from '../server/useReloadWhenOnline'
import { TasksContext } from './tasksContext'

// One count for the bell and the Overview card. It reloads when the dashboard opens, when the tab
// comes back into view and after each decision, never on a timer (the server sleeps when unused).
export default function TasksProvider({ children }) {
  const { token } = useAuth()
  const [state, setState] = useState({ tasks: null, error: '', offline: false })
  const latest = useRef(0)

  const refresh = useCallback(() => {
    if (!token) return
    const request = latest.current + 1
    latest.current = request
    apiRequest('/api/admin/tasks', { token })
      .then((tasks) => request === latest.current && setState({ tasks, error: '', offline: false }))
      .catch((err) => request === latest.current && setState((current) => ({ ...current, error: err.message, offline: err.status === 0 })))
  }, [token])

  useEffect(() => {
    refresh()
    function handleVisible() {
      if (document.visibilityState === 'visible') refresh()
    }
    document.addEventListener('visibilitychange', handleVisible)
    return () => document.removeEventListener('visibilitychange', handleVisible)
  }, [refresh])

  useReloadWhenOnline(state.offline, refresh)

  const value = useMemo(() => ({ tasks: state.tasks, error: state.error, refresh }), [state.tasks, state.error, refresh])
  return <TasksContext.Provider value={value}>{children}</TasksContext.Provider>
}
