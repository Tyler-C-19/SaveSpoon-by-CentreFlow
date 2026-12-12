import { useState } from 'react'
import { Navigate } from 'react-router-dom'
import { useAuth } from '../../core/auth/authContext'
import Icon from '../../core/components/Icon'
import './login.css'

export default function LoginPage({ serverStatus = null }) {
  const { token, notice, login } = useAuth()
  const [email, setEmail] = useState('')
  const [password, setPassword] = useState('')
  const [showPassword, setShowPassword] = useState(false)
  const [error, setError] = useState('')
  const [busy, setBusy] = useState(false)

  if (token) return <Navigate to="/" replace />

  const canSubmit = email.trim() !== '' && password !== '' && !busy

  async function handleSubmit(event) {
    event.preventDefault()
    if (!canSubmit) return
    setBusy(true)
    setError('')
    try {
      await login(email.trim(), password)
    } catch (err) {
      setError(err.message)
      setBusy(false)
    }
  }

  return (
    <div className="login">
      <aside className="login-hero" aria-hidden="true">
        <div className="login-brand">
          <img src="/mark.png" alt="" width="40" height="40" />
          <span>SaveSpoon</span>
        </div>
        <div className="login-hero-copy">
          <p className="eyebrow login-eyebrow">Admin Dashboard</p>
          <p className="login-headline">Every meal saved, at a glance.</p>
          <p className="login-sub">Orders, vendors and cancellations across campus, in one place.</p>
        </div>
        <p className="login-foot">SaveSpoon · Group CentreFlow</p>
      </aside>

      <main className="login-main">
        {serverStatus && <div className="login-status">{serverStatus}</div>}

        <div className="login-panel fade-in">
          <div className="login-brand login-brand-small">
            <img src="/mark.png" alt="" width="36" height="36" />
            <span>SaveSpoon Admin</span>
          </div>

          <h1>Log In</h1>
          <p className="caption login-intro">Sign in with your SaveSpoon admin account.</p>

          {(error || notice) && <p className="message-error fade-in" role="alert">{error || notice}</p>}

          <form className="login-form" onSubmit={handleSubmit} noValidate>
            <div className="field">
              <label htmlFor="email">Email</label>
              <input
                id="email"
                type="email"
                autoComplete="username"
                value={email}
                onChange={(event) => setEmail(event.target.value)}
                required
              />
            </div>

            <div className="field">
              <label htmlFor="password">Password</label>
              <div className="password-field">
                <input
                  id="password"
                  type={showPassword ? 'text' : 'password'}
                  autoComplete="current-password"
                  value={password}
                  onChange={(event) => setPassword(event.target.value)}
                  required
                />
                <button
                  type="button"
                  className="password-toggle"
                  onClick={() => setShowPassword((shown) => !shown)}
                  aria-label={showPassword ? 'Hide password' : 'Show password'}
                  aria-pressed={showPassword}
                >
                  <Icon name={showPassword ? 'eyeOff' : 'eye'} />
                </button>
              </div>
            </div>

            <button type="submit" className="btn btn-primary login-submit" disabled={!canSubmit}>
              {busy && <span className="spinner" aria-hidden="true" />}
              {busy ? 'Logging In' : 'Log In'}
            </button>
          </form>
        </div>
      </main>
    </div>
  )
}
