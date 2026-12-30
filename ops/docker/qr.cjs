'use strict';
const fs = require('node:fs');
const path = require('node:path');
const zlib = require('node:zlib');

// ISO/IEC 18004 EC Level M (indicator bits: 00), Versions 1..10
const VERSION_SPECS = [
  null,
  { ec: 10, blocks: [[1, 16]], align: [] },
  { ec: 16, blocks: [[1, 28]], align: [6, 18] },
  { ec: 26, blocks: [[1, 44]], align: [6, 22] },
  { ec: 18, blocks: [[2, 32]], align: [6, 26] },
  { ec: 24, blocks: [[2, 43]], align: [6, 30] },
  { ec: 16, blocks: [[4, 27]], align: [6, 34] },
  { ec: 18, blocks: [[4, 31]], align: [6, 22, 38] },
  { ec: 22, blocks: [[2, 38], [2, 39]], align: [6, 24, 42] },
  { ec: 22, blocks: [[3, 36], [2, 37]], align: [6, 26, 46] },
  { ec: 26, blocks: [[4, 43], [1, 44]], align: [6, 28, 50] },
];

// GF(256) lookup tables using primitive polynomial x^8 + x^4 + x^3 + x^2 + 1 (0x11D)
const GF_EXP = new Uint8Array(512);
const GF_LOG = new Uint8Array(256);
(() => {
  let x = 1;
  for (let i = 0; i < 255; i++) {
    GF_EXP[i] = x;
    GF_LOG[x] = i;
    x <<= 1;
    if (x & 0x100) x ^= 0x11d;
  }
  for (let i = 255; i < 512; i++) GF_EXP[i] = GF_EXP[i - 255];
})();

function gfMul(a, b) {
  if (a === 0 || b === 0) return 0;
  return GF_EXP[GF_LOG[a] + GF_LOG[b]];
}

function rsGeneratorPoly(degree) {
  let poly = new Uint8Array([1]);
  for (let i = 0; i < degree; i++) {
    const next = new Uint8Array(poly.length + 1);
    const factor = GF_EXP[i];
    for (let j = 0; j < poly.length; j++) {
      next[j] ^= poly[j];
      next[j + 1] ^= gfMul(poly[j], factor);
    }
    poly = next;
  }
  return poly;
}

function rsRemainder(data, ecCount) {
  const gen = rsGeneratorPoly(ecCount);
  const rem = new Uint8Array(ecCount);
  for (let i = 0; i < data.length; i++) {
    const factor = data[i] ^ rem[0];
    rem.copyWithin(0, 1);
    rem[ecCount - 1] = 0;
    if (factor !== 0) {
      for (let j = 0; j < ecCount; j++) {
        rem[j] ^= gfMul(gen[j + 1], factor);
      }
    }
  }
  return rem;
}

function totalDataBytes(spec) {
  let sum = 0;
  for (const [count, size] of spec.blocks) sum += count * size;
  return sum;
}

function chooseVersion(byteLen) {
  for (let v = 1; v < VERSION_SPECS.length; v++) {
    const countBits = v <= 9 ? 8 : 16;
    const capBits = totalDataBytes(VERSION_SPECS[v]) * 8;
    if (4 + countBits + byteLen * 8 <= capBits) return v;
  }
  throw new Error(`Input too long for QR versions 1-10 EC-M (${byteLen} bytes)`);
}

function buildCodewords(bytes, version) {
  const spec = VERSION_SPECS[version];
  const dataCap = totalDataBytes(spec);
  const bits = [];
  const pushBits = (value, len) => {
    for (let i = len - 1; i >= 0; i--) bits.push((value >>> i) & 1);
  };

  // Byte mode indicator (0100) + character count indicator
  pushBits(0b0100, 4);
  pushBits(bytes.length, version <= 9 ? 8 : 16);
  for (const b of bytes) pushBits(b, 8);

  // Terminator (up to 4 zero bits)
  const capBits = dataCap * 8;
  const term = Math.min(4, capBits - bits.length);
  pushBits(0, term);

  // Byte alignment
  while (bits.length % 8 !== 0) bits.push(0);

  const data = new Uint8Array(dataCap);
  let idx = 0;
  for (let i = 0; i < bits.length; i += 8) {
    let val = 0;
    for (let j = 0; j < 8; j++) val = (val << 1) | bits[i + j];
    data[idx++] = val;
  }
  const padBytes = [0xec, 0x11];
  let padIdx = 0;
  while (idx < dataCap) {
    data[idx++] = padBytes[padIdx];
    padIdx ^= 1;
  }

  // Split into RS blocks
  const dataBlocks = [];
  const ecBlocks = [];
  let offset = 0;
  let maxDataLen = 0;
  for (const [count, size] of spec.blocks) {
    for (let i = 0; i < count; i++) {
      const slice = data.subarray(offset, offset + size);
      offset += size;
      dataBlocks.push(slice);
      ecBlocks.push(rsRemainder(slice, spec.ec));
      if (size > maxDataLen) maxDataLen = size;
    }
  }

  // Interleave data codewords, then EC codewords
  const out = [];
  for (let i = 0; i < maxDataLen; i++) {
    for (const blk of dataBlocks) {
      if (i < blk.length) out.push(blk[i]);
    }
  }
  for (let i = 0; i < spec.ec; i++) {
    for (const ec of ecBlocks) out.push(ec[i]);
  }
  return out;
}

function bchRemainder(value, degree, poly) {
  let rem = value << degree;
  while (Math.floor(Math.log2(rem)) >= degree && rem !== 0) {
    const shift = Math.floor(Math.log2(rem)) - degree;
    rem ^= poly << shift;
  }
  return rem;
}

function formatBits(mask) {
  // EC Level M = 00
  const data = (0b00 << 3) | mask;
  const rem = bchRemainder(data, 10, 0x537);
  return ((data << 10) | rem) ^ 0x5412;
}

function versionBits(version) {
  return (version << 12) | bchRemainder(version, 12, 0x1f25);
}

function createMatrix(size) {
  return {
    size,
    modules: Array.from({ length: size }, () => new Uint8Array(size)),
    isFunc: Array.from({ length: size }, () => new Uint8Array(size)),
  };
}

function setFunc(mat, r, c, dark) {
  mat.modules[r][c] = dark ? 1 : 0;
  mat.isFunc[r][c] = 1;
}

function drawFinder(mat, top, left) {
  for (let dr = -1; dr <= 7; dr++) {
    for (let dc = -1; dc <= 7; dc++) {
      const r = top + dr;
      const c = left + dc;
      if (r < 0 || r >= mat.size || c < 0 || c >= mat.size) continue;
      const inOuter = dr >= 0 && dr <= 6 && dc >= 0 && dc <= 6;
      const isBorder = dr === 0 || dr === 6 || dc === 0 || dc === 6;
      const isCenter = dr >= 2 && dr <= 4 && dc >= 2 && dc <= 4;
      setFunc(mat, r, c, inOuter && (isBorder || isCenter));
    }
  }
}

function drawAlignment(mat, cr, cc) {
  for (let dr = -2; dr <= 2; dr++) {
    for (let dc = -2; dc <= 2; dc++) {
      const dist = Math.max(Math.abs(dr), Math.abs(dc));
      setFunc(mat, cr + dr, cc + dc, dist !== 1);
    }
  }
}

function drawFormat(mat, mask) {
  const bits = formatBits(mask);
  const s = mat.size;
  const copy1 = [
    [8, 0], [8, 1], [8, 2], [8, 3], [8, 4], [8, 5], [8, 7], [8, 8],
    [7, 8], [5, 8], [4, 8], [3, 8], [2, 8], [1, 8], [0, 8],
  ];
  const copy2 = [
    [s - 1, 8], [s - 2, 8], [s - 3, 8], [s - 4, 8], [s - 5, 8], [s - 6, 8], [s - 7, 8],
    [8, s - 8], [8, s - 7], [8, s - 6], [8, s - 5], [8, s - 4], [8, s - 3], [8, s - 2], [8, s - 1],
  ];
  for (let i = 0; i < 15; i++) {
    const bit = (bits >>> (14 - i)) & 1;
    setFunc(mat, copy1[i][0], copy1[i][1], bit === 1);
    setFunc(mat, copy2[i][0], copy2[i][1], bit === 1);
  }
}

function drawVersion(mat, version) {
  if (version < 7) return;
  const bits = versionBits(version);
  const s = mat.size;
  for (let i = 0; i < 18; i++) {
    const dark = ((bits >>> i) & 1) === 1;
    const r = Math.floor(i / 3);
    const c = s - 11 + (i % 3);
    setFunc(mat, r, c, dark);
    setFunc(mat, c, r, dark);
  }
}

function placeData(mat, codewords) {
  const s = mat.size;
  let bitIdx = 0;
  const totalBits = codewords.length * 8;
  let upward = true;
  for (let col = s - 1; col >= 1; col -= 2) {
    if (col === 6) col--;
    for (let step = 0; step < s; step++) {
      const r = upward ? s - 1 - step : step;
      for (let dc = 0; dc < 2; dc++) {
        const c = col - dc;
        if (mat.isFunc[r][c]) continue;
        let bit = 0;
        if (bitIdx < totalBits) {
          bit = (codewords[bitIdx >>> 3] >>> (7 - (bitIdx & 7))) & 1;
          bitIdx++;
        }
        mat.modules[r][c] = bit;
      }
    }
    upward = !upward;
  }
}

function maskBit(mask, r, c) {
  switch (mask) {
    case 0: return (r + c) % 2 === 0;
    case 1: return r % 2 === 0;
    case 2: return c % 3 === 0;
    case 3: return (r + c) % 3 === 0;
    case 4: return (Math.floor(r / 2) + Math.floor(c / 3)) % 2 === 0;
    case 5: return ((r * c) % 2) + ((r * c) % 3) === 0;
    case 6: return (((r * c) % 2) + ((r * c) % 3)) % 2 === 0;
    case 7: return (((r + c) % 2) + ((r * c) % 3)) % 2 === 0;
    default: throw new Error(`Invalid mask: ${mask}`);
  }
}

function cloneMatrix(mat) {
  return {
    size: mat.size,
    modules: mat.modules.map((row) => new Uint8Array(row)),
    isFunc: mat.isFunc,
  };
}

function penaltyScore(modules) {
  const s = modules.length;
  let score = 0;

  // Rule 1: 5+ consecutive same-color modules in row or column
  for (let r = 0; r < s; r++) {
    let run = 1;
    for (let c = 1; c < s; c++) {
      if (modules[r][c] === modules[r][c - 1]) {
        run++;
      } else {
        if (run >= 5) score += 3 + (run - 5);
        run = 1;
      }
    }
    if (run >= 5) score += 3 + (run - 5);
  }
  for (let c = 0; c < s; c++) {
    let run = 1;
    for (let r = 1; r < s; r++) {
      if (modules[r][c] === modules[r - 1][c]) {
        run++;
      } else {
        if (run >= 5) score += 3 + (run - 5);
        run = 1;
      }
    }
    if (run >= 5) score += 3 + (run - 5);
  }

  // Rule 2: 2x2 blocks of same color
  for (let r = 0; r < s - 1; r++) {
    for (let c = 0; c < s - 1; c++) {
      const v = modules[r][c];
      if (
        modules[r][c + 1] === v &&
        modules[r + 1][c] === v &&
        modules[r + 1][c + 1] === v
      ) {
        score += 3;
      }
    }
  }

  // Rule 3: finder-like 1:1:3:1:1 patterns preceded or followed by 4 light modules
  const p1 = [1, 0, 1, 1, 1, 0, 1, 0, 0, 0, 0];
  const p2 = [0, 0, 0, 0, 1, 0, 1, 1, 1, 0, 1];
  const matchSeq = (arr, start, pat) => {
    for (let i = 0; i < 11; i++) if (arr[start + i] !== pat[i]) return false;
    return true;
  };
  for (let r = 0; r < s; r++) {
    for (let c = 0; c <= s - 11; c++) {
      if (matchSeq(modules[r], c, p1) || matchSeq(modules[r], c, p2)) score += 40;
    }
  }
  const colBuf = new Uint8Array(s);
  for (let c = 0; c < s; c++) {
    for (let r = 0; r < s; r++) colBuf[r] = modules[r][c];
    for (let r = 0; r <= s - 11; r++) {
      if (matchSeq(colBuf, r, p1) || matchSeq(colBuf, r, p2)) score += 40;
    }
  }

  // Rule 4: balance of dark vs light modules
  let dark = 0;
  for (let r = 0; r < s; r++) {
    for (let c = 0; c < s; c++) dark += modules[r][c];
  }
  const pct = (dark * 100) / (s * s);
  const k = Math.floor(Math.abs(pct - 50) / 5);
  score += k * 10;
  return score;
}

function encodeQr(text) {
  const bytes = Buffer.from(text, 'utf8');
  const version = chooseVersion(bytes.length);
  const size = version * 4 + 17;
  const spec = VERSION_SPECS[version];
  const base = createMatrix(size);

  drawFinder(base, 0, 0);
  drawFinder(base, 0, size - 7);
  drawFinder(base, size - 7, 0);

  for (let i = 8; i < size - 8; i++) {
    setFunc(base, 6, i, i % 2 === 0);
    setFunc(base, i, 6, i % 2 === 0);
  }

  for (const r of spec.align) {
    for (const c of spec.align) {
      const overlapsTL = r <= 8 && c <= 8;
      const overlapsTR = r <= 8 && c >= size - 8;
      const overlapsBL = r >= size - 8 && c <= 8;
      if (!overlapsTL && !overlapsTR && !overlapsBL) drawAlignment(base, r, c);
    }
  }

  // Dark module and reserved format info area
  setFunc(base, size - 8, 8, true);
  drawFormat(base, 0);
  drawVersion(base, version);

  const codewords = buildCodewords(bytes, version);
  placeData(base, codewords);

  let best = null;
  let bestScore = Infinity;
  for (let mask = 0; mask < 8; mask++) {
    const candidate = cloneMatrix(base);
    for (let r = 0; r < size; r++) {
      for (let c = 0; c < size; c++) {
        if (!candidate.isFunc[r][c] && maskBit(mask, r, c)) {
          candidate.modules[r][c] ^= 1;
        }
      }
    }
    drawFormat(candidate, mask);
    const s = penaltyScore(candidate.modules);
    if (s < bestScore) {
      bestScore = s;
      best = candidate;
    }
  }
  return { version, size, modules: best.modules };
}

// Minimal CRC32 + monochrome 8-bit grayscale PNG writer
const CRC_TABLE = (() => {
  const t = new Uint32Array(256);
  for (let i = 0; i < 256; i++) {
    let c = i;
    for (let k = 0; k < 8; k++) c = (c & 1) ? (0xedb88320 ^ (c >>> 1)) : (c >>> 1);
    t[i] = c >>> 0;
  }
  return t;
})();

function crc32(buf) {
  let c = 0xffffffff;
  for (let i = 0; i < buf.length; i++) c = CRC_TABLE[(c ^ buf[i]) & 0xff] ^ (c >>> 8);
  return (c ^ 0xffffffff) >>> 0;
}

function pngChunk(type, data) {
  const len = Buffer.alloc(4);
  len.writeUInt32BE(data.length, 0);
  const tag = Buffer.from(type, 'ascii');
  const body = Buffer.concat([tag, data]);
  const crc = Buffer.alloc(4);
  crc.writeUInt32BE(crc32(body), 0);
  return Buffer.concat([len, body, crc]);
}

function writeQrPng(modules, outPath, scale = 10, quiet = 4) {
  const modSize = modules.length;
  const totalMods = modSize + quiet * 2;
  const pxSize = totalMods * scale;
  const rowBytes = 1 + pxSize;
  const raw = Buffer.alloc(rowBytes * pxSize);

  for (let py = 0; py < pxSize; py++) {
    const my = Math.floor(py / scale) - quiet;
    const rowOff = py * rowBytes;
    raw[rowOff] = 0; // filter: None
    for (let px = 0; px < pxSize; px++) {
      const mx = Math.floor(px / scale) - quiet;
      const dark = my >= 0 && my < modSize && mx >= 0 && mx < modSize && modules[my][mx] === 1;
      raw[rowOff + 1 + px] = dark ? 0 : 255;
    }
  }

  const ihdr = Buffer.alloc(13);
  ihdr.writeUInt32BE(pxSize, 0);
  ihdr.writeUInt32BE(pxSize, 4);
  ihdr[8] = 8; // bit depth
  ihdr[9] = 0; // color type: grayscale
  ihdr[10] = 0;
  ihdr[11] = 0;
  ihdr[12] = 0;

  const sig = Buffer.from([137, 80, 78, 71, 13, 10, 26, 10]);
  const idat = zlib.deflateSync(raw, { level: 9 });
  const png = Buffer.concat([
    sig,
    pngChunk('IHDR', ihdr),
    pngChunk('IDAT', idat),
    pngChunk('IEND', Buffer.alloc(0)),
  ]);

  fs.mkdirSync(path.dirname(path.resolve(outPath)), { recursive: true });
  fs.writeFileSync(outPath, png);
}

function renderTerminal(modules, quietCols = 4, quietRows = 2) {
  const s = modules.length;
  const isDark = (r, c) => (r >= 0 && r < s && c >= 0 && c < s ? modules[r][c] === 1 : false);
  const lines = [];
  for (let r = -quietRows; r < s + quietRows; r += 2) {
    let line = '';
    for (let c = -quietCols; c < s + quietCols; c++) {
      const top = isDark(r, c);
      const bot = isDark(r + 1, c);
      if (top && bot) line += '\u2588';
      else if (top) line += '\u2580';
      else if (bot) line += '\u2584';
      else line += ' ';
    }
    lines.push(`\x1b[47m\x1b[30m${line}\x1b[0m`);
  }
  return lines.join('\n');
}

function parseArgs(argv) {
  const args = { text: null, png: null, scale: 10, noTerm: false };
  for (let i = 0; i < argv.length; i++) {
    const a = argv[i];
    if (a === '--png') args.png = argv[++i];
    else if (a === '--scale') args.scale = Number(argv[++i]);
    else if (a === '--no-term') args.noTerm = true;
    else if (!args.text) args.text = a;
    else throw new Error(`Unexpected argument: ${a}`);
  }
  if (!args.text) throw new Error('Usage: node qr.cjs <text> [--png <output.png>] [--scale <px>] [--no-term]');
  if (!Number.isInteger(args.scale) || args.scale < 1 || args.scale > 40) {
    throw new Error('Invalid --scale value (expected integer 1..40)');
  }
  return args;
}

if (require.main === module || !require.main) {
  const rawArgs = require.main === module ? process.argv.slice(2) : process.argv.slice(1);
  if (!require.main && rawArgs[0] === '-') rawArgs.shift();
  const args = parseArgs(rawArgs);
  const qr = encodeQr(args.text);
  if (args.png) writeQrPng(qr.modules, args.png, args.scale, 4);
  if (!args.noTerm) process.stdout.write(`${renderTerminal(qr.modules)}\n`);
} else {
  module.exports = { encodeQr, writeQrPng, renderTerminal };
}
