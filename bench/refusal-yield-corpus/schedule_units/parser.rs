//! A line-oriented project format. All parsing and error collection are pure.
use crate::core::{append, fields, identifier, message, number};
use crate::model::{Project, Person, Task, new_project, add_person, add_task,
    add_holiday, add_tag, add_dependency, task_index};

pub struct Parsed {
    pub project: Project,
    pub errors: Vec<String>,
}

fn project_header(project: &mut Project, words: &[String]) -> &'static str {
    if words.len() != 3usize {
        return "project expects a name and horizon";
    }
    if !project.title.is_empty() {
        return "duplicate project header";
    }
    if !identifier(words[1usize].as_str()) {
        return "invalid project name";
    }
    let horizon = match number(words[2usize].as_str()) {
        Some(value) => value,
        None => return "invalid horizon",
    };
    if horizon == 0usize || horizon > 1000usize {
        return "horizon must be between 1 and 1000";
    }
    project.title = words[1usize].as_str().to_string();
    project.horizon = horizon;
    ""
}

fn person_record(project: &mut Project, words: &[String]) -> &'static str {
    if words.len() != 3usize {
        return "person expects a name and daily capacity";
    }
    if !identifier(words[1usize].as_str()) {
        return "invalid person name";
    }
    let capacity = match number(words[2usize].as_str()) {
        Some(value) => value,
        None => return "invalid capacity",
    };
    if capacity == 0usize || capacity > 8usize {
        return "capacity must be between 1 and 8";
    }
    let person = Person {
        name: words[1usize].as_str().to_string(),
        capacity,
    };
    if !add_person(project, person) {
        return "duplicate person";
    }
    ""
}

fn task_record(project: &mut Project, words: &[String], line: usize) -> &'static str {
    if words.len() != 6usize {
        return "task expects name, person, effort, earliest and deadline";
    }
    if !identifier(words[1usize].as_str()) || !identifier(words[2usize].as_str()) {
        return "invalid task or person name";
    }
    let duration = match number(words[3usize].as_str()) {
        Some(value) => value,
        None => return "invalid effort",
    };
    let earliest = match number(words[4usize].as_str()) {
        Some(value) => value,
        None => return "invalid earliest day",
    };
    let deadline = match number(words[5usize].as_str()) {
        Some(value) => value,
        None => return "invalid deadline",
    };
    if duration == 0usize || duration > 1000usize {
        return "effort must be between 1 and 1000";
    }
    if earliest == 0usize || deadline < earliest || deadline > 1000usize {
        return "invalid task window";
    }
    let task = Task {
        name: words[1usize].as_str().to_string(),
        person: words[2usize].as_str().to_string(),
        duration,
        earliest,
        deadline,
        tags: Vec::new(),
        prerequisites: Vec::new(),
        line,
    };
    if !add_task(project, task) {
        return "duplicate task";
    }
    ""
}

fn holiday_record(project: &mut Project, words: &[String]) -> &'static str {
    if words.len() != 2usize {
        return "holiday expects a day";
    }
    let day = match number(words[1usize].as_str()) {
        Some(value) => value,
        None => return "invalid holiday",
    };
    if day == 0usize || day > 1000usize {
        return "holiday out of range";
    }
    if !add_holiday(project, day) {
        return "duplicate holiday";
    }
    ""
}

fn task_relation(project: &mut Project, words: &[String], dependency: bool) -> &'static str {
    if words.len() != 3usize {
        return "relation expects a task and a name";
    }
    if !identifier(words[2usize].as_str()) {
        return "invalid relation name";
    }
    let index = match task_index(project, words[1usize].as_str()) {
        Some(value) => value,
        None => return "unknown relation source",
    };
    let accepted = if dependency {
        add_dependency(&mut project.tasks[index], words[2usize].as_str())
    } else {
        add_tag(&mut project.tasks[index], words[2usize].as_str())
    };
    if accepted { "" } else { "duplicate relation" }
}

fn record(project: &mut Project, words: &[String], line: usize) -> &'static str {
    let kind = words[0usize].as_str();
    if kind == "project" {
        project_header(project, words)
    } else if kind == "person" {
        person_record(project, words)
    } else if kind == "task" {
        task_record(project, words, line)
    } else if kind == "holiday" {
        holiday_record(project, words)
    } else if kind == "after" {
        task_relation(project, words, true)
    } else if kind == "tag" {
        task_relation(project, words, false)
    } else {
        "unknown record kind"
    }
}

pub fn parse(input: &str) -> Parsed {
    let mut project = new_project();
    let mut errors = Vec::new();
    let mut line = 0usize;
    for text in input.lines() {
        line += 1usize;
        let words = fields(text);
        if !words.is_empty() {
            let reason = record(&mut project, words.as_slice(), line);
            if !reason.is_empty() {
                append(&mut errors, message(line, reason));
            }
        }
    }
    if project.title.is_empty() {
        append(&mut errors, "missing project header".to_string());
    }
    Parsed { project, errors }
}
