import { afterEach, expect, test, vi } from 'vitest'
import { loadWideFont } from './font'
import { makeExport } from './runExport'

const FONT = { name: 'Wide' }
const built = vi.hoisted(() => [])
vi.mock('./font', () => ({ loadWideFont: vi.fn(async () => FONT) }))
vi.mock('./tablePdf', () => ({
  buildUsersPdf: (options) => {
    built.push(options)
    return { output: () => new Blob(['pdf'], { type: 'application/pdf' }) }
  },
}))

afterEach(() => vi.unstubAllGlobals())

test('the Chinese font is loaded when only the name of the admin needs it', async () => {
  vi.stubGlobal('fetch', async () => ({ ok: true, status: 200, json: async () => ({ users: [], total: 0, truncated: false }), arrayBuffer: async () => new ArrayBuffer(1) }))
  const options = { page: 'users', format: 'pdf', filters: { role: 'all', status: 'all' }, token: 'token' }

  await makeExport({ ...options, preparedBy: 'Admin One' })
  expect(loadWideFont).not.toHaveBeenCalled()

  await makeExport({ ...options, preparedBy: '陈伟' })
  expect(built.at(-1)).toMatchObject({ preparedBy: '陈伟', font: FONT })
})
