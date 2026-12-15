import Icon from '../../core/components/Icon'
import ServerPill from '../server/ServerPill'
import NotificationBell from '../tasks/NotificationBell'
import AccountMenu from './AccountMenu'

export default function TopBar({ menuOpen, onMenu }) {
  return (
    <header className="topbar">
      <button
        type="button"
        className="icon-btn menu-btn"
        onClick={onMenu}
        aria-label={menuOpen ? 'Close menu' : 'Open menu'}
        aria-expanded={menuOpen}
        aria-controls="sidebar"
      >
        <Icon name={menuOpen ? 'close' : 'menu'} />
      </button>

      <div className="topbar-brand">
        <img src="/mark.png" alt="" width="34" height="34" />
        <span className="topbar-name">SaveSpoon</span>
        <span className="topbar-tag">Admin</span>
      </div>

      <div className="topbar-end">
        <ServerPill withDetails />
        <NotificationBell />
        <AccountMenu />
      </div>
    </header>
  )
}
