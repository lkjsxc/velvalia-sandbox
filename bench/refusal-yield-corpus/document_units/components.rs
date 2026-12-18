//! A document revision keeps node identities even when layout positions change.
use crate::arena::{Arena, Handle};

#[derive(Clone, Copy, PartialEq, Eq)]
pub struct DocumentNode;
pub type NodeId = Handle<DocumentNode>;

pub enum Edit {
    Rename(String),
    ReplaceText(String),
    Toggle(usize),
}

pub trait Component {
    fn lay_out(&self, page: &mut Page, depth: usize) -> usize;

    fn edit(&mut self, change: Edit, epoch: usize) -> usize;
}

struct Heading {
    title: String,
}

impl Component for Heading {
    fn lay_out(&self, page: &mut Page, depth: usize) -> usize {
        assert!(depth <= 8usize);
        page.line(depth, "# ", self.title.as_str());
        1usize
    }

    fn edit(&mut self, change: Edit, epoch: usize) -> usize {
        assert!(epoch <= 16usize);
        if let Edit::Rename(title) = change {
            self.title = title;
            epoch + 1usize
        } else {
            epoch
        }
    }
}

struct Paragraph {
    text: String,
}

impl Component for Paragraph {
    fn lay_out(&self, page: &mut Page, depth: usize) -> usize {
        assert!(depth <= 8usize);
        let start = page.next_line;
        let indent = depth * 2usize;
        let columns = page.width.saturating_sub(indent);
        let mut line = String::new();
        let mut used = 0usize;
        for word in self.text.as_str().split_ascii_whitespace() {
            let length = word.chars().count();
            if used != 0usize && used + 1usize + length > columns {
                page.line(depth, "", line.as_str());
                line.clear();
                used = 0usize;
            }
            if used != 0usize {
                line.push(' ');
                used += 1usize;
            }
            line.push_str(word);
            used += length;
        }
        page.line(depth, "", line.as_str());
        let result = page.next_line - start;
        assert!(result >= 1usize);
        result
    }

    fn edit(&mut self, change: Edit, epoch: usize) -> usize {
        assert!(epoch <= 16usize);
        if let Edit::ReplaceText(text) = change {
            self.text = text;
            epoch + 1usize
        } else {
            epoch
        }
    }
}

struct Task {
    label: String,
    done: bool,
}

struct Checklist {
    tasks: Vec<Task>,
}

impl Component for Checklist {
    fn lay_out(&self, page: &mut Page, depth: usize) -> usize {
        assert!(depth <= 8usize);
        let start = page.next_line;
        let mut index = 0usize;
        while index < self.tasks.len() {
            let item = &self.tasks[index];
            let prefix = if item.done { "- [x] " } else { "- [ ] " };
            page.line(depth, prefix, item.label.as_str());
            index += 1usize;
        }
        let result = page.next_line - start;
        assert!(result >= 1usize);
        result
    }

    fn edit(&mut self, change: Edit, epoch: usize) -> usize {
        assert!(epoch <= 16usize);
        if let Edit::Toggle(index) = change && index < self.tasks.len() {
            let item = &mut self.tasks[index];
            item.done = !item.done;
            return epoch + 1usize;
        }
        epoch
    }
}

pub fn heading(title: &str) -> Box<dyn Component> {
    Box::new(Heading { title: title.to_string() })
}

pub fn paragraph(text: &str) -> Box<dyn Component> {
    Box::new(Paragraph { text: text.to_string() })
}

pub fn checklist(first: &str, second: &str) -> Box<dyn Component> {
    Box::new(Checklist {
        tasks: vec![
            Task { label: first.to_string(), done: false },
            Task { label: second.to_string(), done: false },
        ],
    })
}

struct Node {
    component: Box<dyn Component>,
    parent: Option<NodeId>,
    children: Vec<NodeId>,
}

pub struct Document {
    arena: Arena<Node, DocumentNode>,
    pub root: NodeId,
    revision: usize,
}

impl Document {
    pub fn new(namespace: u64, title: &str) -> Document {
        let mut arena: Arena<Node, DocumentNode> = Arena::new(namespace);
        let root = arena.insert(Node {
            component: heading(title), parent: None, children: Vec::new(),
        });
        Document { arena, root, revision: 0usize }
    }

    pub fn append(&mut self, parent: NodeId, component: Box<dyn Component>) -> Option<NodeId> {
        if !self.arena.contains(&parent) {
            return None;
        }
        let id = self.arena.insert(Node {
            component, parent: Some(parent), children: Vec::new(),
        });
        self.arena.get_mut(&parent).unwrap().children.push(id);
        Some(id)
    }

    pub fn edit(&mut self, id: NodeId, change: Edit) -> bool {
        let epoch = self.revision;
        let next = match self.arena.get_mut(&id) {
            Some(node) => node.component.edit(change, epoch),
            None => epoch,
        };
        self.revision = next;
        next > epoch
    }

    fn detach(&mut self, parent: NodeId, id: NodeId) {
        let node = self.arena.get_mut(&parent).unwrap();
        let children = &mut node.children;
        let mut index = 0usize;
        while children[index] != id {
            index += 1usize;
        }
        children.remove(index);
    }

    pub fn move_to_end(&mut self, id: NodeId, destination: NodeId) -> bool {
        if id == self.root || !self.arena.contains(&id) || !self.arena.contains(&destination) {
            return false;
        }
        let mut ancestor = Some(destination);
        while let Some(current) = ancestor {
            if current == id {
                return false;
            }
            ancestor = self.arena.get(&current).unwrap().parent;
        }
        let parent = self.arena.get(&id).unwrap().parent.unwrap();
        self.detach(parent, id);
        self.arena.get_mut(&destination).unwrap().children.push(id);
        self.arena.get_mut(&id).unwrap().parent = Some(destination);
        true
    }

    pub fn remove_subtree(&mut self, id: NodeId) -> usize {
        if id == self.root || !self.arena.contains(&id) {
            return 0usize;
        }
        let parent = self.arena.get(&id).unwrap().parent.unwrap();
        self.detach(parent, id);
        let mut pending = vec![id];
        let mut removed = 0usize;
        while let Some(current) = pending.pop() {
            let node = self.arena.remove(&current).unwrap();
            for child in node.children {
                pending.push(child);
            }
            drop(node.component);
            removed += 1usize;
        }
        removed
    }

    pub fn layout(&self, width: usize) -> Page {
        let mut page = Page { width, text: String::new(), next_line: 1usize, locations: Vec::new() };
        let mut pending = vec![(self.root, 0usize)];
        while let Some((id, depth)) = pending.pop() {
            let node = self.arena.get(&id).unwrap();
            let first = page.next_line;
            node.component.lay_out(&mut page, depth);
            let end = page.next_line;
            page.locations.push(Location { id, first, end });
            // A stack visits siblings in document order when pushed in reverse.
            let mut index = node.children.len();
            while index != 0usize {
                index -= 1usize;
                pending.push((node.children[index], depth + 1usize));
            }
        }
        page
    }
}

struct Location {
    id: NodeId,
    first: usize,
    end: usize,
}

pub struct Page {
    width: usize,
    pub text: String,
    next_line: usize,
    locations: Vec<Location>,
}

impl Page {
    fn line(&mut self, depth: usize, prefix: &str, text: &str) {
        let mut level = 0usize;
        while level < depth {
            self.text.push_str("  ");
            level += 1usize;
        }
        self.text.push_str(prefix);
        for character in text.chars() {
            self.text.push(if character == '\n' || character == '\r' { ' ' } else { character });
        }
        self.text.push('\n');
        self.next_line += 1usize;
    }

    // One-based lines, with an exclusive end. Each range covers one component.
    pub fn lines_for(&self, id: NodeId) -> Option<(usize, usize)> {
        let mut index = 0usize;
        while index < self.locations.len() {
            let location = &self.locations[index];
            if location.id == id {
                return Some((location.first, location.end));
            }
            index += 1usize;
        }
        None
    }
}
