import Icon from '../../core/components/Icon'
import useCountUp from '../../core/components/useCountUp'
import ChangeNote from './ChangeNote'

function Sparkline({ points }) {
  if (!points || points.length < 2) return null
  const largest = Math.max(1, ...points)
  const step = 100 / (points.length - 1)
  const coords = points.map((value, index) => `${(index * step).toFixed(2)},${(26 - (value / largest) * 22).toFixed(2)}`)
  return (
    <svg className="sparkline" viewBox="0 0 100 28" preserveAspectRatio="none" aria-hidden="true">
      <polygon points={`0,28 ${coords.join(' ')} 100,28`} />
      <polyline points={coords.join(' ')} />
    </svg>
  )
}

export default function StatTile({ icon, label, value, format, note, change, previousText, trend }) {
  const shown = useCountUp(value)
  return (
    <div className="stat-tile">
      <div className="stat-top">
        <span className="stat-icon" aria-hidden="true"><Icon name={icon} /></span>
        <Sparkline points={trend} />
      </div>
      <p className="stat-label">{label}</p>
      <p className="stat-value" aria-label={format(value)}>{format(shown)}</p>
      {change ? <ChangeNote change={change} previousText={previousText} /> : note && <p className="stat-note">{note}</p>}
    </div>
  )
}
