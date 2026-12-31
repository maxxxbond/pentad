//! The in-memory file name index.
//!
//! Every file and folder is one entry with an id. Names live back to back in two byte arenas
//! instead of one allocation each: `folded` holds every name lower-cased, separated by NUL bytes,
//! so a search is one SIMD substring scan over a single buffer; `shown` holds the name as written,
//! only for names that are not already lower-case. Entries link to their parent and to their
//! siblings, which makes removing, renaming and listing a folder cheap without a per-folder list.
//!
//! Invariants: ids are handed out in arena order (so `starts` ascends and a byte offset maps back
//! to its entry); a live entry's parent and siblings are live; a removed entry is unlinked and
//! only marked, and `compacted` drops marked entries and their bytes.

use std::collections::HashMap;
use std::ffi::OsStr;
use std::fs;
use std::hash::Hasher;
use std::io::{self, BufRead, BufReader, BufWriter, Read, Write};
use std::os::unix::ffi::OsStrExt;
use std::path::{Path, PathBuf};

pub const NONE: u32 = u32::MAX;
/// Past this many entries (or 4 GiB of names) nothing more is added; `status` reports it.
pub const MAX_ENTRIES: usize = 50_000_000;
const ARENA_LIMIT: usize = u32::MAX as usize - 65_536;
const SNAPSHOT_MAGIC: &[u8] = b"PENTAD-FIND 1\n";
/// A folder with more children than this gets a name table, so lookups in it stay constant time.
const WIDE: usize = 256;

const DIR: u8 = 1;
const ALIVE: u8 = 2;

#[derive(Clone, Copy)]
struct Node {
    parent: u32,
    next: u32,
    prev: u32,
    /// First child, for folders.
    child: u32,
    /// Offset of the name as written in `shown`, or NONE when it equals the folded name.
    shown: u32,
    flags: u8,
}

pub struct Index {
    nodes: Vec<Node>,
    /// Offset of each entry's folded name in `folded`.
    starts: Vec<u32>,
    /// Which letters and digits each folded name contains (`mask_of`), to reject fuzzy candidates.
    masks: Vec<u32>,
    folded: Vec<u8>,
    shown: Vec<u8>,
    wide: HashMap<u32, HashMap<u64, u32>>,
    pub roots: Vec<u32>,
    dead: usize,
    /// Counts every change, so the owner knows when the saved copy is out of date.
    revision: u64,
}

impl Default for Index {
    fn default() -> Index {
        Index {
            nodes: Vec::new(),
            starts: Vec::new(),
            masks: Vec::new(),
            // The leading NUL lets a search step back from a hit to the start of its name.
            folded: vec![0],
            shown: Vec::new(),
            wide: HashMap::new(),
            roots: Vec::new(),
            dead: 0,
            revision: 0,
        }
    }
}

const fn mask_bit(byte: u8) -> u32 {
    match byte {
        b'a'..=b'z' => 1 << (byte - b'a'),
        b'0'..=b'9' => 1 << 26,
        b'.' => 1 << 27,
        b'-' => 1 << 28,
        b'_' => 1 << 29,
        b' ' => 1 << 30,
        0x80.. => 1 << 31,
        _ => 0,
    }
}

const MASK_BITS: [u32; 256] = {
    let mut table = [0; 256];
    let mut byte = 0;
    while byte < 256 {
        table[byte] = mask_bit(byte as u8);
        byte += 1;
    }
    table
};

/// One bit per letter a–z, one for digits, one each for `.`, `-`, `_` and space, one for
/// anything outside ASCII.
pub fn mask_of(folded: &[u8]) -> u32 {
    folded.iter().fold(0, |mask, &byte| mask | MASK_BITS[byte as usize])
}

fn key(name: &[u8]) -> u64 {
    let mut hasher = std::collections::hash_map::DefaultHasher::new();
    hasher.write(name);
    hasher.finish()
}

impl Index {
    pub fn len(&self) -> usize {
        self.nodes.len()
    }

    pub fn alive(&self) -> usize {
        self.nodes.len() - self.dead
    }

    pub fn revision(&self) -> u64 {
        self.revision
    }

    pub fn full(&self) -> bool {
        self.nodes.len() >= MAX_ENTRIES || self.folded.len() >= ARENA_LIMIT || self.shown.len() >= ARENA_LIMIT
    }

    /// Removed entries and their names stay in memory until `compacted`; worth it past a third.
    pub fn wasteful(&self) -> bool {
        self.dead > 16_384 && self.dead * 3 > self.nodes.len()
    }

    pub fn is_alive(&self, id: u32) -> bool {
        self.nodes.get(id as usize).is_some_and(|node| node.flags & ALIVE != 0)
    }

    pub fn is_dir(&self, id: u32) -> bool {
        self.nodes[id as usize].flags & DIR != 0
    }

    pub fn parent(&self, id: u32) -> u32 {
        self.nodes[id as usize].parent
    }

    pub fn mask(&self, id: u32) -> u32 {
        self.masks[id as usize]
    }

    /// Every folded name, NUL-separated, in id order.
    pub fn haystack(&self) -> &[u8] {
        &self.folded
    }

    /// Where an entry's folded name begins in the haystack.
    pub fn start(&self, id: u32) -> usize {
        self.starts[id as usize] as usize
    }

    pub fn folded(&self, id: u32) -> &[u8] {
        let start = self.starts[id as usize] as usize;
        let end = match self.starts.get(id as usize + 1) {
            Some(&next) => next as usize - 1,
            None => self.folded.len() - 1,
        };
        &self.folded[start..end]
    }

    /// The name as written on disk.
    pub fn name(&self, id: u32) -> &[u8] {
        let shown = self.nodes[id as usize].shown;
        if shown == NONE {
            return self.folded(id);
        }
        let rest = &self.shown[shown as usize..];
        &rest[..memchr::memchr(0, rest).unwrap_or(rest.len())]
    }

    /// The entry whose folded name covers byte `at` of the haystack. Hits arrive in ascending
    /// order, so the search gallops forward from `cursor`, the previous answer.
    pub fn owner(&self, at: usize, cursor: &mut usize) -> u32 {
        let starts = &self.starts;
        let at = at as u32;
        let mut low = *cursor;
        let mut high = low + 1;
        let mut step = 1;
        while high < starts.len() && starts[high] <= at {
            low = high;
            high += step;
            step *= 2;
        }
        let high = high.min(starts.len());
        low += starts[low + 1..high].partition_point(|&start| start <= at);
        *cursor = low;
        low as u32
    }

    pub fn add_root(&mut self, path: &str) -> u32 {
        let id = self.push(NONE, path, true);
        self.roots.push(id);
        id
    }

    pub fn root(&self, path: &str) -> Option<u32> {
        self.roots.iter().copied().find(|&id| self.name(id) == path.as_bytes())
    }

    fn push(&mut self, parent: u32, name: &str, dir: bool) -> u32 {
        let id = self.nodes.len() as u32;
        let start = self.folded.len();
        let mut shown = NONE;
        if name.is_ascii() {
            self.folded.extend_from_slice(name.as_bytes());
            self.folded[start..].make_ascii_lowercase();
            if self.folded[start..] != *name.as_bytes() {
                shown = self.shown.len() as u32;
            }
        } else {
            let lower = name.to_lowercase();
            if lower != name {
                shown = self.shown.len() as u32;
            }
            self.folded.extend_from_slice(lower.as_bytes());
        }
        if shown != NONE {
            self.shown.extend_from_slice(name.as_bytes());
            self.shown.push(0);
        }
        self.masks.push(mask_of(&self.folded[start..]));
        self.folded.push(0);
        self.starts.push(start as u32);
        let next = if parent == NONE { NONE } else { self.nodes[parent as usize].child };
        self.nodes.push(Node {
            parent,
            next,
            prev: NONE,
            child: NONE,
            shown,
            flags: ALIVE | if dir { DIR } else { 0 },
        });
        if next != NONE {
            self.nodes[next as usize].prev = id;
        }
        if parent != NONE {
            self.nodes[parent as usize].child = id;
            if let Some(table) = self.wide.get_mut(&parent) {
                table.entry(key(name.as_bytes())).or_insert(id);
            }
        }
        self.revision += 1;
        id
    }

    fn children(&self, parent: u32) -> impl Iterator<Item = u32> + '_ {
        let mut next = self.nodes[parent as usize].child;
        std::iter::from_fn(move || {
            let id = next;
            (id != NONE).then(|| {
                next = self.nodes[id as usize].next;
                id
            })
        })
    }

    /// The live child of `parent` called `name`. Takes `&mut` because a folder that turns out to
    /// be large gets its name table here.
    pub fn child(&mut self, parent: u32, name: &str) -> Option<u32> {
        let bytes = name.as_bytes();
        if let Some(table) = self.wide.get(&parent) {
            match table.get(&key(bytes)) {
                Some(&id) if self.name(id) == bytes => return Some(id),
                // Two names with one hash: only the first is in the table, so look the slow way.
                Some(_) => {}
                None => return None,
            }
        }
        let mut steps = 0;
        let mut found = None;
        for id in self.children(parent) {
            if self.name(id) == bytes {
                found = Some(id);
                break;
            }
            steps += 1;
        }
        if steps > WIDE && !self.wide.contains_key(&parent) {
            let mut table = HashMap::new();
            for id in self.children(parent) {
                table.entry(key(self.name(id))).or_insert(id);
            }
            self.wide.insert(parent, table);
        }
        found
    }

    /// Adds `name` under `parent`, or returns the live entry that already has that name.
    pub fn add(&mut self, parent: u32, name: &str, dir: bool) -> u32 {
        if let Some(id) = self.child(parent, name) {
            if self.is_dir(id) == dir {
                return id;
            }
            self.remove(id);
        }
        self.push(parent, name, dir)
    }

    fn unlink(&mut self, id: u32) {
        let Node { parent, next, prev, .. } = self.nodes[id as usize];
        if prev != NONE {
            self.nodes[prev as usize].next = next;
        } else if parent != NONE {
            self.nodes[parent as usize].child = next;
        }
        if next != NONE {
            self.nodes[next as usize].prev = prev;
        }
        if parent != NONE && self.wide.contains_key(&parent) {
            let hash = key(self.name(id));
            if let Some(table) = self.wide.get_mut(&parent) {
                if table.get(&hash) == Some(&id) {
                    table.remove(&hash);
                }
            }
        }
    }

    /// Takes an entry and everything below it out of the index.
    pub fn remove(&mut self, id: u32) {
        if !self.is_alive(id) {
            return;
        }
        self.unlink(id);
        let mut stack = vec![id];
        while let Some(id) = stack.pop() {
            stack.extend(self.children(id));
            let node = &mut self.nodes[id as usize];
            node.flags &= !ALIVE;
            node.child = NONE;
            self.dead += 1;
            self.wide.remove(&id);
        }
        self.revision += 1;
    }

    /// Moves an entry, with everything below it, to `name` under `parent`. The entry gets a new
    /// id (names are append-only); its contents keep theirs.
    pub fn rename(&mut self, id: u32, parent: u32, name: &str) -> u32 {
        if let Some(existing) = self.child(parent, name) {
            if existing != id {
                self.remove(existing);
            }
        }
        let moved = self.push(parent, name, self.is_dir(id));
        let first = std::mem::replace(&mut self.nodes[id as usize].child, NONE);
        self.nodes[moved as usize].child = first;
        let mut child = first;
        while child != NONE {
            self.nodes[child as usize].parent = moved;
            child = self.nodes[child as usize].next;
        }
        if let Some(table) = self.wide.remove(&id) {
            self.wide.insert(moved, table);
        }
        self.remove(id);
        moved
    }

    /// Makes the children of `folder` equal to `found`, the names just read from disk: new names
    /// are added, missing ones removed with their contents, the rest keep their ids. `ids` gets
    /// the entry of each name in `found`, in order.
    pub fn sync(&mut self, folder: u32, found: &[(String, bool)], ids: &mut Vec<u32>) {
        ids.clear();
        if self.nodes[folder as usize].child == NONE {
            ids.extend(found.iter().map(|(name, dir)| self.push(folder, name, *dir)));
            return;
        }
        // Typical directories have few children. Avoid allocating and hashing
        // a temporary name table for a bounded small listing. Large listings
        // keep the existing hash lookup.
        const SMALL: usize = 16;
        if found.len() <= SMALL {
            let mut known = [NONE; SMALL];
            let mut count = 0;
            let small = {
                let mut children = self.children(folder);
                for id in children.by_ref().take(SMALL) {
                    known[count] = id;
                    count += 1;
                }
                children.next().is_none()
            };
            if small {
                let known = &known[..count];
                let mut kept = [false; SMALL];
                self.sync_known(folder, found, ids, known, &mut kept[..count], |index, bytes| {
                    known.iter().position(|&id| index.name(id) == bytes)
                });
                return;
            }
        }
        let known: Vec<u32> = self.children(folder).collect();
        let mut kept = vec![false; known.len()];
        let mut by_name: HashMap<u64, usize> = HashMap::with_capacity(known.len());
        for (at, &id) in known.iter().enumerate() {
            by_name.entry(key(self.name(id))).or_insert(at);
        }
        self.sync_known(folder, found, ids, &known, &mut kept, |index, bytes| match by_name.get(&key(bytes)) {
            Some(&at) if index.name(known[at]) == bytes => Some(at),
            Some(_) => known.iter().position(|&id| index.name(id) == bytes),
            None => None,
        });
    }

    fn sync_known(
        &mut self,
        folder: u32,
        found: &[(String, bool)],
        ids: &mut Vec<u32>,
        known: &[u32],
        kept: &mut [bool],
        lookup: impl Fn(&Index, &[u8]) -> Option<usize>,
    ) {
        for (name, dir) in found {
            match lookup(self, name.as_bytes()) {
                Some(at) if self.is_dir(known[at]) == *dir && !kept[at] => {
                    kept[at] = true;
                    ids.push(known[at]);
                }
                _ => ids.push(NONE),
            }
        }
        for (at, &id) in known.iter().enumerate() {
            if !kept[at] {
                self.remove(id);
            }
        }
        for (slot, (name, dir)) in ids.iter_mut().zip(found) {
            if *slot == NONE {
                *slot = self.push(folder, name, *dir);
            }
        }
    }

    pub fn path(&self, id: u32) -> PathBuf {
        let mut parts = Vec::new();
        let mut current = id;
        while current != NONE {
            parts.push(self.name(current));
            current = self.nodes[current as usize].parent;
        }
        let mut path = PathBuf::new();
        for part in parts.iter().rev() {
            path.push(OsStr::from_bytes(part));
        }
        path
    }

    /// How many folders lie between the entry and its root.
    pub fn depth(&self, id: u32) -> usize {
        let mut depth = 0usize;
        let mut current = self.nodes[id as usize].parent;
        while current != NONE {
            depth += 1;
            current = self.nodes[current as usize].parent;
        }
        depth.saturating_sub(1)
    }

    /// A copy without the removed entries, and where each old id went (NONE for removed ones).
    pub fn compacted(&self) -> (Index, Vec<u32>) {
        let mut remap = vec![NONE; self.nodes.len()];
        let mut count = 0u32;
        for (id, node) in self.nodes.iter().enumerate() {
            if node.flags & ALIVE != 0 {
                remap[id] = count;
                count += 1;
            }
        }
        let moved = |id: u32| if id == NONE { NONE } else { remap[id as usize] };
        let mut index = Index::default();
        index.nodes.reserve_exact(count as usize);
        index.starts.reserve_exact(count as usize);
        index.masks.reserve_exact(count as usize);
        for (id, node) in self.nodes.iter().enumerate() {
            if node.flags & ALIVE == 0 {
                continue;
            }
            let id = id as u32;
            let mut shown = NONE;
            if node.shown != NONE {
                shown = index.shown.len() as u32;
                index.shown.extend_from_slice(self.name(id));
                index.shown.push(0);
            }
            index.starts.push(index.folded.len() as u32);
            index.folded.extend_from_slice(self.folded(id));
            index.folded.push(0);
            index.masks.push(self.masks[id as usize]);
            index.nodes.push(Node {
                parent: moved(node.parent),
                next: moved(node.next),
                prev: moved(node.prev),
                child: moved(node.child),
                shown,
                flags: node.flags,
            });
        }
        index.roots = self.roots.iter().map(|&id| moved(id)).filter(|&id| id != NONE).collect();
        index.revision = self.revision;
        (index, remap)
    }

    /// Writes live entries depth-first, so a parent always precedes its children.
    pub fn save(&self, path: &Path, signature: &str) -> io::Result<()> {
        let temporary = path.with_extension("tmp");
        if let Some(folder) = path.parent() {
            fs::create_dir_all(folder)?;
        }
        let mut out = BufWriter::with_capacity(1 << 20, fs::File::create(&temporary)?);
        out.write_all(SNAPSHOT_MAGIC)?;
        out.write_all(signature.as_bytes())?;
        out.write_all(b"\n")?;
        let mut renumbered = vec![NONE; self.nodes.len()];
        let mut next = 0u32;
        let mut stack: Vec<u32> = self.roots.iter().rev().copied().collect();
        while let Some(id) = stack.pop() {
            if !self.is_alive(id) {
                continue;
            }
            let parent = match self.parent(id) {
                NONE => NONE,
                parent => renumbered[parent as usize],
            };
            renumbered[id as usize] = next;
            next += 1;
            out.write_all(&parent.to_le_bytes())?;
            out.write_all(&[self.is_dir(id) as u8])?;
            out.write_all(self.name(id))?;
            out.write_all(&[0])?;
            stack.extend(self.children(id));
        }
        out.flush()?;
        drop(out);
        fs::rename(temporary, path)
    }

    /// Reads a snapshot written by `save` for the same roots and exclusions; anything else,
    /// including a damaged file, is None.
    pub fn load(path: &Path, signature: &str) -> Option<Index> {
        let mut input = BufReader::with_capacity(256 * 1024, fs::File::open(path).ok()?);
        let mut header = vec![0; SNAPSHOT_MAGIC.len()];
        input.read_exact(&mut header).ok()?;
        if header != SNAPSHOT_MAGIC || signature.as_bytes().contains(&b'\n') {
            return None;
        }
        header.resize(signature.len(), 0);
        input.read_exact(&mut header).ok()?;
        let mut newline = [0];
        input.read_exact(&mut newline).ok()?;
        if header != signature.as_bytes() || newline != [b'\n'] {
            return None;
        }
        let mut index = Index::default();
        let mut fields = [0; 5];
        let mut name = Vec::new();
        loop {
            let buf = input.fill_buf().ok()?;
            if buf.is_empty() {
                break;
            }
            if index.full() {
                return None;
            }
            // Most records fit in the read buffer; borrow them instead of copying each name.
            if let Some(end) = buf.get(5..).and_then(|b| memchr::memchr(0, b)) {
                if end >= 65_536 {
                    return None;
                }
                index.load_entry(&buf[..5], &buf[5..5 + end])?;
                input.consume(6 + end);
            } else {
                // A record crossing a buffer boundary needs a reusable scratch space.
                input.read_exact(&mut fields).ok()?;
                name.clear();
                (&mut input).take(65_536).read_until(0, &mut name).ok()?;
                index.load_entry(&fields, name.strip_suffix(&[0])?)?;
            }
        }
        index.revision = 0;
        Some(index)
    }

    fn load_entry(&mut self, fields: &[u8], name: &[u8]) -> Option<()> {
        let parent = u32::from_le_bytes(fields[..4].try_into().ok()?);
        let dir = fields[4] != 0;
        let name = std::str::from_utf8(name).ok()?;
        if parent == NONE {
            self.add_root(name);
        } else if (parent as usize) < self.nodes.len() && self.is_dir(parent) && !name.is_empty() {
            self.push(parent, name, dir);
        } else {
            return None;
        }
        Some(())
    }

    /// The paths of every live entry below the roots, sorted. For tests.
    #[cfg(test)]
    pub fn paths(&self) -> Vec<String> {
        let mut paths: Vec<String> = (0..self.nodes.len() as u32)
            .filter(|&id| self.is_alive(id) && self.parent(id) != NONE)
            .map(|id| self.path(id).display().to_string())
            .collect();
        paths.sort();
        paths
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    pub fn sample() -> Index {
        let mut index = Index::default();
        let home = index.add_root("/home/u");
        let docs = index.add(home, "Documents", true);
        index.add(docs, "Tax report 2026.pdf", false);
        index.add(docs, "report.txt", false);
        let deep = index.add(docs, "old", true);
        index.add(deep, "report.txt", false);
        index.add(home, "Reports", true);
        index
    }

    /// Every link points at a live entry of the right folder, and names map back to their ids.
    fn check(index: &Index) {
        let mut cursor = 0;
        for id in 0..index.len() as u32 {
            let start = index.starts[id as usize] as usize;
            assert_eq!(index.owner(start, &mut cursor), id);
            assert_eq!(index.owner(start + index.folded(id).len(), &mut cursor), id);
            assert_eq!(index.mask(id), mask_of(index.folded(id)));
            if !index.is_alive(id) {
                continue;
            }
            let mut previous = NONE;
            for child in index.children(id) {
                assert!(index.is_alive(child) && index.parent(child) == id);
                assert_eq!(index.nodes[child as usize].prev, previous);
                previous = child;
            }
        }
        let dead = (0..index.len() as u32).filter(|&id| !index.is_alive(id)).count();
        assert_eq!(index.alive(), index.len() - dead);
    }

    #[test]
    fn keeps_names_as_written_and_folded() {
        let index = sample();
        let id = (0..index.len() as u32).find(|&id| index.name(id) == b"Tax report 2026.pdf").unwrap();
        assert_eq!(index.folded(id), b"tax report 2026.pdf");
        assert_eq!(index.path(id), PathBuf::from("/home/u/Documents/Tax report 2026.pdf"));
        assert_eq!(index.depth(id), 1);
        check(&index);
    }

    #[test]
    fn folds_names_outside_ascii() {
        let mut index = Index::default();
        let home = index.add_root("/home/u");
        let id = index.add(home, "Звіт ÉTÉ.txt", false);
        assert_eq!(index.folded(id), "звіт été.txt".as_bytes());
        assert_eq!(index.name(id), "Звіт ÉTÉ.txt".as_bytes());
        assert_ne!(index.mask(id) & 1 << 31, 0);
        check(&index);
    }

    #[test]
    fn removing_a_folder_removes_its_contents() {
        let mut index = sample();
        let docs = index.child(index.roots[0], "Documents").unwrap();
        index.remove(docs);
        assert_eq!(index.paths(), vec!["/home/u/Reports"]);
        let again = index.add(index.roots[0], "Documents", true);
        assert_ne!(again, docs);
        check(&index);
    }

    #[test]
    fn add_returns_the_existing_entry_and_replaces_another_kind() {
        let mut index = sample();
        let docs = index.child(index.roots[0], "Documents").unwrap();
        assert_eq!(index.add(index.roots[0], "Documents", true), docs);
        let file = index.add(index.roots[0], "Documents", false);
        assert_ne!(file, docs);
        assert_eq!(index.paths(), vec!["/home/u/Documents", "/home/u/Reports"]);
        check(&index);
    }

    #[test]
    fn rename_keeps_the_contents() {
        let mut index = sample();
        let home = index.roots[0];
        let docs = index.child(home, "Documents").unwrap();
        let reports = index.child(home, "Reports").unwrap();
        let moved = index.rename(docs, reports, "Papers");
        assert!(!index.is_alive(docs) && index.is_alive(moved));
        assert_eq!(
            index.paths(),
            vec![
                "/home/u/Reports",
                "/home/u/Reports/Papers",
                "/home/u/Reports/Papers/Tax report 2026.pdf",
                "/home/u/Reports/Papers/old",
                "/home/u/Reports/Papers/old/report.txt",
                "/home/u/Reports/Papers/report.txt"
            ]
        );
        check(&index);
    }

    #[test]
    fn sync_adds_removes_and_keeps() {
        let mut index = sample();
        let docs = index.child(index.roots[0], "Documents").unwrap();
        let old = index.child(docs, "old").unwrap();
        let mut ids = Vec::new();
        let found = vec![("old".to_string(), true), ("new.txt".to_string(), false), ("report.txt".to_string(), true)];
        index.sync(docs, &found, &mut ids);
        assert_eq!(ids[0], old, "an unchanged folder keeps its id and contents");
        assert!(index.is_dir(ids[2]), "a file that became a folder is a new entry");
        assert_eq!(
            index.paths(),
            vec![
                "/home/u/Documents",
                "/home/u/Documents/new.txt",
                "/home/u/Documents/old",
                "/home/u/Documents/old/report.txt",
                "/home/u/Documents/report.txt",
                "/home/u/Reports"
            ]
        );
        index.sync(docs, &[], &mut ids);
        assert_eq!(index.paths(), vec!["/home/u/Documents", "/home/u/Reports"]);
        check(&index);
    }

    #[test]
    fn sync_reordered_children_keep_ids_across_small_boundary() {
        for size in [1, 8, 16, 17, 32, 64] {
            let mut index = Index::default();
            let root = index.add_root("/fixture");
            let found: Vec<_> = (0..size).map(|n| (format!("Звіт {n}.txt"), n % 5 == 0)).collect();
            let mut ids = Vec::new();
            index.sync(root, &found, &mut ids);
            let revision = index.revision();
            let original = ids.clone();
            let reversed: Vec<_> = found.iter().rev().cloned().collect();
            index.sync(root, &reversed, &mut ids);
            assert_eq!(ids, original.iter().rev().copied().collect::<Vec<_>>());
            assert_eq!(index.revision(), revision);
            check(&index);
        }
    }

    #[test]
    fn sync_small_listing_can_grow_shrink_and_change_type() {
        let mut index = Index::default();
        let root = index.add_root("/fixture");
        let mut found: Vec<_> = (0..16).map(|n| (format!("item-{n}"), false)).collect();
        let mut ids = Vec::new();
        index.sync(root, &found, &mut ids);
        let original = ids.clone();
        found[0].1 = true;
        found.extend((16..33).map(|n| (format!("item-{n}"), false)));
        index.sync(root, &found, &mut ids);
        assert_ne!(ids[0], original[0]);
        assert!(!index.is_alive(original[0]));
        assert!(index.is_dir(ids[0]));
        assert_eq!(&ids[1..16], &original[1..]);
        let grown = ids.clone();
        found.truncate(16);
        index.sync(root, &found, &mut ids);
        assert_eq!(&ids, &grown[..16]);
        assert!(grown[16..].iter().all(|&id| !index.is_alive(id)));
        // A duplicate supplied name follows the existing reconciliation behavior.
        found.push(found[1].clone());
        index.sync(root, &found, &mut ids);
        assert_eq!(ids[1], grown[1]);
        assert_ne!(ids[16], ids[1]);
        check(&index);
    }

    #[test]
    fn large_folders_stay_consistent() {
        let mut index = Index::default();
        let home = index.add_root("/home/u");
        for number in 0..2000 {
            index.add(home, &format!("File {number}.txt"), false);
        }
        assert!(index.child(home, "File 1999.txt").is_some());
        assert!(index.wide.contains_key(&home), "a large folder gets a name table");
        for number in (0..2000).step_by(2) {
            let id = index.child(home, &format!("File {number}.txt")).unwrap();
            index.remove(id);
        }
        assert!(index.child(home, "File 0.txt").is_none());
        assert_eq!(index.add(home, "File 1.txt", false), index.child(home, "File 1.txt").unwrap());
        assert_eq!(index.alive(), 1001);
        check(&index);
    }

    #[test]
    fn compacting_drops_removed_entries() {
        let mut index = sample();
        let docs = index.child(index.roots[0], "Documents").unwrap();
        let old = index.child(docs, "old").unwrap();
        index.remove(old);
        let before = index.paths();
        let (compact, remap) = index.compacted();
        assert_eq!(compact.len(), index.alive());
        assert_eq!(compact.paths(), before);
        assert_eq!(remap[old as usize], NONE);
        assert_eq!(compact.path(remap[docs as usize]), index.path(docs));
        check(&compact);
    }

    #[test]
    fn snapshot_stream_crosses_buffers_and_rejects_bad_records() {
        let path = std::env::temp_dir().join(format!("pentad-find-stream-test-{}", std::process::id()));
        let mut ix = Index::default();
        let root = ix.add_root("/synthetic");
        for i in 0..4000 {
            ix.add(root, &format!("{:05}-{}", i, "Ω-file-".repeat(25)), false);
        }
        ix.save(&path, "sig").unwrap();
        let bytes = fs::read(&path).unwrap();
        assert!(bytes.len() > 2 * 256 * 1024);
        let loaded = Index::load(&path, "sig").unwrap();
        assert_eq!(loaded.paths(), ix.paths());
        assert_eq!(loaded.revision(), 0);
        check(&loaded);
        for cut in [1, SNAPSHOT_MAGIC.len(), SNAPSHOT_MAGIC.len() + 2, bytes.len() - 3] {
            fs::write(&path, &bytes[..cut]).unwrap();
            assert!(Index::load(&path, "sig").is_none());
        }
        let mut corrupt = bytes.clone();
        corrupt.extend_from_slice(&0u32.to_le_bytes());
        corrupt.push(0);
        corrupt.extend(std::iter::repeat(b'x').take(70_000));
        corrupt.push(0);
        fs::write(&path, corrupt).unwrap();
        assert!(Index::load(&path, "sig").is_none());
        fs::remove_file(path).unwrap();
    }

    #[test]
    fn snapshot_round_trip_skips_removed_entries() {
        let mut index = sample();
        let docs = index.child(index.roots[0], "Documents").unwrap();
        let old = index.child(docs, "old").unwrap();
        index.remove(old);
        let moved = index.rename(docs, index.roots[0], "Papers");
        assert!(index.is_alive(moved));
        let path = std::env::temp_dir().join(format!("pentad-find-test-{}", std::process::id()));
        index.save(&path, "sig").unwrap();
        assert!(Index::load(&path, "other").is_none());
        let loaded = Index::load(&path, "sig").unwrap();
        assert_eq!(loaded.alive(), index.alive());
        assert_eq!(loaded.paths(), index.paths());
        check(&loaded);
        // A damaged file is refused, never half-loaded.
        let mut bytes = fs::read(&path).unwrap();
        let cut = bytes.len() - 3;
        bytes.truncate(cut);
        fs::write(&path, &bytes).unwrap();
        assert!(Index::load(&path, "sig").is_none());
        fs::remove_file(&path).unwrap();
    }
}
