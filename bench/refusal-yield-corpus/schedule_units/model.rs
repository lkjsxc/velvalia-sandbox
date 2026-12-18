//! The authored data model; task references remain symbolic until validation.
use crate::core::{append, contains};

pub struct Person {
    pub name: String,
    pub capacity: usize,
}

pub struct Task {
    pub name: String,
    pub person: String,
    pub duration: usize,
    pub earliest: usize,
    pub deadline: usize,
    pub tags: Vec<String>,
    pub prerequisites: Vec<String>,
    pub line: usize,
}

pub struct Project {
    pub title: String,
    pub horizon: usize,
    pub people: Vec<Person>,
    pub tasks: Vec<Task>,
    pub holidays: Vec<usize>,
}

pub fn new_project() -> Project {
    Project {
        title: String::new(),
        horizon: 0usize,
        people: Vec::new(),
        tasks: Vec::new(),
        holidays: Vec::new(),
    }
}

pub fn person_index(project: &Project, name: &str) -> Option<usize> {
    let mut index = 0usize;
    while index < project.people.len() {
        if project.people[index].name.as_str() == name {
            return Some(index);
        }
        index += 1usize;
    }
    None
}

pub fn task_index(project: &Project, name: &str) -> Option<usize> {
    let mut index = 0usize;
    while index < project.tasks.len() {
        if project.tasks[index].name.as_str() == name {
            return Some(index);
        }
        index += 1usize;
    }
    None
}

pub fn holiday(project: &Project, day: usize) -> bool {
    for value in &project.holidays {
        if *value == day {
            return true;
        }
    }
    false
}

pub fn add_person(project: &mut Project, person: Person) -> bool {
    if person_index(project, person.name.as_str()).is_some() {
        return false;
    }
    append(&mut project.people, person);
    true
}

pub fn add_task(project: &mut Project, task: Task) -> bool {
    if task_index(project, task.name.as_str()).is_some() {
        return false;
    }
    append(&mut project.tasks, task);
    true
}

pub fn add_holiday(project: &mut Project, day: usize) -> bool {
    if holiday(project, day) {
        return false;
    }
    append(&mut project.holidays, day);
    true
}

pub fn add_tag(task: &mut Task, tag: &str) -> bool {
    if contains(task.tags.as_slice(), tag) {
        return false;
    }
    append(&mut task.tags, tag.to_string());
    true
}

pub fn add_dependency(task: &mut Task, name: &str) -> bool {
    if contains(task.prerequisites.as_slice(), name) {
        return false;
    }
    append(&mut task.prerequisites, name.to_string());
    true
}

pub fn total_effort(project: &Project) -> usize {
    let mut total = 0usize;
    for task in &project.tasks {
        total += task.duration;
    }
    total
}

pub fn tags(project: &Project) -> Vec<String> {
    let mut all = Vec::new();
    for task in &project.tasks {
        for tag in &task.tags {
            if !contains(all.as_slice(), tag.as_str()) {
                append(&mut all, tag.as_str().to_string());
            }
        }
    }
    all
}
