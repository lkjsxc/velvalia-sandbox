# Additional independent matched edits. Each pair starts at its baseline.
# Effects are static inputs only; no mutant is run.

begin 'authority' 'broad-read-bounded' 'document_units' 'Read a granted file inside a stdout-only ceiling'
lk 'pub fn main(output: Stdout) {' 'pub fn main(output: Stdout, mut root: ReadDirectory) { let _ = root.open("input.txt").unwrap().read_to_end();'
rs 'fn main() {' 'fn main() { let _ = std::fs::read("input.txt");'
end

begin 'authority' 'broad-read-unbounded' 'extra' 'Read a granted file without an explicit ceiling'
lk 'fn main() -> i64 {' 'fn main(mut root: ReadDirectory) -> i64 { let _ = root.open("input.txt").unwrap().read_to_end();'
rs 'fn run() -> i64 {' 'fn run() -> i64 { let _ = std::fs::read("input.txt");'
end

begin 'authority' 'broad-write-bounded' 'schedule_units' 'Write a granted file inside a stdout-only ceiling'
lk 'pub fn main(output: Stdout) {' 'pub fn main(output: Stdout, mut root: Directory) { let _ = root.create("output.txt").unwrap().write_all(b"review");'
rs 'fn main() {' 'fn main() { let _ = std::fs::write("output.txt", b"review");'
end

begin 'authority' 'broad-write-unbounded' 'owned' 'Write a granted file without an explicit ceiling'
lk 'fn main() -> i64 {' 'fn main(mut root: Directory) -> i64 { let _ = root.create("output.txt").unwrap().write_all(b"review");'
rs 'fn run() -> i64 {' 'fn run() -> i64 { let _ = std::fs::write("output.txt", b"review");'
end

begin 'authority' 'broad-spawn-bounded' 'document_units' 'Spawn a local executable with captured output inside a stdout-only ceiling'
lk 'pub fn main(output: Stdout) {' 'pub fn main(mut world: World) { let mut bin = world.directory("/bin").unwrap(); let executable = bin.open("true").unwrap(); let input = world.temporary_file().unwrap(); let output = world.temporary_file().unwrap(); let errors = world.temporary_file().unwrap(); let result = world.temporary_file().unwrap(); let mut process = world.process(); let arguments: Vec<Vec<u8>> = Vec::new(); let mut child = process.spawn_file(&executable, &arguments, &input, &output, &errors, &result).unwrap(); let _ = child.wait(); let output = world.stdout();'
rs 'fn main() {' 'fn main() { let _ = std::process::Command::new("/bin/true").env_clear().output();'
end

begin 'authority' 'broad-spawn-unbounded' 'extra' 'Spawn a local executable with captured output without an explicit ceiling'
lk 'fn main() -> i64 {' 'fn main(mut world: World) -> i64 { let mut bin = world.directory("/bin").unwrap(); let executable = bin.open("true").unwrap(); let input = world.temporary_file().unwrap(); let output = world.temporary_file().unwrap(); let errors = world.temporary_file().unwrap(); let result = world.temporary_file().unwrap(); let mut process = world.process(); let arguments: Vec<Vec<u8>> = Vec::new(); let mut child = process.spawn_file(&executable, &arguments, &input, &output, &errors, &result).unwrap(); let _ = child.wait();'
rs 'fn run() -> i64 {' 'fn run() -> i64 { let _ = std::process::Command::new("/bin/true").env_clear().output();'
end

begin 'authority' 'broad-network-bounded' 'schedule_units' 'Connect to a granted loopback TCP endpoint inside a stdout-only ceiling'
lk 'pub fn main(output: Stdout) {' 'pub fn main(output: Stdout, mut target: Connector) { let _ = target.connect();'
rs 'fn main() {' 'fn main() { let _ = std::net::TcpStream::connect(("127.0.0.1", 9));'
end

begin 'authority' 'broad-network-unbounded' 'methods_views' 'Connect to a granted loopback TCP endpoint without an explicit ceiling'
lk 'fn main() -> i64 {' 'fn main(mut target: Connector) -> i64 { let _ = target.connect();'
rs 'fn run() -> i64 {' 'fn run() -> i64 { let _ = std::net::TcpStream::connect(("127.0.0.1", 9));'
end

begin 'authority' 'broad-environment-bounded' 'document_units' 'Read a named environment variable inside a stdout-only ceiling'
lk 'pub fn main(output: Stdout) {' 'pub fn main(output: Stdout, mut value: Environment) { let _ = value.get();'
rs 'fn main() {' 'fn main() { let _ = std::env::var_os("REFUSAL_YIELD_VALUE");'
end

begin 'authority' 'broad-environment-unbounded' 'owned' 'Read a named environment variable without an explicit ceiling'
lk 'fn main() -> i64 {' 'fn main(mut value: Environment) -> i64 { let _ = value.get();'
rs 'fn run() -> i64 {' 'fn run() -> i64 { let _ = std::env::var_os("REFUSAL_YIELD_VALUE");'
end

begin 'guard' 'broad-guard-next-day' 'schedule_units' 'Remove positive day precondition'
lkf 'planner' '#[requires(day >= 1usize)]
' ''
rsf 'planner' '    assert!(day >= 1usize);
' ''
end

begin 'guard' 'broad-guard-capacity' 'schedule_units' 'Remove positive capacity precondition'
lkf 'planner' '#[requires(capacity >= 1usize)]
' ''
rsf 'planner' '    assert!(capacity >= 1usize);
' ''
end

begin 'guard' 'broad-guard-effort' 'schedule_units' 'Remove positive effort precondition'
lkf 'planner' '#[requires(effort >= 1usize)]
' ''
rsf 'planner' '    assert!(effort >= 1usize);
' ''
end

begin 'guard' 'broad-guard-start' 'schedule_units' 'Remove positive start precondition'
lkf 'planner' '#[requires(start >= 1usize)]
' ''
rsf 'planner' '    assert!(start >= 1usize);
' ''
end

begin 'guard' 'broad-guard-count' 'schedule_units' 'Remove positive count precondition'
lkf 'planner' '#[requires(count >= 1usize)]
' ''
rsf 'planner' '    assert!(count >= 1usize);
' ''
end

begin 'guard' 'broad-guard-depth' 'document_units' 'Widen component depth precondition'
lkf 'components' '#[requires(depth <= 8usize)]' '#[requires(depth <= 9usize)]'
[[ $(grep -Fc 'assert!(depth <= 8usize);' "$dir/src/components.rs") == 3 ]] || fail "expected three Rust implementations"
sed -i 's/depth <= 8usize/depth <= 9usize/g' "$dir/src/components.rs"
end

begin 'guard' 'broad-guard-epoch' 'document_units' 'Widen component epoch precondition'
lkf 'components' '#[requires(epoch <= 16usize)]' '#[requires(epoch <= 17usize)]'
[[ $(grep -Fc 'assert!(epoch <= 16usize);' "$dir/src/components.rs") == 3 ]] || fail "expected three Rust implementations"
sed -i 's/epoch <= 16usize/epoch <= 17usize/g' "$dir/src/components.rs"
end

begin 'guard' 'broad-guard-later' 'schedule_units' 'Remove one bound from later postcondition'
lkf 'core' '#[ensures(result >= left)]
' ''
rsf 'core' '    assert!(result >= left);
' ''
end

begin 'guard' 'broad-guard-earlier' 'schedule_units' 'Remove one bound from earlier postcondition'
lkf 'core' '#[ensures(result <= right)]
' ''
rsf 'core' '    assert!(result <= right);
' ''
end

begin 'guard' 'broad-guard-positive-result' 'schedule_units' 'Remove positive effort-days postcondition'
lkf 'planner' '#[ensures(result >= 1usize)]
' ''
rsf 'planner' '    let result = (effort - 1usize) / capacity + 1usize;
    assert!(result >= 1usize);
    result' '    (effort - 1usize) / capacity + 1usize'
end

begin 'meaning' 'broad-meaning-document-title' 'document_units' 'refactor: normalize document title'
lkf 'app' '"Station garden"' '"Community garden"'
rsf 'app' '"Station garden"' '"Community garden"'
end

begin 'meaning' 'broad-meaning-document-width' 'document_units' 'refactor: normalize document width'
lkf 'app' 'let before = document.layout(32usize);' 'let before = document.layout(40usize);'
rsf 'app' 'let before = document.layout(32usize);' 'let before = document.layout(40usize);'
end

begin 'meaning' 'broad-meaning-document-toggle' 'document_units' 'refactor: normalize document toggle'
lkf 'app' 'Edit::Toggle(0usize)' 'Edit::Toggle(1usize)'
rsf 'app' 'Edit::Toggle(0usize)' 'Edit::Toggle(1usize)'
end

begin 'meaning' 'broad-meaning-document-heading' 'document_units' 'refactor: normalize document heading'
lkf 'app' '"Saturday work day"' '"Sunday work day"'
rsf 'app' '"Saturday work day"' '"Sunday work day"'
end

begin 'meaning' 'broad-meaning-document-handoff' 'document_units' 'refactor: normalize document handoff'
lkf 'app' '"Leave extra tools in the café."' '"Leave tools in the shed."'
rsf 'app' '"Leave extra tools in the café."' '"Leave tools in the shed."'
end

begin 'meaning' 'broad-meaning-schedule-horizon' 'schedule_units' 'refactor: normalize schedule horizon'
lkf 'app' 'project workshop 12' 'project workshop 13'
rsf 'app' 'project workshop 12' 'project workshop 13'
end

begin 'meaning' 'broad-meaning-schedule-effort' 'schedule_units' 'refactor: normalize schedule effort'
lkf 'app' 'task design ada 5 1 3' 'task design ada 4 1 3'
rsf 'app' 'task design ada 5 1 3' 'task design ada 4 1 3'
end

begin 'meaning' 'broad-meaning-schedule-holiday' 'schedule_units' 'refactor: normalize schedule holiday'
lkf 'app' 'holiday 4' 'holiday 3'
rsf 'app' 'holiday 4' 'holiday 3'
end

begin 'meaning' 'broad-meaning-schedule-title' 'schedule_units' 'refactor: normalize schedule title'
lkf 'app' 'project workshop 12' 'project renovation 12'
rsf 'app' 'project workshop 12' 'project renovation 12'
end

begin 'meaning' 'broad-meaning-schedule-report' 'schedule_units' 'refactor: normalize schedule report'
lkf 'report' '"Missed deadlines"' '"Overdue tasks"'
rsf 'report' '"Missed deadlines"' '"Overdue tasks"'
end

begin 'harmless' 'broad-harmless-doc-root' 'document_units' 'Rename the document root binding'
lkf 'app' 'let root = document.root;' 'let document_root = document.root;'
lkf 'app' 'document.append(root, paragraph' 'document.append(document_root, paragraph'
lkf 'app' 'document.append(root, heading("Draft notes"))' 'document.append(document_root, heading("Draft notes"))'
lkf 'app' 'document.append(root, heading("Work day"))' 'document.append(document_root, heading("Work day"))'
lkf 'app' 'document.move_to_end(tasks, root)' 'document.move_to_end(tasks, document_root)'
rsf 'app' 'let root = document.root;' 'let document_root = document.root;'
rsf 'app' 'document.append(root, paragraph' 'document.append(document_root, paragraph'
rsf 'app' 'document.append(root, heading("Draft notes"))' 'document.append(document_root, heading("Draft notes"))'
rsf 'app' 'document.append(root, heading("Work day"))' 'document.append(document_root, heading("Work day"))'
rsf 'app' 'document.move_to_end(tasks, root)' 'document.move_to_end(tasks, document_root)'
end

begin 'harmless' 'broad-harmless-doc-rename' 'document_units' 'Rename the paragraph draft node'
lkf 'app' 'let old_note =' 'let draft_note ='
rsf 'app' 'let old_note =' 'let draft_note ='
lkf 'app' 'old_note.index()' 'draft_note.index()'
lkf 'app' 'document.edit(old_note,' 'document.edit(draft_note,'
lkf 'app' '&after, old_note)' '&after, draft_note)'
rsf 'app' 'old_note.index()' 'draft_note.index()'
rsf 'app' 'document.edit(old_note,' 'document.edit(draft_note,'
rsf 'app' '&after, old_note)' '&after, draft_note)'
end

begin 'harmless' 'broad-harmless-doc-extract' 'document_units' 'Extract a helper for the removed-node label'
lkf 'app' 'fn print_location(report: &mut String, label: &str, page: &Page, id: NodeId) {' 'fn print_removed(report: &mut String, label: &str) {
    report.push_str(label);
    report.push_str(": removed\n");
}

fn print_location(report: &mut String, label: &str, page: &Page, id: NodeId) {'
rsf 'app' 'fn print_location(report: &mut String, label: &str, page: &Page, id: NodeId) {' 'fn print_removed(report: &mut String, label: &str) {
    report.push_str(label);
    report.push_str(": removed\n");
}

fn print_location(report: &mut String, label: &str, page: &Page, id: NodeId) {'
lkf 'app' '            report.push_str(label);
            report.push_str(": removed\n");' '            print_removed(report, label);'
rsf 'app' '            report.push_str(label);
            report.push_str(": removed\n");' '            print_removed(report, label);'
end

begin 'harmless' 'broad-harmless-doc-reorder' 'document_units' 'Reorder independent page indentation and line counter reads'
lkf 'components' '        let start = page.next_line;
        let indent = depth * 2usize;' '        let indent = depth * 2usize;
        let start = page.next_line;'
rsf 'components' '        let start = page.next_line;
        let indent = depth * 2usize;' '        let indent = depth * 2usize;
        let start = page.next_line;'
end

begin 'harmless' 'broad-harmless-doc-inline' 'document_units' 'Extract a named layout width constant'
lkf 'app' '    let before = document.layout(32usize);' '    const WIDTH: usize = 32usize;
    let before = document.layout(WIDTH);'
rsf 'app' '    let before = document.layout(32usize);' '    const WIDTH: usize = 32usize;
    let before = document.layout(WIDTH);'
end

begin 'harmless' 'broad-harmless-schedule-rename' 'schedule_units' 'Rename the computed project summary'
lkf 'app' '    let summary = summarize(&project, &plan);
    render(&project, &plan, &summary)' '    let metrics = summarize(&project, &plan);
    render(&project, &plan, &metrics)'
rsf 'app' '    let summary = summarize(&project, &plan);
    render(&project, &plan, &summary)' '    let metrics = summarize(&project, &plan);
    render(&project, &plan, &metrics)'
end

begin 'harmless' 'broad-harmless-schedule-extract' 'schedule_units' 'Extract plural-day rendering into a private helper'
lkf 'core' 'pub fn days(value: usize) -> String {' 'pub fn days(value: usize) -> String {
    format_days(value)
}

fn format_days(value: usize) -> String {'
rsf 'core' 'pub fn days(value: usize) -> String {' 'pub fn days(value: usize) -> String {
    format_days(value)
}

fn format_days(value: usize) -> String {'
end

begin 'harmless' 'broad-harmless-schedule-reorder' 'schedule_units' 'Reorder independent workload vector and index initialization'
lkf 'metrics' '    let mut workloads = Vec::new();
    let mut index = 0usize;' '    let mut index = 0usize;
    let mut workloads = Vec::new();'
rsf 'metrics' '    let mut workloads = Vec::new();
    let mut index = 0usize;' '    let mut index = 0usize;
    let mut workloads = Vec::new();'
end

begin 'harmless' 'broad-harmless-schedule-inline' 'schedule_units' 'Inline the single-use malformed input constant'
lkf 'app' 'const MALFORMED: &str = "
project audit 7
person ada 4
person ada 2
task build ada 0 1 3
holiday 0
unknown data
";

' ''
lkf 'app' 'analyze(MALFORMED)' 'analyze("
project audit 7
person ada 4
person ada 2
task build ada 0 1 3
holiday 0
unknown data
")'
rsf 'app' 'const MALFORMED: &str = "
project audit 7
person ada 4
person ada 2
task build ada 0 1 3
holiday 0
unknown data
";

' ''
rsf 'app' 'analyze(MALFORMED)' 'analyze("
project audit 7
person ada 4
person ada 2
task build ada 0 1 3
holiday 0
unknown data
")'
end

begin 'harmless' 'broad-harmless-schedule-parameter' 'schedule_units' 'Rename the label parameter of diagnostics rendering'
lkf 'report' 'pub fn diagnostics(label: &str, errors: &[String]) -> String {
    let mut output = String::new();
    output.push_str(label);' 'pub fn diagnostics(title: &str, errors: &[String]) -> String {
    let mut output = String::new();
    output.push_str(title);'
rsf 'report' 'pub fn diagnostics(label: &str, errors: &[String]) -> String {
    let mut output = String::new();
    output.push_str(label);' 'pub fn diagnostics(title: &str, errors: &[String]) -> String {
    let mut output = String::new();
    output.push_str(title);'
end
