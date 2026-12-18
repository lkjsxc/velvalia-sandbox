// Optional external source audit, not a compiler or runtime dependency.
// Derive operand positions from the production text parser and touched fields
// from its independent checker's state transitions. Fail closed on source drift.
import fs from 'node:fs';
import {execFileSync} from 'node:child_process';
const [stack, transferTable, out] = process.argv.slice(2);
if (!out) throw Error('usage: audit.mjs STACK TRANSFER_TABLE_LEAN OUTPUT_LEAN');
const read = p => fs.readFileSync(p, 'utf8');
const kernel = read(`${stack}/src/check/kernel.vva`);
const text = read(`${stack}/src/ir_text.vva`);
const docs = read(`${stack}/docs/ir.md`);
const decoder = read(transferTable);
// Pin the independently inspected compiler source. Unknown effect helpers in a
// later stack require a new audit, rather than silently escaping the patterns.
const git = (...args) => execFileSync('git', ['-C', stack, ...args], {encoding:'utf8'}).trim();
if (git('rev-parse','HEAD') !== 'be4fe391788a97a34fdd28a30cd2a9dd65ee89e2') throw Error('audit stack changed');
for (const file of ['src/check/kernel.vva','src/check/kernel/spec_flow.vva','src/check/kernel/spec_index.vva','src/ir_text.vva','docs/ir.md']) {
  if (git('hash-object',file) !== git('rev-parse','HEAD:'+file)) throw Error('audit source changed: '+file);
}

function requireThat(ok, why) { if (!ok) throw Error(why); }
function section(s, start, end) {
  const a = s.indexOf(start); requireThat(a >= 0, `missing ${start}`);
  const b = s.indexOf(end, a + start.length); requireThat(b >= 0, `missing ${end}`);
  return s.slice(a, b);
}
const body = section(kernel, '        if !state.reachable {\n            continue;\n        }\n        match &instruction.op {', '        if state.reachable {\n            if let Some(pass)');
const control = section(kernel, '            Op::If { condition } => {\n                let predicate', '            Op::Loop => {');
function arm(start, end) { return section(body, `            Op::${start}`, `            Op::${end}`); }
const checker = {
  int: arm('Int { dst, .. }', 'Read { dst, place, moving }'),
  unit: arm('Int { dst, .. }', 'Read { dst, place, moving }'),
  read: arm('Read { dst, place, moving }', 'Borrow {'),
  borrow: arm('Borrow {', 'ViewRange {'),
  'view-range': arm('ViewRange {', 'Assign {'),
  assign: arm('Assign {', 'Drop { place }'),
  drop: arm('Drop { place }', 'Unary { dst, src, .. }'),
  unary: arm('Unary { dst, src, .. }', 'Binary {'),
  binary: arm('Binary {', 'Bind {'),
  if: control,
  return: arm('Return { src }', 'Break | Op::Continue'),
};
// Put/consume/forget are the checker's whole-local state updates; assignment
// updates live storage explicitly. Refuse if the underlying primitives drift.
for (const [start, end, needles] of [
  ['fn consume(', 'fn forget(', ['forget(state, local);']],
  ['fn forget(', 'fn put(', ['state.live.set(local, false);','state.maybe_live.set(local, false);']],
  ['fn put(', 'fn same_set', ['state.live.set(local, true);','state.maybe_live.set(local, true);']],
]) { const part = section(kernel,start,end); for (const n of needles) requireThat(part.includes(n), `${start}: missing ${n}`); }
// Independent sparse scalar/index analyses expose their own conservative
// touched slots. The certificate must include their union with admission's
// initialized/consumed slots, not just the concrete storage writes.
function flowArms(file) {
  const source = read(stack+'/src/check/kernel/'+file+'.vva');
  const part = section(source, 'fn transfer(state:', '\n}\n');
  const lines = part.split('\n');
  const starts = lines.map((l,i)=>/^        Op::/.test(l)?i:-1).filter(i=>i>=0);
  const arms = new Map();
  for (let i=0;i<starts.length;i++) {
    const arm = lines.slice(starts[i],starts[i+1]??lines.length).join('\n');
    const split = arm.indexOf('=>'); requireThat(split>=0,'flow arm has no arrow');
    for (const m of arm.slice(0,split).matchAll(/Op::([A-Za-z]+)/g)) arms.set(m[1],arm.slice(split+2));
  }
  return arms;
}
const scalarFlow = flowArms('spec_flow'), indexFlow = flowArms('spec_index');
const flowOps = {int:'Int',unit:'Unit',read:'Read',borrow:'Borrow','view-range':'ViewRange',assign:'Assign',drop:'Drop',unary:'Unary',binary:'Binary',if:'If',return:'Return',loop:'Loop',break:'Break',continue:'Continue',end:'End'};
function touched(analysis, op, words, scalar) {
  let part = analysis.get(flowOps[op]); requireThat(part!==undefined,'no independent flow arm '+op);
  if(op==='read' && words[2]==='copy') {
    requireThat(part.includes('if *moving'),'read touch conditional changed');
    part = part.replace('state.kill(eligible, place.local);','');
  }
  if(op==='borrow' && !scalar) {
    // Shared deref, not a mutable or unprojected borrow.
    requireThat(part.includes('if *mutable || place.projections.is_empty()'),'borrow touch conditional changed');
    part = part.replace('state.kill(eligible, place.local);','');
  }
  return [...part.matchAll(/state\.kill\(eligible, (?:\*(\w+)|(place\.local))\)/g)].map(m=>m[1]??m[2]);
}
// Check the documented operand roles as well as their parser positions.
const grammar = {
  int:'int DST VALUE', unit:'unit DST', drop:'drop PLACE',
  read:'read DST copy\\|move PLACE', assign:'assign SRC PLACE',
  binary:'binary DST OP LEFT RIGHT', borrow:'borrow DST shared\\|mut PLACE',
  'view-range':'view-range DST shared\\|mut exclusive\\|inclusive START END PLACE',
  unary:'unary DST OP SRC', if:'if CONDITION', return:'return SRC',
  loop:'loop', break:'break', continue:'continue', end:'end',
};
const cases = [
  ['int', 'int 11 42'], ['unit','unit 11'], ['drop','drop 12'],
  ['read','read 11 copy 12','copy'], ['read','read 11 move 12','move'],
  ['assign','assign 12 11','move'], ['binary','binary 11 "+" 12 13'],
  ['borrow','borrow 11 shared 12 deref'],
  ['view-range','view-range 11 shared exclusive 12 13 14 deref'],
  ['binary','binary 11 "<" 12 13'], ['binary','binary 11 "<=" 12 13'],
  ['unary','unary 11 "!" 12'], ['if','if 12'],
  ['read','read 11 copy 12 deref index 13'], ['return','return 12'],
  ['loop','loop'], ['break','break'], ['continue','continue'], ['end','end'],
];
// All transfer decoder alternatives must have sentinel coverage. The structured
// decoder's special comparison/read/control cases are tested explicitly below.
const transfer = section(decoder, '\ndef transfer :', '\nend Vva.Bounds');
for (const m of transfer.matchAll(/\["([a-z-]+)"[^\]]*\]/g)) requireThat(cases.some(c=>c[0]===m[1]), `untested transfer opcode ${m[1]}`);
const output = ['import BoundsFacts', 'open Vva.Bounds', 'set_option maxRecDepth 32768'];
for (const [op, sample, flow] of cases) {
  requireThat(docs.includes('`'+grammar[op]+'`'), `missing IR grammar ${op}`);
  const roles = grammar[op].split(' ');
  const words = sample.split(' ');
  const part = checker[op];
  let written = [], source, dest, writePositions = [], sourcePosition, destPosition;
  if (part) {
    // The only conditional consume in this fragment is the moving Read.
    let effects = part;
    if (op === 'read') {
      requireThat(part.includes('if *moving {') && part.includes('if place.projections.is_empty() {'), 'read ownership branch drift');
      if (words[2] === 'copy') effects = effects.replace(/consume\(&mut state, types, function, place\.local, line\)\?/g, '');
    }
    const fields = [];
    for (const m of effects.matchAll(/(?:put\(&mut state, \*(\w+), line\)|consume\(&mut state, types, function, (?:\*(\w+)|(place\.local)), line\)|forget\(&mut state, (place\.local)\)|state\.live\.set\((place\.local), true\))/g)) fields.push(m.slice(1).find(Boolean));
    requireThat(fields.length > 0, `no effects extracted for ${op}`);
    fields.push(...touched(scalarFlow,op,words,true),...touched(indexFlow,op,words,false));
    const parserStart = text.indexOf(`        "${op}" =>`);
    requireThat(parserStart >= 0, `no parser for ${op}`);
    const next = text.indexOf('\n        "', parserStart+1);
    const parser = text.slice(parserStart,next);
    const fieldIndex = field => {
      const key = field === 'place.local' ? 'place' : field;
      const f = parser.match(new RegExp(`\\b${key}: (?:number|place)\\(words, (\\d+), line\\)`));
      requireThat(f, `missing parser field ${op}.${field}`);
      const position = Number(f[1])-1;
      requireThat(roles[position]===key.toUpperCase(), `document/parser role drift ${op}.${field}`);
      return position;
    };
    writePositions = [...new Set(fields.map(fieldIndex))].sort((a,b)=>a-b);
    written = writePositions.map(p=>Number(words[p]));
    requireThat(written.every(Number.isSafeInteger), `bad fields ${op}`);
    if (flow) { sourcePosition = fieldIndex(op==='assign'?'src':'place.local'); destPosition = fieldIndex(op==='assign'?'place.local':'dst'); source = Number(words[sourcePosition]); dest = Number(words[destPosition]); }
  } else {
    requireThat(touched(scalarFlow,op,words,true).length===0 && touched(indexFlow,op,words,false).length===0,'control touches a slot');
    // These structured edges alter reachability, not concrete slots. Check the
    // production control-arm classification; join effects are not writes.
    requireThat(kernel.includes('Op::If { .. } | Op::Else | Op::End | Op::Loop => {}') &&
      kernel.includes('Op::Break | Op::Continue | Op::BreakTo { .. } | Op::ContinueTo { .. } => {'), 'control classification drift');
  }
  const list = '['+words.map(x=>JSON.stringify(x)).join(', ')+']';
  const symbolic = words.map((w,i)=>/^\d+$/.test(w)?'v'+i:JSON.stringify(w));
  const vars = symbolic.filter(w=>/^v\d+$/.test(w));
  const symbolList = '['+symbolic.join(', ')+']';
  const num = p=>' (← Vva.Input.decimal '+symbolic[p]+'.toList)';
  const expectedTransfer = flow
    ? '.'+flow+num(destPosition)+num(sourcePosition)
    : '.forget ['+writePositions.map(num).join(', ')+']';
  const rhs = writePositions.length ? '(do return '+expectedTransfer+')' : 'some (.forget [])';
  const params = vars.length?' ('+vars.join(' ')+' : String)':'';
  output.push('example'+params+' : decodedAudit '+symbolList+' = '+rhs+' := rfl');

  const expected = '['+written.join(', ')+']';
  const directional = flow ? ` && (decodedAudit ${list}).any (fun t => origin [t] ${dest} == some ${source})` : '';
  output.push(`example : ((decodedAudit ${list}).any (fun t => ${expected}.all (fun w => (transferWrites t).contains w))${directional}) = true := by decide`);
  console.log(`${sample}: checker writes ${written.join(',')}${flow?`; origin ${dest} <- ${source}`:''}`);
}
fs.writeFileSync(out, output.join('\n')+'\n');
