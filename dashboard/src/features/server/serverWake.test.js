import { describe, expect, test } from 'vitest'
import {
  HEARTBEAT_MS, HEARTBEAT_TIMEOUT_MS, IDLE_MS, RELOAD_GAP_MS, WAKE_LIMIT_MS, isIdle, reloadDelay, shouldHeartbeat,
  waitForServer, wakeStage,
} from './serverWake'
import { databaseText, formatDuration } from './statusFormat'

function fakeClock() {
  let time = 0
  return {
    now: () => time,
    sleep: async (ms) => {
      time += ms
    },
    advance: (ms) => {
      time += ms
    },
  }
}

describe('wake stage', () => {
  test('the waking message shows after about 6 seconds without a reply', () => {
    expect(wakeStage({ result: null, elapsedMs: 5000 })).toBe('checking')
    expect(wakeStage({ result: null, elapsedMs: 6000 })).toBe('waking')
    expect(wakeStage({ result: 'awake', elapsedMs: 30000 })).toBe('awake')
    expect(wakeStage({ result: 'failed', elapsedMs: WAKE_LIMIT_MS })).toBe('failed')
  })
})

describe('waiting for the server', () => {
  test('a quick reply ends the wait', async () => {
    const clock = fakeClock()
    const ping = async () => true
    expect(await waitForServer({ ping, ...clock })).toBe(true)
  })

  test('quick failures are retried until the server answers', async () => {
    const clock = fakeClock()
    let calls = 0
    const ping = async () => {
      calls += 1
      if (calls < 4) throw new Error('offline')
      return true
    }
    expect(await waitForServer({ ping, ...clock })).toBe(true)
    expect(calls).toBe(4)
    expect(clock.now()).toBe(15000)
  })

  test('the wait gives up after 75 seconds', async () => {
    const clock = fakeClock()
    const limits = []
    const ping = async (remaining) => {
      limits.push(remaining)
      clock.advance(20000)
      return false
    }
    expect(await waitForServer({ ping, ...clock })).toBe(false)
    expect(clock.now()).toBeLessThanOrEqual(WAKE_LIMIT_MS + 20000)
    expect(limits[0]).toBe(WAKE_LIMIT_MS)
    expect(limits.every((limit) => limit > 0)).toBe(true)
  })

  test('the server counts as idle after 14 minutes', () => {
    expect(isIdle(null, IDLE_MS)).toBe(false)
    expect(isIdle(0, IDLE_MS - 1)).toBe(false)
    expect(isIdle(0, IDLE_MS)).toBe(true)
  })

  test('the quiet check runs every 10 s and each one ends before the next starts', () => {
    expect(HEARTBEAT_MS).toBe(10000)
    expect(HEARTBEAT_TIMEOUT_MS).toBeLessThan(HEARTBEAT_MS)
  })

  test('the quiet check runs while Online and visible, with no mouse or key use needed', () => {
    const base = { visible: true, stage: 'awake', lastAwakeAt: 0, now: 60000 }
    expect(shouldHeartbeat(base)).toBe(true)
    expect(shouldHeartbeat({ ...base, now: IDLE_MS - 1 })).toBe(true)
    expect(shouldHeartbeat({ ...base, visible: false })).toBe(false)
    expect(shouldHeartbeat({ ...base, stage: 'checking' })).toBe(false)
    expect(shouldHeartbeat({ ...base, stage: 'waking' })).toBe(false)
    expect(shouldHeartbeat({ ...base, stage: 'failed' })).toBe(false)
  })

  test('after a long idle spell the full wake check takes over from the quiet check', () => {
    expect(shouldHeartbeat({ visible: true, stage: 'awake', lastAwakeAt: 0, now: IDLE_MS })).toBe(false)
  })
})

describe('automatic reloads', () => {
  test('the first is almost immediate and later ones are kept apart', () => {
    expect(reloadDelay(null, 0)).toBe(500)
    expect(reloadDelay(1000, 2000)).toBe(RELOAD_GAP_MS - 1000)
    expect(reloadDelay(1000, 60000)).toBe(500)
  })
})

describe('status text', () => {
  test('durations are short and readable', () => {
    expect(formatDuration(42)).toBe('42 s')
    expect(formatDuration(600)).toBe('10 min')
    expect(formatDuration(3600)).toBe('1 h')
    expect(formatDuration(4320)).toBe('1 h 12 min')
    expect(formatDuration(90000)).toBe('1 d 1 h')
  })

  test('the database line shows its ping time', () => {
    expect(databaseText({ connected: true, pingMs: 42 })).toBe('Connected · 42 ms')
    expect(databaseText({ connected: false, pingMs: null })).toBe('Not connected')
  })
})
