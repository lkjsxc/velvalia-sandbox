//! Deterministic list scheduling over a five-day work week with holidays.
use crate::core::{append, earlier, later};
use crate::model::{Project, holiday};
use crate::validate::Graph;

pub struct Slot {
    pub task: usize,
    pub owner: usize,
    pub start: usize,
    pub end: usize,
    pub workdays: usize,
    pub dependency_ready: usize,
    pub wait: usize,
}

pub struct Plan {
    pub slots: Vec<Slot>,
    pub finishes: Vec<usize>,
    pub end: usize,
}

pub fn working_day(project: &Project, day: usize) -> bool {
    let weekday = (day - 1usize) % 7usize;
    weekday < 5usize && !holiday(project, day)
}

pub fn next_workday(project: &Project, day: usize) -> usize {
    assert!(day >= 1usize);
    let mut next = day;
    while !working_day(project, next) {
        next += 1usize;
    }
    assert!(next >= day);
    next
}

pub fn effort_days(effort: usize, capacity: usize) -> usize {
    assert!(capacity >= 1usize);
    assert!(effort >= 1usize);
    let result = (effort - 1usize) / capacity + 1usize;
    assert!(result >= 1usize);
    result
}

pub fn finish_day(project: &Project, start: usize, count: usize) -> usize {
    assert!(start >= 1usize);
    assert!(count >= 1usize);
    let mut end = next_workday(project, start);
    let mut remaining = count - 1usize;
    while remaining > 0usize {
        end = next_workday(project, end + 1usize);
        remaining -= 1usize;
    }
    assert!(end >= start);
    end
}

pub fn working_days(project: &Project, start: usize, end: usize) -> usize {
    let mut count = 0usize;
    let mut day = start;
    while day <= end {
        if working_day(project, day) {
            count += 1usize;
        }
        day += 1usize;
    }
    count
}

fn dependency_ready(graph: &Graph, finishes: &[usize], index: usize, earliest: usize) -> usize {
    let mut ready = earliest;
    for parent in &graph.incoming[index] {
        ready = later(ready, finishes[*parent] + 1usize);
    }
    ready
}

pub fn schedule(project: &Project, graph: &Graph) -> Plan {
    let mut available = Vec::new();
    for _person in &project.people {
        available.push(1usize);
    }
    let mut finishes = Vec::new();
    for _task in &project.tasks {
        finishes.push(0usize);
    }
    let mut slots = Vec::new();
    let mut end = 0usize;
    for task_index in &graph.order {
        let index = *task_index;
        let task = &project.tasks[index];
        let owner = graph.owners[index];
        let dependency_ready = dependency_ready(graph, finishes.as_slice(), index, task.earliest);
        let ready = later(dependency_ready, available[owner]);
        let start = next_workday(project, ready);
        let workdays = effort_days(task.duration, project.people[owner].capacity);
        let finish = finish_day(project, start, workdays);
        let wait = start - dependency_ready;
        finishes[index] = finish;
        available[owner] = finish + 1usize;
        end = later(end, finish);
        append(&mut slots, Slot {
            task: index, owner, start, end: finish, workdays,
            dependency_ready, wait,
        });
    }
    Plan { slots, finishes, end }
}

pub fn active_on(slot: &Slot, project: &Project, day: usize) -> bool {
    slot.start <= day && day <= slot.end && working_day(project, day)
}

pub fn occupied_until(plan: &Plan, owner: usize) -> usize {
    let mut end = 0usize;
    for slot in &plan.slots {
        if slot.owner == owner {
            end = later(end, slot.end);
        }
    }
    end
}

pub fn occupied_days(plan: &Plan, owner: usize, project: &Project, end: usize) -> usize {
    let mut count = 0usize;
    for slot in &plan.slots {
        if slot.owner == owner && slot.start <= end {
            count += working_days(project, slot.start, earlier(slot.end, end));
        }
    }
    count
}

pub fn verify(project: &Project, graph: &Graph, plan: &Plan) -> Vec<String> {
    let mut errors = Vec::new();
    if plan.slots.len() != project.tasks.len() {
        append(&mut errors, "incomplete schedule".to_string());
    }
    for slot in &plan.slots {
        let task = &project.tasks[slot.task];
        if slot.start < task.earliest || slot.end < slot.start {
            append(&mut errors, format!("invalid window: {}", task.name.as_str()));
        }
        if working_days(project, slot.start, slot.end) != slot.workdays {
            append(&mut errors, format!("incorrect workdays: {}", task.name.as_str()));
        }
        for parent in &graph.incoming[slot.task] {
            if plan.finishes[*parent] >= slot.start {
                append(&mut errors, format!("precedence violated: {}", task.name.as_str()));
            }
        }
        for other in &plan.slots {
            if slot.task != other.task && slot.owner == other.owner
                && slot.start <= other.end && other.start <= slot.end {
                append(&mut errors, format!("overlap: {}", task.name.as_str()));
            }
        }
    }
    errors
}
