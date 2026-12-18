#!/usr/bin/env node
import assert from 'node:assert/strict';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import {spawnSync} from 'node:child_process';
import {normalize,rank,incidence,inputLocations} from './blocker-sets.mjs';
const synthetic={kind:'inspection',reason:'complete context required: where-clause or outlives context',contract:'f',cause:{code:'E_UNSUPPORTED',message:'unsupported construct: extern'}};
assert.equal(normalize(synthetic),'where clause');
assert.equal(normalize({...synthetic,reason:'complete context required: macro, trait, iterator, closure or generated-helper inputs'}),null);
assert.equal(normalize({...synthetic,kind:'source',reason:'the authored item overlaps a refused source region'}),'extern');
assert.equal(normalize({...synthetic,kind:'coherence',reason:'implementation coherence depends on refused source',contract:'std::hash::Hasher'}),'coherence-on-refused-producer of trait std::hash::Hasher / extern');
const rows=[
 {key:'a',status:'blocked',blockers:['A'],inspection_complete:true},
 {key:'b',status:'blocked',blockers:['B'],inspection_complete:false},
 {key:'ab',status:'blocked',blockers:['A','B'],inspection_complete:true},
 {key:'abc',status:'blocked',blockers:['A','B','C'],inspection_complete:false},
 {key:'ok',status:'checked',blockers:[],inspection_complete:true},
];
const ranking=rank(rows), pair=ranking.pairs.find(e=>e.causes.join() === 'A,B');
assert.equal(pair.exact_observed,1);assert.equal(pair.combined_observed,3);assert.equal(pair.exact_closed,1);assert.equal(pair.combined_closed,2);assert.equal(pair.actual_admissions,0);
assert.deepEqual(pair.rows,['a','b','ab']);
assert.deepEqual(incidence(rows).map(({cause,observed,closed,open})=>({cause,observed,closed,open})),[
 {cause:'A',observed:3,closed:2,open:1},{cause:'B',observed:3,closed:1,open:2},{cause:'C',observed:1,closed:0,open:1},
]);
assert.deepEqual(inputLocations([{cwd:'/old/sozu'},{cwd:'/old/sozu'},{cwd:'/old/dom'}],'/restored'),{'/old/sozu':'/restored/sozu','/old/dom':'/restored/dom'});
assert.deepEqual(inputLocations([{cwd:'/old/sozu'}],null),{'/old/sozu':'/old/sozu'});
assert.throws(()=>inputLocations([{cwd:'/first/dom'},{cwd:'/second/dom'}],'/restored'),/distinct directory names/);
const compilerArg=process.argv[2];
if(!compilerArg){console.log('ok blocker sets: independent normalization, singleton/pair accounting and row incidence');process.exit(0);}
const compiler=path.resolve(compilerArg), baseline=process.argv[3]?path.resolve(process.argv[3]):compiler;
const library=path.resolve('library');fs.mkdirSync('target',{recursive:true});
const directory=fs.mkdtempSync(path.resolve('target/blocker-sets-test.'));
const specimens={
 macros:`fn refused() { unsafe { 1; } }\nmacro_rules! local { () => { 1 }; }\nmod nested { macro_rules! other { () => { 2 }; } }\nfn probe() -> i64 { local!() + nested::other!() }\n`,
 fields:`fn refused() { unsafe { 1; } }\nstruct Holder { value: i64 }\nimpl Holder { fn read(&self) -> i64 { self.value + missing() } fn other(&self) -> i64 { self.value } }\n`,
 applied_impl:`extern crate absent;\ntrait Value<T> { fn get(&self, value: T) -> i64; }\nstruct Holder { value: i64 }\nimpl Value<i32> for Holder { fn get(&self, value: i32) -> i64 { self.value } }\n`,
 bound_owners:`extern crate absent;\ntrait A { fn a(&self) -> i64; }\ntrait B { fn b(&self) -> i64; }\nfn both<T: A + B>(value: T) -> i64 { value.a() }\n`,
 siblings:`extern crate absent;\nstruct A { value: i64 }\nstruct B { value: i64 }\nfn siblings(a: A, b: B) -> i64 where A: Clone { let c = || 1; 7 }\nfn independent() -> i64 { 42 }\n`,
 callables:`extern crate absent;\nfn siblings(a: fn() -> i64, b: fn() -> i64) -> i64 { 7 }\nfn independent() -> i64 { 42 }\n`,
 nominal_where:`extern crate absent;\ntrait Read { fn read(&self) -> i64; }\nstruct Holder<T> where T: Read { value: T }\nfn probe<T>(value: &Holder<T>) -> i64 where T: Read { let c = || 1; 7 }\nfn independent() -> i64 { 42 }\n`,
 callees:`extern crate absent;\nfn first() -> i64 where i64: Clone { 1 }\nfn second() -> i64 { let f = || 2; 2 }\nfn root() -> i64 { first() + second() }\n`,
 producers:`extern crate absent;\nmod hidden { unsafe fn opaque() {} }\ntrait Measure { fn value(&self) -> i64; }\nfn measured<T: Measure>(value: T) -> i64 { value.value() }\n`,
 poison:`unknown!();\nfn values() -> i64 { missing() + 1 }\n`,
 traits:`extern crate absent;\ntrait Pair { fn required(&self) -> i64; fn one(&self) -> i64 { 1 } fn two(&self) -> i64 where Self: Sized { 2 } }\nfn simple() -> i64 { 42 }\n`,
};
function run(exe,file,mode,measurement){const args=['check',file,'--library-dir',library,'--debug-assertions',mode,'--no-store'];if(measurement)args.push('--blocker-sets');const r=spawnSync(exe,args,{encoding:'utf8',maxBuffer:128*1024*1024});if(r.error)throw r.error;assert.equal(r.status,1);assert.equal(r.signal,null);assert.equal(r.stdout,'');const lines=r.stderr.split('\n');const ordinary=lines.filter(l=>!l.startsWith('VELVALIA_BLOCKER_SETS ')).join('\n');const catalogs=lines.filter(l=>l.startsWith('VELVALIA_ITEMS '));assert.equal(catalogs.length,1);const catalog=JSON.parse(catalogs[0].slice(16));const measured=lines.filter(l=>l.startsWith('VELVALIA_BLOCKER_SETS '));assert.equal(measured.length,measurement?1:0);return {ordinary,catalog,measurement:measurement?JSON.parse(measured[0].slice(23)):null};}
let controls=0;
for(const [name,text]of Object.entries(specimens)){
 const file=path.join(directory,name+'.vva');fs.writeFileSync(file,text);
 for(const mode of ['off','on']){
  const before=run(baseline,file,mode,false), off=run(compiler,file,mode,false), on=run(compiler,file,mode,true);
  assert.equal(off.ordinary,before.ordinary,name+' baseline raw output');assert.equal(on.ordinary,before.ordinary,name+' mode-on raw output');
  assert.equal(on.measurement.items.length,before.catalog.items.length);
  for(let i=0;i<before.catalog.items.length;i++){const a=before.catalog.items[i],b=on.measurement.items[i];assert.equal(b.id,a.id);assert.equal(b.status,a.status);assert.deepEqual(b.first_cause,a.cause);assert.equal(b.first_reason,a.reason);}
  const find=n=>{const row=before.catalog.items.find(r=>r.name===n);assert(row,`${name}: ${n}`);return on.measurement.items.find(r=>r.id===row.id);};
  if(name==='siblings'){
   const r=find('siblings'),categories=r.blockers.map(normalize);assert(categories.includes('nominal where predicate needs a declared type parameter'));assert(!categories.includes('nominal/generic/callable type'));assert(categories.includes('closure inputs'));assert(r.unknown.length>0);assert.equal(find('independent').blockers.length,0);
  }
  if(name==='callables'){
   const r=find('siblings'),callable=r.blockers.filter(o=>normalize(o)==='nominal/generic/callable type');assert(callable.some(o=>o.line===2&&o.column===16));assert(callable.some(o=>o.line===2&&o.column===32));assert(r.unknown.length>0);assert.equal(find('independent').blockers.length,0);
  }
  if(name==='nominal_where'){
   const r=find('probe'),categories=r.blockers.map(normalize);assert(categories.includes('closure inputs'));assert(!categories.some(c=>c.includes('where')));assert(!categories.includes('nominal/generic/callable type'));assert(r.unknown.length>0);assert.equal(find('independent').blockers.length,0);
  }
  if(name==='callees'){const r=find('root'),categories=r.blockers.map(normalize);assert(categories.includes('nominal where predicate needs a declared type parameter'));assert(categories.includes('closure inputs'));assert(r.dependencies.length>=2);}
  if(name==='producers'){const r=find('measured'),messages=r.blockers.filter(o=>o.kind==='coherence').map(o=>o.cause.message);assert(messages.some(x=>x.includes('extern')));assert(messages.some(x=>x.includes('unsafe')));}
  if(name==='fields')assert(!on.measurement.items.flatMap(r=>r.blockers).some(o=>o.reason.includes('receiver use outside a direct field')));
  if(name==='applied_impl')assert(!on.measurement.items.flatMap(r=>r.blockers).some(o=>normalize(o)==='applied bound'));
  if(name==='bound_owners'){const r=find('both');const coherent=r.blockers.filter(o=>o.kind==='coherence');assert(coherent.some(o=>o.contract==='A'));assert(!coherent.some(o=>o.contract==='B'||o.contract==='both'));}
  if(name==='macros'){const m=find('probe').blockers.filter(o=>o.kind==='macro');assert(m.some(o=>o.contract==='nested::other'));assert(!m.some(o=>o.contract==='local'));}
  if(name==='poison')assert(find('values').unknown.length>0);
  if(name==='traits')assert.equal(find('simple').blockers.length,0);
  controls++;
 }
}
const clean=path.join(directory,'clean.vva');fs.writeFileSync(clean,'fn probe() -> i64 { 42 }\n');
for(const enabled of [false,true]){const r=spawnSync(compiler,['check',clean,'--no-store',...(enabled?['--blocker-sets']:[])],{encoding:'utf8'});assert.equal(r.status,0);assert.equal(r.stdout,'');assert.equal(r.stderr,'');}
const refused=spawnSync(compiler,['run',clean,'--blocker-sets'],{encoding:'utf8'});assert.notEqual(refused.status,0);assert(refused.stderr.includes('E_USAGE --blocker-sets requires source check'));
console.log(`ok blocker sets: ${controls} raw baseline/off/on controls; independent siblings, transitive callees, multiple coherence producers, open poison, trait alternatives, clean source and check-only option; ${directory}`);
