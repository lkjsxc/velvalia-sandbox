//! Rendering is independent of the output capability.
use crate::core::{days, join, padded};
use crate::model::{Project, total_effort};
use crate::planner::{Plan, working_day};
use crate::metrics::{Summary, percent};

fn heading(output: &mut String, label: &str) {
    output.push('\n');
    output.push_str(label);
    output.push('\n');
}

fn overview(output: &mut String, project: &Project, plan: &Plan, summary: &Summary) {
    output.push_str(format!("Project: {}\n", project.title.as_str()).as_str());
    output.push_str(format!("{} tasks / {} people / {} effort units\n",
        project.tasks.len(), project.people.len(), total_effort(project)).as_str());
    output.push_str(format!("Horizon: {} | Finish: day {}\n",
        days(project.horizon).as_str(), plan.end).as_str());
    output.push_str(format!("Peak parallelism: {} | Waiting: {}\n",
        summary.peak, days(summary.wait).as_str()).as_str());
}

fn task_table(output: &mut String, project: &Project, plan: &Plan) {
    heading(output, "Schedule");
    for slot in &plan.slots {
        let task = &project.tasks[slot.task];
        padded(output, task.name.as_str(), 12usize);
        padded(output, task.person.as_str(), 8usize);
        output.push_str(format!("{}-{} ({} workdays; ready {})",
            slot.start, slot.end, slot.workdays, slot.dependency_ready).as_str());
        if slot.end > task.deadline {
            output.push_str(format!(" LATE +{}", slot.end - task.deadline).as_str());
        }
        output.push('\n');
    }
}

fn workload_table(output: &mut String, summary: &Summary) {
    heading(output, "Workload");
    for entry in &summary.workloads {
        padded(output, entry.name.as_str(), 8usize);
        output.push_str(format!("{} tasks; effort {}; {}/{} workdays ({}%); last {}\n",
            entry.tasks, entry.effort, entry.occupied, entry.available,
            percent(entry.occupied, entry.available), entry.last).as_str());
    }
}

fn tag_table(output: &mut String, summary: &Summary) {
    heading(output, "Tags");
    for entry in &summary.tags {
        padded(output, entry.name.as_str(), 12usize);
        output.push_str(format!("{} tasks; effort {}; {} late\n",
            entry.tasks, entry.effort, entry.late).as_str());
    }
}

fn deadline_table(output: &mut String, summary: &Summary) {
    heading(output, "Missed deadlines");
    if summary.deadlines.is_empty() {
        output.push_str("none\n");
    }
    for entry in &summary.deadlines {
        output.push_str(format!("{}: due {}, finish {}, {} late\n",
            entry.name.as_str(), entry.due, entry.finish, days(entry.delay).as_str()).as_str());
    }
}

fn timeline_table(output: &mut String, project: &Project, summary: &Summary) {
    heading(output, "Timeline");
    for entry in &summary.timeline {
        padded(output, format!("day {}", entry.day).as_str(), 8usize);
        if !working_day(project, entry.day) {
            output.push_str("closed");
        } else if entry.active.is_empty() {
            output.push_str("idle");
        } else {
            output.push_str(join(entry.active.as_slice(), ", ").as_str());
        }
        output.push('\n');
    }
}

pub fn render(project: &Project, plan: &Plan, summary: &Summary) -> String {
    let mut output = String::new();
    overview(&mut output, project, plan, summary);
    task_table(&mut output, project, plan);
    workload_table(&mut output, summary);
    tag_table(&mut output, summary);
    deadline_table(&mut output, summary);
    timeline_table(&mut output, project, summary);
    output
}

pub fn diagnostics(label: &str, errors: &[String]) -> String {
    let mut output = String::new();
    output.push_str(label);
    output.push('\n');
    for error in errors {
        output.push_str("- ");
        output.push_str(error.as_str());
        output.push('\n');
    }
    output
}
