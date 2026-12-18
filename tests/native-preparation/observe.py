"""Instrument private source copies. Pin each probe to the code it measures."""
from pathlib import Path
import sys

root = Path(sys.argv[1])
queue = (root / "native/preparation.vva").exists()


def edit(file, old, new, count=1):
    path = root / (file + ".vva")
    text = path.read_text()
    if text.count(old) != count:
        raise SystemExit(f"{path}: expected {count} copies of {old!r}, saw {text.count(old)}")
    path.write_text(text.replace(old, new))


event_type = "Vec<(usize, usize, usize, usize)>"
edit("x86", "pub struct Assembler {", f"""pub struct Assembler {{
    pub events: {event_type},
    pub image_visits: usize,""")
edit("x86", "            base: 0usize,", "            base: 0usize, events: Vec::new(), image_visits: 0,")
edit("x86", "impl Assembler {", """impl Assembler {
    pub fn record(&mut self, wave: usize, kind: usize, index: usize) {
        self.events.push((wave, kind, index, self.bytes.len()));
    }""")
edit("x86/units", "struct Linkable {", f"struct Linkable {{ pub events: {event_type},")
edit("x86/units", "Ok(Linkable { bytes:", "Ok(Linkable { events: self.events, bytes:")
edit("native/units", "code: Linkable { bytes:", "code: Linkable { events: Vec::new(), bytes:")
edit("native/units", "    code: Linkable,\n    symbols:", "    pub code: Linkable,\n    symbols:")
edit("native/units", "if !unit.imported(index) {", "if !unit.imported(index) {\n            a.record(0, 0, index);")
edit("native/units", "for index in 0usize..runtime_functions.len() {",
     "for index in 0usize..runtime_functions.len() {\n        a.record(0, 2, index);")
edit("native/units/table_tests", "for disk in vec![false, true] {", """
        crate::capture(world, &format!("table-{case}"), &expected.bytes, &expected.events);
        for disk in vec![false, true] {""")
edit("native/units/table_tests", "assert_eq!(actual.data_offset, data_offset);",
     "assert_eq!(actual.code.events, expected.events);\n            assert_eq!(actual.data_offset, data_offset);")
edit("native/uefi", "pub(crate) struct Image {", f"pub(crate) struct Image {{ pub events: {event_type},")
edit("native/uefi", "if let Some(leaf) = self.machine.as_ref()",
     "a.record(0, 0, index);\n                if let Some(leaf) = self.machine.as_ref()")
edit("native/uefi", "let platform_text = entry_text", "let events = a.events.clone();\n        let platform_text = entry_text")
edit("native/uefi", "Ok(Image { bytes, platform_text", "Ok(Image { events, bytes, platform_text")
edit("native/image_data", "for instruction in &function.body {",
     "for instruction in &function.body { a.image_visits += 1usize;")

# Restoration is recorded after both copy validation and successful append.
cache = "native/cache"
edit(cache, "pub prefix: usize,", """pub prefix: usize, pub restores: Vec<usize>,
    pub image_tests: usize, pub skipped: usize, pub dependencies: [usize; 2],""")
edit(cache, "if let Some(fragment) = decode(&payload) {", """if let Some(mut fragment) = decode(&payload) {
            if index == 2 && (cache.namespace == "bad-append" || cache.namespace == "bad-copy") {
                cache.skipped += 1;
                // A rejected dependency would spuriously make function 1 live.
                let at = if cache.namespace == "bad-append" { fragment.bytes.len() } else { 0usize };
                fragment.references.push(FragmentReference { at, label: selection.functions[1], site: fragment.site });
                if cache.namespace == "bad-copy" {
                    fragment.copies.push(crate::x86::CopySite { start: 0, end: 1, function: 0, instruction: 0,
                        subsite: 0, ty: ir::I64, width: 8, tags: 0 });
                }
            }""")
edit(cache, "                for reference in &fragment.references {",
     "                cache.restores.push(index);\n                for reference in &fragment.references {")
for i, kind in enumerate(["function", "drop"]):
    mark = (f"demand.require_{kind}(reference.label - start);" if queue else
            "needed" + ("_drops" if i else "") + "[reference.label - start] = true;")
    guard = ('if cache.namespace == "omit-one" && cache.skipped == 0 { cache.skipped += 1; } else { '
             + mark + ' }') if i == 0 else mark
    edit(cache, mark, f"cache.dependencies[{i}] += 1;\n                            {guard}")

edit("native", "pub struct PreparedImage {\n    assembler:", """pub struct PreparedImage {
    pub restores: Vec<usize>, pub counts: [usize; 15], pub assembler:""")
edit("native", "records, prefix: 0 };", """records, prefix: 0, restores: Vec::new(),
        image_tests: 0, skipped: 0, dependencies: [0usize; 2] };""")
edit("native", "fn prepare_program(", """pub(crate) fn model(runtime: &Runtime) -> PreparedImage {
    let program = runtime.checked_program();
    let function = runtime.entry(runtime::Entry::Allocate);
    let entry = Entry { function, arguments: vec![0i64; program.functions[function].params], result_fd: None };
    prepare_program(program, runtime, entry, true, None, None, None, None).unwrap()
}
fn observed(n: &mut usize) -> bool { *n += 1; true }
fn prepare_program(""")
edit("native", "let layout = Layouts::new(program)?;", """let mut counts = [0usize; 15];
    let mut type_tests = 0usize;
    let mut instruction_tests = 0usize;
    let layout = Layouts::new(program)?;""")
edit("native", "let region = a.region_kind(if profile.is_some()",
     "a.record(0, 2, index);\n            let region = a.region_kind(if profile.is_some()")
edit("native", "    let code_end = a.bytes.len();", "    counts[11] = a.image_visits;\n    let code_end = a.bytes.len();")
end = """let restores = if let Some(hit) = cache {
        counts[4] = hit.image_tests;
        counts[12] = hit.dependencies[0]; counts[13] = hit.dependencies[1]; counts[14] = hit.skipped;
        hit.restores.clone()
    } else { Vec::new() };
    counts[2] = type_tests; counts[3] = instruction_tests;
    """
if queue:
    prep = "native/preparation"
    edit(prep, "pub flags: u64,", "pub flags: u64, pub visits: (usize, usize),")
    edit(prep, "let mut flags = 0u64;", "let mut flags = 0u64; let mut visits = (0usize, 0usize);")
    edit(prep, "for ty in &program.types {", "for ty in &program.types { visits.0 += 1;")
    edit(prep, "for instruction in &function.body {", "for instruction in &function.body { visits.1 += 1;")
    edit(prep, "Features { flags, image_ref_body }", "Features { flags, image_ref_body, visits }")
    edit("native", "let features = census(program);",
         "let features = census(program); type_tests = features.visits.0; instruction_tests = features.visits.1;")
    edit(prep, "    wave: usize,", "    pub wave: usize, pub stats: [usize; 5],")
    edit(prep, "            wave: 0,", "            wave: 0, stats: [0usize; 5],")
    edit(prep, "let state = self.", "self.stats[0] += 1;\n        let state = self.", 2)
    edit(prep, "if state == 0 &&", "if state & REQUIRED == 0 { self.stats[1] += 1; }\n        if state == 0 &&", 2)
    edit(prep, "self.pending.push((!wave, !slot));", """self.pending.push((!wave, !slot));
        self.stats[2] += 1; self.stats[4] = self.stats[4].max(self.pending.len());""")
    edit(prep, "self.wave = !wave;", "self.stats[3] += 1; self.wave = !wave;")
    heap = "library/binary_heap"
    edit(heap, "    values: Vec<T>,", "    values: Vec<T>, pub comparisons: usize,")
    edit(heap, "Self { values: Vec::new() }", "Self { values: Vec::new(), comparisons: 0 }")
    for call in ("push_by(&mut self.values, value, ", "pop_by(&mut self.values, "):
        returns = call.startswith("pop")
        edit(heap, call + "|left: &T, right: &T| *left < *right)" + ("" if returns else ";"),
             "let mut count = 0usize;\n        " + ("let result = " if returns else "") + call +
             "|left: &T, right: &T| { count += 1; *left < *right });\n        self.comparisons += count;" +
             (" result" if returns else ""))
    edit(prep, "    pending: BinaryHeap<", "    pub pending: BinaryHeap<")
    edit("native", "let body_start = a.bytes.len();",
         "counts[0] += 1; a.record(demand.wave, 0, index);\n                    let body_start = a.bytes.len();")
    drop = "emit_drop(&mut a, p, &selection, ty, &mut demand)?"
    edit("native", "Work::Drop(ty) => " + drop + ",",
         "Work::Drop(ty) => { counts[1] += 1; a.record(demand.wave, 1, ty); " + drop + "; }")
    edit("native/units", "emit_drop(a, p, selection, ty, demand)?;",
         "a.record(demand.wave, 1, ty);\n        emit_drop(a, p, selection, ty, demand)?;")
    end += """for index in 0usize..4usize { counts[index + 5] = demand.stats[index]; }
    counts[9] = demand.pending.comparisons; counts[10] = demand.stats[4];
    """
else:
    # Count actual short-circuit predicates, including workers and regions.
    edit("native", ".any(|ty| matches!", ".any(|ty| observed(&mut type_tests) && matches!", 7)
    edit("native", ".any(|instruction|", ".any(|instruction| observed(&mut instruction_tests) &&", 15)
    edit(cache, ".any(|instruction| matches!", ".any(|instruction| observed(&mut cache.image_tests) && matches!")
    edit("native", "if needed[index] && !emitted[index]", "counts[0] += 1;\n                if needed[index] && !emitted[index]")
    edit("native", "if needed_drops[ty] && !emitted_drops[ty]", "counts[1] += 1;\n                if needed_drops[ty] && !emitted_drops[ty]")
    for file, n in [("native", 1), ("native/units", 2)]:
        edit(file, "loop {\n" + (" " * (12 if file == "native" else 8)) + "let mut progress = false;",
             "let mut wave = 0usize;\n    loop {\n        let mut progress = false;", n)
        edit(file, "emit_drop(&mut a, p, &selection, ty, &mut needed_drops, &mut needed)?;",
             "a.record(wave, 1, ty);\n                emit_drop(&mut a, p, &selection, ty, &mut needed_drops, &mut needed)?;", n)
        edit(file, "if !progress {", "wave += 1;\n        if !progress {", n)
    edit("native", "let body_start = a.bytes.len();", "a.record(wave, 0, index);\n                    let body_start = a.bytes.len();")
edit("native", "Ok(PreparedImage { assembler:", end + "Ok(PreparedImage { restores, counts, assembler:")

# A clock exists only for uncached graph and workload observations. Preserve
# the actual level at which the old worker and region predicates short-circuit.
edit("native", "[usize; 15]", "[usize; 17]")
edit("native", "[0usize; 15]", "[0usize; 17]")
edit("native", "    prepare_program(", "    prepare_program(None, ", 5)
edit("native", "fn prepare_program(", """fn tick(timer: &mut Option<Clock>) -> usize {
    if let Some(clock) = timer { clock.nanoseconds().unwrap() as usize } else { 0usize }
}
pub(crate) fn timed(clock: Clock, checked: &CheckedProgram, runtime: &Runtime,
    function: usize, grants: &[ir::EntryGrant]) -> Result<PreparedImage, Diagnostic> {
    let entry = Entry { function, arguments: vec![0i64; grants.len()], result_fd: None };
    prepare_program(Some(clock), checked.program(), runtime, entry, false, None, Some(grants), None, None)
}
fn prepare_program(mut timer: Option<Clock>,""")
edit("native", "let layout = Layouts::new(program)?;", """let begin = tick(&mut timer);
    let layout = Layouts::new(program)?;
    counts[15] = tick(&mut timer) - begin;""")
start = "let features = census(program);" if queue else "let listener_reuse = program.functions.iter()"
edit("native", start, "let begin = tick(&mut timer);\n    " + start)
edit("native", "let mut a = Assembler::new();", "counts[16] = tick(&mut timer) - begin;\n    let mut a = Assembler::new();")
if not queue:
    for kinds, helper in [("Image | TypeKind::Channel | TypeKind::Worker", "workers"),
                          ("Image | TypeKind::ReadRegion", "read_region")]:
        predicate = f"program.types.iter().any(|ty| observed(&mut type_tests) && matches!(ty.kind, TypeKind::{kinds}))"
        edit("native", f"if {predicate} {{ {helper}::emit", f"""let begin = tick(&mut timer);
    let enabled = {predicate};
    counts[16] += tick(&mut timer) - begin;
    if enabled {{ {helper}::emit""")
