import Icon from '../../core/components/Icon'
import { STATUS_LABELS } from './verification'

const ICONS = { waiting: 'hourglass', verified: 'seal', rejected: 'info' }

export default function StatusChip({ status }) {
  return (
    <span className={`status-chip is-${status}`}>
      <Icon name={ICONS[status]} />
      {STATUS_LABELS[status]}
    </span>
  )
}
