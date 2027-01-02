const { test } = require('node:test');
const assert = require('node:assert/strict');
const zlib = require('zlib');

const { cleanPng } = require('../src/services/cleanPng');

const SIGNATURE = Buffer.from([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]);

function chunk(type, data = Buffer.alloc(0)) {
  const body = Buffer.concat([Buffer.from(type, 'latin1'), Buffer.from(data)]);
  const out = Buffer.alloc(body.length + 8);
  out.writeUInt32BE(body.length - 4, 0);
  body.copy(out, 4);
  out.writeUInt32BE(zlib.crc32(body), body.length + 4);
  return out;
}

// Camera details with a direction, followed by a place name standing in for the location.
function cameraDetails(direction, little = false) {
  const head = Buffer.alloc(26);
  const u16 = (value, at) => (little ? head.writeUInt16LE(value, at) : head.writeUInt16BE(value, at));
  const u32 = (value, at) => (little ? head.writeUInt32LE(value, at) : head.writeUInt32BE(value, at));
  head.write(little ? 'II' : 'MM', 0, 'latin1');
  u16(42, 2);
  u32(8, 4);
  u16(1, 8);
  u16(0x0112, 10);
  u16(3, 12);
  u32(1, 14);
  u16(direction, 18);
  return Buffer.concat([head, Buffer.from('SECRET PLACE')]);
}

const HEADER = chunk('IHDR', [0, 0, 0, 1, 0, 0, 0, 1, 8, 2, 0, 0, 0]);
const PICTURE = chunk('IDAT', zlib.deflateSync(Buffer.from([0, 255, 0, 0])));
const END = chunk('IEND');
const png = (...extra) => Buffer.concat([SIGNATURE, HEADER, ...extra, PICTURE, END]);

test('text, dates, camera details and anything after the end are removed from a PNG', () => {
  const dirty = Buffer.concat([
    png(
      chunk('tEXt', Buffer.from('exif:GPSLatitude\0SECRET PLACE')),
      chunk('zTXt', Buffer.from('SECRET PLACE')),
      chunk('iTXt', Buffer.from('XML:com.adobe.xmp SECRET PLACE')),
      chunk('tIME', [7, 234, 1, 1, 1, 1, 1]),
      chunk('eXIf', cameraDetails(1))
    ),
    Buffer.from('SECRET PLACE'),
  ]);

  assert.deepEqual(cleanPng(dirty), png());
});

test('the parts that draw a PNG are kept as they are', () => {
  const drawn = png(chunk('gAMA', [0, 0, 177, 143]), chunk('pHYs', [0, 0, 11, 19, 0, 0, 11, 19, 1]), chunk('tRNS', [0, 0, 0, 0, 0, 0]));

  assert.deepEqual(cleanPng(drawn), drawn);
});

test('a sideways PNG still says which way up it goes, with no other camera details', () => {
  for (const little of [false, true]) {
    for (let direction = 2; direction <= 8; direction += 1) {
      const cleaned = cleanPng(png(chunk('eXIf', cameraDetails(direction, little))));

      assert.deepEqual(cleaned, png(chunk('eXIf', cameraDetails(direction).subarray(0, 26))));
    }
  }
});

test('unreadable camera details are removed', () => {
  for (const details of ['', 'MM', 'MM\0*\xff\xff\xff\xff', cameraDetails(0), cameraDetails(9)]) {
    assert.deepEqual(cleanPng(png(chunk('eXIf', Buffer.from(details, 'latin1')))), png());
  }
});

test('a cut-off PNG does not crash or pass on the cut-off part', () => {
  const cut = Buffer.concat([SIGNATURE, HEADER, chunk('tEXt', Buffer.from('SECRET PLACE')).subarray(0, 15)]);

  assert.deepEqual(cleanPng(cut), Buffer.concat([SIGNATURE, HEADER]));
});

test('other files are not changed', () => {
  const jpeg = Buffer.from([0xff, 0xd8, 0xff, 0xe0, 1, 2, 3]);

  assert.equal(cleanPng(jpeg), jpeg);
});
