import { useCallback, useState } from 'react'
import { useSearchParams } from 'react-router-dom'
import Icon from '../../core/components/Icon'
import LoadError from '../../core/components/LoadError'
import RefreshIcon from '../../core/components/RefreshIcon'
import ExportDialog, { ExportButton } from '../export/ExportDialog'
import FilterSwitch from '../moderation/FilterSwitch'
import { filterValue, plural } from '../moderation/moderation'
import useModerationList from '../moderation/useModerationList'
import { useTasks } from '../tasks/tasksContext'
import { AnimatedList, Swap } from '../vendors/VendorList'
import ReportPanel from './ReportPanel'
import ReportStatus from './ReportStatus'
import { MAX_TRAIL, REPORT_STATUS_FILTERS, REPORT_TYPE_FILTERS, emptyText, reportParams, reportedByLine, reportedLine, shownFilters, statusOf, trailOf } from './reports'
import '../vendors/vendors.css'
import '../moderation/moderation.css'
import './reports.css'

const reportKey = (report) => report.id

// Actions and Insights add the decision tools and the AI summary to the open report's panel.
export default function ReportsPage({ Actions, Insights }) {
  const { refresh: refreshTasks } = useTasks()
  const [params, setParams] = useSearchParams()
  const status = statusOf(params.get('status'))
  const type = filterValue(REPORT_TYPE_FILTERS, params.get('type'))
  const q = params.get('q') ?? ''
  const openId = params.get('report')
  const trail = trailOf(params.get('from'))
  const list = useModerationList('/api/admin/reports', 'reports', { status, type, q })
  const { refreshQuietly } = list
  const [exporting, setExporting] = useState(false)

  const changed = useCallback(() => {
    refreshQuietly()
    refreshTasks()
  }, [refreshQuietly, refreshTasks])

  const update = (changes, replace = true) => setParams(reportParams({ status, type, q, report: openId, from: trail.join(','), ...changes }), { replace })
  // A report opened from another one goes back to it; the first one goes back to the list.
  const openFrom = (id) => update({ report: id, from: [openId, ...trail].slice(0, MAX_TRAIL).join(',') }, false)
  const back = () => (trail.length
    ? update({ report: trail[0], from: trail.slice(1).join(',') }, false)
    : update({ report: null, from: null }, false))

  return (
    <div className={`vendors-page${openId ? ' has-panel' : ''}`}>
      <div className="vendors-main">
        <header className="page-head">
          <div>
            <h1>Reports</h1>
            <p className="caption">What customers and vendors reported about food, photos, stalls and customers. Review each one, act on it if needed, then resolve or dismiss it.</p>
          </div>
          <div className="page-actions">
            <ExportButton onClick={() => setExporting(true)} />
            <button type="button" className="icon-btn" onClick={list.reload} disabled={list.loading} aria-label="Refresh reports">
              <RefreshIcon busy={list.loading} />
            </button>
          </div>
        </header>

        <div className="vendors-tools moderation-tools">
          <FilterSwitch label="Show reports by status" options={REPORT_STATUS_FILTERS} value={status} onChange={(next) => update({ status: next })} />
          <FilterSwitch label="Show reports by type" options={REPORT_TYPE_FILTERS} value={type} onChange={(next) => update({ type: next })} />
          <label className="vendor-search">
            <Icon name="search" />
            <span className="visually-hidden">Search reports</span>
            <input
              type="search"
              value={q}
              placeholder="Search by stall, customer, listing or reporter"
              maxLength={50}
              onChange={(event) => update({ q: event.target.value })}
              enterKeyHint="search"
            />
          </label>
        </div>

        {!list.rows && list.loading && <div className="stall-list" aria-hidden="true">{[0, 1, 2, 3, 4].map((key) => <div key={key} className="skeleton vendor-skeleton" />)}</div>}
        {!list.rows && !list.loading && list.error && <LoadError title="Couldn't load the reports" message={list.error} onRetry={list.reload} />}

        {list.rows && (
          <div key={list.filterKey} className="fade-in" aria-busy={list.loading}>
            {list.error && <p className="message-error vendors-error" role="alert">Couldn&apos;t refresh: {list.error}</p>}
            <p className="caption moderation-count">{list.stale ? 'Searching…' : plural(list.total, 'report')}</p>
            <AnimatedList
              className="stall-list motion-list"
              itemClassName="stall-list-item"
              values={list.rows}
              keyOf={reportKey}
              resetKey={list.filterKey}
              renderEmpty={() => <div className="card vendors-empty"><p>{emptyText(shownFilters(list.key))}</p></div>}
              renderItem={(report) => (
                <button
                  type="button"
                  className={`vendor-row report-row${report.id === openId ? ' is-open' : ''}`}
                  onClick={() => update({ report: report.id, from: null }, false)}
                  aria-current={report.id === openId ? 'true' : undefined}
                >
                  <span className="vendor-row-main">
                    <span className="report-row-title">
                      <span className="vendor-row-name">{report.reasonLabel}</span>
                      <span className="report-row-type">{report.typeLabel} Report</span>
                    </span>
                    <span className="vendor-row-meta">{reportedLine(report)}</span>
                    <span className="vendor-row-meta">{reportedByLine(report)}</span>
                  </span>
                  <Swap as="span" className="vendor-row-status" swapKey={`${report.status}-${report.outcome ?? ''}`}>
                    <ReportStatus status={report.status} outcomeLabel={report.outcomeLabel} />
                  </Swap>
                  <Icon name="chevron" />
                </button>
              )}
            />
            {list.hasMore && (
              <button type="button" className="btn btn-outline btn-small moderation-more" onClick={list.loadMore} disabled={list.loadingMore}>
                {list.loadingMore ? 'Loading…' : 'Load More'}
              </button>
            )}
          </div>
        )}
      </div>

      {exporting && <ExportDialog page="reports" initial={{ status, type }} onClose={() => setExporting(false)} />}

      {openId && (
        <ReportPanel
          id={openId}
          onClose={back}
          toReport={trail.length > 0}
          onOpen={openFrom}
          onChanged={changed}
          Actions={Actions}
          Insights={Insights}
        />
      )}
    </div>
  )
}
