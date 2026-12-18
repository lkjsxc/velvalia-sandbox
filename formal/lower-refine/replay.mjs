#!/usr/bin/env node
// Fresh closed-scalar IR, emitted ELF bytes, kernel witnesses, and byte mutants.
import {readFileSync, writeFileSync, appendFileSync, mkdirSync, rmSync, copyFileSync} from 'node:fs';
import {spawnSync} from 'node:child_process';
import {dirname, join, resolve, delimiter} from 'node:path';
import {fileURLToPath} from 'node:url';
import {extract, mutate} from './extract.mjs';

const repo = resolve(dirname(fileURLToPath(import.meta.url)), '../..');
const entries = [
  ['probe','Probe','42'], ['signed_ok','SignedOk','42'],
  ['signed_negative','SignedNegative','-1'],
  ['signed_add_overflow','SignedAddOverflow','R0001'],
  ['signed_sub_underflow','SignedSubUnderflow','R0001'],
  ['signed_mul_overflow','SignedMulOverflow','R0001'],
  ['unsigned_ok','UnsignedOk','42'],
  ['unsigned_add_overflow','UnsignedAddOverflow','R0001'],
  ['unsigned_sub_underflow','UnsignedSubUnderflow','R0001'],
  ['unsigned_mul_overflow','UnsignedMulOverflow','R0001'],
];
function ensure(ok, message) { if (!ok) throw new Error(message); }
function outcome(expected) {
  return expected === 'R0001' ? '.trapped .arithmetic' :
    '.returned (BitVec.ofInt 64 (' + expected + '))';
}
function quote(region) {
  return 'def basePC : Nat := ' + region.nativeStart + '\n' +
    'def trapPC : Nat := ' + region.trapTarget + '\n' +
    'def regionBytes : List (Fin 256) := [' + region.bytes.join(',') + ']\n';
}
function header(imports, name) {
  return imports.map(m => 'import ' + m).join('\n') +
    '\nset_option maxRecDepth 65536\nset_option maxHeartbeats 40000000\n' +
    'open Vva Vva.IRStepConcrete Vva.LowerMachine Vva.LowerValidate\nnamespace ' + name + '\n';
}
function footer(name, theorems) {
  return theorems.map(t => '#print axioms ' + t).join('\n') + '\nend ' + name + '\n';
}
function replay(compiler, lean, out) {
  ensure(process.env.LEAN_PATH, 'Set LEAN_PATH to fresh LowerValidate dependencies');
  mkdirSync(out, {recursive:true});
  rmSync(join(out,'summary.json'), {force:true});
  const leanLog = join(out,'lean.log'), timingFile = join(out,'timings.tsv');
  writeFileSync(leanLog,''); writeFileSync(timingFile,'phase\tseconds\texit\n');
  const env = {...process.env, LEAN_PATH:out + delimiter + process.env.LEAN_PATH};
  const timings = [], observations = [], witnesses = [], controls = [], abiControls = [], unsupportedControls = [];
  function run(phase, executable, args, expectedExit = 0, isLean = false) {
    const started = performance.now();
    const r = spawnSync(executable,args,{cwd:repo,env,encoding:'utf8'});
    const seconds = Number(((performance.now()-started)/1000).toFixed(6));
    const stdout = r.stdout ?? '', stderr = r.stderr ?? '';
    for (const [suffix,text] of [['stdout',stdout],['stderr',stderr],['log',stdout+stderr]])
      writeFileSync(join(out,phase+'.'+suffix),text);
    if (isLean) appendFileSync(leanLog,stdout+stderr);
    timings.push({phase,seconds,exit:r.status,signal:r.signal});
    appendFileSync(timingFile,[phase,seconds,r.status ?? r.signal ?? 'error'].join('\t')+'\n');
    if (r.error) throw new Error(phase+': '+r.error.message);
    ensure(r.status===expectedExit,phase+': expected exit '+expectedExit+', got '+r.status+
      '; inspect '+join(out,phase+'.log'));
    return {stdout,stderr,seconds,exit:r.status};
  }
  function compile(name,text) {
    const source=join(out,name+'.lean'); writeFileSync(source,text);
    return run('lean-'+name,lean,['-DwarningAsError=true','-o',join(out,name+'.olean'),source],0,true);
  }
  const source=join(out,'scalars.vva'), ir=join(out,'scalars.vvair');
  copyFileSync(join(repo,'formal/lower-refine/scalars.vva'),source);
  run('source-ir',compiler,['ir',source,'--no-store','-o',ir]);
  run('check-ir',compiler,['check',ir,'--no-store']);
  run('quote-ir',lean,['--run',join(repo,'formal/QuoteIR.lean'),ir,join(out,'ScalarRows.lean'),'Init'],0,true);
  run('compile-rows',lean,['-DwarningAsError=true','-o',join(out,'ScalarRows.olean'),join(out,'ScalarRows.lean')],0,true);
  const functions=readFileSync(ir,'utf8').split('\n').filter(line=>line.startsWith('fn '));
  const nativeFuel=1024, irFuel=1024;
  const nativeResult='(LowerMachine.run code '+nativeFuel+' (unknown basePC)).map (·.outcome)';
  const irResult='(concreteResult p '+irFuel+').2.outcome';
  const validated='validate p regionBytes basePC trapPC '+nativeFuel+' '+irFuel;
  for (const [entry,suffix,expected] of entries) {
    const fid=functions.findIndex(line=>line==='fn "'+entry+'" 0 3');
    ensure(fid>=0,'Missing closed entry in checked IR: '+entry);
    const elf=join(out,entry+'.elf');
    run('build-'+entry,compiler,['build',ir,'--entry',entry,'--no-opt','--no-store','-o',elf]);
    const region=extract(readFileSync(elf));
    writeFileSync(join(out,entry+'.bytes.json'),JSON.stringify(region,null,2)+'\n');
    const pair=[];
    for (const engine of ['native','interpreter']) {
      const trapped=expected==='R0001';
      const r=run(entry+'-'+engine,compiler,
        ['run',ir,'--entry',entry,'--engine',engine,'--no-opt','--no-store'],trapped?1:0);
      ensure(trapped ? r.stdout==='' && /^[^\n]+:\d+: R0001 integer overflow\n$/.test(r.stderr) :
        r.stdout===expected+'\n' && r.stderr==='',entry+' '+engine+': unexpected exact observation');
      pair.push(r); observations.push({entry,engine,expected,...r});
    }
    ensure(pair[0].stdout===pair[1].stdout && pair[0].stderr===pair[1].stderr,entry+': engines disagree');
    const name='LowerCase'+suffix;
    const text=header(['ScalarRows','LowerValidate'],name)+quote(region)+
      'def p : IRStep.Program := (IRStep.decodeProgram rows '+fid+').getD ⟨.vector,[],[]⟩\n'+
      'theorem decodedIR : IRStep.decodeProgram rows '+fid+' = some p := by decide\n'+
      'def code : LowerMachine.Code := (LowerDecode.decode regionBytes basePC trapPC).getD []\n'+
      'theorem decodedBytes : LowerDecode.decode regionBytes basePC trapPC = some code := by decide\n'+
      'theorem guards : guardPolicy p code trapPC = true := by decide\n'+
      'theorem nativeOutcome : '+nativeResult+' = some ('+outcome(expected)+') := by decide\n'+
      'theorem concreteOutcome : '+irResult+' = ('+outcome(expected)+') := by decide\n'+
      'theorem accepted : '+validated+' = true := by decide\n'+
      'def finiteExecution := every_finite_execution_refines accepted\n'+
      'def terminalExists := validated_terminal_exists accepted\n'+
      'def concreteSafety := validated_concrete_safety accepted\n'+
      footer(name,['decodedIR','decodedBytes','guards','nativeOutcome','concreteOutcome','accepted',
        'finiteExecution','terminalExists','concreteSafety']);
    compile(name,text);
    witnesses.push({entry,function:fid,module:name,bytes:region.bytes.length,expected,
      nativeFuel,irFuel,basePC:region.nativeStart,trapPC:region.trapTarget});
    console.log('ok '+entry+': both engines '+expected+', '+region.bytes.length+' emitted bytes, kernel refinement');
  }
  const original=readFileSync(join(out,'probe.elf'));
  for (const [mutation,suffix,expectedGuard,expectedWord] of [
    ['overflow-removed','OverflowRemoved',false,42],
    ['trap-dropped','TrapDropped',false,42],
    ['wrong-target','WrongTarget',true,0],
    ['frame-clobber','FrameClobber',null,null],
    ['stack-clobber','StackClobber',null,null],
    ['context-clobber','ContextClobber',null,null],
    ['floor-clobber','FloorClobber',null,null],
  ]) {
    const changed=mutate(original,mutation), region=extract(changed.image);
    writeFileSync(join(out,mutation+'.elf'),changed.image,{mode:0o755});
    writeFileSync(join(out,mutation+'.mutation.json'),JSON.stringify(changed.metadata,null,2)+'\n');
    writeFileSync(join(out,mutation+'.bytes.json'),JSON.stringify(region,null,2)+'\n');
    const name='LowerMutant'+suffix, refusedByDecoder=expectedGuard===null;
    let text=header(['LowerCaseProbe','LowerValidate'],name)+quote(region)+
      'def p : IRStep.Program := LowerCaseProbe.p\n';
    let names;
    if (refusedByDecoder) {
      text+='theorem decodedRefused : LowerDecode.decode regionBytes basePC trapPC = none := by decide\n';
      names=['decodedRefused','refused'];
    } else {
      text+='def code : LowerMachine.Code := (LowerDecode.decode regionBytes basePC trapPC).getD []\n'+
        'theorem decodedBytes : LowerDecode.decode regionBytes basePC trapPC = some code := by decide\n'+
        'theorem guardResult : guardPolicy p code trapPC = '+expectedGuard+' := by decide\n'+
        'theorem nativeOutcome : '+nativeResult+' = some (.returned '+expectedWord+') := by decide\n'+
        'theorem concreteOutcome : '+irResult+' = .returned 42 := LowerCaseProbe.concreteOutcome\n';
      names=['decodedBytes','guardResult','nativeOutcome','concreteOutcome','refused'];
    }
    text+='theorem refused : '+validated+' = false := by decide\n'+footer(name,names);
    compile(name,text);
    controls.push({mutation,module:name,decoded:!refusedByDecoder,guardPolicy:expectedGuard,
      nativeWord:expectedWord,concreteWord:42,refused:true,
      fileOffset:changed.metadata.fileOffset,byteOffset:changed.metadata.byteOffset});
    console.log('ok separate mutant '+mutation+': '+(refusedByDecoder?'protected frame/runtime write refused':
      'decoded, guards='+expectedGuard+', native='+expectedWord+', IR=42, validation refused'));
  }

  // These are permitted rewrites under the terminal entry contract, not faults.
  for (const [rewrite,suffix] of [
    ['entry-rbx-clobber','Rbx'],['entry-r14-clobber','R14'],['entry-r15-clobber','R15'],
  ]) {
    const changed=mutate(original,rewrite), region=extract(changed.image);
    writeFileSync(join(out,rewrite+'.elf'),changed.image,{mode:0o755});
    writeFileSync(join(out,rewrite+'.bytes.json'),JSON.stringify(region,null,2)+'\n');
    writeFileSync(join(out,rewrite+'.mutation.json'),JSON.stringify(changed.metadata,null,2)+'\n');
    const name='LowerEntry'+suffix;
    const text=header(['LowerCaseProbe','LowerValidate'],name)+quote(region)+
      'def p : IRStep.Program := LowerCaseProbe.p\n'+
      'theorem accepted : '+validated+' = true := by decide\n'+
      'def finiteExecution := every_finite_execution_refines accepted\n'+
      'def terminalExists := validated_terminal_exists accepted\n'+
      footer(name,['accepted','finiteExecution','terminalExists']);
    compile(name,text);
    abiControls.push({rewrite,module:name,expected:'42',accepted:true});
    console.log('ok permitted terminal-entry rewrite '+rewrite+': byte validation accepts 42');
  }

  const profiled=join(out,'profile-control.elf');
  run('build-profile-control',compiler,
    ['build',ir,'--entry','probe','--profile','--no-opt','--no-store','-o',profiled]);
  let profileReason='';
  try { extract(readFileSync(profiled)); } catch (error) { profileReason=error.message; }
  ensure(profileReason.includes('unsupported startup contract'),'profile mode was not refused at startup contract');
  writeFileSync(join(out,'profile-refusal.log'),profileReason+'\n');
  unsupportedControls.push({kind:'profile',refused:true,reason:profileReason});
  console.log('ok profile mode: unsupported startup contract refused');

  const savedName='saved_registers', savedElf=join(out,savedName+'.elf');
  run('build-saved-registers',compiler,
    ['build',ir,'--entry',savedName,'--no-opt','--no-store','-o',savedElf]);
  const savedRegion=extract(readFileSync(savedElf));
  const savedRegs=[3,14,15].filter(reg =>
    savedRegion.instructions.some(i=>i.kind==='store' && i.reg===reg && i.base===5) &&
    savedRegion.instructions.some(i=>i.kind==='load' && i.reg===reg && i.base===5));
  ensure(savedRegs.length>0,'saved-register control did not emit an actual save/restore pair');
  writeFileSync(join(out,savedName+'.bytes.json'),JSON.stringify(savedRegion,null,2)+'\n');
  const savedModule='LowerSavedFrame';
  compile(savedModule,header(['LowerValidate'],savedModule)+quote(savedRegion)+
    'theorem refused : LowerDecode.decode regionBytes basePC trapPC = none := by decide\n'+
    footer(savedModule,['refused']));
  for (const engine of ['native','interpreter']) {
    const r=run(savedName+'-'+engine,compiler,
      ['run',ir,'--entry',savedName,'--engine',engine,'--no-opt','--no-store']);
    ensure(r.stdout==='36\n' && r.stderr==='',savedName+' '+engine+': expected 36');
  }
  unsupportedControls.push({kind:'saved-register-frame',refused:true,registers:savedRegs,
    native:'36',interpreter:'36',module:savedModule});
  console.log('ok saved-register frame: both engines 36, actual save/restore bytes conservatively refused');
  run('axiom-audit','awk',['-f',join(repo,'formal/check-axiom-log.awk'),leanLog]);
  writeFileSync(join(out,'summary.json'),JSON.stringify({witnesses,controls,abiControls,unsupportedControls,observations,timings},null,2)+'\n');
  console.log('ok closed-scalar replay: '+witnesses.length+' witnesses, '+controls.length+' separate byte mutants, '+abiControls.length+' permitted ABI rewrites, '+unsupportedControls.length+' unsupported-mode controls');
}
try {
  ensure(process.argv.length===5,'usage: replay.mjs COMPILER LEAN OUTPUT_DIRECTORY');
  replay(resolve(process.argv[2]),resolve(process.argv[3]),resolve(process.argv[4]));
} catch (error) { console.error(error.message); process.exitCode=1; }
