import { useEffect, useState } from 'react'
import Icon from '../../core/components/Icon'
import { plural } from '../moderation/moderation'
import { Reveal } from '../vendors/VendorList'
import ReportDecisionDialog from './ReportDecisionDialog'
import { actionsFor } from './decisions'
import './decisions.css'

// Resolve and Dismiss, and the Act on It buttons. Each button opens Resolve with its outcome chosen;
// resolving does it (warns, removes the listing or badge, or suspends), linked to the report.
export default function ReportActions({ data, onBusy, onChanged, refresh }) {
  const [dialog, setDialog] = useState(null)
  const [done, setDone] = useState('')
  const can = actionsFor(data)

  // Leaving this report while it is read again must not hold the next one.
  useEffect(() => () => onBusy(false), [onBusy])

  // The report is read again just before a dialog opens, so it uses today's figures.
  async function open(next) {
    onBusy(true)
    const fresh = await refresh()
    if (fresh) onChanged(fresh)
    setDialog(next)
  }

  function close() {
    setDialog(null)
    onBusy(false)
  }

  function decided(result) {
    close()
    const closed = result.closed > 1 ? ` ${plural(result.closed, 'report')} closed. Each reporter is told.` : ''
    setDone(`${result.done ?? ''}${closed}`.trim())
    onChanged(result)
  }

  return (
    <div className="report-actions">
      <Reveal when={Boolean(done)} className="reveal-gap">
        <p className="vendor-notice" role="status">{done}</p>
      </Reveal>

      {can.open && (
        <div className="vendor-actions">
          <button type="button" className="btn btn-small btn-primary" onClick={() => open({ kind: 'resolve', outcome: '' })}>
            <Icon name="check" />
            Resolve
          </button>
          <button type="button" className="btn btn-small btn-outline" onClick={() => open({ kind: 'dismiss' })}>
            <Icon name="close" />
            Dismiss
          </button>
        </div>
      )}

      {can.open && can.buttons.length > 0 && (
        <div className="report-act">
          <p className="caption">Act on It</p>
          <div className="vendor-actions">
            {can.buttons.map((button) => (
              <button
                key={button.outcome}
                type="button"
                className={`btn btn-small btn-outline${button.danger ? ' btn-danger' : ''}`}
                onClick={() => open({ kind: 'resolve', outcome: button.outcome })}
              >
                <Icon name={button.icon} />
                {button.label}
              </button>
            ))}
          </div>
        </div>
      )}

      {dialog && (
        <ReportDecisionDialog
          key={`${dialog.kind}-${dialog.outcome ?? ''}`}
          mode={dialog.kind}
          data={data}
          initialOutcome={dialog.outcome}
          onCancel={close}
          onDone={decided}
        />
      )}
    </div>
  )
}
