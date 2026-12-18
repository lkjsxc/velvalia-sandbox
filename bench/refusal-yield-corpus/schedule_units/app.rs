//! The single output-capability holder; data and computation remain pure.
use crate::parser::parse;
use crate::validate::validate;
use crate::planner::{schedule, verify};
use crate::metrics::summarize;
use crate::report::{render, diagnostics};

fn analyze(input: &str) -> String {
    let parsed = parse(input);
    if !parsed.errors.is_empty() {
        return diagnostics("Parse errors", parsed.errors.as_slice());
    }
    let project = parsed.project;
    let graph = validate(&project);
    if !graph.errors.is_empty() {
        return diagnostics("Validation errors", graph.errors.as_slice());
    }
    let plan = schedule(&project, &graph);
    let errors = verify(&project, &graph, &plan);
    if !errors.is_empty() {
        return diagnostics("Schedule errors", errors.as_slice());
    }
    let summary = summarize(&project, &plan);
    render(&project, &plan, &summary)
}

const WORK: &str = "
# The community workshop plan
project workshop 12
person ada 4
person ben 3
person cam 2
holiday 4
task design ada 5 1 3
task survey ben 3 1 2
task parts ben 4 1 5
task build ada 8 1 8
task test cam 5 1 10
task docs cam 2 2 5
task launch ben 3 1 12
after parts survey
after build design
after build parts
after test build
after launch test
after launch docs
tag design planning
tag survey planning
tag parts supply
tag build delivery
tag test delivery
tag docs delivery
tag docs writing
tag launch delivery
";

const MALFORMED: &str = "
project audit 7
person ada 4
person ada 2
task build ada 0 1 3
holiday 0
unknown data
";

const INVALID: &str = "
project audit 7
person ada 4
task build ada 2 1 3
task test ada 1 1 3
task ghost ben 3 1 8
after build test
after test build
after ghost missing
holiday 8
";

pub fn main() {
    let mut report = analyze(WORK);
    report.push('\n');
    report.push_str(analyze(MALFORMED).as_str());
    report.push('\n');
    report.push_str(analyze(INVALID).as_str());
    std::io::Write::write_all(&mut std::io::stdout(), report.as_bytes()).unwrap();
}
