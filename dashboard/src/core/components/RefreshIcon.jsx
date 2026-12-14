import { useState } from 'react'
import Icon from './Icon'

// The refresh arrow turns while busy and always finishes a whole turn before stopping,
// so a check that answers in a few milliseconds still shows one smooth turn.
export default function RefreshIcon({ busy }) {
  const [spinning, setSpinning] = useState(busy)
  if (busy && !spinning) setSpinning(true)

  return (
    <span
      className={`refresh-icon${spinning ? ' is-spinning' : ''}`}
      aria-hidden="true"
      onAnimationIteration={() => {
        if (!busy) setSpinning(false)
      }}
    >
      <Icon name="refresh" />
    </span>
  )
}
