const BOM = String.fromCharCode(0xfeff)
// A spreadsheet runs a cell that starts with one of these as a formula, full-width forms included.
const FORMULA_START = new RegExp(`^[=+\\-@\\t\\r${String.fromCharCode(0xff1d, 0xff0b, 0xff0d, 0xff20)}]`)
const NEEDS_QUOTES = /[",\r\n]/
const dayKey = new Intl.DateTimeFormat('en-CA', { timeZone: 'Asia/Kuala_Lumpur' })

export function csvCell(value) {
  if (value === null || value === undefined) return ''
  if (typeof value === 'number') return Number.isFinite(value) ? String(value) : ''
  let text = String(value)
  if (FORMULA_START.test(text)) text = `'${text}`
  return NEEDS_QUOTES.test(text) ? `"${text.replace(/"/g, '""')}"` : text
}

// UTF-8 with a byte order mark, so Excel reads Chinese and Malay names correctly.
export function toCsv(rows) {
  return `${BOM}${rows.map((row) => row.map(csvCell).join(',')).join('\r\n')}\r\n`
}

export function tableRows(columns, items) {
  return [columns.map((column) => column.heading), ...items.map((item) => columns.map((column) => column.value(item) ?? ''))]
}

// Titled tables one after another, a blank row between them.
export function sectionRows(sections) {
  return sections.flatMap(({ title, headings, rows }, index) => [
    ...(index ? [[]] : []),
    [title],
    headings,
    ...rows,
  ])
}

export function exportFileName(page, extension, date = new Date()) {
  return `SaveSpoon-${page}-${dayKey.format(date)}.${extension}`
}
