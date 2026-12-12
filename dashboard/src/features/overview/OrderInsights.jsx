import { formatHour, formatMoney, rangeText } from './format'

export default function OrderInsights({ insights, range }) {
  const rows = [
    ['Average order value', formatMoney(insights.averageOrderValue), 'Excluding cancelled orders'],
    ['Items per order', insights.itemsPerOrder.toFixed(1), 'Excluding cancelled orders'],
    ['Cancellation rate', `${insights.cancellationRate}%`, 'Of all orders'],
    ['Busiest pickup hour', formatHour(insights.busiestPickupHour), 'Most pickups start then'],
  ]

  return (
    <section className="card" aria-labelledby="insights-title">
      <div className="card-head">
        <div>
          <p className="eyebrow">Insights</p>
          <h2 id="insights-title">Order Insights</h2>
          <p className="caption">{rangeText(range).title}</p>
        </div>
      </div>

      <dl className="insight-grid">
        {rows.map(([label, value, note]) => (
          <div key={label} className="insight">
            <dt>{label}</dt>
            <dd>{value}</dd>
            <p className="caption">{note}</p>
          </div>
        ))}
      </dl>
    </section>
  )
}
