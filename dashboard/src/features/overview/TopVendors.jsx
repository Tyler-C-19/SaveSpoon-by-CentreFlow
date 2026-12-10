import { formatMoney, formatNumber, rangeText } from './format'

export default function TopVendors({ vendors, range }) {
  const text = rangeText(range)
  const largest = Math.max(1, ...vendors.map((vendor) => vendor.orders))

  return (
    <section className="card" aria-labelledby="vendors-title">
      <div className="card-head">
        <div>
          <p className="eyebrow">Vendors</p>
          <h2 id="vendors-title">Top Vendors</h2>
          <p className="caption">Most orders {text.inPeriod}</p>
        </div>
      </div>

      {vendors.length === 0 ? (
        <p className="chart-empty">{range === 'all' ? 'No orders yet.' : `No orders ${text.inPeriod}.`}</p>
      ) : (
        <ol className="vendor-list">
          {vendors.map((vendor, index) => (
            <li key={`${vendor.stallName}-${index}`}>
              <span className="vendor-rank">{index + 1}</span>
              <div className="vendor-main">
                <div className="vendor-line">
                  <span className="vendor-name">{vendor.stallName}</span>
                  <strong>{formatNumber(vendor.orders)} {vendor.orders === 1 ? 'order' : 'orders'}</strong>
                </div>
                <div className="bar-track" aria-hidden="true">
                  <span className="bar-fill" style={{ width: `${(vendor.orders / largest) * 100}%`, background: 'var(--chart-1)' }} />
                </div>
                <p className="vendor-meta">
                  {formatNumber(vendor.completed)} completed · {formatMoney(vendor.completedValue)}
                </p>
              </div>
            </li>
          ))}
        </ol>
      )}
    </section>
  )
}
