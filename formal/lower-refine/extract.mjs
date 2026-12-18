#!/usr/bin/env node
// File I/O and ELF/entry location propose inputs to the Lean validator. This
// script does not certify native behavior; Lean decodes the quoted bytes again.
import { readFileSync, writeFileSync } from 'node:fs';
import { pathToFileURL } from 'node:url';

function check(ok, reason) { if (!ok) throw new Error(reason); }
function equalAt(image, at, bytes) {
  return at >= 0 && at + bytes.length <= image.length &&
    bytes.every((byte, i) => image[at + i] === byte);
}
function u(image, at, width) {
  check(at >= 0 && at + width <= image.length, 'truncated integer at ' + at);
  let value = 0n;
  for (let i = width - 1; i >= 0; i--) value = value * 256n + BigInt(image[at + i]);
  check(value <= BigInt(Number.MAX_SAFE_INTEGER), 'unrepresentable host offset at ' + at);
  return Number(value);
}
function signed32(image, at) { return image.readInt32LE(at); }
function relTarget(image, at, bytes, displacement) {
  return at + bytes + signed32(image, at + displacement);
}

// This decoder locates instruction boundaries only. Its output is untrusted:
// no disassembly result or mnemonic is imported into the proof.
export function decodeAt(image, start) {
  let at = start, rex = 0;
  if (image[at] >= 0x40 && image[at] <= 0x4f) rex = image[at++];
  const opcode = image[at++];
  const finish = (kind, extra = {}) => ({ at: start, size: at - start, kind, ...extra });
  if (opcode >= 0xb8 && opcode <= 0xbf) {
    const width = (rex & 8) ? 8 : 4;
    check(at + width <= image.length, 'truncated immediate');
    let value = 0n;
    for (let i = width - 1; i >= 0; i--) value = value * 256n + BigInt(image[at + i]);
    at += width;
    return finish('imm', { dst: opcode - 0xb8 + ((rex & 1) ? 8 : 0), value: String(value), width });
  }
  if (!rex && opcode === 0x90) return finish('nop');
  if (!rex && opcode === 0xe9) {
    const target = relTarget(image, start, 5, 1); at += 4;
    return finish('jmp', { target });
  }
  let second;
  if (opcode === 0x0f) {
    second = image[at++];
    if (!rex && second >= 0x80 && second <= 0x8f) {
      const target = relTarget(image, start, 6, 2); at += 4;
      return finish('jcc', { condition: second & 15, target });
    }
  }
  const hasModrm = [0x89, 0x8b, 0x01, 0x29, 0x39, 0x85, 0x31, 0xf7].includes(opcode) ||
    (opcode === 0x0f && (second === 0xaf || second === 0xb6 || (second >= 0x90 && second <= 0x9f)));
  check(hasModrm, 'unsupported locator opcode at ' + start + ': ' + image.subarray(start, start + 10).toString('hex'));
  const modrm = image[at++], mode = modrm >> 6;
  const reg = ((modrm >> 3) & 7) + ((rex & 4) ? 8 : 0);
  const rm = (modrm & 7) + ((rex & 1) ? 8 : 0);
  if (mode !== 3) {
    check((opcode === 0x89 || opcode === 0x8b) && (rex & 8), 'only full-word frame loads/stores are located');
    check((rm & 7) === 5 && mode !== 0, 'only RBP-relative frame storage is located');
    let displacement;
    if (mode === 1) { displacement = image.readInt8(at); at++; }
    else if (mode === 2) { displacement = image.readInt32LE(at); at += 4; }
    else throw new Error('unsupported memory addressing');
    return finish(opcode === 0x89 ? 'store' : 'load', { reg, base: rm, displacement });
  }
  if (opcode === 0x89) return finish('mov', { dst: rm, src: reg, width: (rex & 8) ? 8 : 4 });
  if (opcode === 0x8b) return finish('mov', { dst: reg, src: rm, width: (rex & 8) ? 8 : 4 });
  const arithmetic = { 1: 'add', 41: 'sub', 57: 'cmp', 133: 'test', 49: 'xor' }[opcode];
  if (arithmetic) return finish(arithmetic, { dst: rm, src: reg, width: (rex & 8) ? 8 : 4 });
  if (opcode === 0xf7) {
    check((rex & 8) && ((modrm >> 3) & 7) === 4, 'only MUL is located from F7');
    return finish('mul', { src: rm });
  }
  if (second === 0xaf) return finish('imul', { dst: reg, src: rm, width: (rex & 8) ? 8 : 4 });
  if (second === 0xb6) return finish('movzx', { dst: reg, src: rm });
  return finish('setcc', { dst: rm, condition: second & 15 });
}

export function extract(image) {
  check(equalAt(image, 0, [0x7f, 0x45, 0x4c, 0x46, 2, 1, 1]), 'expected ELF64 little endian');
  check(u(image, 16, 2) === 2 && u(image, 18, 2) === 62, 'expected x86-64 ET_EXEC');
  const entry = u(image, 24, 8), ph = u(image, 32, 8);
  const phSize = u(image, 54, 2), phCount = u(image, 56, 2);
  check(phSize === 56 && ph + phCount * phSize <= image.length, 'invalid program headers');
  const segments = [];
  for (let i = 0; i < phCount; i++) {
    const at = ph + phSize * i;
    if (u(image, at, 4) !== 1) continue;
    const segment = { offset: u(image, at + 8, 8), address: u(image, at + 16, 8),
      fileSize: u(image, at + 32, 8), memorySize: u(image, at + 40, 8), flags: u(image, at + 4, 4) };
    check(segment.offset + segment.fileSize <= image.length, 'truncated load segment');
    segments.push(segment);
  }
  const matching = segments.filter(s => s.flags === 5 && s.address <= entry && entry < s.address + s.fileSize);
  check(matching.length === 1, 'entry must lie in one RX segment');
  const segment = matching[0], addressBias = segment.address - segment.offset;
  const entryFile = entry - addressBias, dispatch = entryFile + 0x168;
  check(equalAt(image, dispatch, [0x49, 0x8b, 0x64, 0x24, 0x30, 0xbd, 0, 0, 0, 0, 0xe8]) &&
    equalAt(image, dispatch + 15, [0x49, 0x89, 0x44, 0x24, 0x18]), 'unsupported startup contract: require unprofiled no-grant zero-argument scalar entry');
  const callee = relTarget(image, dispatch + 10, 5, 1);
  check(equalAt(image, callee, [0x49, 0x89, 0xe3, 0xb8]) &&
    equalAt(image, callee + 8, [0x49, 0x29, 0xc3, 0x0f, 0x82]) &&
    equalAt(image, callee + 17, [0x4d, 0x39, 0xeb, 0x0f, 0x83]), 'unrecognized stack guard');
  check(relTarget(image, callee + 11, 6, 2) === callee + 47 &&
    relTarget(image, callee + 20, 6, 2) === callee + 69, 'unexpected stack guard targets');
  check(equalAt(image, callee + 47, [0x41, 0xbe]) && equalAt(image, callee + 53, [0x41, 0xbf]) &&
    equalAt(image, callee + 59, [0xb8, 8, 0, 0, 0, 0xe9]), 'unrecognized stack-failure route');
  const trapFile = relTarget(image, callee + 64, 5, 1);
  check(trapFile >= segment.offset && trapFile < segment.offset + segment.fileSize, 'trap is not inside RX segment');
  const frame = callee + 69;
  check(equalAt(image, frame, [0x55, 0x48, 0x89, 0xe5, 0xb8]) &&
    equalAt(image, frame + 9, [0x48, 0x29, 0xc4]), 'unrecognized frame setup');
  const frameBytes = u(image, frame + 5, 4);
  check(u(image, callee + 4, 4) === frameBytes + 16, 'frame/guard extent mismatch');
  const start = frame + 12, limit = segment.offset + segment.fileSize, instructions = [];
  let stop = start;
  for (;;) {
    check(stop < limit, 'missing selected function epilogue');
    if (equalAt(image, stop, [0x48, 0x89, 0xec, 0x5d, 0xc3])) {
      instructions.push({ at: stop, size: 5, kind: 'return' }); stop += 5; break;
    }
    const instruction = decodeAt(image, stop);
    check(instruction.size > 0 && stop + instruction.size <= limit, 'truncated selected instruction');
    instructions.push(instruction); stop += instruction.size;
  }
  const boundaries = new Set(instructions.map(i => i.at));
  for (const ins of instructions) {
    if (!('target' in ins)) continue;
    check(boundaries.has(ins.target) || (ins.kind === 'jmp' && ins.target === trapFile),
      'branch target outside selected instruction boundaries: ' + ins.at + ' -> ' + ins.target);
  }
  check(trapFile < start || trapFile >= stop, 'trap overlaps selected function');
  return { entryContract: 'unprofiled-no-grant-zero-argument-scalar',
    entry, entryFile, dispatch, functionStart: callee, frameBytes, start, stop,
    nativeStart: start + addressBias, nativeStop: stop + addressBias,
    trapTarget: trapFile + addressBias, trapFile, trapOffset: trapFile - start, segments,
    bytes: [...image.subarray(start, stop)],
    instructions: instructions.map(i => ({ ...i, offset: i.at - start,
      ...('target' in i ? { targetOffset: i.target - start } : {}) })) };
}

export function guards(region) {
  const found = [], rows = region.instructions;
  for (let i = 0; i < rows.length - 4; i++) {
    const [j, line, file, code, tail] = rows.slice(i, i + 5);
    if (j.kind !== 'jcc' || line.kind !== 'imm' || line.dst !== 14 ||
      file.kind !== 'imm' || file.dst !== 15 || code.kind !== 'imm' || code.dst !== 0 ||
      tail.kind !== 'jmp' || tail.target !== region.trapFile || j.target !== tail.at + tail.size) continue;
    found.push({ jump: j, line, file, code, tail, previous: rows[i - 1] });
  }
  return found;
}

export function mutate(image, name) {
  const original = extract(image), result = Buffer.from(image), all = guards(original);
  const arithmetic = all.filter(g => g.code.value === '1');
  check(arithmetic.length > 0, 'no located arithmetic trap guard');
  let site, description;
  if (name === 'overflow-removed') {
    const guard = arithmetic[0]; site = guard.jump.at;
    result[site] = 0xe9;
    result.writeInt32LE(guard.jump.target - (site + 5), site + 1);
    result[site + 5] = 0x90;
    description = 'Conditional arithmetic guard replaced by an unconditional success jump and NOP';
  } else if (name === 'trap-dropped') {
    const guard = arithmetic[0]; site = guard.tail.at;
    result.writeInt32LE(guard.jump.target - (site + 5), site + 1);
    description = 'Arithmetic trap jump redirected to the normal continuation';
  } else if (name === 'wrong-target') {
    const guarded = new Set(all.map(g => g.jump.at));
    const target = original.instructions.at(-1).at;
    const branch = original.instructions.find(i => i.kind === 'jcc' && !guarded.has(i.at) && i.target !== target);
    check(branch, 'no ordinary conditional branch for wrong-target mutant');
    site = branch.at; result.writeInt32LE(target - (site + 6), site + 2);
    description = 'Ordinary conditional branch redirected to the return epilogue';
  } else if (['frame-clobber','stack-clobber','context-clobber','floor-clobber',
      'entry-rbx-clobber','entry-r14-clobber','entry-r15-clobber'].includes(name)) {
    const epilogue = original.instructions.at(-1);
    const branch = original.instructions.at(-2);
    check(branch.kind === 'jmp' && branch.size === 5 && branch.target === epilogue.at &&
      branch.at + branch.size === epilogue.at, 'expected final jump to immediate epilogue');
    site = branch.at;
    const changes = {
      'frame-clobber': [[0xbd,0,0,0,0], 'MOV EBP,0 destroys the return frame'],
      'stack-clobber': [[0xbc,0,0,0,0], 'MOV ESP,0 destroys the established stack'],
      'context-clobber': [[0x49,0x89,0xc4,0x90,0x90], 'MOV R12,RAX destroys the runtime context'],
      'floor-clobber': [[0x49,0x89,0xc5,0x90,0x90], 'MOV R13,RAX changes the runtime stack floor'],
      'entry-rbx-clobber': [[0xbb,0,0,0,0], 'MOV EBX,0 changes a value dead across the terminal entry call'],
      'entry-r14-clobber': [[0x49,0x89,0xc6,0x90,0x90], 'MOV R14,RAX changes a value dead on normal entry return'],
      'entry-r15-clobber': [[0x49,0x89,0xc7,0x90,0x90], 'MOV R15,RAX changes a value dead on normal entry return'],
    };
    const [replacement, meaning] = changes[name];
    result.set(replacement, site);
    description = 'Final jump replaced: ' + meaning;
  } else throw new Error('unknown mutant ' + name);
  check(!result.equals(image), 'mutant did not change image');
  const mutated = extract(result);
  return { image: result, metadata: { name, description, fileOffset: site,
    byteOffset: site - original.start, before: original.bytes, after: mutated.bytes,
    nativeStart: original.nativeStart, trapTarget: original.trapTarget } };
}

function lean(region) {
  return '-- Quoted from the supplied ELF; this file contains no certificate.\n' +
    'def basePC : Nat := ' + region.nativeStart + '\n' +
    'def trapPC : Nat := ' + region.trapTarget + '\n' +
    'def regionBytes : List (Fin 256) := [' + region.bytes.join(',') + ']\n';
}
function main(args) {
  if (args[0] === 'extract' && (args.length === 3 || args.length === 4)) {
    const region = extract(readFileSync(args[1]));
    writeFileSync(args[2], JSON.stringify(region, null, 2) + '\n');
    if (args[3]) writeFileSync(args[3], lean(region));
    console.log('selected entry: ELF [' + region.start + ',' + region.stop + '), ' + region.bytes.length + ' bytes, trap ' + region.trapTarget);
  } else if (args[0] === 'mutate' && args.length === 5) {
    const result = mutate(readFileSync(args[1]), args[3]);
    writeFileSync(args[2], result.image, { mode: 0o755 });
    writeFileSync(args[4], JSON.stringify(result.metadata, null, 2) + '\n');
    console.log(args[3] + ' at ELF ' + result.metadata.fileOffset + ': ' + result.metadata.description);
  } else throw new Error('usage: extract.mjs extract ELF JSON [LEAN] | mutate ELF OUTPUT NAME JSON');
}
if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  try { main(process.argv.slice(2)); }
  catch (error) { console.error(error.message); process.exitCode = 1; }
}
