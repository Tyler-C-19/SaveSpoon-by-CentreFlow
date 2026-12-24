import Icon from '../../core/components/Icon'

// struck: the account was suspended just now, so the gavel comes down once.
export default function UserStatus({ user, struck = false }) {
  if (user.role === 'admin') return <span className="status-chip is-admin">Admin</span>
  if (user.status === 'suspension_scheduled') {
    return <span className="status-chip is-waiting"><Icon name="hourglass" />Suspension Scheduled</span>
  }
  return user.status === 'suspended'
    ? <span className={`status-chip is-rejected${struck ? ' is-struck' : ''}`}><Icon name="gavel" />Suspended</span>
    : <span className="status-chip is-verified">Active</span>
}
