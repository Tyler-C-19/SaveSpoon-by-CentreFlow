import { useCallback, useEffect, useState } from 'react'
import { useSearchParams } from 'react-router-dom'
import { Area, AreaChart, ResponsiveContainer, Tooltip, XAxis } from 'recharts'
import { apiRequest } from '../../core/api/client'
import { useAuth } from '../../core/auth/authContext'
import RefreshIcon from '../../core/components/RefreshIcon'
import LoadError from '../../core/components/LoadError'
import useCountUp from '../../core/components/useCountUp'
import useReloadWhenOnline from '../server/useReloadWhenOnline'
import ExportDialog, { ExportButton } from '../export/ExportDialog'
import AdminTasksCard from '../tasks/AdminTasksCard'
import AiSummaryCard from './AiSummaryCard'
import CancellationBars from './CancellationBars'
import ChangeNote from './ChangeNote'
import OrderInsights from './OrderInsights'
import OrdersChart from './OrdersChart'
import RangeSwitch from './RangeSwitch'
import StatTile from './StatTile'
import StatusBreakdown from './StatusBreakdown'
import TopVendors from './TopVendors'
import {
  DEFAULT_RANGE, changeFrom, chartPoints, formatMoney, formatNumber, formatWhen, isRange, rangeText,
} from './format'
import './overview.css'

function HeroFigure({ label, value, format, change, previousText, note }) {
  const shown = useCountUp(value)
  return (
    <div className="hero-figure">
      <p>{label}</p>
      <p className="hero-value" aria-label={format(value)}>{format(shown)}</p>
      {change ? <ChangeNote change={change} previousText={previousText} /> : <p className="hero-note">{note}</p>}
    </div>
  )
}

const TREND_UNIT = { hour: 'by hour', day: 'by day', week: 'by week', month: 'by month' }

function TrendTooltip({ active, payload }) {
  if (!active || !payload?.length) return null
  const point = payload[0].payload
  return (
    <div className="chart-tooltip">
      <p className="chart-tooltip-label">{point.fullLabel}</p>
      <p className="chart-tooltip-value">{formatNumber(point.meals)} {point.meals === 1 ? 'meal' : 'meals'} saved</p>
    </div>
  )
}

function ImpactTrend({ series, unit, total, inPeriod }) {
  const data = chartPoints(series, unit)
  return (
    <div className="hero-trend">
      <p className="hero-trend-label">Meals saved {TREND_UNIT[unit]}</p>
      {total === 0 ? (
        <p className="hero-trend-empty">No meals saved {inPeriod} yet.</p>
      ) : (
        <div className="hero-trend-frame" role="img" aria-label={`Meals saved ${TREND_UNIT[unit]}: ${data.map((point) => `${point.fullLabel} ${point.meals}`).join(', ')}`}>
          <ResponsiveContainer width="100%" height="100%">
            <AreaChart data={data} margin={{ top: 8, right: 4, bottom: 0, left: 4 }} accessibilityLayer={false}>
              <defs>
                <linearGradient id="impact-trend" x1="0" y1="0" x2="0" y2="1">
                  <stop offset="0%" stopColor="var(--mint)" stopOpacity={0.45} />
                  <stop offset="100%" stopColor="var(--mint)" stopOpacity={0} />
                </linearGradient>
              </defs>
              <XAxis
                dataKey="label"
                tickLine={false}
                axisLine={false}
                tick={{ fill: 'var(--on-ink-soft)', fontSize: 12 }}
                interval="preserveStartEnd"
                minTickGap={18}
                tickMargin={8}
              />
              <Tooltip cursor={{ stroke: 'var(--on-ink-soft)', strokeDasharray: '3 3' }} content={<TrendTooltip />} isAnimationActive={false} />
              <Area
                type="monotone"
                dataKey="meals"
                stroke="var(--mint)"
                strokeWidth={2.5}
                fill="url(#impact-trend)"
                activeDot={{ r: 4, fill: 'var(--mint)', stroke: 'none' }}
                animationDuration={600}
              />
            </AreaChart>
          </ResponsiveContainer>
        </div>
      )}
    </div>
  )
}

function OverviewSkeleton() {
  return (
    <div className="overview" aria-hidden="true">
      <div className="area-hero skeleton skeleton-hero" />
      <div className="area-tiles stat-grid">
        {Array.from({ length: 6 }, (_, index) => <div key={index} className="skeleton" style={{ minHeight: 120 }} />)}
      </div>
      <div className="area-chart skeleton skeleton-chart" />
    </div>
  )
}

export default function OverviewPage() {
  const { token } = useAuth()
  const [params, setParams] = useSearchParams()
  const range = isRange(params.get('range')) ? params.get('range') : DEFAULT_RANGE
  const [{ data, error, offline, loading }, setState] = useState({ data: null, error: '', offline: false, loading: true })
  const [reloadKey, setReloadKey] = useState(0)
  const [exporting, setExporting] = useState(false)

  const load = useCallback(() => {
    setState((current) => ({ ...current, loading: true }))
    setReloadKey((key) => key + 1)
  }, [])

  useReloadWhenOnline(offline, load)

  function changeRange(next) {
    if (next === range) return
    setState((current) => ({ ...current, loading: true }))
    setParams(next === DEFAULT_RANGE ? {} : { range: next }, { replace: true })
  }

  useEffect(() => {
    let active = true
    apiRequest(`/api/admin/overview?range=${range}`, { token })
      .then((overview) => active && setState({ data: overview, error: '', offline: false, loading: false }))
      .catch((err) => active && setState((current) => ({ ...current, error: err.message, offline: err.status === 0, loading: false })))
    return () => {
      active = false
    }
  }, [token, range, reloadKey])

  // The figures on screen keep their own period's name until the new period's figures arrive.
  const text = rangeText(data?.range ?? range)
  const previous = data?.previous
  const compare = (key, value) => (previous ? changeFrom(value, previous[key]) : null)
  const trendOf = (series) => series?.map((bucket) => bucket.count)

  return (
    <>
      <header className="page-head">
        <div>
          <h1>Overview</h1>
          <p className="caption">
            Showing {text.period}{data ? ` · Updated ${formatWhen(data.generatedAt)}` : ''}
          </p>
        </div>
        <div className="page-actions">
          <RangeSwitch value={range} onChange={changeRange} />
          <ExportButton onClick={() => setExporting(true)} />
          <button type="button" className="icon-btn" onClick={load} disabled={loading} aria-label="Refresh figures">
            <RefreshIcon busy={loading} />
          </button>
        </div>
      </header>

      {exporting && <ExportDialog page="overview" initial={{ range }} onClose={() => setExporting(false)} />}

      {!data && loading && <OverviewSkeleton />}

      {!data && !loading && error && <LoadError message={error} onRetry={load} />}

      {data && (
        <div className="overview fade-in" aria-busy={loading}>
          {error && <p className="message-error area-full" role="alert">Couldn&apos;t refresh: {error}</p>}

          <section className="area-hero hero-panel" aria-label="Impact">
            <p className="eyebrow">Impact · {text.title}</p>
            <div className="hero-figures">
              <HeroFigure
                label="Meals Saved"
                value={data.impact.mealsSaved}
                format={formatNumber}
                change={compare('mealsSaved', data.impact.mealsSaved)}
                previousText={text.previous}
                note="From completed orders"
              />
              <HeroFigure
                label="Completed Order Value"
                value={data.impact.completedValue}
                format={formatMoney}
                change={compare('completedValue', data.impact.completedValue)}
                previousText={text.previous}
                note="Completed orders only"
              />
            </div>
            <ImpactTrend series={data.orders.series} unit={data.orders.unit} total={data.impact.mealsSaved} inPeriod={text.inPeriod} />
            <AiSummaryCard range={range} />
          </section>

          <div className="area-tiles tiles-column">
            <div className="stat-grid">
              <StatTile icon="users" label="Customers" value={data.users.customers} format={formatNumber} note="All accounts" />
              <StatTile icon="store" label="Vendors" value={data.users.vendors} format={formatNumber} note="All accounts" />
              <StatTile
                icon="userPlus"
                label="New Sign-ups"
                value={data.users.newInRange}
                format={formatNumber}
                note={text.title}
                change={compare('newUsers', data.users.newInRange)}
                previousText={text.previous}
                trend={trendOf(data.users.series)}
              />
              <StatTile icon="tag" label="Listings on Sale" value={data.listings.onSaleNow} format={formatNumber} note="Right now" />
              <StatTile icon="bag" label="Orders Today" value={data.orders.today} format={formatNumber} note="Since midnight" />
              <StatTile
                icon="receipt"
                label="Orders"
                value={data.orders.inRange}
                format={formatNumber}
                note={text.title}
                change={compare('orders', data.orders.inRange)}
                previousText={text.previous}
                trend={trendOf(data.orders.series)}
              />
            </div>
            <AdminTasksCard />
            <OrderInsights insights={data.insights} range={data.range} />
          </div>

          <div className="area-chart">
            <OrdersChart series={data.orders.series} unit={data.orders.unit} range={data.range} total={data.orders.inRange} />
          </div>
          <div className="area-status">
            <StatusBreakdown byStatus={data.orders.byStatus} total={data.orders.inRange} range={data.range} />
          </div>
          <div className="area-cancel">
            <CancellationBars cancellations={data.cancellations} range={data.range} />
          </div>
          <div className="area-vendors">
            <TopVendors vendors={data.topVendors} range={data.range} />
          </div>
        </div>
      )}
    </>
  )
}
