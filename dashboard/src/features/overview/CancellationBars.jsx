import { cancellationRows, formatNumber, rangeText } from './format'

const COLORS = {
  changed_mind: 'var(--chart-1)',
  ordered_by_mistake: 'var(--chart-2)',
  cannot_make_pickup: 'var(--chart-3)',
  other: 'var(--chart-5)',
  not_given: 'var(--chart-5)',
  vendor: 'var(--chart-4)',
}

export default function CancellationBars({ cancellations, range }) {
  const rows = cancellationRows(cancellations)
  const text = rangeText(range)
  const largest = Math.max(1, ...rows.map((row) => row.count))

  return (
    <section className="card" aria-labelledby="cancel-title">
      <div className="card-head">
        <div>
          <p className="eyebrow">Cancellations</p>
          <h2 id="cancel-title">Cancellations by Reason</h2>
          <p className="caption">{formatNumber(cancellations.total)} cancelled {text.inPeriod}</p>
        </div>
      </div>

      {cancellations.total === 0 ? (
        <p className="chart-empty">{range === 'all' ? 'No cancelled orders yet.' : `No cancelled orders ${text.inPeriod}.`}</p>
      ) : (
        <ul className="bar-list">
          {rows.map((row) => (
            <li key={row.key}>
              <div className="bar-row-text">
                <span>{row.label}</span>
                <strong>{formatNumber(row.count)}</strong>
              </div>
              <div className="bar-track" aria-hidden="true">
                <span className="bar-fill" style={{ width: `${(row.count / largest) * 100}%`, background: COLORS[row.key] }} />
              </div>
            </li>
          ))}
        </ul>
      )}
    </section>
  )
}
