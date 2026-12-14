import { NavLink } from 'react-router-dom'
import Icon from '../../core/components/Icon'

export default function Sidebar({ open, onClose }) {
  return (
    <>
      <div className={`sidebar-backdrop${open ? ' is-open' : ''}`} onClick={onClose} aria-hidden="true" />
      <nav id="sidebar" className={`sidebar${open ? ' is-open' : ''}`} aria-label="Main">
        <p className="sidebar-label">Dashboard</p>
        <NavLink to="/" end className="nav-item">
          <Icon name="overview" />
          <span>Overview</span>
        </NavLink>
      </nav>
    </>
  )
}
