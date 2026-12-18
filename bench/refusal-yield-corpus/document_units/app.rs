use crate::components::{Document, Edit, NodeId, Page, heading, paragraph, checklist};

fn print_location(report: &mut String, label: &str, page: &Page, id: NodeId) {
    match page.lines_for(id) {
        Some((first, end)) => report.push_str(format!("{}: lines {}–{}\n", label, first, end - 1usize).as_str()),
        None => {
            report.push_str(label);
            report.push_str(": removed\n");
        }
    }
}

fn revise() -> String {
    let mut document = Document::new(1u64, "Station garden");
    let root = document.root;
    let introduction = document.append(root, paragraph("Neighbors are planning a garden beside the old station.")).unwrap();
    let draft = document.append(root, heading("Draft notes")).unwrap();
    let old_note = document.append(draft, paragraph("Wait for the depot survey.")).unwrap();
    let work = document.append(root, heading("Work day")).unwrap();
    let tasks = document.append(work, checklist("Mark the paths", "Bring watering cans")).unwrap();
    let before = document.layout(32usize);

    assert!(document.edit(work, Edit::Rename("Saturday work day".to_string())));
    assert!(document.edit(tasks, Edit::Toggle(0usize)));
    assert!(document.edit(introduction, Edit::ReplaceText("Meet at the old station at nine. The east gate will be open.".to_string())));
    assert!(document.move_to_end(tasks, root));
    assert_eq!(document.remove_subtree(draft), 2usize);
    let handoff = document.append(work, paragraph("Leave extra tools in the café.")).unwrap();
    assert_eq!(old_note.index(), handoff.index());
    assert!(!document.edit(old_note, Edit::ReplaceText("A stale edit".to_string())));
    let after = document.layout(32usize);
    drop(document);

    let mut report = String::from("Before review\n");
    report.push_str(before.text.as_str());
    print_location(&mut report, "Checklist", &before, tasks);
    report.push_str("\nAfter review\n");
    report.push_str(after.text.as_str());
    print_location(&mut report, "Checklist", &after, tasks);
    print_location(&mut report, "Draft note", &after, old_note);
    report
}

pub fn main() {
    let report = revise();
    std::io::Write::write_all(&mut std::io::stdout(), report.as_bytes()).unwrap();
}
