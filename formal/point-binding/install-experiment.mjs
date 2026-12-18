// This modifies ONLY the experiment's own detached stack. No production CLI,
// runtime, checker, seed or cache changes are proposed for integration.
import fs from 'node:fs';
import path from 'node:path';
const [stack, cases] = process.argv.slice(2);
if (!cases) throw Error('usage: install-experiment.mjs STACK APPROVED_CASES');
const read = p => fs.readFileSync(p,'utf8');
function modify(file, edits) {
  const p = path.join(stack,file); let s = read(p);
  for (const [from,to] of edits) {
    if (s.split(from).length !== 2) throw Error(`non-unique patch anchor in ${file}: ${from}`);
    s = s.replace(from,to);
  }
  fs.writeFileSync(p,s);
}
const approved = ['base','matrix'].map(label=>{
  const site = read(path.join(cases,label+'.approved.site')).trim().split(' ');
  if (site.length!==4 || site.some(x=>!/^\d+$/.test(x))) throw Error('invalid exported numeric site');
  const [f,pc,d,i]=site;
  const dest = path.join(stack,'src/native',`point-binding-${label}.vvair`);
  fs.copyFileSync(path.join(cases,label+'.approved.vvair'),dest);
  return `    if function == ${f}usize && text.as_str() == include_str!("point-binding-${label}.vvair") {\n        return Some((${pc}usize, ${d}usize, ${i}usize));\n    }`;
});
fs.writeFileSync(path.join(stack,'src/native/point_binding_experiment.vva'),`//! Disposable opt-in experiment, built only after external Lean replay.
use crate::ir::Program;

// Match the actual checked Program serialized at the emitter boundary. Full
// bytes, not a source name, query, digest or an externally supplied allow flag.
pub(super) fn site(program: &Program, function: usize) -> Option<(usize, usize, usize)> {
    if function != 0usize { return None; }
    let text = crate::ir_text::write(program);
${approved.join('\n')}
    None
}
`);
modify('src/native.vva',[
  ['mod spec_contracts;','mod spec_contracts;\nmod point_binding_experiment;'],
  ['    instruction_index: usize,\n    layout:', '    instruction_index: usize,\n    point_binding: Option<(usize, usize, usize)>,\n    layout:'],
  ['    fn place_address(&mut self, place: &Place, register: u8) -> Result<usize, Diagnostic> {\n        let mut ty', `    fn place_address(&mut self, place: &Place, register: u8) -> Result<usize, Diagnostic> {
        self.place_address_experiment(place, register, false)
    }
    fn place_address_experiment(&mut self, place: &Place, register: u8, omit_bound: bool) -> Result<usize, Diagnostic> {
        let mut ty`],
  ['                    self.check_compare(A, R11, 3, 3);', '                    if !omit_bound { self.check_compare(A, R11, 3, 3); }'],
  ['            Op::Read { dst, place, .. } => {\n                if place.projections.is_empty()', '            Op::Read { dst, place, moving } => {\n                if place.projections.is_empty()'],
  ['                let ty = self.place_address(place, SI)?;\n                let scalar', `                let omit_bound = match self.point_binding {
                    Some((pc, descriptor, index)) => !*moving && at == pc
                        && place.local == descriptor
                        && place.projections.as_slice() == &[Projection::Deref, Projection::Index(index)],
                    None => false,
                };
                let ty = self.place_address_experiment(place, SI, omit_bound)?;
                let scalar`],
  ['        instruction_index: !0usize,\n        layout,','        instruction_index: !0usize,\n        point_binding: point_binding_experiment::site(program, function_index),\n        layout,'],
]);
modify('src/check/driver.vva',[
  ['    if out.command == "check-library" {\n        out.path = "$toolchain/library-check.vva".to_string();\n    }\n    Ok(out)', `    if !matches!(out.command.as_str(), "build" | "run") || !out.path.ends_with(".vvair")
        || out.store_directory.is_some() || out.store_key.is_some() || out.inline_limit != Some(0usize)
        || out.unchecked || out.runtime_source.is_some() || out.image_key.is_some() {
        return Err("E_POINT_EXPERIMENT use only canonical checked IR with --no-opt --no-store, built-in runtime, run or build".to_string());
    }
    Ok(out)`],
  ['        let meaning = ir_text::read_located(&input, &options.path).map_err(|problem| report(&options.path, problem))?;\n        stats.mark("parse_ir")?;', `        let meaning = ir_text::read_located(&input, &options.path).map_err(|problem| report(&options.path, problem))?;
        if ir_text::write(&meaning) != input {
            return Err("E_POINT_EXPERIMENT input is not the exact canonical checked text".to_string());
        }
        stats.mark("parse_ir")?;`],
]);
