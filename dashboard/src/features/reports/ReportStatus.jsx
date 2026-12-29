import { STATUS_CHIPS } from './reports'

// A resolved report names what was done: "Resolved: Warned".
export default function ReportStatus({ status, outcomeLabel }) {
  const [label, style] = STATUS_CHIPS[status] ?? [status, 'is-muted']
  return <span className={`status-chip ${style}`}>{status === 'resolved' && outcomeLabel ? `${label}: ${outcomeLabel}` : label}</span>
}
