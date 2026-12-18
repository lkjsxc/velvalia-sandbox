// Independent parser-role and source-drift audit. This is not a proof of
// equivalence with the production parser or execution engines.
import fs from 'node:fs';
import {execFileSync} from 'node:child_process';
const [stack,out] = process.argv.slice(2);
if (!out) throw Error('usage: audit.mjs STACK OUTPUT_LEAN');
const git = (...a) => execFileSync('git',['-C',stack,...a],{encoding:'utf8'}).trim();
if(git('rev-parse','HEAD')!=='be4fe391788a97a34fdd28a30cd2a9dd65ee89e2')throw Error('audit stack drift');
for(const f of ['src/ir_text.vva','src/check/kernel.vva','src/check/kernel/spec_flow.vva','src/check/kernel/spec_index.vva','docs/ir.md']) {
  if(git('hash-object',f)!==git('rev-parse','HEAD:'+f))throw Error('audit source drift: '+f);
}
const text = fs.readFileSync(stack+'/src/ir_text.vva','utf8');
const kernel = fs.readFileSync(stack+'/src/check/kernel.vva','utf8');
const check=(h,why)=>{if(!h)throw Error(why)};
const instructions=text.slice(text.indexOf('fn instruction('),text.indexOf('fn instruction(')+18000);
const parser=op=>{
  const a=instructions.indexOf('        "'+op+'" =>');
  check(a>=0,'missing parser arm '+op);
  const b=instructions.indexOf('\n        "',a+1);
  return instructions.slice(a,b<0?undefined:b);
};
// Positions in canonical IR include the source-location token. The proof
// decoder receives the suffix with that token already removed.
function position(op,field) {
  const m=parser(op).match(new RegExp('\\b'+field+': (?:number|place|indices|word|flag)\\(words, (\\d+),'));
  check(m,'missing '+op+'.'+field);
  return Number(m[1])-1;
}
const place=text.slice(text.indexOf('fn place('),text.indexOf('fn instruction('));
for (const s of ['Place::local(number(words, start, line)?)','let mut at = start + 1','"deref" =>','Projection::Deref','"index" =>','number(words, at + 1, line)?','Projection::Index(index)','"field" =>','Projection::Field(index)'])
  check(place.includes(s),'place parser drift: '+s);
for(const s of ['consume(&mut state, types, function, *left, line)?;','consume(&mut state, types, function, *right, line)?;','consume(&mut state, types, function, *src, line)?;','for arg in args {','consume(&mut state, types, function, *arg, line)?;','put(&mut state, *dst, line)?;'])
  check(kernel.includes(s),'checker consumption anchor drift: '+s);
const ds=[['unit',0],['flag',1],['flag',1],['i64',3],['i64',3],['i64',3],['usize',4],['usize',4],['usize',4],['slice',7],['item',8],['vec',9],['sharedVec',10],['mutVec',11],['sharedItem',12]];
const leanList = xs=>'['+xs.map(s=>JSON.stringify(s)).join(',')+']';
const output=['import IRStepDecode','open Vva.IRStep','def auditDecls : List Decl := ['+ds.map(([ty,id])=>'⟨'+id+',.'+ty+',true⟩').join(',')+']'];
let count=0;
function test(sample,expect) {
  const w=sample.split(' ');
  const role=f=>w[position(w[0],f)];
  output.push('example : decodeRow auditDecls '+leanList(w)+' = some ('+expect(role,w)+') := by decide');
  count++;
}
const op=(name,...xs)=>'.op (.'+name+(xs.length?' '+xs.join(' '):'')+')';
test('int 3 42',r=>op('literal',r('dst'),r('value')));
test('unit 0',r=>op('unit',r('dst')));
test('read 3 copy 4',r=>op('copy',r('dst'),r('place')));
test('read 3 move 4',r=>op('move',r('dst'),r('place'),'false'));
test('assign 4 3',r=>op('move',r('place'),r('src'),'true'));
test('drop 4',r=>op('drop',r('place')));
for(const [symbol,ctor] of [['+','add'],['-','sub'],['*','mul']])
  test('binary 3 "'+symbol+'" 4 5',r=>op('arith',r('dst'),r('left'),r('right'),'.'+ctor));
for(const [symbol,ctor] of [['<','lt'],['<=','le']])
  test('binary 1 "'+symbol+'" 4 5',r=>op('cmp',r('dst'),r('left'),r('right'),'.'+ctor));
test('unary 1 "!" 2',r=>op('not',r('dst'),r('src')));
const proj=(w,field,delta)=>w[position(w[0],field)+delta];
test('read 3 copy 9 deref index 6',(r,w)=>op('readSlice',r('dst'),r('place'),proj(w,'place',3)));
test('intrinsic 11 "vec_new"',r=>op('newVec',r('dst')));
test('struct 10 3',r=>op('item',r('dst'),r('fields')));
test('borrow 13 mut 11',r=>op('borrow',r('dst'),r('place'),'true','none'));
test('borrow 12 shared 11',r=>op('borrow',r('dst'),r('place'),'false','none'));
test('borrow 14 shared 11 index 6',(r,w)=>op('borrow',r('dst'),r('place'),'false','(some '+proj(w,'place',2)+')'));
test('intrinsic 6 "vec_len" 12',r=>op('len',r('dst'),r('args')));
test('intrinsic 0 "vec_push" 13 10',(r,w)=>op('push',r('dst'),r('args'),proj(w,'args',1)));
test('read 3 copy 11 index 6 field 0',(r,w)=>op('readVec',r('dst'),r('place'),proj(w,'place',2)));
test('read 3 copy 14 deref field 0',r=>op('readLoan',r('dst'),r('place')));
test('if 1',r=>'.branch '+r('condition'));
test('return 3',r=>'.ret '+r('src'));
for(const [name,ctor] of [['loop','loop'],['else','otherwise'],['end','close'],['break','leave'],['continue','again']]){
  check(instructions.includes('"'+name+'" => Op::'),'missing control '+name);
  test(name,()=>'.'+ctor);
}
for(const row of ['binary 3 "wrapping_add" 4 5','continue-to 0','read 3 copy 11 index 6 field 1','assign 4 6','intrinsic 6 "vec_len" 13','call 3 0','borrow 13 mut 11 index 6','return 6','int 3 -1']){
  output.push('example : decodeRow auditDecls '+leanList(row.split(' '))+' = none := by decide');
}
fs.writeFileSync(out,output.join('\n')+'\n');
console.log('audited '+count+' admitted row shapes, with independently extracted operand positions');
