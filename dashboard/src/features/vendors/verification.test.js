import { describe, expect, it } from 'vitest'
import {
  EMPTY_KEY, VENDOR_GONE, actionText, actionsFor, filterOf, firstShown, historyStallName, historyText, isGone, mapsUrl, matchesSearch, nextShown,
  paramsFor, reasonError, sinceText,
} from './verification'

describe('vendor verification', () => {
  it('keeps only known filters, defaulting to All', () => {
    expect(filterOf('waiting')).toBe('waiting')
    expect(filterOf('rejected')).toBe('rejected')
    expect(filterOf('pending')).toBe('all')
    expect(filterOf(null)).toBe('all')
  })

  it('keeps the filter and open vendor in the address, leaving out the defaults', () => {
    expect(paramsFor('all', null)).toEqual({})
    expect(paramsFor('waiting', null)).toEqual({ status: 'waiting' })
    expect(paramsFor('all', 'v1')).toEqual({ vendor: 'v1' })
    expect(paramsFor('verified', 'v2')).toEqual({ status: 'verified', vendor: 'v2' })
  })

  it('offers only the actions each status allows', () => {
    expect(actionsFor('waiting')).toEqual(['verify', 'reject'])
    expect(actionsFor('rejected')).toEqual(['verify'])
    expect(actionsFor('verified')).toEqual(['unverify'])
  })

  it('needs a reason, and Other needs it written', () => {
    expect(reasonError('', '')).toBe('Choose a reason.')
    expect(reasonError('rude', '')).toBe('Choose a reason.')
    expect(reasonError('wrong_pin', '')).toBe('')
    expect(reasonError('other', '  ')).toBe('Write the reason.')
    expect(reasonError('other', 'x'.repeat(201))).toBe('Keep the reason to 200 characters.')
    expect(reasonError('other', 'Closed at pickup times.')).toBe('')
  })

  it('says how long a stall has waited, in Malaysia days', () => {
    const now = new Date('2026-12-14T04:00:00Z')
    expect(sinceText('waiting', '2026-12-14T01:00:00Z', now)).toBe('Waiting since today')
    expect(sinceText('waiting', '2026-12-13T15:59:00Z', now)).toBe('Waiting 1 day')
    expect(sinceText('waiting', '2026-12-13T16:01:00Z', now)).toBe('Waiting since today')
    expect(sinceText('waiting', '2026-12-10T04:00:00Z', now)).toBe('Waiting 4 days')
    expect(sinceText('verified', '2026-11-12T04:00:00Z', now)).toBe('Verified 12 Nov 2026')
  })

  it('describes each history entry', () => {
    expect(historyText({ action: 'verify', adminName: 'Admin One' })).toEqual({ title: 'Verified', by: 'By Admin One', reason: '', changes: [] })
    expect(historyText({ action: 'unverify', adminName: 'Admin Two', reason: 'Closed at pickup times.' })).toEqual({
      title: 'Badge removed', by: 'By Admin Two', reason: 'Closed at pickup times.', changes: [],
    })
    expect(historyText({ action: 'details_changed', from: 'verified' }).by).toBe('By the vendor. Back to waiting.')
    expect(historyText({ action: 'details_changed', from: 'waiting' }).by).toBe('By the vendor, while waiting.')
  })

  it("shows what a vendor's edit changed, old to new, and links a moved pin", () => {
    const { changes } = historyText({
      action: 'details_changed',
      from: 'verified',
      changes: [
        { field: 'phone', from: '012-3456789', to: '013-1112222' },
        { field: 'address', from: '', to: 'Arked Meranti' },
        { field: 'pin', from: '1.5, 103.6', to: '1.51, 103.61' },
      ],
    })
    expect(changes).toEqual([
      { field: 'phone', label: 'Contact number', text: '012-3456789 → 013-1112222', href: null },
      { field: 'address', label: 'Pickup address', text: 'None → Arked Meranti', href: null },
      { field: 'pin', label: 'Map pin', text: 'Moved', href: 'https://www.google.com/maps/search/?api=1&query=1.51,103.61' },
    ])
  })

  it('links the pin to Google Maps', () => {
    expect(mapsUrl({ lat: 1.559, lng: 103.6385 })).toBe('https://www.google.com/maps/search/?api=1&query=1.559,103.6385')
    expect(mapsUrl(null)).toBe(null)
  })
})

describe('vendor search and history', () => {
  const stall = { stallName: 'Mee Tarik Pak Hassan', ownerName: 'Pak Hassan', address: 'Kolej Tun Dr Ismail, UTM Skudai', email: 'demo.vendor09@savespoon.test' }

  it('finds stalls by any word of their name, owner, address or email', () => {
    expect(matchesSearch(stall, '')).toBe(true)
    expect(matchesSearch(stall, '  mee   TARIK ')).toBe(true)
    expect(matchesSearch(stall, 'hassan ismail')).toBe(true)
    expect(matchesSearch(stall, 'vendor09')).toBe(true)
    expect(matchesSearch(stall, 'laksa')).toBe(false)
    expect(matchesSearch({ stallName: 'Dapur Siswa' }, 'dapur')).toBe(true)
  })

  it('keeps the search in the address', () => {
    expect(paramsFor('waiting', 'v1', 'mee')).toEqual({ status: 'waiting', q: 'mee', vendor: 'v1' })
    expect(paramsFor('all', null, '')).toEqual({})
  })

  it('shows a re-verify request as the vendor sending the stall back to waiting', () => {
    expect(historyText({ action: 'reverify_requested' })).toEqual({
      title: 'Asked to be re-verified', by: 'By the vendor. Back to waiting.', reason: '', changes: [],
    })
  })

  it('marks the stall name of a vendor who deleted their account', () => {
    expect(historyStallName({ stallName: 'Kafe Cendana', vendorDeleted: false })).toBe('Kafe Cendana')
    expect(historyStallName({ stallName: 'Kafe Cendana', vendorDeleted: true })).toBe('Kafe Cendana (deleted account)')
    expect(historyStallName({ stallName: null, vendorDeleted: true })).toBe('Unknown stall (deleted account)')
  })
})

describe('Re-verify', () => {
  it('calls verifying a rejected stall Re-verify, and keeps Verify for waiting ones', () => {
    expect(actionText('verify', 'rejected').button).toBe('Re-verify')
    expect(actionText('verify', 'rejected').title('Chapati Hut')).toBe('Re-verify Chapati Hut?')
    expect(actionText('verify', 'rejected').confirm).toBe('Re-verify Stall')
    expect(actionText('verify', 'waiting').button).toBe('Verify')
    expect(actionText('reject', 'waiting').button).toBe('Reject')
    expect(actionText('unverify', 'verified').button).toBe('Remove Badge')
  })
})

describe('a vendor who deleted their account', () => {
  it('is recognised from the server answering 404, and nothing else', () => {
    expect(isGone({ status: 404 })).toBe(true)
    expect(isGone({ status: 409 })).toBe(false)
    expect(isGone({ status: 0 })).toBe(false)
    expect(isGone(undefined)).toBe(false)
    expect(VENDOR_GONE).toBe('This vendor deleted their account.')
  })
})

describe('an animated list', () => {
  const keyOf = (row) => row.id
  const rows = (...ids) => ids.map((id) => ({ id }))
  const phases = (shown) => shown.map((item) => `${item.key}:${item.phase}`)

  it('starts with its rows, or the empty message, already shown', () => {
    expect(phases(firstShown(rows('a', 'b'), keyOf))).toEqual(['a:shown', 'b:shown'])
    expect(phases(firstShown([], keyOf))).toEqual([`${EMPTY_KEY}:shown`])
    expect(firstShown([], keyOf, false)).toEqual([])
  })

  it('grows new rows in and keeps a row that left where it was until it has closed', () => {
    const shown = firstShown(rows('a', 'b', 'c'), keyOf)
    expect(phases(nextShown(shown, rows('x', 'a', 'c'), keyOf))).toEqual(['x:enter', 'a:shown', 'b:leave', 'c:shown'])
    expect(phases(nextShown(shown, rows('b', 'c'), keyOf))).toEqual(['a:leave', 'b:shown', 'c:shown'])
  })

  it('opens a closing row again when it comes back', () => {
    const closing = nextShown(firstShown(rows('a', 'b'), keyOf), rows('a'), keyOf)
    expect(phases(nextShown(closing, rows('a', 'b'), keyOf))).toEqual(['a:shown', 'b:enter'])
  })

  it('closes the empty message while the first rows grow in', () => {
    const empty = firstShown([], keyOf)
    const swapping = nextShown(empty, rows('a'), keyOf)
    expect(phases(swapping)).toEqual([`${EMPTY_KEY}:leave`, 'a:enter'])
    expect(phases(nextShown(swapping.slice(1), rows('a'), keyOf))).toEqual(['a:enter'])
  })

  it('grows the empty message while the last rows close', () => {
    const swapping = nextShown(firstShown(rows('a'), keyOf), [], keyOf)
    expect(phases(swapping)).toEqual([`${EMPTY_KEY}:enter`, 'a:leave'])
    expect(phases(nextShown(swapping.slice(0, 1), [], keyOf))).toEqual([`${EMPTY_KEY}:enter`])
    expect(phases(nextShown(firstShown(rows('a'), keyOf), [], keyOf, false))).toEqual(['a:leave'])
  })

  it('keeps each row up to date', () => {
    const shown = firstShown([{ id: 'a', name: 'Old' }], keyOf)
    expect(nextShown(shown, [{ id: 'a', name: 'New' }], keyOf)[0].value.name).toBe('New')
  })
})
