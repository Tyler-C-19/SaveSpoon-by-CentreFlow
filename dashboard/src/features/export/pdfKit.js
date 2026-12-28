import { jsPDF } from 'jspdf'

export const COLORS = {
  primary: [27, 138, 58],
  deep: [15, 90, 36],
  brand: [40, 167, 69],
  pale: [232, 245, 234],
  paleLine: [205, 232, 211],
  text: [22, 38, 28],
  soft: [74, 90, 80],
  muted: [95, 110, 100],
  border: [230, 224, 210],
  ink: [14, 42, 28],
  inkSoft: [201, 218, 206],
  mint: [166, 255, 187],
  lime: [132, 219, 89],
  amber: [181, 71, 8],
  amberPale: [254, 240, 199],
  plum: [122, 46, 142],
  grey: [138, 150, 142],
  grid: [236, 231, 219],
  track: [244, 239, 227],
  stripe: [250, 248, 242],
  error: [180, 35, 24],
  white: [255, 255, 255],
}

export const MARGIN = 14
export const TOP = 36
export const BOTTOM = 24
export const CLASSIFICATION = 'CONFIDENTIAL · INTERNAL USE ONLY'
export const TIME_ZONE_TEXT = 'MYT (GMT+8)'
const SLOGAN = "Great food isn't wasted."
const TAG_HEIGHT = 8.5
const PT_TO_MM = 25.4 / 72
// Helvetica's capital letters are about 0.72 of the font size tall.
const capHeight = (size) => size * PT_TO_MM * 0.72

const stamp = new Intl.DateTimeFormat('en-GB', {
  day: 'numeric', month: 'short', year: 'numeric', hour: '2-digit', minute: '2-digit', hourCycle: 'h23', timeZone: 'Asia/Kuala_Lumpur',
})

export function stampText(date) {
  return stamp.format(date)
}

export function generatedText(date) {
  return `Generated ${stampText(date)} ${TIME_ZONE_TEXT}`
}

// Helvetica covers Western European text only; anything else is drawn in the embedded font.
const OUTSIDE_HELVETICA = /[^\n -ÿ–—‘’“”•…€™]/

export function needsWideFont(values) {
  return values.some((value) => typeof value === 'string' && OUTSIDE_HELVETICA.test(value))
}

function addWideFont(doc, font) {
  doc.addFileToVFS(font.file, font.data)
  doc.addFont(font.file, font.name, 'normal')
  const wide = (value) => (Array.isArray(value) ? value : [value]).some((line) => typeof line === 'string' && OUTSIDE_HELVETICA.test(line))
  const inFont = (value, draw) => {
    if (!wide(value)) return draw()
    const { fontName, fontStyle } = doc.getFont()
    doc.setFont(font.name, 'normal')
    try {
      return draw()
    } finally {
      doc.setFont(fontName, fontStyle)
    }
  }
  const { text, getTextWidth, splitTextToSize } = doc
  doc.text = (value, ...rest) => inFont(value, () => text.call(doc, value, ...rest))
  doc.getTextWidth = (value) => inFont(value, () => getTextWidth.call(doc, value))
  doc.splitTextToSize = (value, ...rest) => inFont(value, () => splitTextToSize.call(doc, value, ...rest))
  doc.wideFont = font.name
}

export function setText(doc, { size = 9, style = 'normal', color = COLORS.text } = {}) {
  doc.setFont('helvetica', style)
  doc.setFontSize(size)
  doc.setTextColor(...color)
}

export function coverDetails({ preparedBy, generatedAt, scope, records, order }) {
  return [
    ['Prepared by', preparedBy ? `${preparedBy}, SaveSpoon Admin` : 'SaveSpoon Admin'],
    ['Prepared for', 'SaveSpoon Admin Team'],
    ['Generated', `${stampText(generatedAt)} ${TIME_ZONE_TEXT}`],
    ['Showing', scope.join('\n')],
    ...(records ? [['Records', records]] : []),
    ...(order ? [['Order', order]] : []),
    ['Classification', 'Confidential, Internal Use Only'],
  ]
}

function drawHeader(doc, { title, scope, generatedAt, logo }, width) {
  if (logo) doc.addImage(logo, 'PNG', MARGIN, 10, 11, 11)
  const left = MARGIN + (logo ? 14 : 0)
  setText(doc, { size: 8, style: 'bold', color: COLORS.primary })
  doc.text('SaveSpoon Admin', left, 14.2)
  setText(doc, { size: 15, style: 'bold' })
  doc.text(title, left, 20.6)
  setText(doc, { size: 7.5, style: 'bold', color: COLORS.error })
  doc.text(CLASSIFICATION, width - MARGIN, 14.2, { align: 'right' })
  setText(doc, { size: 8, color: COLORS.muted })
  doc.text(generatedText(generatedAt), width - MARGIN, 20.6, { align: 'right' })
  setText(doc, { size: 8.5, color: COLORS.soft })
  doc.text(doc.splitTextToSize(scope.join(' · '), width - MARGIN * 2)[0], MARGIN, 27.4)
  doc.setDrawColor(...COLORS.border)
  doc.setLineWidth(0.3)
  doc.line(MARGIN, 30.5, width - MARGIN, 30.5)
}

function drawFooter(doc, { title, generatedAt }, page, pages, width, height) {
  doc.setDrawColor(...COLORS.border)
  doc.setLineWidth(0.3)
  doc.line(MARGIN, height - 18, width - MARGIN, height - 18)
  setText(doc, { size: 7, style: 'bold', color: COLORS.error })
  doc.text(CLASSIFICATION, MARGIN, height - 13.6)
  setText(doc, { size: 7, color: COLORS.muted })
  doc.text(
    `Contains personal data of SaveSpoon users, handled under the SaveSpoon Privacy Policy. Do not copy, forward or share it outside the SaveSpoon admin team, and delete it once it is no longer needed. SaveSpoon ${title}, ${stampText(generatedAt)} ${TIME_ZONE_TEXT}.`,
    MARGIN, height - 10.2, { maxWidth: width - MARGIN * 2, lineHeightFactor: 1.3 },
  )
  setText(doc, { size: 7.5, style: 'bold', color: COLORS.text })
  doc.text(`Page ${page} of ${pages}`, width - MARGIN, height - 13.6, { align: 'right' })
}

function drawCover(doc, cover, width, height) {
  doc.setFillColor(...COLORS.ink)
  doc.rect(0, 0, width, height * 0.46, 'F')
  if (cover.logo) doc.addImage(cover.logo, 'PNG', MARGIN + 4, 26, 18, 18)
  setText(doc, { size: 12, style: 'bold', color: COLORS.white })
  doc.text('SaveSpoon Admin', MARGIN + 26, 33.5)
  setText(doc, { size: 9.5, style: 'italic', color: COLORS.mint })
  doc.text(SLOGAN, MARGIN + 26, 39.8)

  const titleY = height * 0.46 - 44
  setText(doc, { size: 30, style: 'bold', color: COLORS.white })
  doc.text(cover.title, MARGIN + 4, titleY)
  setText(doc, { size: 11, color: COLORS.inkSoft })
  doc.text(cover.scope, MARGIN + 4, titleY + 10, { lineHeightFactor: 1.45 })

  setText(doc, { size: 8, style: 'bold', color: COLORS.white })
  const tagW = doc.getTextWidth(CLASSIFICATION) + 12
  const tagY = height * 0.46 - 18
  doc.setFillColor(...COLORS.error)
  doc.roundedRect(MARGIN + 4, tagY, tagW, TAG_HEIGHT, 1.6, 1.6, 'F')
  doc.text(CLASSIFICATION, MARGIN + 10, tagY + (TAG_HEIGHT + capHeight(8)) / 2)

  let y = height * 0.46 + 18
  setText(doc, { size: 8, style: 'bold', color: COLORS.primary })
  doc.text('REPORT DETAILS', MARGIN + 4, y)
  y += 7
  for (const [label, value] of cover.details) {
    setText(doc, { size: 9, color: COLORS.muted })
    doc.text(label, MARGIN + 4, y)
    setText(doc, { size: 9.5, color: COLORS.text })
    const lines = doc.splitTextToSize(value, width - MARGIN * 2 - 52)
    doc.text(lines, MARGIN + 48, y, { lineHeightFactor: 1.3 })
    y += Math.max(1, lines.length) * 4.6 + 2.6
  }

  y += 6
  setText(doc, { size: 8, style: 'bold', color: COLORS.primary })
  doc.text('CONTENTS', MARGIN + 4, y)
  y += 7
  const right = width - MARGIN - 4
  cover.contents.forEach(({ title, page }, index) => {
    setText(doc, { size: 9.5, style: 'bold', color: COLORS.deep })
    doc.text(`${index + 1}`, MARGIN + 4, y)
    setText(doc, { size: 9.5, color: COLORS.text })
    doc.text(title, MARGIN + 12, y)
    const from = MARGIN + 14 + doc.getTextWidth(title)
    const to = right - 8
    doc.setDrawColor(...COLORS.border)
    doc.setLineDashPattern([0.4, 1.2], 0)
    if (to > from) doc.line(from, y - 0.6, to, y - 0.6)
    doc.setLineDashPattern([], 0)
    setText(doc, { size: 9.5, style: 'bold', color: COLORS.deep })
    doc.text(String(page), right, y, { align: 'right' })
    doc.link(MARGIN + 4, y - 4.2, right - MARGIN - 4, 6, { pageNumber: page })
    y += 7
  })
}

// A report keeps a cursor (y) and adds a page when the next block doesn't fit. Page 1 is the cover,
// and the summary pages are portrait; table pages may be landscape.
export function createReport({ title, scope, generatedAt, logo, font, cover }) {
  const doc = new jsPDF({ unit: 'mm', format: 'a4', compress: true })
  if (font) addWideFont(doc, font)
  doc.setProperties({ title: `SaveSpoon ${title}`, subject: CLASSIFICATION, creator: 'SaveSpoon Admin' })
  // Viewers that follow it open with the bookmarks panel instead of page thumbnails.
  doc.setDisplayMode('fullwidth', 'continuous', 'UseOutlines')
  const size = () => ({ width: doc.internal.pageSize.getWidth(), height: doc.internal.pageSize.getHeight() })
  doc.addPage()
  const marks = []
  const report = {
    doc,
    y: TOP,
    left: MARGIN,
    width: size().width - MARGIN * 2,
    fits(height) {
      return report.y + height <= size().height - BOTTOM
    },
    ensure(height) {
      if (!report.fits(height)) report.newPage()
    },
    // Starts a contents entry and a bookmark at the current page.
    mark(title) {
      marks.push({ title, page: doc.getNumberOfPages() })
    },
    newPage(landscape = size().width > size().height) {
      doc.addPage('a4', landscape ? 'landscape' : 'portrait')
      report.y = TOP
      report.width = size().width - MARGIN * 2
    },
    finish() {
      const pages = doc.getNumberOfPages()
      for (let page = 1; page <= pages; page += 1) {
        doc.setPage(page)
        const { width, height } = size()
        if (page === 1) drawCover(doc, { ...cover, contents: marks, title, scope, logo }, width, height)
        else drawHeader(doc, { title, scope, generatedAt, logo }, width)
        drawFooter(doc, { title, generatedAt }, page, pages, width, height)
      }
      for (const entry of marks) doc.outline.add(null, entry.title, { pageNumber: entry.page })
      return doc
    },
  }
  return report
}

export function sectionTitle(doc, { x, y, eyebrow, title, caption }) {
  setText(doc, { size: 7, style: 'bold', color: COLORS.primary })
  doc.text(eyebrow.toUpperCase(), x, y + 3)
  setText(doc, { size: 11.5, style: 'bold' })
  doc.text(title, x, y + 8.4)
  if (!caption) return 11
  setText(doc, { size: 8, color: COLORS.muted })
  doc.text(caption, x, y + 12.8)
  return 16
}

export function card(doc, { x, y, w, h, fill = COLORS.white, stroke = COLORS.border }) {
  doc.setFillColor(...fill)
  if (stroke) doc.setDrawColor(...stroke)
  doc.setLineWidth(0.3)
  doc.roundedRect(x, y, w, h, 2.5, 2.5, stroke ? 'FD' : 'F')
}

// A row of figure tiles: [label, value, note].
export function figureTiles(report, items) {
  const { doc, left, width } = report
  const gap = 4
  const w = (width - gap * (items.length - 1)) / items.length
  const h = 24
  report.ensure(h)
  items.forEach(([label, value, note], index) => {
    const x = left + index * (w + gap)
    card(doc, { x, y: report.y, w, h })
    setText(doc, { size: 8, color: COLORS.muted })
    doc.text(label, x + 5, report.y + 7)
    setText(doc, { size: 16, style: 'bold' })
    doc.text(String(value), x + 5, report.y + 15.5)
    if (note) {
      setText(doc, { size: 7.5, color: COLORS.muted })
      doc.text(doc.splitTextToSize(note, w - 10)[0], x + 5, report.y + 20.5)
    }
  })
  report.y += h + gap
}

// Key findings as a bulleted card.
export function findingsCard(report, { title = 'Key Findings', points }) {
  const { doc, left, width } = report
  setText(doc, { size: 9 })
  const blocks = points.map((point) => doc.splitTextToSize(point, width - 18))
  const h = 18 + blocks.reduce((sum, lines) => sum + lines.length * 4.3 + 2.2, 0)
  report.ensure(h)
  card(doc, { x: left, y: report.y, w: width, h, fill: COLORS.pale, stroke: COLORS.paleLine })
  sectionTitle(doc, { x: left + 6, y: report.y + 3, eyebrow: 'Executive Summary', title })
  let y = report.y + 19
  for (const lines of blocks) {
    doc.setFillColor(...COLORS.primary)
    doc.circle(left + 7.5, y - 1.2, 0.9, 'F')
    setText(doc, { size: 9 })
    doc.text(lines, left + 11, y, { lineHeightFactor: 1.35 })
    y += lines.length * 4.3 + 2.2
  }
  report.y += h + 4
}

// Counts as labelled meters in a card: rows of { label, count, color }.
export function countsCard(doc, { x, y, w, eyebrow, title, rows, total }) {
  const h = 22 + rows.length * 8
  card(doc, { x, y, w, h })
  sectionTitle(doc, { x: x + 5, y: y + 3, eyebrow, title })
  const largest = Math.max(1, ...rows.map((row) => row.count))
  rows.forEach((row, index) => {
    const rowY = y + 19 + index * 8
    setText(doc, { size: 8 })
    doc.text(row.label, x + 5, rowY)
    setText(doc, { size: 8, style: 'bold' })
    const share = total ? ` (${Math.round((row.count / total) * 100)}%)` : ''
    doc.text(`${row.count}${share}`, x + w - 5, rowY, { align: 'right' })
    meter(doc, { x: x + 5, y: rowY + 1.6, w: w - 10, share: row.count / largest, color: row.color ?? COLORS.primary })
  })
  return h
}

export function countsRow(report, cards) {
  const gap = 4
  const w = (report.width - gap * (cards.length - 1)) / cards.length
  const h = Math.max(...cards.map((item) => 22 + item.rows.length * 8))
  report.ensure(h)
  cards.forEach((item, index) => countsCard(report.doc, { ...item, x: report.left + index * (w + gap), y: report.y, w }))
  report.y += h + gap
}

function niceStep(max, steps) {
  const raw = Math.max(1, max) / steps
  const power = 10 ** Math.floor(Math.log10(raw))
  const step = [1, 2, 5, 10].map((n) => n * power).find((n) => n >= raw)
  return Math.max(1, step)
}

// Shows about `most` labels, always the first and the last.
export function labelIndexes(count, most) {
  if (count <= most) return Array.from({ length: count }, (_, index) => index)
  const every = Math.ceil((count - 1) / (most - 1))
  const picked = []
  for (let index = 0; index < count - 1; index += every) picked.push(index)
  if (count - 1 - picked[picked.length - 1] < every / 2) picked.pop()
  picked.push(count - 1)
  return picked
}

export function barChart(doc, { x, y, w, h, points, color = COLORS.brand }) {
  const axis = 9
  const plotX = x + axis
  const plotW = w - axis
  const plotH = h - 7
  const max = Math.max(0, ...points.map((point) => point.value))
  const step = niceStep(max, 4)
  const top = Math.max(step, Math.ceil(max / step) * step)

  setText(doc, { size: 7, color: COLORS.muted })
  doc.setDrawColor(...COLORS.grid)
  doc.setLineWidth(0.25)
  for (let value = 0; value <= top; value += step) {
    const lineY = y + plotH - (value / top) * plotH
    doc.line(plotX, lineY, x + w, lineY)
    doc.text(String(value), plotX - 2, lineY + 1, { align: 'right' })
  }

  const slot = plotW / points.length
  const barW = Math.min(12, slot * 0.62)
  doc.setFillColor(...color)
  points.forEach((point, index) => {
    if (!point.value) return
    const barH = (point.value / top) * plotH
    const barX = plotX + slot * index + (slot - barW) / 2
    const radius = Math.min(1.2, barW / 2, barH / 2)
    doc.roundedRect(barX, y + plotH - barH, barW, barH, radius, radius, 'F')
    doc.rect(barX, y + plotH - Math.min(barH, radius), barW, Math.min(barH, radius), 'F')
  })

  setText(doc, { size: 7, color: COLORS.muted })
  for (const index of labelIndexes(points.length, Math.max(2, Math.floor(plotW / 16)))) {
    doc.text(points[index].label, plotX + slot * index + slot / 2, y + h - 1, { align: 'center' })
  }
}

// A filled line chart for the dark impact panel.
export function areaChart(doc, { x, y, w, h, values, color = COLORS.mint }) {
  if (values.length < 2) return
  const max = Math.max(1, ...values)
  const at = (value, index) => [x + (index / (values.length - 1)) * w, y + h - (value / max) * h]
  const points = values.map(at)
  const steps = points.slice(1).map(([px, py], index) => [px - points[index][0], py - points[index][1]])

  doc.saveGraphicsState()
  doc.setGState(new doc.GState({ opacity: 0.22 }))
  doc.setFillColor(...color)
  doc.lines([...steps, [0, y + h - points[points.length - 1][1]], [-w, 0]], points[0][0], points[0][1], [1, 1], 'F', true)
  doc.restoreGraphicsState()

  doc.setDrawColor(...color)
  doc.setLineWidth(0.6)
  doc.lines(steps, points[0][0], points[0][1], [1, 1], 'S', false)
}

export function meter(doc, { x, y, w, share, color }) {
  doc.setFillColor(...COLORS.track)
  doc.roundedRect(x, y, w, 2, 1, 1, 'F')
  if (share <= 0) return
  doc.setFillColor(...color)
  doc.roundedRect(x, y, Math.max(2, w * Math.min(1, share)), 2, 1, 1, 'F')
}
