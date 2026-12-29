const FONT_URL = '/fonts/noto-sans-sc.ttf'

let loading = null

function toBase64(buffer) {
  const bytes = new Uint8Array(buffer)
  let binary = ''
  for (let start = 0; start < bytes.length; start += 0x8000) {
    binary += String.fromCharCode(...bytes.subarray(start, start + 0x8000))
  }
  return btoa(binary)
}

// The Chinese font is about 2 MB, so it loads only for an export that needs it, once per visit.
export function loadWideFont() {
  loading ??= fetch(FONT_URL)
    .then((response) => {
      if (!response.ok) throw new Error('Couldn\'t load the font for Chinese text.')
      return response.arrayBuffer()
    })
    .then((buffer) => ({ file: 'noto-sans-sc.ttf', name: 'NotoSansSC', data: toBase64(buffer) }))
    .catch((error) => {
      loading = null
      throw error
    })
  return loading
}
