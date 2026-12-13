import Icon from './Icon'

export default function LoadError({ title = "Couldn't load the latest figures", message, onRetry }) {
  return (
    <div className="load-error fade-in" role="alert">
      <Icon name="plug" />
      <h2>{title}</h2>
      {message && <p className="caption">{message}</p>}
      {onRetry && (
        <button type="button" className="btn btn-outline btn-small" onClick={onRetry}>
          Try Again
        </button>
      )}
    </div>
  )
}
