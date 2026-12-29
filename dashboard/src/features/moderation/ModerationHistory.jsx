import { useMemo, useState } from 'react'
import Icon from '../../core/components/Icon'
import { AnimatedList, Reveal } from '../vendors/VendorList'
import { formatDateTime } from '../vendors/verification'
import { moderationHistoryText } from './moderation'

const HISTORY_SHOWN = 3
const historyKey = (entry) => entry.id
const UNDO_ACTIONS = ['unsuspend', 'restore_listing', 'cancel_suspension']

function Entry({ entry }) {
  const text = moderationHistoryText(entry)
  return (
    <div className={`history-item ${UNDO_ACTIONS.includes(entry.action) ? 'is-verified' : 'is-rejected'}`}>
      <p className="history-title">{text.title}</p>
      <p className="caption">{text.by} · {formatDateTime(entry.at)}</p>
      {text.reason && <p className="history-reason">{text.reason}</p>}
    </div>
  )
}

export default function ModerationHistory({ history, emptyText }) {
  const [all, setAll] = useState(false)
  const shown = useMemo(() => (all ? history : history.slice(0, HISTORY_SHOWN)), [all, history])
  return (
    <section className="vendor-history" aria-labelledby="moderation-history-title">
      <h3 id="moderation-history-title">
        <Icon name="history" />
        History
      </h3>
      <AnimatedList
        as="ol"
        className="history"
        values={shown}
        keyOf={historyKey}
        renderItem={(entry) => <Entry entry={entry} />}
        renderEmpty={() => <p className="caption history-empty">{emptyText}</p>}
      />
      <Reveal when={history.length > HISTORY_SHOWN}>
        <button
          type="button"
          className="btn btn-outline btn-small history-more"
          onClick={() => setAll((shownAll) => !shownAll)}
          aria-expanded={all}
        >
          {all ? 'Show Less' : `View All History (${history.length})`}
        </button>
      </Reveal>
    </section>
  )
}
