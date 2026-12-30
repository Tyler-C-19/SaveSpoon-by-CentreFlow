const zlib = require('zlib');

const SIGNATURE = Buffer.from([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]);
// The parts that draw the picture. Everything else (text, dates, camera details) is left out.
const KEPT = new Set([
  'IHDR', 'PLTE', 'IDAT', 'IEND', 'tRNS', 'gAMA', 'cHRM', 'sRGB', 'iCCP', 'cICP', 'sBIT', 'bKGD', 'pHYs',
  'acTL', 'fcTL', 'fdAT',
]);
const ORIENTATION_TAG = 0x0112;

// Which way up the photo was taken (1 to 8), or 1 when the camera details don't say.
function orientationOf(exif) {
  try {
    const little = exif.toString('latin1', 0, 2) === 'II';
    const u16 = (at) => (little ? exif.readUInt16LE(at) : exif.readUInt16BE(at));
    const start = little ? exif.readUInt32LE(4) : exif.readUInt32BE(4);
    for (let i = 0; i < u16(start); i += 1) {
      const entry = start + 2 + i * 12;
      if (u16(entry) === ORIENTATION_TAG) {
        const value = u16(entry + 8);
        return value >= 1 && value <= 8 ? value : 1;
      }
    }
  } catch {
    return 1;
  }
  return 1;
}

function orientationChunk(value) {
  const body = Buffer.from(`eXIfMM\0*\0\0\0\x08\0\x01\x01\x12\0\x03\0\0\0\x01\0${String.fromCharCode(value)}\0\0\0\0\0\0`, 'latin1');
  const chunk = Buffer.alloc(body.length + 8);
  chunk.writeUInt32BE(body.length - 4, 0);
  body.copy(chunk, 4);
  chunk.writeUInt32BE(zlib.crc32(body), body.length + 4);
  return chunk;
}

// Removes the hidden details from a PNG, such as where the photo was taken, but keeps which way up it goes.
// Cloudinary copies them into the PNG as text, even when told to remove them. Other files come back unchanged.
function cleanPng(buffer) {
  if (!buffer.subarray(0, 8).equals(SIGNATURE)) return buffer;
  const parts = [SIGNATURE];
  let at = 8;
  while (at + 12 <= buffer.length) {
    const end = at + 12 + buffer.readUInt32BE(at);
    if (end > buffer.length) break;
    const type = buffer.toString('latin1', at + 4, at + 8);
    if (KEPT.has(type)) parts.push(buffer.subarray(at, end));
    if (type === 'eXIf') {
      const orientation = orientationOf(buffer.subarray(at + 8, end - 4));
      if (orientation !== 1) parts.splice(2, 0, orientationChunk(orientation));
    }
    if (type === 'IEND') break;
    at = end;
  }
  return Buffer.concat(parts);
}

module.exports = { cleanPng };
