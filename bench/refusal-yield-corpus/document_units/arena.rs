//! Owning storage for long-lived graphs. Handles contain values, never views.
//! Kind gives a nominal graph class. owner is an application-assigned namespace;
//! distinct arenas of one Kind must receive different owner values while any
//! handle from either arena can still exist. The arena itself is not Clone.
//! A removed slot changes generation before reuse. Generation exhaustion retires
//! the slot permanently, so a previously issued handle never becomes valid again.

#[derive(Clone, Copy, PartialEq, Eq)]
pub struct Handle<Kind> {
    owner: u64,
    index: usize,
    generation: u64,
    _kind: [Kind; 0],
}
impl<Kind> Handle<Kind> {
    pub fn index(&self) -> usize { self.index }
}

struct Slot<T> {
    value: Option<T>,
    generation: u64,
    next: usize,
}

pub struct Arena<T, Kind> {
    slots: Vec<Slot<T>>,
    owner: u64,
    free: usize,
    count: usize,
    retired: usize,
    _kind: [Kind; 0],
}

impl<T, Kind> Arena<T, Kind> {
    pub fn new(owner: u64) -> Arena<T, Kind> {
        Arena {
            slots: Vec::new(), owner, free: 0usize,
            count: 0usize, retired: 0usize, _kind: [],
        }
    }

    pub fn insert(&mut self, value: T) -> Handle<Kind> {
        let index: usize;
        if self.free != 0usize {
            index = self.free - 1usize;
            self.free = self.slots[index].next;
            self.slots[index].next = 0usize;
            self.slots[index].value = Option::Some(value);
        } else {
            index = self.slots.len();
            self.slots.push(Slot {
                value: Option::Some(value), generation: 1u64, next: 0usize,
            });
        }
        self.count += 1usize;
        Handle { owner: self.owner, index, generation: self.slots[index].generation, _kind: [] }
    }
    pub fn contains(&self, handle: &Handle<Kind>) -> bool {
        handle.owner == self.owner && handle.index < self.slots.len()
            && self.slots[handle.index].generation == handle.generation
            && self.slots[handle.index].value.is_some()
    }
    pub fn get(&self, handle: &Handle<Kind>) -> Option<&T> {
        if !self.contains(handle) { return Option::None; }
        self.slots[handle.index].value.as_ref()
    }
    pub fn get_mut(&mut self, handle: &Handle<Kind>) -> Option<&mut T> {
        if !self.contains(handle) { return Option::None; }
        self.slots[handle.index].value.as_mut()
    }
    pub fn remove(&mut self, handle: &Handle<Kind>) -> Option<T> {
        if !self.contains(handle) { return Option::None; }
        let index = handle.index;
        let value = self.slots[index].value.take();
        self.count -= 1usize;
        if self.slots[index].generation == 18_446_744_073_709_551_615u64 {
            // Never wrap: wrapping could authenticate an ancient observer.
            self.retired += 1usize;
        } else {
            self.slots[index].generation += 1u64;
            self.slots[index].next = self.free;
            self.free = index + 1usize;
        }
        value
    }
}
