import { STATUS_LABELS, formatNumber, rangeText, shareOf } from './format'

const STATUS_COLORS = {
  pending: 'var(--chart-3)',
  confirmed: 'var(--chart-2)',
  completed: 'var(--chart-1)',
  cancelled: 'var(--chart-5)',
}

export default function StatusBreakdown({ byStatus, total, range }) {
  const entries = Object.entries(STATUS_LABELS).map(([key, label]) => ({ key, label, count: byStatus[key] ?? 0 }))

  return (
    <section className="card" aria-labelledby="status-title">
      <div className="card-head">
        <div>
          <p className="eyebrow">Orders</p>
          <h2 id="status-title">Orders by Status</h2>
          <p className="caption">{formatNumber(total)} {total === 1 ? 'order' : 'orders'} {rangeText(range).inPeriod}</p>
        </div>
      </div>

      <div className="stack-bar" aria-hidden="true">
        {total > 0 ? (
          entries.filter((entry) => entry.count > 0).map((entry) => (
            <span key={entry.key} style={{ flexGrow: entry.count, background: STATUS_COLORS[entry.key] }} />
          ))
        ) : (
          <span className="stack-empty" />
        )}
      </div>

      <ul className="legend-list">
        {entries.map((entry) => (
          <li key={entry.key}>
            <span className="legend-swatch" style={{ background: STATUS_COLORS[entry.key] }} aria-hidden="true" />
            <span className="legend-label">{entry.label}</span>
            <span className="legend-share">{shareOf(entry.count, total)}%</span>
            <span className="legend-count">{formatNumber(entry.count)}</span>
          </li>
        ))}
      </ul>
    </section>
  )
}
