import { useState } from 'react'
import Icon from '../../core/components/Icon'

// An info icon that shows its text on hover, or on tap on a phone.
export default function InfoTip({ text }) {
  const [open, setOpen] = useState(false)
  return (
    <span className={`info-tip${open ? ' is-open' : ''}`}>
      <button
        type="button"
        className="info-tip-button"
        aria-label={text}
        aria-expanded={open}
        onClick={(event) => {
          event.preventDefault()
          event.stopPropagation()
          setOpen((shown) => !shown)
        }}
        onBlur={() => setOpen(false)}
      >
        <Icon name="info" />
      </button>
      <span className="info-tip-bubble" role="tooltip">{text}</span>
    </span>
  )
}
