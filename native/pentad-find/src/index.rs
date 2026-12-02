//! The in-memory file name index: one entry per file or folder, linked to its parent folder.
//! Names are kept twice, as written and lower-cased, so a search is a plain substring scan.

use std::collections::HashMap;
use std::fs;
use std::io::{self, BufWriter, Read, Write};
use std::path::{Path, PathBuf};

pub const NONE: u32 = u32::MAX;
const SNAPSHOT_MAGIC: &[u8] = b"PENTAD-FIND 1\n";
const MAX_MATCHES: usize = 20_000;

pub struct Entry {
    pub parent: u32,
    pub name: Box<str>,
    lower: Box<str>,
    pub dir: bool,
    pub alive: bool,
}

#[derive(Default)]
pub struct Index {
    pub entries: Vec<Entry>,
    children: HashMap<u32, Vec<u32>>,
    pub roots: Vec<u32>,
    dead: usize,
}

pub struct Match {
    pub id: u32,
    pub score: f32,
}

fn lower(name: &str) -> Box<str> {
    name.to_lowercase().into_boxed_str()
}

impl Index {
    pub fn alive(&self) -> usize {
        self.entries.len() - self.dead
    }

    /// Dead entries are only marked; a rescan drops them once they are a large share.
    pub fn wasteful(&self) -> bool {
        self.dead > 50_000 && self.dead * 4 > self.entries.len()
    }

    pub fn add_root(&mut self, path: &str) -> u32 {
        let id = self.push(NONE, path, true);
        self.roots.push(id);
        id
    }

    fn push(&mut self, parent: u32, name: &str, dir: bool) -> u32 {
        let id = self.entries.len() as u32;
        self.entries.push(Entry { parent, name: name.into(), lower: lower(name), dir, alive: true });
        if parent != NONE {
            self.children.entry(parent).or_default().push(id);
        }
        id
    }

    pub fn child(&self, parent: u32, name: &str) -> Option<u32> {
        self.children.get(&parent)?.iter().copied().find(|&id| {
            let entry = &self.entries[id as usize];
            entry.alive && &*entry.name == name
        })
    }

    /// Adds `name` under `parent`, or returns the live entry that already has that name.
    pub fn add(&mut self, parent: u32, name: &str, dir: bool) -> u32 {
        if let Some(id) = self.child(parent, name) {
            if self.entries[id as usize].dir == dir {
                return id;
            }
            self.remove(id);
        }
        self.push(parent, name, dir)
    }

    /// Marks an entry and everything below it as gone.
    pub fn remove(&mut self, id: u32) {
        let mut stack = vec![id];
        while let Some(id) = stack.pop() {
            let entry = &mut self.entries[id as usize];
            if !entry.alive {
                continue;
            }
            entry.alive = false;
            self.dead += 1;
            if let Some(children) = self.children.remove(&id) {
                stack.extend(children);
            }
        }
        if let Some(parent) = self.entries.get(id as usize).map(|entry| entry.parent) {
            if let Some(siblings) = self.children.get_mut(&parent) {
                siblings.retain(|&other| other != id);
            }
        }
    }

    pub fn path(&self, id: u32) -> PathBuf {
        let mut parts = Vec::new();
        let mut current = id;
        while current != NONE {
            let entry = &self.entries[current as usize];
            parts.push(&*entry.name);
            current = entry.parent;
        }
        let mut path = PathBuf::new();
        for part in parts.iter().rev() {
            path.push(part);
        }
        path
    }

    fn depth(&self, id: u32) -> usize {
        let mut depth = 0;
        let mut current = self.entries[id as usize].parent;
        while current != NONE {
            depth += 1;
            current = self.entries[current as usize].parent;
        }
        depth
    }

    /// Entries whose name contains every term (already lower-cased), best first. A name that
    /// starts with the first term outranks one where it starts a word, which outranks the rest;
    /// shallower paths win ties, as in Spotlight's own file ranking.
    pub fn search(&self, terms: &[String], limit: usize) -> Vec<Match> {
        if terms.is_empty() {
            return Vec::new();
        }
        let whole = terms.join(" ");
        let first = &terms[0];
        let mut found = Vec::new();
        for (id, entry) in self.entries.iter().enumerate() {
            if !entry.alive || entry.parent == NONE {
                continue;
            }
            let name = &*entry.lower;
            if !terms.iter().all(|term| name.contains(term.as_str())) {
                continue;
            }
            let start = if name == whole {
                5.0
            } else if name.starts_with(first.as_str()) {
                3.0
            } else if name.match_indices(first.as_str()).any(|(at, _)| {
                matches!(name.as_bytes()[at - 1], b' ' | b'_' | b'-' | b'.')
            }) {
                2.0
            } else {
                0.0
            };
            found.push(Match { id: id as u32, score: start });
            if found.len() >= MAX_MATCHES {
                break;
            }
        }
        for item in &mut found {
            item.score -= self.depth(item.id).min(9) as f32 * 0.1;
        }
        found.sort_by(|a, b| {
            b.score.total_cmp(&a.score).then_with(|| {
                self.entries[a.id as usize].name.len().cmp(&self.entries[b.id as usize].name.len())
            })
        });
        found.truncate(limit);
        found
    }

    /// Writes live entries depth-first, so a parent always precedes its children.
    pub fn save(&self, path: &Path, signature: &str) -> io::Result<()> {
        let temporary = path.with_extension("tmp");
        if let Some(folder) = path.parent() {
            fs::create_dir_all(folder)?;
        }
        let mut out = BufWriter::new(fs::File::create(&temporary)?);
        out.write_all(SNAPSHOT_MAGIC)?;
        out.write_all(signature.as_bytes())?;
        out.write_all(b"\n")?;
        let mut renumbered: HashMap<u32, u32> = HashMap::new();
        let mut next = 0u32;
        let mut stack: Vec<u32> = self.roots.iter().rev().copied().collect();
        while let Some(id) = stack.pop() {
            let entry = &self.entries[id as usize];
            if !entry.alive {
                continue;
            }
            let parent = if entry.parent == NONE { NONE } else { renumbered[&entry.parent] };
            renumbered.insert(id, next);
            next += 1;
            out.write_all(&parent.to_le_bytes())?;
            out.write_all(&[entry.dir as u8])?;
            out.write_all(entry.name.as_bytes())?;
            out.write_all(&[0])?;
            if let Some(children) = self.children.get(&id) {
                stack.extend(children.iter().rev());
            }
        }
        out.flush()?;
        drop(out);
        fs::rename(temporary, path)
    }

    /// Reads a snapshot written by `save` for the same roots and exclusions; anything else is None.
    pub fn load(path: &Path, signature: &str) -> Option<Index> {
        let mut data = Vec::new();
        fs::File::open(path).ok()?.read_to_end(&mut data).ok()?;
        let rest = data.strip_prefix(SNAPSHOT_MAGIC)?;
        let line = rest.iter().position(|&byte| byte == b'\n')?;
        if &rest[..line] != signature.as_bytes() {
            return None;
        }
        let mut body = &rest[line + 1..];
        let mut index = Index::default();
        while !body.is_empty() {
            if body.len() < 6 {
                return None;
            }
            let parent = u32::from_le_bytes(body[..4].try_into().ok()?);
            let dir = body[4] != 0;
            let end = body[5..].iter().position(|&byte| byte == 0)? + 5;
            let name = std::str::from_utf8(&body[5..end]).ok()?;
            body = &body[end + 1..];
            if parent == NONE {
                index.add_root(name);
            } else if (parent as usize) < index.entries.len() {
                index.push(parent, name, dir);
            } else {
                return None;
            }
        }
        Some(index)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn sample() -> Index {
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

    fn names(index: &Index, query: &[&str]) -> Vec<String> {
        let terms: Vec<String> = query.iter().map(|term| term.to_string()).collect();
        index.search(&terms, 10).iter().map(|item| index.path(item.id).display().to_string()).collect()
    }

    #[test]
    fn ranks_prefix_then_word_then_depth() {
        let index = sample();
        assert_eq!(
            names(&index, &["report"]),
            vec!["/home/u/Reports", "/home/u/Documents/report.txt", "/home/u/Documents/old/report.txt",
                "/home/u/Documents/Tax report 2026.pdf"]
        );
    }

    #[test]
    fn every_term_must_match() {
        let index = sample();
        assert_eq!(names(&index, &["tax", "2026"]), vec!["/home/u/Documents/Tax report 2026.pdf"]);
        assert!(names(&index, &["tax", "2025"]).is_empty());
    }

    #[test]
    fn removing_a_folder_removes_its_contents() {
        let mut index = sample();
        let docs = index.child(index.roots[0], "Documents").unwrap();
        index.remove(docs);
        assert_eq!(names(&index, &["report"]), vec!["/home/u/Reports"]);
        let again = index.add(index.roots[0], "Documents", true);
        assert_ne!(again, docs);
    }

    #[test]
    fn add_returns_existing_entry() {
        let mut index = sample();
        let docs = index.child(index.roots[0], "Documents").unwrap();
        assert_eq!(index.add(index.roots[0], "Documents", true), docs);
    }

    #[test]
    fn snapshot_round_trip_skips_dead_entries() {
        let mut index = sample();
        let old = index.child(index.child(index.roots[0], "Documents").unwrap(), "old").unwrap();
        index.remove(old);
        let path = std::env::temp_dir().join(format!("pentad-find-test-{}", std::process::id()));
        index.save(&path, "sig").unwrap();
        assert!(Index::load(&path, "other").is_none());
        let loaded = Index::load(&path, "sig").unwrap();
        fs::remove_file(&path).unwrap();
        assert_eq!(loaded.alive(), index.alive());
        assert_eq!(names(&loaded, &["report"]), names(&index, &["report"]));
    }
}
