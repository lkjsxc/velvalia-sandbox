//! Resolve symbolic names, check the project boundary, and diagnose cycles.
use crate::core::{append, message};
use crate::model::{Project, person_index, task_index};

pub struct Graph {
    pub owners: Vec<usize>,
    pub incoming: Vec<Vec<usize>>,
    pub outgoing: Vec<Vec<usize>>,
    pub order: Vec<usize>,
    pub errors: Vec<String>,
}

fn empty_graph(project: &Project) -> Graph {
    let mut graph = Graph {
        owners: Vec::new(),
        incoming: Vec::new(),
        outgoing: Vec::new(),
        order: Vec::new(),
        errors: Vec::new(),
    };
    for _task in &project.tasks {
        graph.owners.push(0usize);
        graph.incoming.push(Vec::new());
        graph.outgoing.push(Vec::new());
    }
    graph
}

fn validate_window(project: &Project, graph: &mut Graph, index: usize) {
    let task = &project.tasks[index];
    if task.deadline > project.horizon {
        append(&mut graph.errors, message(task.line, "deadline exceeds horizon"));
    }
    if task.earliest > project.horizon {
        append(&mut graph.errors, message(task.line, "earliest exceeds horizon"));
    }
}

fn resolve_owner(project: &Project, graph: &mut Graph, index: usize) {
    let task = &project.tasks[index];
    match person_index(project, task.person.as_str()) {
        Some(owner) => graph.owners[index] = owner,
        None => append(&mut graph.errors,
            message(task.line, format!("unknown person {}", task.person.as_str()).as_str())),
    }
}

fn resolve_edges(project: &Project, graph: &mut Graph, index: usize) {
    let task = &project.tasks[index];
    for name in &task.prerequisites {
        match task_index(project, name.as_str()) {
            Some(parent) => {
                if parent == index {
                    append(&mut graph.errors, message(task.line, "task depends on itself"));
                } else {
                    append(&mut graph.incoming[index], parent);
                    append(&mut graph.outgoing[parent], index);
                }
            }
            None => append(&mut graph.errors,
                message(task.line, format!("unknown prerequisite {}", name.as_str()).as_str())),
        }
    }
}

fn next_ready(project: &Project, indegree: &[usize], visited: &[bool]) -> Option<usize> {
    let mut selected = None;
    let mut index = 0usize;
    while index < indegree.len() {
        if indegree[index] == 0usize && !visited[index] {
            match selected {
                None => selected = Some(index),
                Some(previous) => {
                    if project.tasks[index].deadline < project.tasks[previous].deadline {
                        selected = Some(index);
                    }
                }
            }
        }
        index += 1usize;
    }
    selected
}

fn order_tasks(project: &Project, graph: &mut Graph) {
    let mut indegree = Vec::new();
    let mut visited = Vec::new();
    for parents in &graph.incoming {
        indegree.push(parents.len());
        visited.push(false);
    }
    while graph.order.len() < project.tasks.len() {
        let selected = match next_ready(project, indegree.as_slice(), visited.as_slice()) {
            Some(index) => index,
            None => break,
        };
        visited[selected] = true;
        append(&mut graph.order, selected);
        for child in &graph.outgoing[selected] {
            indegree[*child] -= 1usize;
        }
    }
    let mut index = 0usize;
    while index < visited.len() {
        if !visited[index] {
            let task = &project.tasks[index];
            append(&mut graph.errors,
                message(task.line, format!("blocked by cycle: {}", task.name.as_str()).as_str()));
        }
        index += 1usize;
    }
}

pub fn validate(project: &Project) -> Graph {
    let mut graph = empty_graph(project);
    if project.people.is_empty() {
        append(&mut graph.errors, "no people declared".to_string());
    }
    if project.tasks.is_empty() {
        append(&mut graph.errors, "no tasks declared".to_string());
    }
    for day in &project.holidays {
        if *day > project.horizon {
            append(&mut graph.errors, format!("holiday {} exceeds horizon", *day));
        }
    }
    let mut index = 0usize;
    while index < project.tasks.len() {
        validate_window(project, &mut graph, index);
        resolve_owner(project, &mut graph, index);
        resolve_edges(project, &mut graph, index);
        index += 1usize;
    }
    order_tasks(project, &mut graph);
    graph
}
