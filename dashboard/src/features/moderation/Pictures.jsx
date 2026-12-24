import { useState } from 'react'
import Icon from '../../core/components/Icon'

// A listing photo, or a placeholder when there is none or it fails to load.
export function ListingPicture({ src, alt = '', className }) {
  const [failed, setFailed] = useState(false)
  if (!src || failed) {
    return (
      <span className={`${className} picture-placeholder`} role={alt ? 'img' : undefined} aria-label={alt || undefined} aria-hidden={alt ? undefined : 'true'}>
        <Icon name="image" />
      </span>
    )
  }
  return <img className={className} src={src} alt={alt} loading="lazy" onError={() => setFailed(true)} />
}

const initialsOf = (name = '') => name.trim().split(/\s+/).slice(0, 2).map((word) => word[0]?.toUpperCase() ?? '').join('') || '?'

// A person's profile picture, or their initials when they have none.
export function Avatar({ src, name, size = 'small' }) {
  const [failed, setFailed] = useState(false)
  return (
    <span className={`avatar is-${size}`} aria-hidden="true">
      {src && !failed ? <img src={src} alt="" loading="lazy" onError={() => setFailed(true)} /> : initialsOf(name)}
    </span>
  )
}
