#!/usr/bin/env node
// File/ELF location proposes inputs; the Lean validator independently decodes
// every quoted callee byte. Locator instructions never establish semantics.
import {readFileSync, writeFileSync} from 'node:fs';
import {pathToFileURL} from 'node:url';
import {decodeAt as scalarAt} from '../lower-refine/extract.mjs';

function check(ok, reason) { if (!ok) throw new Error(reason); }
function equalAt(image, at, bytes) {
  return Number.isSafeInteger(at) && at >= 0 && at + bytes.length <= image.length &&
    bytes.every((byte, i) => image[at + i] === byte);
}
function u(image, at, width) {
  check(Number.isSafeInteger(at) && at >= 0 && at + width <= image.length,
    'truncated ELF integer at ' + at);
  let value = 0n;
  for (let i = width - 1; i >= 0; i--) value = value * 256n + BigInt(image[at + i]);
  check(value <= BigInt(Number.MAX_SAFE_INTEGER), 'unrepresentable host offset at ' + at);
  return Number(value);
}
function relative(image, at, size, displacement) {
  check(at >= 0 && at + size <= image.length, 'truncated relative instruction');
  return at + size + image.readInt32LE(at + displacement);
}
function elf(image) {
  check(equalAt(image, 0, [0x7f,0x45,0x4c,0x46,2,1,1]),
    'expected ELF64 little endian');
  check(u(image,16,2) === 2 && u(image,18,2) === 62, 'expected x86-64 ET_EXEC');
  const entry = u(image,24,8), ph = u(image,32,8);
  const phSize = u(image,54,2), phCount = u(image,56,2);
  check(phSize === 56 && ph + phCount * phSize <= image.length,
    'invalid program headers');
  const segments = [];
  for (let i = 0; i < phCount; i++) {
    const at = ph + phSize * i;
    if (u(image,at,4) !== 1) continue;
    const segment = {offset:u(image,at+8,8), address:u(image,at+16,8),
      fileSize:u(image,at+32,8), memorySize:u(image,at+40,8), flags:u(image,at+4,4)};
    check(segment.offset + segment.fileSize <= image.length, 'truncated load segment');
    segments.push(segment);
  }
  const matching = segments.filter(s =>
    s.flags === 5 && s.address <= entry && entry < s.address + s.fileSize);
  check(matching.length === 1, 'entry must lie in exactly one RX segment');
  const segment = matching[0], addressBias = segment.address - segment.offset;
  const entryFile = entry - addressBias, dispatch = entryFile + 0x168;
  check(equalAt(image,dispatch,[0x49,0x8b,0x64,0x24,0x30,0xbd,0,0,0,0,0xe8]) &&
    equalAt(image,dispatch+15,[0x49,0x89,0x44,0x24,0x18]),
    'unsupported startup: require an unprofiled no-grant zero-argument scalar wrapper');
  return {entry,entryFile,dispatch,segment,segments,addressBias,
    wrapperStart:relative(image,dispatch+10,5,1)};
}
function frame(image, at, segment) {
  const limit = segment.offset + segment.fileSize;
  check(at >= segment.offset && at + 81 <= limit, 'selected prologue lies outside RX segment');
  check(equalAt(image,at,[0x49,0x89,0xe3,0xb8]) &&
    equalAt(image,at+8,[0x49,0x29,0xc3,0x0f,0x82]) &&
    equalAt(image,at+17,[0x4d,0x39,0xeb,0x0f,0x83]),
    'unrecognized selected stack guard');
  check(relative(image,at+11,6,2) === at+47 &&
    relative(image,at+20,6,2) === at+69, 'unexpected stack guard targets');
  check(equalAt(image,at+47,[0x41,0xbe]) &&
    equalAt(image,at+53,[0x41,0xbf]) &&
    equalAt(image,at+59,[0xb8,8,0,0,0,0xe9]), 'unrecognized stack-failure route');
  const trapFile = relative(image,at+64,5,1);
  check(trapFile >= segment.offset && trapFile < limit, 'trap lies outside RX segment');
  const setup = at+69;
  check(equalAt(image,setup,[0x55,0x48,0x89,0xe5,0xb8]) &&
    equalAt(image,setup+9,[0x48,0x29,0xc4]), 'unrecognized frame setup');
  const frameBytes = u(image,setup+5,4);
  check(u(image,at+4,4) === frameBytes+16, 'frame/guard extent mismatch');
  check(frameBytes % 16 === 0 && frameBytes <= 0x7fffffff,
    'invalid frame extent');
  return {functionStart:at,frameBytes,start:setup+12,trapFile};
}
function scan(image, region, segment, calls) {
  const limit = segment.offset + segment.fileSize, instructions = [];
  let stop = region.start;
  for (;;) {
    check(stop < limit, 'missing selected epilogue');
    if (equalAt(image,stop,[0x48,0x89,0xec,0x5d,0xc3])) {
      instructions.push({at:stop,size:5,kind:'return'});
      stop += 5;
      break;
    }
    let ins;
    if (calls && image[stop] === 0xe8) {
      ins = {at:stop,size:5,kind:'call',target:relative(image,stop,5,1)};
      check(ins.target >= segment.offset && ins.target < limit,
        'wrapper call target lies outside RX segment');
    } else {
      ins = scalarAt(image,stop);
    }
    check(ins.size > 0 && stop + ins.size <= limit, 'truncated selected instruction');
    instructions.push(ins);
    stop += ins.size;
  }
  const boundaries = new Set(instructions.map(i => i.at));
  for (const ins of instructions) {
    if (!('target' in ins) || ins.kind === 'call') continue;
    check(boundaries.has(ins.target) ||
      (ins.kind === 'jmp' && ins.target === region.trapFile),
      'branch target outside selected instruction boundaries: ' + ins.at + ' -> ' + ins.target);
  }
  check(region.trapFile < region.start || region.trapFile >= stop,
    'trap overlaps selected function');
  return {...region,stop,instructions};
}
const savedRegisters = [3,14,15];
const argumentRegisters = [7,6,2,1,8,9];
const allocatedRegisters = [8,9,10,7,6,3,14,15];
function savePrefix(instructions) {
  const saves = [];
  for (const ins of instructions) {
    if (ins.kind !== 'store' || ins.base !== 5 ||
        !savedRegisters.includes(ins.reg) || ins.displacement >= 0 ||
        saves.some(s => s.reg === ins.reg)) break;
    saves.push(ins);
  }
  return saves;
}
function restoreSuffix(instructions) {
  const restores = [];
  for (let i = instructions.length-2; i >= 0; i--) {
    const ins = instructions[i];
    if (ins.kind !== 'load' || ins.base !== 5 ||
        !savedRegisters.includes(ins.reg) || ins.displacement >= 0) break;
    restores.unshift(ins);
  }
  return restores;
}

/** Select the unique direct callee of the closed wrapper reached from ELF entry.
 *  There is no inferred function-name or compiler storage-map authority here.
 *  The caller separately pairs this unique call with the selected numeric IR call.
 */
export function extract(image) {
  check(Buffer.isBuffer(image), 'extract expects an ELF Buffer');
  const layout = elf(image);
  const wrapper = scan(image,frame(image,layout.wrapperStart,layout.segment),layout.segment,true);
  const calls = wrapper.instructions.filter(i => i.kind === 'call');
  check(calls.length === 1, 'wrapper must contain exactly one direct call');
  const call = calls[0];
  check(call.target < wrapper.functionStart || call.target >= wrapper.stop,
    'wrapper call must select a separate function');
  const selected = scan(image,frame(image,call.target,layout.segment),layout.segment,false);
  check(selected.trapFile === wrapper.trapFile, 'wrapper and callee disagree about trap target');
  check(selected.stop <= wrapper.functionStart || selected.functionStart >= wrapper.stop,
    'selected function overlaps wrapper');
  const {addressBias} = layout;
  const instructions = selected.instructions.map(i => ({...i,offset:i.at-selected.start,
    ...('target' in i ? {targetOffset:i.target-selected.start} : {})}));
  return {
    entryContract:'unprofiled-scalar-call-after-frame-setup',
    entry:layout.entry,entryFile:layout.entryFile,dispatch:layout.dispatch,
    functionStart:selected.functionStart,frameBytes:selected.frameBytes,
    start:selected.start,stop:selected.stop,
    nativeStart:selected.start+addressBias,nativeStop:selected.stop+addressBias,
    trapTarget:selected.trapFile+addressBias,trapFile:selected.trapFile,
    trapOffset:selected.trapFile-selected.start,segments:layout.segments,
    wrapper:{functionStart:wrapper.functionStart,frameBytes:wrapper.frameBytes,
      start:wrapper.start,stop:wrapper.stop,
      callFile:call.at,callNative:call.at+addressBias,
      calleeFile:call.target,calleeNative:call.target+addressBias},
    bytes:[...image.subarray(selected.start,selected.stop)],instructions,
    savedFrameSlots:savePrefix(instructions).map(i => ({register:i.reg,displacement:i.displacement,
      saveOffset:i.offset})),
    restoredFrameSlots:restoreSuffix(instructions).map(i => ({register:i.reg,
      displacement:i.displacement,restoreOffset:i.offset}))
  };
}
function written(ins) {
  if (['imm','mov','movzx','add','sub','imul','xor','setcc'].includes(ins.kind)) return [ins.dst];
  if (ins.kind === 'load') return [ins.reg];
  if (ins.kind === 'mul') return [0,2];
  return [];
}
function read(ins) {
  if (['mov','movzx'].includes(ins.kind)) return [ins.src];
  if (['add','sub','imul','xor','cmp','test'].includes(ins.kind)) return [ins.dst,ins.src];
  if (ins.kind === 'store') return [ins.reg,ins.base];
  if (ins.kind === 'load') return [ins.base];
  if (ins.kind === 'mul') return [0,ins.src];
  if (ins.kind === 'return') return [0];
  return [];
}
function usedBeforeWrite(rows, begin, end, reg) {
  for (let i = begin; i < end; i++) {
    if (read(rows[i]).includes(reg)) return true;
    if (written(rows[i]).includes(reg)) return false;
    if (rows[i].kind === 'jcc') return false;
  }
  return false;
}
function replaceDestination(image, ins, reg) {
  check(allocatedRegisters.includes(reg), 'live overwrite destination is not allocatable');
  let at = ins.at, rex = 0;
  if (image[at] >= 0x40 && image[at] <= 0x4f) rex = image[at++];
  const opcode = image[at];
  if (ins.kind === 'imm') {
    check(opcode >= 0xb8 && opcode <= 0xbf, 'live overwrite needs a MOV immediate');
    check((reg >= 8) === (ins.dst >= 8), 'immediate destination needs the same prefix width');
    image[at] = 0xb8 | (reg & 7);
    return;
  }
  check(ins.kind === 'mov' && rex !== 0 && (rex & 8), 'live overwrite needs a word MOV');
  const m = image[at+1];
  check((m >> 6) === 3 && (opcode === 0x89 || opcode === 0x8b),
    'live overwrite needs register addressing');
  if (opcode === 0x89) {
    image[ins.at] = (rex & ~1) | (reg >= 8 ? 1 : 0);
    image[at+1] = (m & ~7) | (reg & 7);
  } else {
    image[ins.at] = (rex & ~4) | (reg >= 8 ? 4 : 0);
    image[at+1] = (m & ~0x38) | ((reg & 7) << 3);
  }
}

/** Mutate actual bytes and re-extract them. Optional byteOffset/register select
 *  an independently identified live-local site; otherwise straight-line liveness
 *  proposes a concrete site which the proof must still reject.
 */
export function mutate(image, name, options = {}) {
  const original = extract(image), result = Buffer.from(image), rows = original.instructions;
  const saves = savePrefix(rows), restores = restoreSuffix(rows);
  let ins, description, detail;
  if (name === 'wrong-parameter-slot') {
    ins = options.byteOffset === undefined ?
      rows.slice(saves.length).find(i => i.kind === 'store' && i.base === 5 &&
        argumentRegisters.includes(i.reg) && i.displacement < 0) :
      rows.find(i => i.offset === options.byteOffset);
    check(ins && ins.kind === 'store' && ins.base === 5 && ins.displacement < 0,
      'no scalar parameter frame store was located');
    const width = ins.size-3;
    check(width === 1 || width === 4, 'unexpected frame displacement encoding');
    const used = new Set(rows.filter(i => ['load','store'].includes(i.kind) && i.base === 5)
      .map(i => i.displacement));
    let changed = options.displacement;
    if (changed === undefined) {
      for (let offset = -8; offset >= -original.frameBytes; offset -= 8) {
        if (!used.has(offset) && (width === 4 || offset >= -128)) { changed = offset; break; }
      }
    }
    check(Number.isInteger(changed) && changed < 0 && changed % 8 === 0 &&
      changed >= -original.frameBytes && changed !== ins.displacement &&
      (width === 4 || changed >= -128), 'no distinct representable in-frame parameter slot');
    if (width === 1) result.writeInt8(changed,ins.at+ins.size-1);
    else result.writeInt32LE(changed,ins.at+ins.size-4);
    description = 'Scalar parameter store redirected to a different in-frame slot';
    detail = {sourceRegister:ins.reg,beforeDisplacement:ins.displacement,afterDisplacement:changed};
  } else if (name === 'saved-not-restored') {
    ins = restores.find(i => options.register === undefined || i.reg === options.register);
    check(ins && saves.some(s => s.reg === ins.reg && s.displacement === ins.displacement),
      'no matching saved-register reload was located');
    result.fill(0x90,ins.at,ins.at+ins.size);
    description = 'A saved-register reload replaced by equal-length NOPs';
    detail = {register:ins.reg,displacement:ins.displacement};
  } else if (name === 'live-overwrite') {
    let reg = options.register;
    if (options.byteOffset !== undefined) {
      ins = rows.find(i => i.offset === options.byteOffset);
      check(ins && Number.isInteger(reg), 'explicit live overwrite needs an instruction and register');
    } else {
      check(!rows.some(i => i.kind === 'jcc'), 'automatic live overwrite needs a straight-line body');
      const end = restores.length ? rows.indexOf(restores[0]) : rows.length-1;
      const defined = new Set();
      for (let i = saves.length; i < end && !ins; i++) {
        const candidate = rows[i];
        if (candidate.kind === 'imm' && allocatedRegisters.includes(candidate.dst)) {
          const live = allocatedRegisters.find(r => r !== candidate.dst && defined.has(r) &&
            (r >= 8) === (candidate.dst >= 8) && usedBeforeWrite(rows,i+1,end,r));
          if (live !== undefined) { ins = candidate; reg = live; break; }
        }
        for (const dst of written(candidate)) defined.add(dst);
      }
    }
    check(ins && reg !== undefined && reg !== ins.dst, 'no live register overwrite was located');
    replaceDestination(result,ins,reg);
    description = 'An actual scalar write redirected onto a register used before its next overwrite';
    detail = {beforeRegister:ins.dst,afterRegister:reg};
  } else {
    throw new Error('unknown mutant ' + name);
  }
  check(!result.equals(image), 'mutant did not change the ELF');
  const changed = extract(result);
  check(changed.start === original.start && changed.stop === original.stop,
    'mutation changed selected region boundaries');
  return {image:result,metadata:{name,description,fileOffset:ins.at,byteOffset:ins.offset,
    originalSize:ins.size,beforeBytes:[...image.subarray(ins.at,ins.at+ins.size)],
    afterBytes:[...result.subarray(ins.at,ins.at+ins.size)],...detail,
    nativeStart:original.nativeStart,trapTarget:original.trapTarget}};
}

function quote(region) {
  return '-- Actual selected callee bytes; no supplied instruction semantics.\n' +
    'def basePC : Nat := ' + region.nativeStart + '\n' +
    'def trapPC : Nat := ' + region.trapTarget + '\n' +
    'def frameBytes : Nat := ' + region.frameBytes + '\n' +
    'def regionBytes : List (Fin 256) := [' + region.bytes.join(',') + ']\n';
}
function main(args) {
  if (args[0] === 'extract' && (args.length === 3 || args.length === 4)) {
    const region = extract(readFileSync(args[1]));
    writeFileSync(args[2],JSON.stringify(region,null,2)+'\n');
    if (args[3]) writeFileSync(args[3],quote(region));
    console.log('selected callee: ELF ['+region.start+','+region.stop+'), frame '+
      region.frameBytes+', '+region.bytes.length+' bytes');
  } else if (args[0] === 'mutate' && args.length === 5) {
    const changed = mutate(readFileSync(args[1]),args[3]);
    writeFileSync(args[2],changed.image,{mode:0o755});
    writeFileSync(args[4],JSON.stringify(changed.metadata,null,2)+'\n');
    console.log(args[3]+' at ELF '+changed.metadata.fileOffset+': '+changed.metadata.description);
  } else {
    throw new Error('usage: extract.mjs extract ELF JSON [LEAN] | mutate ELF OUTPUT NAME JSON');
  }
}
if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  try { main(process.argv.slice(2)); }
  catch (error) { console.error(error.message); process.exitCode = 1; }
}
