import { LISTING_STATES } from '../moderation/moderation'
import { STATE_STYLES } from './listings'

export default function ListingState({ state }) {
  return <span className={`status-chip ${STATE_STYLES[state] ?? 'is-muted'}`}>{LISTING_STATES[state] ?? state}</span>
}
