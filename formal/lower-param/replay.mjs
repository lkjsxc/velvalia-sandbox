#!/usr/bin/env node
// Untrusted file/plan production; every acceptance/refusal below is kernel checked.
import {readFileSync,writeFileSync,appendFileSync,mkdirSync,copyFileSync} from 'node:fs';
import {spawnSync} from 'node:child_process';
import {resolve,join,delimiter} from 'node:path';
import {extract,mutate} from './extract.mjs';
import {plan} from './plan.mjs';

function ensure(ok,message) { if (!ok) throw new Error(message); }
const [compilerArg,leanArg,outArg]=process.argv.slice(2);
ensure(outArg,'usage: replay.mjs COMPILER LEAN OUTPUT_DIRECTORY');
const compiler=resolve(compilerArg), lean=resolve(leanArg), out=resolve(outArg);
mkdirSync(out,{recursive:true});
const env={...process.env,LEAN_PATH:out+delimiter+process.env.LEAN_PATH};
const log=join(out,'lean.log'), timings=join(out,'timings.tsv');
writeFileSync(log,''); writeFileSync(timings,'phase\tseconds\texit\n');
const observations=[],controls=[],witnesses=[];
function run(phase,exe,args,expected=0,kernel=false) {
  const start=performance.now();
  const r=spawnSync(exe,args,{env,encoding:'utf8',maxBuffer:16*1024*1024});
  const seconds=(performance.now()-start)/1000;
  writeFileSync(join(out,phase+'.log'),(r.stdout??'')+(r.stderr??''));
  appendFileSync(timings,[phase,seconds.toFixed(6),r.status??r.signal].join('\t')+'\n');
  if(kernel)appendFileSync(log,(r.stdout??'')+(r.stderr??''));
  if(r.error)throw r.error;
  ensure(r.status===expected,phase+': exit '+r.status+'; inspect '+join(out,phase+'.log'));
  return {stdout:r.stdout,stderr:r.stderr,seconds};
}
function compile(name,body) {
  const path=join(out,name+'.lean'); writeFileSync(path,body);
  return run('lean-'+name,lean,['-DwarningAsError=true','-o',join(out,name+'.olean'),path],0,true);
}
function head(name,imports=['ParamRows','LowerParamValidate']) {
  return imports.map(x=>'import '+x).join('\n')+
    '\nset_option maxRecDepth 65536\nset_option maxHeartbeats 40000000\n'+
    'open Vva Vva.IRStep Vva.LowerParamStorage Vva.LowerParamValidate\nnamespace '+name+'\n';
}
function foot(name,names) { return names.map(x=>'#print axioms '+x).join('\n')+'\nend '+name+'\n'; }
function quote(region) {
  return 'def basePC : Nat := '+region.nativeStart+'\ndef frameBytes : Nat := '+region.frameBytes+
    '\ndef regionBytes : List LowerDecode.Byte := ['+region.bytes.join(',')+']\n';
}
function quoteMaps(maps,name='maps') {
  return 'def '+name+' : List Mapping := [\n'+maps.map(m=>
    '  ⟨'+m.address+',['+m.locations.join(',')+']⟩').join(',\n')+']\n';
}
function functions(text) {
  return text.split('\nfn ').slice(1).map(body=>{
    const [header,...lines]=body.split('\n');
    const match=header.match(/^"([^"]+)" (\d+) (\d+)$/);
    ensure(match,'unrecognized function header');
    return {name:match[1],params:Number(match[2]),result:Number(match[3]),lines:lines.slice(0,lines.indexOf('endfn'))};
  });
}
const source=join(out,'parameters.vva'),ir=join(out,'parameters.vvair');
copyFileSync('formal/lower-param/parameters.vva',source);
run('source-ir',compiler,['ir',source,'--no-store','-o',ir]);
run('check-ir',compiler,['check',ir,'--no-store']);
run('quote-ir',lean,['--run','formal/QuoteIR.lean',ir,join(out,'ParamRows.lean'),'Init'],0,true);
run('compile-rows',lean,['-DwarningAsError=true','-o',join(out,'ParamRows.olean'),join(out,'ParamRows.lean')],0,true);
const text=readFileSync(ir,'utf8'),fns=functions(text);
let baseline,baselinePlan,baselineFid;
for(const [entry,expected] of [['probe','36'],['changed','42']]) {
  const wrapper=fns.findIndex(f=>f.name===entry);
  ensure(wrapper>=0&&fns[wrapper].params===0&&fns[wrapper].result===3,'invalid wrapper');
  const calls=fns[wrapper].lines.filter(l=>/^@\d+:\d+ call /.test(l));
  ensure(calls.length===1,'wrapper needs exactly one numeric IR call');
  const call=calls[0].split(' '),fid=Number(call[3]);
  ensure(Number.isInteger(fid)&&fns[fid].name==='pressure'&&fns[fid].params===4,'selected numeric callee mismatch');
  ensure(call.length-4===fns[fid].params,'argument count mismatch');
  const elf=join(out,entry+'.elf');
  run('build-'+entry,compiler,['build',ir,'--entry',entry,'--no-opt','--no-store','-o',elf]);
  const image=readFileSync(elf),region=extract(image),proposal=plan(text,fid,region);
  writeFileSync(join(out,entry+'.bytes.json'),JSON.stringify(region,null,2)+'\n');
  writeFileSync(join(out,entry+'.plan.json'),JSON.stringify(proposal,null,2)+'\n');
  const name=entry==='probe'?'ParamPressure':'ParamChanged';
  const body=head(name)+quote(region)+quoteMaps(proposal.maps)+
    'def functionId : Nat := '+fid+'\n'+
    'def f : LowerParamIR.Function := (LowerParamIR.decode rows functionId).getD ⟨0,⟨.vector,[],[]⟩⟩\n'+
    'theorem decodedIR : LowerParamIR.decode rows functionId = some f := by decide\n'+
    'def code : LowerParamDecode.Code := (LowerParamDecode.decode regionBytes basePC frameBytes).getD []\n'+
    'theorem decodedBytes : LowerParamDecode.decode regionBytes basePC frameBytes = some code := by decide\n'+
    'theorem accepted : validateIR rows functionId regionBytes basePC frameBytes 512 maps = true := by decide\n'+
    'theorem coreAccepted : validate f regionBytes basePC frameBytes 512 maps = true := by decide\n'+
    'def cutRefinement := every_cutpoint coreAccepted\n'+
    'def universalCutRefinement := every_execution_at_cut coreAccepted\n'+
    'def returnExists := normal_return coreAccepted\n'+
    'def universalReturn := every_terminal_execution coreAccepted\n'+
    'theorem terminalShape : terminalAtom (LowerParamIR.cuts f.program f.params) (.input (.reg 1)) = true := by decide\n'+
    foot(name,['decodedIR','decodedBytes','accepted','coreAccepted','cutRefinement','universalCutRefinement','returnExists','universalReturn','terminalShape']);
  compile(name,body);
  for(const engine of ['native','interpreter']) {
    const r=run(entry+'-'+engine,compiler,['run',ir,'--entry',entry,'--engine',engine,'--no-opt','--no-store']);
    ensure(r.stdout===expected+'\n'&&r.stderr==='',entry+' '+engine+' observation mismatch');
    observations.push({entry,engine,expected,seconds:r.seconds});
  }
  if(!baseline){baseline=image;baselinePlan=proposal;baselineFid=fid;}
  else ensure(JSON.stringify(extract(baseline).bytes)===JSON.stringify(region.bytes),'same callee bytes changed across wrappers');
  witnesses.push({entry,wrapper,fid,expected,bytes:region.bytes.length,frameBytes:region.frameBytes,cuts:proposal.maps.length});
  console.log('ok '+entry+': '+region.bytes.length+' emitted bytes, '+proposal.maps.length+' universal cuts, both engines '+expected);
}
for(const [mutation,suffix,expectedAtom,saved] of [
  ['wrong-parameter-slot','WrongSlot','.input (.frame 8)',true],
  ['saved-not-restored','MissingRestore','.input (.reg 1)',false],
  ['live-overwrite','LiveOverwrite','.literal 5',true]
]) {
  const changed=mutate(baseline,mutation),region=extract(changed.image),proposal=plan(text,baselineFid,region);
  writeFileSync(join(out,mutation+'.elf'),changed.image,{mode:0o755});
  writeFileSync(join(out,mutation+'.bytes.json'),JSON.stringify(region,null,2)+'\n');
  writeFileSync(join(out,mutation+'.mutation.json'),JSON.stringify(changed.metadata,null,2)+'\n');
  writeFileSync(join(out,mutation+'.plan.json'),JSON.stringify(proposal,null,2)+'\n');
  const name='ParamMutant'+suffix;
  const result='LowerParamDecode.runTerminal code 512 (initialNative basePC)';
  const counterWord=mutation==='wrong-parameter-slot'?99:mutation==='live-overwrite'?5:36;
  const universal=
    'def counterInputs : Cells := fun loc => if loc == .reg 1 then 36 else if loc == .reg 3 then 123 '+
    'else if loc == .frame 8 then 99 else if loc == .reg 5 then 8192 else if loc == .reg 4 then 8048 '+
    'else if loc == .reg 12 then 16384 else if loc == .reg 13 then 4096 else 0\n'+
    'def nativeEnd := ('+result+').getD (initialNative basePC)\n'+
    'theorem nativeFound : '+result+' = some nativeEnd := present_getD (by decide) _\n'+
    'theorem concreteCounterexample : (LowerParamDecode.evalState counterInputs nativeEnd).returned = some '+counterWord+' := by decide\n'+
    'theorem anyPlanRefused (fuel : Nat) (otherMaps : List Mapping) : validate f regionBytes basePC frameBytes fuel otherMaps = false := by\n'+
    (mutation==='saved-not-restored'?
      '  exact bad_saved_refuses decodedBytes (LowerParamDecode.runTerminal_sound nativeFound counterInputs) (by rw [concreteCounterexample]; rfl) (loc := .reg 3) (by decide) (by decide) fuel otherMaps\n':
      '  exact wrong_return_refuses decodedBytes ParamPressure.terminalShape (LowerParamDecode.runTerminal_sound nativeFound counterInputs) concreteCounterexample (by decide) fuel otherMaps\n');
  const body=head(name,['ParamPressure','LowerParamValidate'])+quote(region)+
    'def f := ParamPressure.f\n'+quoteMaps(baselinePlan.maps)+quoteMaps(proposal.maps,'replanned')+
    'def code : LowerParamDecode.Code := (LowerParamDecode.decode regionBytes basePC frameBytes).getD []\n'+
    'theorem decodedBytes : LowerParamDecode.decode regionBytes basePC frameBytes = some code := by decide\n'+
    'theorem nativeResult : ('+result+').map (·.returned) = some (some ('+expectedAtom+')) := by decide\n'+
    'theorem restoration : ('+result+').any savedMatch = '+saved+' := by decide\n'+
    'theorem refused : validate f regionBytes basePC frameBytes 512 maps = false := by decide\n'+
    'theorem replannedRefused : validate f regionBytes basePC frameBytes 512 replanned = false := by decide\n'+universal+
    foot(name,['decodedBytes','nativeResult','restoration','refused','replannedRefused','nativeFound','concreteCounterexample','anyPlanRefused']);
  const checked=compile(name,body);
  controls.push({mutation,byteOffset:changed.metadata.byteOffset,decoded:true,refused:true,replannedRefused:true,anyPlanRefused:true,
    expectedAtom,restoration:saved,seconds:checked.seconds});
  console.log('ok '+mutation+': actual ELF decoded, original and refreshed cut proposals refused');
}
// Change the actual selected IR (still accepted by the production checker),
// and independently falsify the address and storage witnesses on intact bytes.
const original=extract(baseline);
const irLines=text.split('\n');
const selected=fns[baselineFid];
const returnRow=selected.lines.find(l=>/^@\d+:\d+ return /.test(l));
ensure(returnRow,'missing selected return');
const returnSlot=returnRow.split(' ')[2];
const readRow=selected.lines.find(l=>{const w=l.split(' '); return w[1]==='read'&&w[2]===returnSlot&&w[3]==='copy'&&w.length===5;});
const firstLocal=selected.lines.filter(l=>l.startsWith('local ')).findIndex(l=>l.startsWith('local "first" '));
ensure(readRow&&firstLocal>=0,'missing return read / first local');
const rowIndex=irLines.indexOf(readRow);
ensure(rowIndex>=0&&irLines.lastIndexOf(readRow)===rowIndex,'ambiguous selected row');
const changedRow=readRow.replace(/ \d+$/,' '+firstLocal);
ensure(changedRow!==readRow,'IR mutant did not change the return operand');
const mutatedIR=join(out,'mutated-return.vvair');
irLines[rowIndex]=changedRow;
writeFileSync(mutatedIR,irLines.join('\n'));
run('check-mutated-ir',compiler,['check',mutatedIR,'--no-store']);
for(const engine of ['native','interpreter']) {
  const r=run('mutated-ir-'+engine,compiler,['run',mutatedIR,'--entry','probe','--engine',engine,'--no-opt','--no-store']);
  ensure(r.stdout==='1\n'&&r.stderr==='','mutated IR must return the first parameter');
}
const cutIndex=baselinePlan.maps.findIndex((m,i)=>i>0&&m.address>baselinePlan.maps[i-1].address+1);
ensure(cutIndex>0,'no nontrivial native cutpoint');
const badAddress=baselinePlan.maps[cutIndex].address-1;
ensure(!original.instructions.some(i=>original.nativeStart+i.offset===badAddress),'bad cut must lie inside an instruction');
ensure(baselinePlan.maps[0].locations[0]==='.reg 7'&&baselinePlan.maps[0].locations[1]==='.reg 6',
  'storage control needs distinct live first and second parameters');
const bindingName='ParamBindingControls';
const bindingBody=head(bindingName,['ParamPressure','LowerParamValidate'])+
  'open ParamPressure\n'+
  'def changedRows : List String := rows.set '+rowIndex+' '+JSON.stringify(changedRow)+'\n'+
  'theorem originalRow : rows['+rowIndex+']? = some '+JSON.stringify(readRow)+' := by decide\n'+
  'def changedFunction := (LowerParamIR.decode changedRows functionId).getD f\n'+
  'theorem mutatedDecoded : LowerParamIR.decode changedRows functionId = some changedFunction := by decide\n'+
  'theorem mutatedShape : terminalAtom (LowerParamIR.cuts changedFunction.program changedFunction.params) (.input (.reg 7)) = true := by decide\n'+
  'theorem mutatedIRRefused : validateIR changedRows functionId regionBytes basePC frameBytes 512 maps = false := by decide\n'+
  'def wrongCutMaps : List Mapping := maps.set '+cutIndex+' { ((maps['+cutIndex+']?).getD (Mapping.mk 0 [])) with address := '+badAddress+' }\n'+
  'def wrongStorageMaps : List Mapping := maps.set 0 { ((maps[0]?).getD (Mapping.mk 0 [])) with locations := ((maps[0]?).getD (Mapping.mk 0 [])).locations.set 0 (.reg 6) }\n'+
  'theorem wrongCutOrdered : ordered wrongCutMaps = true := by decide\n'+
  'theorem wrongCutRefused : validateIR rows functionId regionBytes basePC frameBytes 512 wrongCutMaps = false := by decide\n'+
  'theorem wrongStorageOrdered : ordered wrongStorageMaps = true := by decide\n'+
  'theorem wrongStorageRefused : validateIR rows functionId regionBytes basePC frameBytes 512 wrongStorageMaps = false := by decide\n'+
  foot(bindingName,['originalRow','mutatedDecoded','mutatedShape','mutatedIRRefused','wrongCutOrdered','wrongCutRefused','wrongStorageOrdered','wrongStorageRefused']);
compile(bindingName,bindingBody);
const bindingControls={mutatedIR:{rowIndex,before:readRow,after:changedRow,productionReturn:1},
  wrongCut:{cutIndex,address:badAddress},wrongStorage:{cutIndex:0,local:0,before:'.reg 7',after:'.reg 6'}};
console.log('ok binding controls: checked IR mutation, misaddressed cut, wrong live storage refused');

// A real arithmetic baseline remains outside this transfer-only parameter slice.
const sum=join(out,'sum.elf');
run('build-sum-scope',compiler,['build',ir,'--entry','sum','--no-opt','--no-store','-o',sum]);
const sumRegion=extract(readFileSync(sum));
compile('ParamArithmeticScope',head('ParamArithmeticScope',['LowerParamValidate'])+quote(sumRegion)+
  'theorem unsupported : LowerParamDecode.decode regionBytes basePC frameBytes = none := by decide\n'+
  foot('ParamArithmeticScope',['unsupported']));
for(const engine of ['native','interpreter']) {
  const r=run('sum-'+engine,compiler,['run',ir,'--entry','sum','--engine',engine,'--no-opt','--no-store']);
  ensure(r.stdout==='36\n'&&r.stderr==='','arithmetic scope witness mismatch');
}
run('axiom-audit','awk',['-f','formal/check-axiom-log.awk',log]);
writeFileSync(join(out,'summary.json'),JSON.stringify({witnesses,controls,bindingControls,observations,
  unsupported:{arithmetic:true,slices:true,vectors:true}},null,2)+'\n');
console.log('ok parameter replay: '+witnesses.length+' wrappers, '+controls.length+' separate ELF mutants');
