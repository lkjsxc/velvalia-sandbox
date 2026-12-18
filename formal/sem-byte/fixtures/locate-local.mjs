// UNTRUSTED local capture helper for hand-authored SemByte fixtures.
// It is NOT Astra's production capture (formal/sem-byte/capture.mjs) and its
// output is never authoritative: the Lean binder re-checks every span,
// prologue, trap anchor and byte boundary, and the validator re-derives all
// semantics. Usage: node locate-local.mjs NAME FUNCTION_ID ELF
import {readFileSync} from 'node:fs';
import {createHash} from 'node:crypto';
const [name, functionId, path] = process.argv.slice(2);
const img = readFileSync(path);
const u = (a, w) => { let v = 0n; for (let i = w - 1; i >= 0; i--) v = v * 256n + BigInt(img[a + i]); return v; };
const entry = u(24, 8), ph = Number(u(32, 8)), n = Number(u(56, 2));
let seg = null;
for (let i = 0; i < n; i++) {
  const a = ph + 56 * i;
  if (u(a, 4) !== 1n) continue;
  const s = {off: u(a + 8, 8), addr: u(a + 16, 8), fs: u(a + 32, 8), fl: u(a + 4, 4)};
  if (s.fl === 5n && s.addr <= entry && entry < s.addr + s.fs) seg = s;
}
if (!seg) throw new Error('no RX segment holds the entry');
const bias = seg.addr - seg.off;
const fileOf = (va) => Number(va - bias);
const rel = (at, size, d) => at + size + img.readInt32LE(at + d);
const wrapper = rel(fileOf(entry) + 0x168 + 10, 5, 1);
let callee = null;
for (let a = wrapper + 81; a < wrapper + 400 && callee === null; a++) {
  if (img[a] === 0xe8) { const t = rel(a, 5, 1); if (t > Number(seg.off) && t < Number(seg.off + seg.fs)) callee = t; }
}
if (callee === null) throw new Error('no direct call in wrapper');
const body = callee + 81;
let stop = body;
while (!(img[stop] === 0x48 && img[stop + 1] === 0x89 && img[stop + 2] === 0xec && img[stop + 3] === 0x5d && img[stop + 4] === 0xc3)) stop++;
const fn = img.subarray(callee, stop + 5);
const trap = BigInt(rel(callee + 64, 5, 1)) + bias;
const sha = (b) => createHash('sha256').update(b).digest('hex');
console.log(['capture', name, functionId, seg.off, seg.addr, seg.fs, callee, fn.length, trap, sha(img), sha(fn)].join(' '));
console.log('bytes ' + Array.from(fn).map((b) => b.toString(16).padStart(2, '0')).join(''));
