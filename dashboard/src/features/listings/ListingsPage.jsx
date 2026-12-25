import { useSearchParams } from 'react-router-dom'
import Icon from '../../core/components/Icon'
import LoadError from '../../core/components/LoadError'
import RefreshIcon from '../../core/components/RefreshIcon'
import FilterSwitch from '../moderation/FilterSwitch'
import { LISTING_FILTERS, filterValue, money, paramsOf, plural } from '../moderation/moderation'
import { ListingPicture } from '../moderation/Pictures'
import useModerationList from '../moderation/useModerationList'
import { AnimatedList, Swap } from '../vendors/VendorList'
import ListingPanel from './ListingPanel'
import ListingState from './ListingState'
import { pickupWindow } from './listings'
import '../vendors/vendors.css'
import '../moderation/moderation.css'

const listingKey = (listing) => listing.id

const EMPTY_TEXT = {
  all: 'No listings yet.',
  on_sale: 'Nothing is on sale right now.',
  off_sale: 'Every listing is on sale.',
  removed: 'No listings are removed.',
  suspended: 'No suspended stall has listings.',
}

export default function ListingsPage() {
  const [params, setParams] = useSearchParams()
  const status = filterValue(LISTING_FILTERS, params.get('status'))
  const q = params.get('q') ?? ''
  const stall = params.get('stall') ?? ''
  const openId = params.get('listing')
  const list = useModerationList('/api/admin/listings', 'listings', { status, stall, q })

  const update = (changes, replace = true) => setParams(paramsOf({ status, stall, q, listing: openId, ...changes }), { replace })
  const stallName = stall ? list.rows?.find((row) => row.vendorId === stall)?.stallName : null
  const emptyText = q.trim() ? `No listings match "${q.trim()}".` : EMPTY_TEXT[status]

  return (
    <div className={`vendors-page${openId ? ' has-panel' : ''}`}>
      <div className="vendors-main">
        <header className="page-head">
          <div>
            <h1>Listings</h1>
            <p className="caption">Find any listing. Remove one that breaks the rules; the vendor sees why and customers no longer see it.</p>
          </div>
          <div className="page-actions">
            <button type="button" className="icon-btn" onClick={list.reload} disabled={list.loading} aria-label="Refresh listings">
              <RefreshIcon busy={list.loading} />
            </button>
          </div>
        </header>

        <div className="vendors-tools moderation-tools">
          <FilterSwitch label="Show listings" options={LISTING_FILTERS} value={status} onChange={(next) => update({ status: next })} />
          <label className="vendor-search">
            <Icon name="search" />
            <span className="visually-hidden">Search listings</span>
            <input
              type="search"
              value={q}
              placeholder="Search by item or stall"
              maxLength={50}
              onChange={(event) => update({ q: event.target.value })}
              enterKeyHint="search"
            />
          </label>
          {stall && (
            <button type="button" className="btn btn-outline btn-small" onClick={() => update({ stall: null })}>
              <Icon name="close" />
              {stallName ? `Only ${stallName}` : 'Only one stall'}
            </button>
          )}
        </div>

        {!list.rows && list.loading && <div className="stall-list" aria-hidden="true">{[0, 1, 2, 3, 4].map((key) => <div key={key} className="skeleton vendor-skeleton" />)}</div>}
        {!list.rows && !list.loading && list.error && <LoadError title="Couldn't load the listings" message={list.error} onRetry={list.reload} />}

        {list.rows && (
          <div key={list.filterKey} className="fade-in" aria-busy={list.loading}>
            {list.error && <p className="message-error vendors-error" role="alert">Couldn&apos;t refresh: {list.error}</p>}
            <p className="caption moderation-count">{list.stale ? 'Searching…' : plural(list.total, 'listing')}</p>
            <AnimatedList
              className="stall-list motion-list"
              itemClassName="stall-list-item"
              values={list.rows}
              keyOf={listingKey}
              resetKey={list.filterKey}
              renderEmpty={() => <div className="card vendors-empty"><p>{emptyText}</p></div>}
              renderItem={(listing) => (
                <button
                  type="button"
                  className={`vendor-row${listing.id === openId ? ' is-open' : ''}`}
                  onClick={() => update({ listing: listing.id }, false)}
                  aria-current={listing.id === openId ? 'true' : undefined}
                >
                  <span className="listing-row-head">
                    <ListingPicture className="listing-row-thumb" src={listing.imageThumbUrl} />
                    <span className="vendor-row-main">
                      <span className="vendor-row-name">{listing.title}</span>
                      <span className="vendor-row-meta">{[listing.stallName, pickupWindow(listing)].filter(Boolean).join(' · ')}</span>
                    </span>
                  </span>
                  <span className="vendor-row-figures caption">
                    {money(listing.discountedPrice)} · {listing.quantityAvailable} left · {listing.soldCount} sold
                  </span>
                  <Swap as="span" className="vendor-row-status" swapKey={listing.state}>
                    <ListingState state={listing.state} />
                  </Swap>
                  <Icon name="chevron" />
                </button>
              )}
            />
            {list.hasMore && (
              <button type="button" className="btn btn-outline btn-small moderation-more" onClick={list.loadMore} disabled={list.loadingMore}>
                {list.loadingMore ? 'Loading…' : 'Load More'}
              </button>
            )}
          </div>
        )}
      </div>

      {openId && (
        <ListingPanel key={openId} id={openId} onClose={() => update({ listing: null }, false)} onChanged={list.refreshQuietly} />
      )}
    </div>
  )
}
