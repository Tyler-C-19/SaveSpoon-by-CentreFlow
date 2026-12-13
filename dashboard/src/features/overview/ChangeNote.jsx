const ARROWS = { up: '▲', down: '▼', same: '•' }

export default function ChangeNote({ change, previousText }) {
  let text
  if (change.direction === 'same') text = `No change vs ${previousText}`
  else if (change.percent === null) text = `Up from 0 in the ${previousText}`
  else text = `${change.percent}% vs ${previousText}`

  return (
    <p className={`change-note is-${change.direction}`}>
      <span aria-hidden="true">{ARROWS[change.direction]}</span> {text}
    </p>
  )
}
