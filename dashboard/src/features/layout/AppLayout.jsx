import { useEffect, useState } from 'react'
import { Navigate, Outlet, useLocation } from 'react-router-dom'
import { useAuth } from '../../core/auth/authContext'
import { watchWidthStage } from '../../core/components/widthStage'
import TasksProvider from '../tasks/TasksProvider'
import Sidebar from './Sidebar'
import TopBar from './TopBar'
import './layout.css'

export default function AppLayout() {
  const { token } = useAuth()
  const [menuOpen, setMenuOpen] = useState(false)
  const location = useLocation()
  const [lastPath, setLastPath] = useState(location.pathname)

  if (location.pathname !== lastPath) {
    setLastPath(location.pathname)
    setMenuOpen(false)
  }

  useEffect(() => watchWidthStage(), [])

  useEffect(() => {
    if (!menuOpen) return undefined
    function handleKey(event) {
      if (event.key === 'Escape') setMenuOpen(false)
    }
    document.addEventListener('keydown', handleKey)
    return () => document.removeEventListener('keydown', handleKey)
  }, [menuOpen])

  if (!token) return <Navigate to="/login" replace />

  return (
    <TasksProvider>
      <div className="shell">
        <TopBar menuOpen={menuOpen} onMenu={() => setMenuOpen((open) => !open)} />
        <Sidebar open={menuOpen} onClose={() => setMenuOpen(false)} />
        <main className="content" id="main">
          <Outlet />
        </main>
      </div>
    </TasksProvider>
  )
}
