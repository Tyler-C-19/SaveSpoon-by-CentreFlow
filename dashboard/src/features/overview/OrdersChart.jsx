import { Bar, BarChart, CartesianGrid, ResponsiveContainer, Tooltip, XAxis, YAxis } from 'recharts'
import { chartPoints, formatNumber, rangeText } from './format'

const UNIT_TEXT = { hour: 'by hour', day: 'by day', week: 'by week (from Monday)', month: 'by month' }

function ChartTooltip({ active, payload }) {
  if (!active || !payload?.length) return null
  const point = payload[0].payload
  return (
    <div className="chart-tooltip">
      <p className="chart-tooltip-label">{point.fullLabel}</p>
      <p className="chart-tooltip-value">{formatNumber(point.count)} {point.count === 1 ? 'order' : 'orders'}</p>
    </div>
  )
}

export default function OrdersChart({ series, unit, range, total }) {
  const data = chartPoints(series, unit)
  const text = rangeText(range)

  return (
    <section className="card chart-card" aria-labelledby="orders-chart-title">
      <div className="card-head">
        <div>
          <p className="eyebrow">Orders</p>
          <h2 id="orders-chart-title">Orders Over Time</h2>
          <p className="caption">{formatNumber(total)} {total === 1 ? 'order' : 'orders'} {text.inPeriod}, {UNIT_TEXT[unit]}, Malaysian time</p>
        </div>
      </div>

      {total === 0 ? (
        <p className="chart-empty">{range === 'all' ? 'No orders yet.' : `No orders ${text.inPeriod}.`}</p>
      ) : (
        <div className="chart-frame" role="img" aria-label={`Orders ${UNIT_TEXT[unit]}: ${data.map((point) => `${point.fullLabel} ${point.count}`).join(', ')}`}>
          <ResponsiveContainer width="100%" height="100%">
            {/* The frame's label already reads out every bar, so the chart itself isn't focusable:
                tapping it on iPhone otherwise draws Safari's black focus ring around it. */}
            <BarChart data={data} margin={{ top: 8, right: 4, bottom: 0, left: -18 }} accessibilityLayer={false}>
              <defs>
                <linearGradient id="orders-bar" x1="0" y1="0" x2="0" y2="1">
                  <stop offset="0%" stopColor="var(--brand)" />
                  <stop offset="100%" stopColor="var(--primary-deep)" />
                </linearGradient>
              </defs>
              <CartesianGrid vertical={false} stroke="var(--chart-grid)" />
              <XAxis
                dataKey="label"
                tickLine={false}
                axisLine={false}
                tick={{ fill: 'var(--text-muted)', fontSize: 12 }}
                interval="preserveStartEnd"
                minTickGap={18}
                tickMargin={8}
              />
              <YAxis allowDecimals={false} tickLine={false} axisLine={false} tick={{ fill: 'var(--text-muted)', fontSize: 12 }} width={44} />
              {/* No slide: Recharts otherwise moves the label in from the chart's left edge on the first hover. */}
              <Tooltip
                cursor={{ fill: 'var(--primary-pale)', radius: 6 }}
                content={<ChartTooltip />}
                isAnimationActive={false}
              />
              <Bar dataKey="count" fill="url(#orders-bar)" radius={[6, 6, 2, 2]} maxBarSize={48} animationDuration={600} />
            </BarChart>
          </ResponsiveContainer>
        </div>
      )}
    </section>
  )
}
