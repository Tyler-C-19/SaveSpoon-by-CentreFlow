import { Link } from 'react-router-dom'
import Icon from '../../core/components/Icon'
import { NOTHING_TO_REVIEW, taskLines } from './tasks'
import { useTasks } from './tasksContext'
import './tasks.css'

// The admin's own to-do list on the Overview. Only admin work goes here.
export default function AdminTasksCard() {
  const { tasks, error } = useTasks()
  const lines = taskLines(tasks)

  return (
    <section className="card tasks-card" aria-labelledby="tasks-title">
      <div className="tasks-head">
        <p className="eyebrow">Admin Tasks</p>
        <h2 id="tasks-title" className="visually-hidden">Admin Tasks</h2>
      </div>
      {!tasks && !error && <p className="caption">Checking for tasks…</p>}
      {!tasks && error && <p className="caption">Couldn&apos;t check for tasks: {error}</p>}
      {tasks && lines.length === 0 && (
        <p className="tasks-empty">
          <Icon name="check" />
          {NOTHING_TO_REVIEW}
        </p>
      )}
      {lines.length > 0 && (
        <ul className="tasks-list">
          {lines.map((line) => (
            <li key={line.type}>
              <Link to={line.to} className="tasks-item">
                <span className="tasks-count">{line.count}</span>
                <span className="tasks-text">{line.text}</span>
                <span className="tasks-go">
                  Review
                  <Icon name="chevron" />
                </span>
              </Link>
            </li>
          ))}
        </ul>
      )}
    </section>
  )
}
