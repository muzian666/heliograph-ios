#!/usr/bin/env node
// Interoperability with the iOS app, both ways, through real pictures of codes,
// using the web page's own code: its sender, its receiver, its QR encoder and decoder.
//
//   node tools/interop/web-interop.mjs <web project> make <dir>   the web sender draws every frame
//   node tools/interop/web-interop.mjs <web project> read <dir>   the web receiver reads what the iOS app drew
//
// Pictures are exchanged as raw RGBA (8 bytes of little-endian width and height,
// then the pixels) so that neither side needs a PNG decoder; a PNG is written too,
// to look at. `read` expects dir/manifest.json from tools/interop/main.swift.
import vm from 'node:vm';
import { pathToFileURL } from 'node:url';
import path from 'node:path';
import { mkdirSync, readFileSync, readdirSync, writeFileSync } from 'node:fs';
import { deflateSync } from 'node:zlib';

const [webRoot, mode, dir] = process.argv.slice(2);
if (!webRoot || !['make', 'read'].includes(mode) || !dir) {
  console.error('usage: web-interop.mjs <web project> make|read <dir>');
  process.exit(2);
}
const load = (rel) => import(pathToFileURL(path.join(webRoot, rel)).href);

const pass = (text) => console.log(`PASS ${text}`);
const fail = (text) => {
  console.error(`FAIL ${text}`);
  process.exitCode = 1;
};

// --- pictures ------------------------------------------------------------------------------

function rgbaToPng({ data, width, height }) {
  const crcTable = Array.from({ length: 256 }, (_, n) => {
    let c = n;
    for (let k = 0; k < 8; k += 1) c = c & 1 ? 0xedb88320 ^ (c >>> 1) : c >>> 1;
    return c >>> 0;
  });
  const crc32 = (bytes) => {
    let c = 0xffffffff;
    for (const b of bytes) c = crcTable[(c ^ b) & 0xff] ^ (c >>> 8);
    return (c ^ 0xffffffff) >>> 0;
  };
  const chunk = (type, body) => {
    const out = Buffer.alloc(12 + body.length);
    out.writeUInt32BE(body.length, 0);
    out.write(type, 4, 'ascii');
    body.copy(out, 8);
    out.writeUInt32BE(crc32(Buffer.concat([Buffer.from(type, 'ascii'), body])), 8 + body.length);
    return out;
  };
  const rows = Buffer.alloc((width * 4 + 1) * height);
  for (let y = 0; y < height; y += 1) {
    rows[y * (width * 4 + 1)] = 0; // no filter
    Buffer.from(data.buffer, data.byteOffset + y * width * 4, width * 4).copy(rows, y * (width * 4 + 1) + 1);
  }
  const ihdr = Buffer.alloc(13);
  ihdr.writeUInt32BE(width, 0);
  ihdr.writeUInt32BE(height, 4);
  ihdr[8] = 8; // bits
  ihdr[9] = 6; // RGBA
  return Buffer.concat([
    Buffer.from([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]),
    chunk('IHDR', ihdr),
    chunk('IDAT', deflateSync(rows)),
    chunk('IEND', Buffer.alloc(0)),
  ]);
}

function writePicture(raster, base) {
  const head = Buffer.alloc(8);
  head.writeUInt32LE(raster.width, 0);
  head.writeUInt32LE(raster.height, 4);
  writeFileSync(`${base}.rgba`, Buffer.concat([head, Buffer.from(raster.data)]));
  writeFileSync(`${base}.png`, rgbaToPng(raster));
}

function readPicture(base) {
  const raw = readFileSync(`${base}.rgba`);
  const width = raw.readUInt32LE(0);
  const height = raw.readUInt32LE(4);
  const data = new Uint8ClampedArray(raw.buffer, raw.byteOffset + 8, width * height * 4);
  return { data, width, height };
}

// --- the two directions -----------------------------------------------------------------------

if (mode === 'make') {
  const { SenderSession } = await load('web/assets/js/protocol/sender.js');
  const { buildMatrix } = await load('web/assets/js/qr/matrix.js');
  const { rasterize } = await load('web/assets/js/qr/raster.js');
  const { utf8Encode } = await load('web/assets/js/util/bytes.js');
  const text = '隔空传码 interop through a picture of a code. '.repeat(9);
  let state = 12345;
  const fileBytes = Uint8Array.from({ length: 2200 }, () => {
    state = (Math.imul(state, 1664525) + 1013904223) >>> 0;
    return (state >>> 24) & 0xff;
  });
  const specs = [
    { name: 'web-encrypted-text', kind: 'text', kindId: 1, fileName: '', bytes: utf8Encode(text), passphrase: 'MPFX-EKB3-VBW5-5HJX', version: 15, ecc: 'H' },
    { name: 'web-plain-text', kind: 'text', kindId: 1, fileName: '', bytes: utf8Encode(text), passphrase: null, version: 15, ecc: 'H' },
    { name: 'web-encrypted-file', kind: 'file', kindId: 2, fileName: '钱包地址-notes.bin', bytes: fileBytes, passphrase: 'correct horse battery staple', version: 20, ecc: 'M' },
    { name: 'web-legacy-form', kind: 'text', kindId: 1, fileName: '', bytes: utf8Encode('made with the first version'), passphrase: null, version: 10, ecc: 'Q' },
  ];
  const manifest = { transfers: [] };
  for (const spec of specs) {
    let session;
    if (spec.name === 'web-legacy-form') {
      // The first version of the page derived its key from the text exactly as typed (KDF id 01),
      // and showed the plain content hash (protocol version 01). Its frame is built here from the
      // specification with the page's own pieces.
      const { buildHeader, buildFrame, encodeFrameText, nonceForIndex, KDF_IDS } = await load('web/assets/js/protocol/frame.js');
      const { deriveKeyBytes, passwordBytes } = await load('web/assets/js/protocol/kdf.js');
      const { deriveIvPrefix, deriveNonceMask, buildIv, seal, sha256 } = await load('web/assets/js/protocol/cipher.js');
      const { encodeManifest, KIND } = await load('web/assets/js/protocol/message.js');
      const { frameCapacity } = await load('web/assets/js/qr/capacity.js');
      const { randomBytes } = await load('web/assets/js/util/bytes.js');
      const typed = 'Case-Matters-Here';
      const capacity = frameCapacity(spec.version, spec.ecc, { encrypted: true });
      const salt = randomBytes(16);
      const rawKey = await deriveKeyBytes(passwordBytes(typed, KDF_IDS.ARGON2ID_V1), salt);
      const key = await crypto.subtle.importKey('raw', rawKey, 'AES-GCM', false, ['encrypt']);
      const ivPrefix = await deriveIvPrefix(salt);
      const mask = await deriveNonceMask(key, ivPrefix);
      const frameNonce = nonceForIndex(0, mask);
      const plain = encodeManifest({ count: 1, kind: KIND.TEXT, nameBytes: new Uint8Array(0), size: spec.bytes.length, hash: await sha256(spec.bytes), lead: spec.bytes, plaintextLength: capacity.plaintextBytes });
      const header = buildHeader(salt, frameNonce, KDF_IDS.ARGON2ID_V1, 0x01);
      const cipher = await seal(key, buildIv(ivPrefix, frameNonce), header, plain);
      const frame = buildFrame(header, cipher, capacity.frameBytes);
      const folder = path.join(dir, spec.name);
      mkdirSync(folder, { recursive: true });
      writePicture(rasterize(buildMatrix(encodeFrameText(frame), spec.ecc), { scale: 6, quiet: 4 }), path.join(folder, '000'));
      manifest.transfers.push({ name: spec.name, kind: 'text', fileName: '', contentBase64: Buffer.from(spec.bytes).toString('base64'), passphrase: typed, version: spec.version, ecc: spec.ecc, checkHex: null });
      pass(`drew 1 frame of ${spec.name} (protocol version 1, KDF id 01)`);
      continue;
    }
    session = await SenderSession.create({ kind: spec.kindId, name: spec.fileName, bytes: spec.bytes, passphrase: spec.passphrase, version: spec.version, ecc: spec.ecc, allowUnencrypted: spec.passphrase === null });
    const folder = path.join(dir, spec.name);
    mkdirSync(folder, { recursive: true });
    for (let index = 0; index < session.count; index += 1) {
      const text = await session.frameText(index);
      writePicture(rasterize(buildMatrix(text, session.capacity.ecc), { scale: 6, quiet: 4 }), path.join(folder, String(index).padStart(3, '0')));
    }
    manifest.transfers.push({ name: spec.name, kind: spec.kind, fileName: session.name, contentBase64: Buffer.from(spec.bytes).toString('base64'), passphrase: spec.passphrase, version: spec.version, ecc: spec.ecc, checkHex: session.checkHex });
    pass(`drew ${session.count} frames of ${spec.name} (${session.checkHex})`);
    session.dispose();
  }
  writeFileSync(path.join(dir, 'manifest.json'), JSON.stringify(manifest, null, 2));
} else {
  const { ReceiverSession } = await load('web/assets/js/protocol/receiver.js');
  const { utf8Encode, hexToBytes } = await load('web/assets/js/util/bytes.js');
  const { checkCodeHex } = await load('web/assets/js/protocol/checkcode.js');
  // The vendored decoder is a script that puts itself on the global object, as it does on the page.
  vm.runInThisContext(readFileSync(path.join(webRoot, 'web/vendor/jsQR.js'), 'utf8'));
  const jsQR = globalThis.jsQR;
  const manifest = JSON.parse(readFileSync(path.join(dir, 'manifest.json'), 'utf8'));
  let failures = 0;
  for (const spec of manifest.transfers) {
    const folder = path.join(dir, spec.name);
    const files = readdirSync(folder).filter((f) => f.endsWith('.rgba')).sort();
    const texts = [];
    for (const file of files) {
      const { data, width, height } = readPicture(path.join(folder, file.replace(/\.rgba$/, '')));
      const result = jsQR(data, width, height, { inversionAttempts: 'dontInvert' });
      if (!result || !result.data) {
        fail(`${spec.name}: ${file} could not be read`);
        failures += 1;
        continue;
      }
      texts.push(result.data);
    }
    const receiver = new ReceiverSession();
    const items = [];
    receiver.on('complete', ({ item }) => items.push(item));
    // A missing passphrase (an omitted key, as the iOS side writes it) means the same as null: unencrypted.
    const encrypted = spec.passphrase !== null && spec.passphrase !== undefined;
    receiver.setPassphrase(encrypted ? spec.passphrase : null);
    for (const text of texts.slice().reverse()) await receiver.ingestText(text);
    const expected = new Uint8Array(Buffer.from(spec.contentBase64, 'base64'));
    if (items.length !== 1) {
      fail(`${spec.name}: received ${items.length} items, ${receiver.pending().length} pending`);
      failures += 1;
      continue;
    }
    const item = items[0];
    const same = item.bytes.length === expected.length && item.bytes.every((b, i) => b === expected[i]) && item.name === spec.fileName && item.encrypted === encrypted;
    if (!same) {
      fail(`${spec.name}: content, name or protection differs ('${item.name}' vs '${spec.fileName}', ${item.bytes.length} vs ${expected.length} bytes)`);
      failures += 1;
      continue;
    }
    // The check code the web page would show for this very transfer is the one the iOS sender shows.
    const shownHere = await checkCodeHex({ kind: item.kind, nameBytes: item.kind === 2 ? utf8Encode(item.name) : new Uint8Array(0), size: item.size, contentHash: hexToBytes(item.sha256) });
    const codeMatches = spec.checkHex === null || spec.checkHex === undefined ? 'n/a' : shownHere === spec.checkHex;
    if (codeMatches === false) {
      fail(`${spec.name}: check code differs between the two senders (${shownHere} vs ${spec.checkHex})`);
      failures += 1;
      continue;
    }
    pass(`${spec.name}: ${texts.length} frames, ${expected.length} bytes, name '${item.name}', check ${shownHere.slice(0, 8)}…${shownHere.slice(-8)}`);
    receiver.dispose();
  }
  process.exitCode = failures === 0 ? 0 : 1;
}
