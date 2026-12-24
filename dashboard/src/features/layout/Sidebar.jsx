import { NavLink } from 'react-router-dom'
import Icon from '../../core/components/Icon'
import { CountBadge } from '../tasks/NotificationBell'
import { useTasks } from '../tasks/tasksContext'

export default function Sidebar({ open, onClose }) {
  const { tasks } = useTasks()
  const waiting = tasks?.items?.find((item) => item.type === 'vendors_waiting')?.count ?? 0

  return (
    <>
      <div className={`sidebar-backdrop${open ? ' is-open' : ''}`} onClick={onClose} aria-hidden="true" />
      <nav id="sidebar" className={`sidebar${open ? ' is-open' : ''}`} aria-label="Main">
        <p className="sidebar-label">Dashboard</p>
        <NavLink to="/" end className="nav-item">
          <Icon name="overview" />
          <span>Overview</span>
        </NavLink>
        <NavLink to="/vendors" className="nav-item">
          <Icon name="store" />
          <span>Vendors</span>
          <CountBadge count={waiting} className="nav-badge" aria-label={`${waiting} waiting for verification`} />
        </NavLink>
        <NavLink to="/users" className="nav-item">
          <Icon name="users" />
          <span>Users</span>
        </NavLink>
        <NavLink to="/listings" className="nav-item">
          <Icon name="tag" />
          <span>Listings</span>
        </NavLink>
      </nav>
    </>
  )
}
