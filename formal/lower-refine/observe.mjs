#!/usr/bin/env node
// Optional observations of the exact ELF artifacts from a completed replay.
// GDB software breakpoints change instruction bytes in memory, not on disk.
// This empirical check does not extend the theorem or reduce its trusted base.
import {accessSync, constants, mkdirSync, readFileSync, writeFileSync} from 'node:fs';
import {spawnSync} from 'node:child_process';
import {join, resolve} from 'node:path';
import {extract} from './extract.mjs';

const debuggerPath = '/usr/bin/gdb';
const limit = 1n << 64n;
function ensure(ok, message) { if (!ok) throw new Error(message); }
function safeName(value) {
  ensure(typeof value === 'string' && /^[A-Za-z][A-Za-z0-9_-]*$/.test(value),
    'Invalid image name in replay summary');
  return value;
}
function word(value) {
  if (typeof value === 'number') {
    ensure(Number.isSafeInteger(value), 'Expected word is not an exact integer');
    value = String(value);
  }
  ensure(typeof value === 'string' && /^-?[0-9]+$/.test(value),
    'Expected word must be a decimal integer');
  const n = BigInt(value);
  ensure(-(1n << 63n) <= n && n < limit, 'Expected word is outside 64-bit representation');
  return String(n < 0n ? n + limit : n);
}
function expected(value) {
  return value === 'R0001' ? {kind:'trap', word:'1', exit:1} :
    {kind:'return', word:word(value), exit:0};
}
function unchanged(path, before, description) {
  let after;
  try { after = readFileSync(path); }
  catch (error) { throw new Error(description+' became unreadable: '+path+': '+error.message); }
  ensure(before.equals(after), description+' changed: '+path);
}
function projection(image, saved, name) {
  const actual = extract(image);
  ensure(saved && typeof saved === 'object', name+': missing byte metadata');
  for (const key of ['entry','entryFile','dispatch','functionStart','frameBytes',
    'start','stop','nativeStart','nativeStop','trapTarget','trapFile','trapOffset']) {
    ensure(Number.isSafeInteger(saved[key]) && saved[key] === actual[key],
      name+': saved projection disagrees with the actual ELF at '+key);
  }
  ensure(Array.isArray(saved.bytes) &&
    saved.bytes.every(b => Number.isInteger(b) && b >= 0 && b <= 255),
    name+': invalid saved byte array');
  ensure(Buffer.from(saved.bytes).equals(Buffer.from(actual.bytes)),
    name+': saved region bytes do not match the actual ELF');
  return actual;
}
function commands(region) {
  return [
    'set pagination off', 'set confirm off', 'set disable-randomization off',
    'set startup-with-shell off', 'break *'+(region.nativeStop-5),
    'commands', 'silent', 'printf "observed-return=%llu\\n", $rax', 'continue', 'end',
    'break *'+region.trapTarget, 'commands', 'silent',
    'printf "observed-trap=%llu\\n", $rax', 'continue', 'end', 'run', '',
  ].join('\n');
}
function checkResult(name, result, wanted, logPath) {
  const text = (result.stdout ?? '') + (result.stderr ?? '');
  if (/ptrace:|could not trace|tracing.*not permitted|operation not permitted/i.test(text))
    throw new Error(name+': GDB could not trace the child; exact-image observation was requested. See '+logPath);
  if (result.error) throw new Error(name+': GDB execution failed: '+result.error.message+'. See '+logPath);
  ensure(result.status === 0 && result.signal === null,
    name+': GDB failed (status='+result.status+', signal='+result.signal+'). See '+logPath);
  ensure(!/Program (received|terminated with) signal|SIG[A-Z0-9]+/.test(text),
    name+': inferior reported a signal. See '+logPath);
  const seen = [...text.matchAll(/^observed-(return|trap)=([0-9]+)\r?$/gm)];
  ensure(seen.length === 1, name+': expected exactly one register observation. See '+logPath);
  const observation = {kind:seen[0][1], word:seen[0][2]};
  ensure(observation.kind === wanted.kind && observation.word === wanted.word,
    name+': expected '+wanted.kind+' '+wanted.word+', observed '+
    observation.kind+' '+observation.word+'. See '+logPath);
  // GDB can exit zero after an inferior crash. Check termination separately
  // from the RAX observation taken immediately before the return epilogue.
  const exits = [...text.matchAll(
    /^\[Inferior [^\]\r\n]+ exited (normally|with code ([0-7]+))\]\r?$/gm)];
  ensure(exits.length === 1, name+': missing or ambiguous inferior exit. See '+logPath);
  const inferiorExit = exits[0][1] === 'normally' ? 0 : Number.parseInt(exits[0][2], 8);
  ensure(inferiorExit === wanted.exit,
    name+': expected inferior exit '+wanted.exit+', got '+inferiorExit+'. See '+logPath);
  return {...observation, inferiorExit, gdbExit:result.status};
}
function observe(directory) {
  const summaryPath = join(directory,'summary.json'), summaryBytes = readFileSync(summaryPath);
  const summary = JSON.parse(summaryBytes.toString('utf8'));
  ensure(Array.isArray(summary.witnesses) && summary.witnesses.length > 0 &&
    Array.isArray(summary.controls), 'Expected a completed replay summary with witnesses and controls');
  ensure(summary.abiControls === undefined || Array.isArray(summary.abiControls),
    'Invalid ABI control list in replay summary');
  const jobs = [], skipped = [], names = new Set();
  function reserve(value) {
    const name = safeName(value);
    ensure(!names.has(name), 'Duplicate image name: '+name);
    names.add(name);
    return name;
  }
  for (const witness of summary.witnesses)
    jobs.push({name:reserve(witness.entry), role:'positive', expected:expected(witness.expected), witness});
  for (const control of summary.controls) {
    const name = reserve(control.mutation);
    if (control.decoded === false) {
      skipped.push({name, reason:'Byte decoder refused; this optional stage does not execute decoder-refused images'});
      continue;
    }
    ensure(control.decoded === true, name+': missing decoder result');
    ensure(control.nativeWord !== null && control.nativeWord !== undefined,
      name+': missing expected native word');
    jobs.push({name, role:'mutant', expected:{kind:'return', word:word(control.nativeWord), exit:0}});
  }
  for (const control of summary.abiControls ?? []) {
    const name = reserve(control.rewrite);
    ensure(control.accepted === true, name+': ABI rewrite was not accepted');
    jobs.push({name, role:'abi-rewrite', expected:expected(control.expected)});
  }
  const output = join(directory,'observe'), resultPath = join(output,'results.json');
  mkdirSync(output,{recursive:true});
  const report = {
    complete:false, debugger:debuggerPath,
    description:'Debugger-observed execution of the exact saved ELF files; separate CLI observations compile independently',
    caveats:[
      'Software breakpoints temporarily change instruction bytes in memory, not the input ELF files',
      'RAX is observed before the epilogue; inferior termination is checked separately',
      'These observations do not extend the theorem or reduce its trusted boundary',
      'Pre/post byte comparisons detect persistent changes; concurrent mutation during execution remains excluded',
    ],
    observations:[], skipped,
  };
  const save = () => writeFileSync(resultPath,JSON.stringify(report,null,2)+'\n');
  const snapshots = [];
  save();
  try {
    try { accessSync(debuggerPath,constants.X_OK); }
    catch (error) {
      throw new Error('Exact-image observation requires executable '+debuggerPath+
        '; the opted-in stage cannot run: '+error.message);
    }
    for (const job of jobs) {
      const elf = join(directory,job.name+'.elf'), metadataPath = join(directory,job.name+'.bytes.json');
      const image = readFileSync(elf), metadataBytes = readFileSync(metadataPath);
      const region = projection(image,JSON.parse(metadataBytes.toString('utf8')),job.name);
      if (job.witness)
        ensure(job.witness.basePC === region.nativeStart && job.witness.trapPC === region.trapTarget &&
          job.witness.bytes === region.bytes.length, job.name+': summary and exact projection disagree');
      snapshots.push({elf,image,metadataPath,metadataBytes});
      const commandFile = join(output,job.name+'.gdb'), logPath = join(output,job.name+'.log');
      writeFileSync(commandFile,commands(region));
      const started = performance.now();
      // A test watchdog is not a semantic execution bound. Mutants receive
      // a shorter nontermination allowance than accepted images.
      const result = spawnSync(debuggerPath,['-q','-nx','-batch','-x',commandFile,elf],
        {encoding:'utf8',env:{...process.env,LC_ALL:'C',LANG:'C'},
          timeout:job.role === 'mutant' ? 10000 : 60000,killSignal:'SIGTERM'});
      const milliseconds = Number((performance.now()-started).toFixed(3));
      const stdout = result.stdout ?? '', stderr = result.stderr ?? '';
      writeFileSync(join(output,job.name+'.stdout'),stdout);
      writeFileSync(join(output,job.name+'.stderr'),stderr);
      writeFileSync(logPath,stdout+stderr);
      unchanged(elf,image,'Input ELF');
      unchanged(metadataPath,metadataBytes,'Input byte metadata');
      const resultObservation = checkResult(job.name,result,job.expected,logPath);
      report.observations.push({name:job.name,role:job.role,expected:job.expected,...resultObservation,
        basePC:region.nativeStart,epiloguePC:region.nativeStop-5,trapPC:region.trapTarget,
        milliseconds,inputUnchanged:true,commands:commandFile,log:logPath});
      save();
      console.log('observed '+job.name+': '+resultObservation.kind+' '+resultObservation.word+
        ', inferior exit '+resultObservation.inferiorExit+', exact input unchanged');
    }
    for (const snapshot of snapshots) {
      unchanged(snapshot.elf,snapshot.image,'Input ELF');
      unchanged(snapshot.metadataPath,snapshot.metadataBytes,'Input byte metadata');
    }
    unchanged(summaryPath,summaryBytes,'Replay summary');
    report.complete = true;
    save();
    console.log('ok exact-image observations: '+report.observations.length+
      ' images; '+skipped.length+' decoder-refused controls skipped');
  } catch (error) {
    report.error = error.message;
    save();
    throw error;
  }
}
try {
  ensure(process.argv.length === 3,'usage: observe.mjs REPLAY_OUTPUT_DIRECTORY');
  observe(resolve(process.argv[2]));
} catch (error) {
  console.error(error.message);
  process.exitCode = 1;
}
