//! Workload, deadline, tag, and timeline metrics derived from the plan.
use crate::core::{append, contains, later};
use crate::model::{Project, tags};
use crate::planner::{Plan, active_on, occupied_days, occupied_until, working_days};

pub struct Workload {
    pub name: String,
    pub tasks: usize,
    pub effort: usize,
    pub occupied: usize,
    pub available: usize,
    pub last: usize,
}

pub struct TagTotal {
    pub name: String,
    pub tasks: usize,
    pub effort: usize,
    pub late: usize,
}

pub struct Deadline {
    pub name: String,
    pub due: usize,
    pub finish: usize,
    pub delay: usize,
}

pub struct Day {
    pub day: usize,
    pub active: Vec<String>,
}

pub struct Summary {
    pub workloads: Vec<Workload>,
    pub tags: Vec<TagTotal>,
    pub deadlines: Vec<Deadline>,
    pub timeline: Vec<Day>,
    pub peak: usize,
    pub wait: usize,
}

fn workload(project: &Project, plan: &Plan, owner: usize) -> Workload {
    let person = &project.people[owner];
    let mut tasks = 0usize;
    let mut effort = 0usize;
    for slot in &plan.slots {
        if slot.owner == owner {
            tasks += 1usize;
            effort += project.tasks[slot.task].duration;
        }
    }
    Workload {
        name: person.name.as_str().to_string(),
        tasks,
        effort,
        occupied: occupied_days(plan, owner, project, project.horizon),
        available: working_days(project, 1usize, project.horizon),
        last: occupied_until(plan, owner),
    }
}

fn tag_total(project: &Project, plan: &Plan, name: &str) -> TagTotal {
    let mut tasks = 0usize;
    let mut effort = 0usize;
    let mut late = 0usize;
    for slot in &plan.slots {
        let task = &project.tasks[slot.task];
        if contains(task.tags.as_slice(), name) {
            tasks += 1usize;
            effort += task.duration;
            if slot.end > task.deadline {
                late += 1usize;
            }
        }
    }
    TagTotal { name: name.to_string(), tasks, effort, late }
}

fn deadlines(project: &Project, plan: &Plan) -> Vec<Deadline> {
    let mut result = Vec::new();
    for slot in &plan.slots {
        let task = &project.tasks[slot.task];
        if slot.end > task.deadline {
            append(&mut result, Deadline {
                name: task.name.as_str().to_string(),
                due: task.deadline,
                finish: slot.end,
                delay: slot.end - task.deadline,
            });
        }
    }
    result
}

fn day_activity(project: &Project, plan: &Plan, day: usize) -> Day {
    let mut active = Vec::new();
    for slot in &plan.slots {
        if active_on(slot, project, day) {
            append(&mut active, project.tasks[slot.task].name.as_str().to_string());
        }
    }
    Day { day, active }
}

pub fn summarize(project: &Project, plan: &Plan) -> Summary {
    let mut workloads = Vec::new();
    let mut index = 0usize;
    while index < project.people.len() {
        append(&mut workloads, workload(project, plan, index));
        index += 1usize;
    }
    let mut tag_totals = Vec::new();
    for name in &tags(project) {
        append(&mut tag_totals, tag_total(project, plan, name.as_str()));
    }
    let mut day = 1usize;
    let mut timeline = Vec::new();
    let mut peak = 0usize;
    while day <= project.horizon {
        let activity = day_activity(project, plan, day);
        peak = later(peak, activity.active.len());
        append(&mut timeline, activity);
        day += 1usize;
    }
    let mut wait = 0usize;
    for slot in &plan.slots {
        wait += slot.wait;
    }
    Summary {
        workloads,
        tags: tag_totals,
        deadlines: deadlines(project, plan),
        timeline,
        peak,
        wait,
    }
}

pub fn percent(used: usize, available: usize) -> usize {
    if available == 0usize {
        0usize
    } else {
        (used * 100usize).checked_div(available).unwrap()
    }
}
