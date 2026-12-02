//! Builds the index by walking the roots and keeps it current with inotify.

use crate::index::Index;
use inotify::{EventMask, Inotify, WatchDescriptor, WatchMask};
use std::collections::HashMap;
use std::fs;
use std::os::fd::AsRawFd;
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{Arc, RwLock};
use std::time::{Duration, Instant};

pub struct Options {
    pub roots: Vec<String>,
    pub exclude: Vec<String>,
    pub cache: Option<PathBuf>,
}

impl Options {
    pub fn signature(&self) -> String {
        format!("roots={:?} exclude={:?}", self.roots, self.exclude)
    }
    fn skipped(&self, name: &str) -> bool {
        name.starts_with('.') || self.exclude.iter().any(|item| item == name)
    }
}

pub struct Shared {
    pub index: RwLock<Index>,
    /// The first full walk has finished (a snapshot alone does not count).
    pub complete: AtomicBool,
    /// Every folder has a watch; false once the inotify watch limit is reached.
    pub live: AtomicBool,
    pub dirty: AtomicBool,
}

const SAVE_EVERY: Duration = Duration::from_secs(120);
/// Without live watches the index is refreshed by walking again this often.
const RESCAN_EVERY: Duration = Duration::from_secs(600);

fn mask() -> WatchMask {
    WatchMask::CREATE | WatchMask::DELETE | WatchMask::MOVED_FROM | WatchMask::MOVED_TO
        | WatchMask::DELETE_SELF | WatchMask::ONLYDIR | WatchMask::DONT_FOLLOW | WatchMask::EXCL_UNLINK
}

/// Where a walk writes: straight into the shared index (first start, so searches see partial
/// results) or into a private one that replaces the shared index when done.
enum Sink<'a> {
    Shared(&'a Shared),
    Owned(Index),
}

impl Sink<'_> {
    fn with<T>(&mut self, f: impl FnOnce(&mut Index) -> T) -> T {
        match self {
            Sink::Shared(shared) => f(&mut shared.index.write().unwrap()),
            Sink::Owned(index) => f(index),
        }
    }
}

pub struct Watcher {
    options: Options,
    shared: Arc<Shared>,
    inotify: Option<Inotify>,
    watches: HashMap<WatchDescriptor, u32>,
}

impl Watcher {
    pub fn new(options: Options, shared: Arc<Shared>) -> Watcher {
        let inotify = Inotify::init().ok();
        if inotify.is_none() {
            shared.live.store(false, Ordering::Relaxed);
        }
        Watcher { options, shared, inotify, watches: HashMap::new() }
    }

    fn watch(&mut self, path: &Path, id: u32) {
        let Some(inotify) = self.inotify.as_mut() else { return };
        match inotify.watches().add(path, mask()) {
            Ok(wd) => {
                self.watches.insert(wd, id);
            }
            // ENOSPC: the user's watch limit is spent. Keep what is watched and rescan on a timer.
            Err(error) if error.raw_os_error() == Some(28) => self.shared.live.store(false, Ordering::Relaxed),
            Err(_) => {}
        }
    }

    /// Walks the folder `id` at `path` and everything below it.
    fn walk(&mut self, sink: &mut Sink, id: u32, path: PathBuf) {
        let mut stack = vec![(id, path)];
        while let Some((folder, path)) = stack.pop() {
            // The watch comes first, so nothing created while the folder is read goes unseen.
            self.watch(&path, folder);
            let Ok(reader) = fs::read_dir(&path) else { continue };
            let mut found = Vec::new();
            for item in reader.flatten() {
                let Ok(name) = item.file_name().into_string() else { continue };
                if self.options.skipped(&name) {
                    continue;
                }
                // Symbolic links are not followed: they count as files.
                let dir = item.file_type().map(|kind| kind.is_dir()).unwrap_or(false);
                found.push((name, dir));
            }
            let added = sink.with(|index| {
                found.iter().map(|(name, dir)| (index.add(folder, name, *dir), *dir)).collect::<Vec<_>>()
            });
            for ((id, dir), (name, _)) in added.into_iter().zip(found) {
                if dir {
                    stack.push((id, path.join(name)));
                }
            }
        }
    }

    fn scan(&mut self, into_shared: bool) {
        self.watches.clear();
        self.shared.live.store(self.inotify.is_some(), Ordering::Relaxed);
        let shared = Arc::clone(&self.shared);
        let mut sink = if into_shared {
            *shared.index.write().unwrap() = Index::default();
            Sink::Shared(&shared)
        } else {
            Sink::Owned(Index::default())
        };
        for root in self.options.roots.clone() {
            if !Path::new(&root).is_dir() {
                continue;
            }
            let id = sink.with(|index| index.add_root(&root));
            self.walk(&mut sink, id, PathBuf::from(&root));
        }
        if let Sink::Owned(index) = sink {
            *shared.index.write().unwrap() = index;
        }
        shared.complete.store(true, Ordering::Relaxed);
        shared.dirty.store(true, Ordering::Relaxed);
    }

    pub fn save(&self) {
        let Some(cache) = &self.options.cache else { return };
        if self.shared.dirty.swap(false, Ordering::Relaxed) {
            let _ = self.shared.index.read().unwrap().save(cache, &self.options.signature());
        }
    }

    fn apply(&mut self, wd: &WatchDescriptor, mask: EventMask, name: Option<String>) -> bool {
        if mask.contains(EventMask::IGNORED) {
            self.watches.remove(wd);
            return false;
        }
        let Some(&folder) = self.watches.get(wd) else { return false };
        let Some(name) = name else { return false };
        if self.options.skipped(&name) {
            return false;
        }
        let path;
        let added;
        {
            let mut index = self.shared.index.write().unwrap();
            if folder as usize >= index.entries.len() || !index.entries[folder as usize].alive {
                return false;
            }
            if mask.intersects(EventMask::DELETE | EventMask::MOVED_FROM) {
                if let Some(id) = index.child(folder, &name) {
                    index.remove(id);
                }
                return true;
            }
            if !mask.intersects(EventMask::CREATE | EventMask::MOVED_TO) {
                return false;
            }
            let dir = mask.contains(EventMask::ISDIR);
            added = index.add(folder, &name, dir);
            if !dir {
                return true;
            }
            path = index.path(added);
        }
        // A folder that appears (or moves in) brings its whole contents.
        let shared = Arc::clone(&self.shared);
        self.walk(&mut Sink::Shared(&shared), added, path);
        true
    }

    /// Runs forever: load the snapshot, walk, then follow changes.
    pub fn run(mut self) {
        let signature = self.options.signature();
        let snapshot = self.options.cache.as_deref().and_then(|cache| Index::load(cache, &signature));
        let had_snapshot = snapshot.is_some();
        if let Some(index) = snapshot {
            *self.shared.index.write().unwrap() = index;
        }
        self.scan(!had_snapshot);
        self.save();
        let mut last_save = Instant::now();
        let mut last_scan = Instant::now();
        let mut buffer = vec![0u8; 64 * 1024];
        loop {
            let live = self.shared.live.load(Ordering::Relaxed);
            let mut rescan = !live && last_scan.elapsed() >= RESCAN_EVERY;
            if let Some(inotify) = self.inotify.as_mut() {
                let fd = inotify.as_raw_fd();
                let mut poll = libc::pollfd { fd, events: libc::POLLIN, revents: 0 };
                // SAFETY: one valid pollfd, owned by this frame.
                let ready = unsafe { libc::poll(&mut poll, 1, 30_000) };
                if ready > 0 {
                    let mut changes = Vec::new();
                    if let Some(inotify) = self.inotify.as_mut() {
                        if let Ok(events) = inotify.read_events(&mut buffer) {
                            for event in events {
                                if event.mask.contains(EventMask::Q_OVERFLOW) {
                                    rescan = true;
                                    continue;
                                }
                                let name = event.name.and_then(|name| name.to_str()).map(str::to_owned);
                                changes.push((event.wd.clone(), event.mask, name));
                            }
                        }
                    }
                    for (wd, mask, name) in changes {
                        if self.apply(&wd, mask, name) {
                            self.shared.dirty.store(true, Ordering::Relaxed);
                        }
                    }
                }
            } else {
                std::thread::sleep(Duration::from_secs(30));
            }
            if rescan || self.shared.index.read().unwrap().wasteful() {
                self.scan(false);
                last_scan = Instant::now();
            }
            if last_save.elapsed() >= SAVE_EVERY {
                self.save();
                last_save = Instant::now();
            }
        }
    }
}

/// Paths under `home` read as "~/…", others in full.
pub fn folder_label(path: &Path, home: &Path) -> String {
    let parent = path.parent().unwrap_or(Path::new("/"));
    match parent.strip_prefix(home) {
        Ok(rest) if rest.as_os_str().is_empty() => "~".to_string(),
        Ok(rest) => format!("~/{}", rest.display()),
        Err(_) => parent.display().to_string(),
    }
}

