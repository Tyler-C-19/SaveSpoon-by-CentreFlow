import { useEffect, useRef, useState } from 'react'
import { useAuth } from '../../core/auth/authContext'
import Icon from '../../core/components/Icon'

function initialsOf(name = '') {
  const parts = name.trim().split(/\s+/).filter(Boolean)
  return (parts.length > 1 ? parts[0][0] + parts[parts.length - 1][0] : parts[0]?.slice(0, 2) ?? 'A').toUpperCase()
}

export default function AccountMenu() {
  const { admin, logout } = useAuth()
  const [open, setOpen] = useState(false)
  const box = useRef(null)

  useEffect(() => {
    if (!open) return undefined
    function handlePointer(event) {
      if (!box.current?.contains(event.target)) setOpen(false)
    }
    function handleKey(event) {
      if (event.key === 'Escape') setOpen(false)
    }
    document.addEventListener('pointerdown', handlePointer)
    document.addEventListener('keydown', handleKey)
    return () => {
      document.removeEventListener('pointerdown', handlePointer)
      document.removeEventListener('keydown', handleKey)
    }
  }, [open])

  return (
    <div className="account" ref={box}>
      <button
        type="button"
        className="account-btn"
        onClick={() => setOpen((shown) => !shown)}
        aria-expanded={open}
        aria-haspopup="menu"
        aria-label="Account"
      >
        {initialsOf(admin?.name)}
      </button>

      {open && (
        <div className="account-menu topbar-popover fade-in" role="menu">
          <div className="account-who">
            <p className="account-name">{admin?.name}</p>
            <p className="account-email">{admin?.email}</p>
          </div>
          <button type="button" role="menuitem" className="account-item" onClick={() => logout()}>
            <Icon name="logout" />
            Log Out
          </button>
        </div>
      )}
    </div>
  )
}
