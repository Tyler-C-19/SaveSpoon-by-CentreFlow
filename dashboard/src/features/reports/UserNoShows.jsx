import { useEffect, useState } from 'react'
import { apiRequest } from '../../core/api/client'
import { useAuth } from '../../core/auth/authContext'
import { noShowDates, noShowText, summaryPath } from './insights'

// The customer's no-shows, as a row of the account's facts.
export default function UserNoShows({ customerId }) {
  const { token } = useAuth()
  const [noShows, setNoShows] = useState(null)
  const [error, setError] = useState('')
  const path = summaryPath({ kind: 'customer', id: customerId })

  useEffect(() => {
    let active = true
    apiRequest(path, { token })
      .then((found) => active && setNoShows(found.noShows))
      .catch((err) => active && setError(err.message))
    return () => {
      active = false
    }
  }, [token, path])

  const dates = noShowDates(noShows)
  return (
    <div>
      <dt>No-shows</dt>
      <dd>
        {noShows ? noShowText(noShows) : error ? `Couldn't check for no-shows: ${error}` : 'Checking…'}
        {dates && <span className="caption report-fact-line">{dates}</span>}
      </dd>
    </div>
  )
}
