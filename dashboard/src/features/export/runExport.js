import { apiRequest } from '../../core/api/client'
import { listPath, plural } from '../moderation/moderation'
import { exportFileName } from './csv'

const PAGE_NAMES = { overview: 'Overview', users: 'Users', reports: 'Reports' }
const CSV_TYPE = 'text/csv;charset=utf-8'
const NOUNS = { users: 'account', reports: 'report' }

async function loadLogo() {
  const response = await fetch('/mark.png')
  if (!response.ok) throw new Error('Couldn\'t load the SaveSpoon logo. Try again.')
  return new Uint8Array(await response.arrayBuffer())
}

export function saveFile(file) {
  const url = URL.createObjectURL(file)
  const link = document.createElement('a')
  link.href = url
  link.download = file.name
  document.body.append(link)
  link.click()
  link.remove()
  setTimeout(() => URL.revokeObjectURL(url), 1000)
}

// On a phone a download link opens the file over the dashboard (iPhone), so a phone gets a second
// tap that hands the file to the share sheet, or opens it in a new tab where there is no share sheet
// (it needs HTTPS, so not on a local network address).
export function isPhone(coarse = window.matchMedia?.('(pointer: coarse)').matches) {
  return Boolean(coarse)
}

export function canShareFile(file, nav = navigator) {
  return Boolean(nav.share && nav.canShare?.({ files: [file] }))
}

export async function saveOnPhone(file, nav = navigator) {
  if (!canShareFile(file, nav)) {
    const url = URL.createObjectURL(file)
    if (!window.open(url, '_blank')) saveFile(file)
    setTimeout(() => URL.revokeObjectURL(url), 60000)
    return
  }
  try {
    await nav.share({ files: [file], title: file.name })
  } catch (err) {
    if (err?.name !== 'AbortError') throw new Error('Couldn\'t open the share sheet. Try again.', { cause: err })
  }
}

async function readData(page, filters, token) {
  if (page === 'overview') {
    const [data, latest] = await Promise.all([
      apiRequest(`/api/admin/overview?range=${filters.range}`, { token }),
      apiRequest('/api/admin/summary', { token }),
    ])
    return { data, summary: latest.latest ?? null, count: null, truncated: false }
  }
  const path = listPath(`/api/admin/${page}/export`, filters)
  const found = await apiRequest(path, { token })
  return { rows: found[page], count: found.total, truncated: found.truncated }
}

// The PDF code and its library load only when a PDF is asked for, and the Chinese font only when
// the export has Chinese text.
async function pdfBlob(page, found, filters, preparedBy, generatedAt) {
  const [kit, builders, logo] = await Promise.all([
    import('./pdfKit'),
    page === 'overview' ? import('./overviewPdf') : import('./tablePdf'),
    loadLogo(),
  ])
  const needsFont = kit.needsWideFont([JSON.stringify(found.data ?? found.rows), JSON.stringify(found.summary ?? ''), preparedBy])
  const font = needsFont ? await (await import('./font')).loadWideFont() : null
  const shared = { preparedBy, generatedAt, logo, font, filters }
  const doc = page === 'overview'
    ? builders.buildOverviewPdf({ ...shared, data: found.data, summary: found.summary })
    : page === 'users'
      ? builders.buildUsersPdf({ ...shared, users: found.rows })
      : builders.buildReportsPdf({ ...shared, reports: found.rows })
  return doc.output('blob')
}

async function csvBlob(page, found, generatedAt) {
  const files = await import('./csvFiles')
  const text = page === 'overview'
    ? files.overviewCsv(found.data, found.summary, generatedAt)
    : page === 'users' ? files.usersCsv(found.rows) : files.reportsCsv(found.rows)
  return new Blob([text], { type: CSV_TYPE })
}

export async function makeExport({ page, format, filters, token, preparedBy }) {
  const found = await readData(page, filters, token)
  const generatedAt = new Date()
  const blob = format === 'pdf'
    ? await pdfBlob(page, found, filters, preparedBy, generatedAt)
    : await csvBlob(page, found, generatedAt)
  const fileName = exportFileName(PAGE_NAMES[page], format, generatedAt)
  return { file: new File([blob], fileName, { type: blob.type }), fileName, count: found.count, truncated: found.truncated }
}

export function doneText(page, { fileName, count, truncated }, { ready = false } = {}) {
  const what = count === null || count === undefined ? '' : ` with ${plural(count, NOUNS[page])}`
  const cut = truncated ? ` Only the newest ${plural(count, NOUNS[page])} fit in one file; narrow the filters to get the rest.` : ''
  return ready ? `${fileName}${what}.${cut}` : `Downloaded ${fileName}${what}.${cut}`
}
