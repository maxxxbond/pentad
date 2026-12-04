//! Builds the index by walking the roots and keeps it current with inotify.
//!
//! One walk does everything: the first start fills an empty index, a restart corrects the saved
//! one in place (so searches work from the first millisecond and memory never doubles), and a
//! refresh after a lost event or without watches does the same again. Folders are read by a few
//! worker threads; the index itself is changed one folder at a time under a short write lock.

use crate::index::{Index, NONE};
use std::collections::{HashMap, HashSet};
use std::ffi::CString;
use std::fs;
use std::os::fd::AsRawFd;
use std::os::unix::ffi::OsStrExt;
use std::os::unix::fs::{DirEntryExt, MetadataExt, OpenOptionsExt};
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicBool, AtomicU64, AtomicUsize, Ordering};
use std::sync::{Arc, Condvar, Mutex, RwLock};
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
    /// The index hit its size limit and holds only part of the tree.
    pub truncated: AtomicBool,
    /// Folders with a watch.
    pub watched: AtomicUsize,
    /// The index revision that is saved in the cache file.
    pub saved: AtomicU64,
}

impl Shared {
    pub fn new(index: Index) -> Shared {
        Shared {
            saved: AtomicU64::new(index.revision()),
            index: RwLock::new(index),
            complete: AtomicBool::new(false),
            live: AtomicBool::new(true),
            truncated: AtomicBool::new(false),
            watched: AtomicUsize::new(0),
        }
    }
}

/// The cache is written when the index changed, at most this often, and when the shell lets go.
const SAVE_EVERY: Duration = Duration::from_secs(900);
/// Without live watches the index is refreshed by walking again this often.
const RESCAN_EVERY: Duration = Duration::from_secs(600);
/// How long a folder that moved away is kept for the event that says where it went.
const ORPHAN_WAIT: Duration = Duration::from_millis(25);
const WALKERS: usize = 4;

const WATCH_MASK: u32 = libc::IN_CREATE
    | libc::IN_DELETE
    | libc::IN_MOVED_FROM
    | libc::IN_MOVED_TO
    | libc::IN_DELETE_SELF
    | libc::IN_ONLYDIR
    | libc::IN_DONT_FOLLOW
    | libc::IN_EXCL_UNLINK;

/// The kernel's inotify queue, through libc.
struct Inotify {
    fd: i32,
}

struct Event {
    wd: i32,
    mask: u32,
    name: Option<String>,
}

impl Inotify {
    fn new() -> Option<Inotify> {
        // SAFETY: no pointers; the result is checked.
        let fd = unsafe { libc::inotify_init1(libc::IN_CLOEXEC | libc::IN_NONBLOCK) };
        (fd >= 0).then_some(Inotify { fd })
    }

    /// Watches the folder at `path`; the error is the errno. `follow` is for a /proc/self/fd
    /// link to a folder that is already open.
    fn add(&self, path: &Path, follow: bool) -> Result<i32, i32> {
        let path = CString::new(path.as_os_str().as_bytes()).map_err(|_| libc::EINVAL)?;
        let mask = if follow { WATCH_MASK & !libc::IN_DONT_FOLLOW } else { WATCH_MASK };
        // SAFETY: `path` is a NUL-terminated string that outlives the call.
        let wd = unsafe { libc::inotify_add_watch(self.fd, path.as_ptr(), mask) };
        if wd < 0 {
            Err(std::io::Error::last_os_error().raw_os_error().unwrap_or(libc::EIO))
        } else {
            Ok(wd)
        }
    }

    fn remove(&self, wd: i32) {
        // SAFETY: no pointers; a stale descriptor only fails with EINVAL.
        unsafe { libc::inotify_rm_watch(self.fd, wd) };
    }

    /// Waits up to `milliseconds` for events.
    fn wait(&self, milliseconds: i32) -> bool {
        let mut poll = libc::pollfd { fd: self.fd, events: libc::POLLIN, revents: 0 };
        // SAFETY: one valid pollfd, owned by this frame.
        unsafe { libc::poll(&mut poll, 1, milliseconds) > 0 }
    }

    /// The events that are queued now, read into `buffer`.
    fn read(&self, buffer: &mut [u8]) -> Vec<Event> {
        // SAFETY: the kernel writes at most `buffer.len()` bytes into `buffer`.
        let size = unsafe { libc::read(self.fd, buffer.as_mut_ptr().cast(), buffer.len()) };
        let mut events = Vec::new();
        let mut rest = &buffer[..size.max(0) as usize];
        // struct inotify_event: wd, mask, cookie, len, then `len` bytes of NUL-padded name.
        while rest.len() >= 16 {
            let field = |at: usize| u32::from_ne_bytes([rest[at], rest[at + 1], rest[at + 2], rest[at + 3]]);
            let length = field(12) as usize;
            if rest.len() < 16 + length {
                break;
            }
            let padded = &rest[16..16 + length];
            let bytes = &padded[..memchr::memchr(0, padded).unwrap_or(length)];
            let name = (!bytes.is_empty()).then(|| std::str::from_utf8(bytes).ok().map(str::to_owned)).flatten();
            events.push(Event { wd: field(0) as i32, mask: field(4), name });
            rest = &rest[16 + length..];
        }
        events
    }
}

impl Drop for Inotify {
    fn drop(&mut self) {
        // SAFETY: the descriptor is ours and is closed once.
        unsafe { libc::close(self.fd) };
    }
}

const REMOTE_FILESYSTEMS: &[&str] = &[
    "nfs",
    "nfs4",
    "cifs",
    "smb3",
    "smbfs",
    "9p",
    "afs",
    "ceph",
    "coda",
    "davfs",
    "autofs",
    "fuse.sshfs",
    "fuse.rclone",
    "fuse.gvfsd-fuse",
    "fuse.davfs2",
    "fuse.s3fs",
    "fuse.gcsfuse",
    "fuse.curlftpfs",
    "fuse.portal",
];

/// Mount points of network filesystems. Walking them is slow and inotify does not see what
/// changes on the other side, so they are left out, as `updatedb` leaves them out.
fn remote_mounts() -> HashSet<PathBuf> {
    let Ok(table) = fs::read_to_string("/proc/self/mountinfo") else { return HashSet::new() };
    let mut mounts = HashSet::new();
    for line in table.lines() {
        // "36 35 98:0 /mnt1 /mnt2 rw,noatime master:1 - ext3 /dev/root rw": the mount point is
        // the fifth field, the filesystem the first after the lone dash.
        let Some((before, after)) = line.split_once(" - ") else { continue };
        let (Some(point), Some(kind)) = (before.split(' ').nth(4), after.split(' ').next()) else { continue };
        if REMOTE_FILESYSTEMS.contains(&kind) {
            mounts.insert(PathBuf::from(unescape(point)));
        }
    }
    mounts
}

/// mountinfo writes space, tab, newline and backslash as \040, \011, \012 and \134.
fn unescape(field: &str) -> String {
    let bytes = field.as_bytes();
    let mut out = Vec::with_capacity(bytes.len());
    let mut at = 0;
    while at < bytes.len() {
        let octal = bytes
            .get(at + 1..at + 4)
            .filter(|digits| bytes[at] == b'\\' && digits.iter().all(|d| (b'0'..=b'7').contains(d)));
        if let Some(digits) = octal {
            out.push(digits.iter().fold(0u32, |value, digit| value * 8 + (digit - b'0') as u32) as u8);
            at += 4;
        } else {
            out.push(bytes[at]);
            at += 1;
        }
    }
    String::from_utf8_lossy(&out).into_owned()
}

/// A folder's identity on disk: device and inode. Names and paths change under a rename; this
/// does not, which is how a folder is recognised when it turns up somewhere else.
type Key = (u64, u64);

/// Which folder a walk expects to find at a path. Events are read after the fact, so by the
/// time a path is opened another folder may sit there; then the walk leaves it alone and the
/// later events sort it out.
#[derive(Clone, Copy)]
enum Expect {
    Any,
    /// A root, which may be a symbolic link (a home folder on another disk); nothing below is.
    Root,
    /// The inode its parent's listing gave, on the parent's device (a mount point shows another).
    Listed(u64, u64),
    Exactly(Key),
}

struct Task {
    id: u32,
    path: PathBuf,
    expect: Expect,
}

impl Task {
    fn new(id: u32, path: PathBuf, expect: Expect) -> Task {
        Task { id, path, expect }
    }
}

/// What ties index entries of folders to the disk: their inode and their inotify watch.
#[derive(Default)]
struct Folders {
    by_key: HashMap<Key, (u32, i32)>,
    key_of: HashMap<u32, Key>,
    by_watch: HashMap<i32, u32>,
}

impl Folders {
    /// Records that entry `id` is the folder `key`, watched as `wd` (negative: not watched).
    /// Returns the entry that was known as this folder before, when it is another one.
    fn bind(&mut self, id: u32, key: Key, wd: i32) -> Option<u32> {
        if let Some(old) = self.key_of.insert(id, key) {
            if old != key && self.by_key.get(&old).is_some_and(|known| known.0 == id) {
                // The entry stood for another folder before; that one's events are not its own.
                if let Some((_, watch)) = self.by_key.remove(&old) {
                    if self.by_watch.get(&watch) == Some(&id) {
                        self.by_watch.remove(&watch);
                    }
                }
            }
        }
        if wd >= 0 {
            self.by_watch.insert(wd, id);
        }
        match self.by_key.insert(key, (id, wd)) {
            Some((other, _)) if other != id => {
                self.key_of.remove(&other);
                Some(other)
            }
            _ => None,
        }
    }

    /// A parent's listing says entry `id` is the folder `key` now. When the entry was bound to another
    /// folder on the same device, that binding and its watch no longer speak for it: the folder it
    /// named was moved or removed, and its inode may already belong to a new folder elsewhere.
    fn unbind_other(&mut self, id: u32, key: Key) {
        let Some(&old) = self.key_of.get(&id) else { return };
        if old == key || old.0 != key.0 {
            return;
        }
        self.key_of.remove(&id);
        if self.by_key.get(&old).is_some_and(|known| known.0 == id) {
            if let Some((_, watch)) = self.by_key.remove(&old) {
                if self.by_watch.get(&watch) == Some(&id) {
                    self.by_watch.remove(&watch);
                }
            }
        }
    }

    /// The entry got a new id (a rename).
    fn moved(&mut self, old: u32, new: u32) {
        let Some(key) = self.key_of.remove(&old) else { return };
        self.key_of.insert(new, key);
        if let Some(known) = self.by_key.get_mut(&key) {
            known.0 = new;
            if let Some(watched) = self.by_watch.get_mut(&known.1) {
                *watched = new;
            }
        }
    }

    /// Keeps the folders `keep` maps to a (possibly new) id; returns the watches of the rest.
    fn retain(&mut self, keep: impl Fn(u32) -> Option<u32>) -> Vec<i32> {
        let mut dropped = Vec::new();
        self.by_watch.retain(|&wd, id| match keep(*id) {
            Some(new) => {
                *id = new;
                true
            }
            None => {
                dropped.push(wd);
                false
            }
        });
        self.by_key.retain(|_, known| match keep(known.0) {
            Some(new) => {
                known.0 = new;
                true
            }
            None => false,
        });
        self.key_of = self.by_key.iter().map(|(&key, &(id, _))| (id, key)).collect();
        dropped
    }
}

struct Queue {
    tasks: Vec<Task>,
    busy: usize,
}

/// One walk over some folders and everything below them.
struct Walk<'a> {
    options: &'a Options,
    shared: &'a Shared,
    inotify: Option<&'a Inotify>,
    folders: &'a Mutex<Folders>,
    remote: &'a HashSet<PathBuf>,
    /// Folders are opened once and then watched and read through /proc/self/fd, so the watch,
    /// the listing and the inode all belong to the same folder even if the path changes hands.
    through_proc: bool,
    /// Skip folders that are already known by inode under the same entry: after a rename only
    /// what is new inside the folder needs walking.
    only_new: bool,
    /// The queue has drained: a folder that is still missing is gone, not on the move.
    last_try: bool,
    /// Folders that were not where the index said (their path changed hands mid-walk).
    missed: Mutex<Vec<u32>>,
    queue: Mutex<Queue>,
    wake: Condvar,
}

impl Walk<'_> {
    fn run(&self, threads: usize) {
        if threads <= 1 {
            self.work();
            return;
        }
        std::thread::scope(|scope| {
            for _ in 0..threads {
                scope.spawn(|| {
                    // The walk is background work: below the shell and the user's programs.
                    // SAFETY: no pointers; on Linux both calls act on the calling thread.
                    unsafe {
                        libc::setpriority(libc::PRIO_PROCESS, 0, 10);
                        // ioprio_set(IOPRIO_WHO_PROCESS, this thread, IOPRIO_CLASS_IDLE).
                        libc::syscall(libc::SYS_ioprio_set, 1, 0, 3 << 13);
                    }
                    self.work();
                });
            }
        });
    }

    fn work(&self) {
        loop {
            let task = {
                let mut queue = self.queue.lock().unwrap();
                loop {
                    if let Some(task) = queue.tasks.pop() {
                        queue.busy += 1;
                        break Some(task);
                    }
                    if queue.busy == 0 {
                        break None;
                    }
                    queue = self.wake.wait(queue).unwrap();
                }
            };
            let Some(task) = task else {
                self.wake.notify_all();
                return;
            };
            let below = self.visit(task);
            let mut queue = self.queue.lock().unwrap();
            queue.busy -= 1;
            queue.tasks.extend(below);
            drop(queue);
            self.wake.notify_all();
        }
    }

    /// Reads one folder into the index and returns the folders inside it.
    fn visit(&self, task: Task) -> Vec<Task> {
        let mut found = Vec::new();
        let mut inodes = Vec::new();
        let mut device = 0;
        let mut displaced = None;
        // A folder that may not be read keeps its entry and loses its contents.
        let opened = if self.remote.contains(&task.path) {
            None
        } else {
            let follow = if matches!(task.expect, Expect::Root) { 0 } else { libc::O_NOFOLLOW };
            match fs::OpenOptions::new()
                .read(true)
                .custom_flags(libc::O_DIRECTORY | libc::O_NONBLOCK | follow)
                .open(&task.path)
            {
                Ok(folder) => Some(folder),
                Err(error)
                    if matches!(error.raw_os_error(), Some(libc::ENOENT | libc::ENOTDIR | libc::ELOOP))
                        && !self.last_try =>
                {
                    // Not there under this path: it, or a folder above it, was renamed or removed
                    // since the path was put together. Events still queued say which; look again
                    // once they are read.
                    self.missed.lock().unwrap().push(task.id);
                    return Vec::new();
                }
                Err(_) => None,
            }
        };
        if let Some((folder, info)) = opened.and_then(|folder| folder.metadata().ok().map(|info| (folder, info))) {
            let key = (info.dev(), info.ino());
            let other = match task.expect {
                Expect::Listed(on, inode) => on == key.0 && inode != key.1,
                Expect::Exactly(wanted) => wanted != key,
                Expect::Any | Expect::Root => false,
            };
            if other {
                self.missed.lock().unwrap().push(task.id);
                return Vec::new();
            }
            device = key.0;
            let via = if self.through_proc {
                PathBuf::from(format!("/proc/self/fd/{}", folder.as_raw_fd()))
            } else {
                task.path.clone()
            };
            // The watch comes first, so nothing created while the folder is read goes unseen.
            let mut wd = -1;
            if let Some(inotify) = self.inotify {
                match inotify.add(&via, self.through_proc) {
                    Ok(added) => wd = added,
                    // The user's watch limit is spent. Keep what is watched and walk on a timer.
                    Err(libc::ENOSPC) => self.shared.live.store(false, Ordering::Relaxed),
                    Err(_) => {}
                }
            }
            {
                let mut folders = self.folders.lock().unwrap();
                displaced = folders.bind(task.id, key, wd).map(|stale| (stale, key));
                self.shared.watched.store(folders.by_watch.len(), Ordering::Relaxed);
            }
            for item in fs::read_dir(&via).into_iter().flatten().flatten() {
                let Ok(name) = item.file_name().into_string() else { continue };
                if self.options.skipped(&name) {
                    continue;
                }
                // Symbolic links are not followed: they count as files.
                let dir = item.file_type().map(|kind| kind.is_dir()).unwrap_or(false);
                found.push((name, dir));
                inodes.push(item.ino());
            }
        }
        let mut ids = Vec::new();
        {
            let mut index = self.shared.index.write().unwrap();
            if let Some((stale, key)) = displaced {
                // This folder was known under another entry; the disk says it is here now.
                if stale != task.id && index.is_alive(stale) && index.parent(stale) != NONE {
                    // The old entry's name may have been taken by another folder since (a listing
                    // in this walk can already have reused the entry for it). Then the entry stays
                    // and is read again; only an entry whose name holds no folder now is dropped.
                    let path = index.path(stale);
                    let there = fs::symlink_metadata(&path).ok().filter(|info| info.is_dir());
                    if there.is_some_and(|info| (info.dev(), info.ino()) != key) {
                        self.missed.lock().unwrap().push(stale);
                    } else {
                        // A folder may move in under that name right after the look: its parent's
                        // listing gives the entry back for it, and its visit may already be queued.
                        // Removing the entry drops that folder too, and no event brings it back, so
                        // the parent is listed again.
                        self.missed.lock().unwrap().push(index.parent(stale));
                        index.remove(stale);
                    }
                }
            }
            if !index.is_alive(task.id) {
                return Vec::new();
            }
            if index.full() {
                self.shared.truncated.store(true, Ordering::Relaxed);
                return Vec::new();
            }
            index.sync(task.id, &found, &mut ids);
        }
        let mut below = Vec::new();
        if device != 0 {
            // The listing keeps an entry by name. If another folder now has that name, the entry
            // stands for it, and the folder it was bound to must not be recognised by it any more.
            // Otherwise a folder reusing the old inode would displace this entry, and with it the
            // folder that really sits under the name.
            let mut folders = self.folders.lock().unwrap();
            for (((_, dir), &id), &inode) in found.iter().zip(&ids).zip(&inodes) {
                if *dir {
                    folders.unbind_other(id, (device, inode));
                }
            }
            self.shared.watched.store(folders.by_watch.len(), Ordering::Relaxed);
        }
        let folders = self.only_new.then(|| self.folders.lock().unwrap());
        for (((name, dir), id), inode) in found.into_iter().zip(ids).zip(inodes) {
            let known = folders
                .as_ref()
                .is_some_and(|folders| folders.by_key.get(&(device, inode)).map(|known| known.0) == Some(id));
            if dir && !known {
                below.push(Task::new(id, task.path.join(name), Expect::Listed(device, inode)));
            }
        }
        below
    }
}

pub struct Watcher {
    options: Options,
    shared: Arc<Shared>,
    inotify: Option<Inotify>,
    folders: Mutex<Folders>,
    through_proc: bool,
    /// Folders that just moved away, kept until the event that says where to, or until `ORPHAN_WAIT`.
    orphans: Vec<(u32, Instant)>,
    /// The index and the disk disagree in a way events cannot settle; walk again.
    confused: bool,
    /// Entries of folders were removed; their watches are dropped before the next wait.
    stale: AtomicBool,
    /// Folders a walk did not find where the index said; walked again once the queue is read.
    missed: Mutex<Vec<u32>>,
}

impl Watcher {
    pub fn new(options: Options, shared: Arc<Shared>) -> Watcher {
        let inotify = Inotify::new();
        let through_proc = Path::new("/proc/self/fd").is_dir();
        Watcher {
            options,
            shared,
            inotify,
            folders: Mutex::new(Folders::default()),
            through_proc,
            orphans: Vec::new(),
            confused: false,
            stale: AtomicBool::new(false),
            missed: Mutex::new(Vec::new()),
        }
    }

    fn walk(&self, tasks: Vec<Task>, threads: usize, only_new: bool) {
        self.walk_with(tasks, threads, only_new, false);
    }

    fn walk_with(&self, tasks: Vec<Task>, threads: usize, only_new: bool, last_try: bool) {
        let remote = remote_mounts();
        let walk = Walk {
            options: &self.options,
            shared: &self.shared,
            inotify: self.inotify.as_ref(),
            folders: &self.folders,
            remote: &remote,
            through_proc: self.through_proc,
            only_new,
            last_try,
            missed: Mutex::new(Vec::new()),
            queue: Mutex::new(Queue { tasks, busy: 0 }),
            wake: Condvar::new(),
        };
        walk.run(threads);
        self.missed.lock().unwrap().append(&mut walk.missed.into_inner().unwrap());
        self.stale.store(true, Ordering::Relaxed);
    }

    /// Walks every root and makes the index match the disk.
    pub fn refresh(&mut self) {
        self.shared.live.store(self.inotify.is_some(), Ordering::Relaxed);
        self.shared.truncated.store(false, Ordering::Relaxed);
        self.confused = false;
        let mut tasks = Vec::new();
        {
            let mut index = self.shared.index.write().unwrap();
            for root in &self.options.roots {
                if !Path::new(root).is_dir() {
                    continue;
                }
                let id = index.root(root).unwrap_or_else(|| index.add_root(root));
                tasks.push(Task::new(id, PathBuf::from(root), Expect::Root));
            }
        }
        let threads = std::thread::available_parallelism().map_or(2, |count| count.get()).clamp(2, WALKERS);
        self.walk(tasks, threads, false);
        if self.inotify.is_none() {
            // No events will come to say where a missed folder went.
            self.look_again(true);
        }
        self.prune();
        self.shared.complete.store(true, Ordering::Relaxed);
    }

    pub fn save(&self) {
        let Some(cache) = &self.options.cache else { return };
        let index = self.shared.index.read().unwrap();
        if index.revision() != self.shared.saved.load(Ordering::Relaxed)
            && index.save(cache, &self.options.signature()).is_ok()
        {
            self.shared.saved.store(index.revision(), Ordering::Relaxed);
        }
    }

    /// Drops removed entries once they are a large share, and points everything at the new ids.
    fn compact(&mut self) {
        if !self.shared.index.read().unwrap().wasteful() {
            return;
        }
        // Only this thread changes the index, so the copy made under the read lock is current.
        let (compact, remap) = self.shared.index.read().unwrap().compacted();
        *self.shared.index.write().unwrap() = compact;
        let moved = |id: u32| remap.get(id as usize).copied().filter(|&id| id != NONE);
        self.unwatch(moved);
        self.orphans = self.orphans.iter().filter_map(|&(id, since)| moved(id).map(|id| (id, since))).collect();
    }

    fn unwatch(&self, keep: impl Fn(u32) -> Option<u32>) {
        let mut folders = self.folders.lock().unwrap();
        for wd in folders.retain(keep) {
            if let Some(inotify) = &self.inotify {
                inotify.remove(wd);
            }
        }
        self.shared.watched.store(folders.by_watch.len(), Ordering::Relaxed);
    }

    /// Stops watching folders whose entries are gone.
    fn prune(&self) {
        if self.stale.swap(false, Ordering::Relaxed) {
            let index = self.shared.index.read().unwrap();
            self.unwatch(|id| index.is_alive(id).then_some(id));
        }
    }

    /// Walks again the folders that were not where the index said. Once the queue has drained
    /// (`settled`) their paths are current, and one that is still missing is simply gone.
    fn look_again(&mut self, settled: bool) {
        let missed = std::mem::take(&mut *self.missed.lock().unwrap());
        if missed.is_empty() {
            return;
        }
        let tasks: Vec<Task> = {
            let index = self.shared.index.read().unwrap();
            let folders = self.folders.lock().unwrap();
            let mut seen = HashSet::new();
            missed
                .into_iter()
                .filter(|&id| index.is_alive(id) && seen.insert(id))
                .map(|id| {
                    // While events are still coming, only the folder the entry stands for will do.
                    let expect = match folders.key_of.get(&id) {
                        _ if index.parent(id) == NONE => Expect::Root,
                        Some(&key) if !settled => Expect::Exactly(key),
                        _ => Expect::Any,
                    };
                    Task::new(id, index.path(id), expect)
                })
                .collect()
        };
        // Folders inside that are known by inode had their own events; only new ones are walked.
        self.walk_with(tasks, 1, true, settled);
    }

    /// What the disk holds under `name` in the folder that entry `folder` stands for, or None
    /// when that folder is not at `path` (the index is behind on a rename above it). The folder
    /// is opened and checked by inode, and the name is looked up through that handle.
    fn look(&self, folder: u32, path: &Path, root: bool, name: &str) -> Option<Option<fs::Metadata>> {
        let wanted = self.folders.lock().unwrap().key_of.get(&folder).copied();
        let follow = if root { 0 } else { libc::O_NOFOLLOW };
        let handle = fs::OpenOptions::new()
            .read(true)
            .custom_flags(libc::O_DIRECTORY | libc::O_NONBLOCK | follow)
            .open(path)
            .ok()?;
        let info = handle.metadata().ok()?;
        if wanted.is_some_and(|key| key != (info.dev(), info.ino())) {
            return None;
        }
        let via = if self.through_proc {
            PathBuf::from(format!("/proc/self/fd/{}", handle.as_raw_fd()))
        } else {
            path.to_path_buf()
        };
        Some(fs::symlink_metadata(via.join(name)).ok())
    }

    /// Makes the entry `name` of `folder` match what the disk holds under that name now. Used for
    /// every event about a folder: the event says where to look, the disk says what is true.
    fn settle(&mut self, folder: u32, name: &str, left: bool) {
        let (folder_path, root) = {
            let index = self.shared.index.read().unwrap();
            (index.path(folder), index.parent(folder) == NONE)
        };
        let Some(info) = self.look(folder, &folder_path, root, name) else {
            // The folder is not where the index has it: a folder above it was renamed and that
            // event is still queued. Read it again once its path is right.
            self.missed.lock().unwrap().push(folder);
            return;
        };
        let path = folder_path.join(name);
        let mut index = self.shared.index.write().unwrap();
        let child = index.child(folder, name);
        let Some(key) = info.as_ref().filter(|info| info.is_dir()).map(|info| (info.dev(), info.ino())) else {
            // No folder under this name any more.
            if let Some(child) = child.filter(|&child| index.is_dir(child)) {
                if left {
                    // It moved; where to is the next thing to hear. Until then it stays, so an
                    // arrival elsewhere can take it over whole.
                    self.orphans.push((child, Instant::now()));
                } else {
                    index.remove(child);
                    self.stale.store(true, Ordering::Relaxed);
                }
            }
            if info.is_some() {
                index.add(folder, name, false);
            }
            return;
        };
        // Whatever sits under this name now is no longer on its way somewhere.
        self.orphans.retain(|&(id, _)| Some(id) != child);
        let known = self.folders.lock().unwrap().by_key.get(&key).map(|known| known.0).filter(|&id| index.is_alive(id));
        if known.is_some() && known == child {
            return;
        }
        if let Some(elsewhere) = known.filter(|&id| index.parent(id) != NONE) {
            // The same folder, known under another name or place: it was renamed. A stale entry
            // could sit above `folder`; moving it below itself would tie the tree in a knot.
            let mut above = folder;
            while above != NONE && above != elsewhere {
                above = index.parent(above);
            }
            if above == NONE {
                let moved = index.rename(elsewhere, folder, name);
                drop(index);
                self.folders.lock().unwrap().moved(elsewhere, moved);
                self.orphans.retain(|&(id, _)| id != elsewhere);
                // One look at its listing catches what changed while it was on the move; folders
                // inside it are recognised by inode and not walked again.
                self.walk(vec![Task::new(moved, path, Expect::Exactly(key))], 1, true);
                return;
            }
            self.confused = true;
            return;
        }
        if index.full() {
            self.shared.truncated.store(true, Ordering::Relaxed);
            return;
        }
        // A folder not seen before: it brings its whole contents.
        let added = index.add(folder, name, true);
        drop(index);
        self.walk(vec![Task::new(added, path, Expect::Exactly(key))], 1, false);
    }

    fn apply(&mut self, event: Event) {
        let Event { wd, mask, name } = event;
        if mask & libc::IN_IGNORED != 0 {
            // The watch is gone: the folder was removed, or its filesystem unmounted.
            let Some(folder) = self.folders.lock().unwrap().by_watch.remove(&wd) else { return };
            let (parent, name) = {
                let mut index = self.shared.index.write().unwrap();
                if !index.is_alive(folder) {
                    return;
                }
                let parent = index.parent(folder);
                if parent == NONE {
                    // A root went away, or its disk did; a walk finds out what is left.
                    self.confused = true;
                    return;
                }
                let name = String::from_utf8_lossy(index.name(folder)).into_owned();
                index.remove(folder);
                (parent, name)
            };
            self.stale.store(true, Ordering::Relaxed);
            // After an unmount the folder underneath shows again; nothing else says so.
            self.settle(parent, &name, false);
            return;
        }
        let Some(folder) = self.folders.lock().unwrap().by_watch.get(&wd).copied() else { return };
        let Some(name) = name else { return };
        if self.options.skipped(&name) || !self.shared.index.read().unwrap().is_alive(folder) {
            return;
        }
        let gone = mask & (libc::IN_DELETE | libc::IN_MOVED_FROM) != 0;
        if !gone && mask & (libc::IN_CREATE | libc::IN_MOVED_TO) == 0 {
            return;
        }
        if mask & libc::IN_ISDIR != 0 {
            self.settle(folder, &name, mask & libc::IN_MOVED_FROM != 0);
            return;
        }
        // Files: the events of one folder, replayed in order, end at its true listing. Only a
        // name that is a folder in the index needs a look at the disk, since this event may be
        // about a file that had the name earlier.
        let mut index = self.shared.index.write().unwrap();
        match index.child(folder, &name) {
            Some(child) if index.is_dir(child) => {
                drop(index);
                self.settle(folder, &name, false);
            }
            Some(child) if gone => index.remove(child),
            None if !gone && !index.full() => {
                index.add(folder, &name, false);
            }
            _ => {}
        }
    }

    /// Runs forever: correct the index against the disk, then follow changes.
    pub fn run(mut self) {
        self.refresh();
        self.save();
        let mut last_save = Instant::now();
        let mut last_scan = Instant::now();
        let mut buffer = vec![0u8; 256 * 1024];
        loop {
            let live = self.shared.live.load(Ordering::Relaxed);
            let mut rescan = !live && last_scan.elapsed() >= RESCAN_EVERY;
            let waiting = !self.orphans.is_empty() || !self.missed.lock().unwrap().is_empty();
            let timeout = if waiting { ORPHAN_WAIT.as_millis() as i32 } else { 30_000 };
            let ready = match &self.inotify {
                Some(inotify) => inotify.wait(timeout),
                None => {
                    std::thread::sleep(Duration::from_secs(30));
                    false
                }
            };
            if ready {
                let events = self.inotify.as_ref().map(|inotify| inotify.read(&mut buffer)).unwrap_or_default();
                for event in events {
                    if event.mask & libc::IN_Q_OVERFLOW != 0 {
                        // Events were lost; only a walk can tell what changed.
                        rescan = true;
                    } else {
                        self.apply(event);
                    }
                }
            }
            // Folders that moved away and did not arrive anywhere indexed.
            let expired: Vec<u32> = self
                .orphans
                .iter()
                .filter(|(_, since)| !ready || since.elapsed() >= ORPHAN_WAIT * 4)
                .map(|&(id, _)| id)
                .collect();
            if !expired.is_empty() {
                self.orphans.retain(|(id, _)| !expired.contains(id));
                let mut index = self.shared.index.write().unwrap();
                for id in expired {
                    index.remove(id);
                }
                self.stale.store(true, Ordering::Relaxed);
            }
            self.look_again(!ready);
            self.prune();
            if rescan || self.confused {
                self.refresh();
                last_scan = Instant::now();
            }
            self.compact();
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

#[cfg(test)]
mod tests {
    use super::*;

    struct Tree {
        root: PathBuf,
        shared: Arc<Shared>,
    }

    impl Tree {
        /// A temporary tree with a running watcher; `prepare` fills it before the first walk.
        fn start(label: &str, prepare: impl FnOnce(&Path)) -> Tree {
            let root = std::env::temp_dir().join(format!("pentad-find-{label}-{}", std::process::id()));
            let _ = fs::remove_dir_all(&root);
            fs::create_dir_all(&root).unwrap();
            let root = root.canonicalize().unwrap();
            prepare(&root);
            let shared = Arc::new(Shared::new(Index::default()));
            let options =
                Options { roots: vec![root.display().to_string()], exclude: vec!["node_modules".into()], cache: None };
            let watcher = Watcher::new(options, Arc::clone(&shared));
            std::thread::spawn(move || watcher.run());
            let tree = Tree { root, shared };
            tree.settle(|_| tree.shared.complete.load(Ordering::Relaxed));
            tree
        }

        fn indexed(&self) -> Vec<String> {
            let prefix = format!("{}/", self.root.display());
            self.shared
                .index
                .read()
                .unwrap()
                .paths()
                .iter()
                .map(|path| path.strip_prefix(&prefix).unwrap().to_string())
                .collect()
        }

        fn on_disk(&self) -> Vec<String> {
            let mut paths = Vec::new();
            let mut stack = vec![self.root.clone()];
            while let Some(folder) = stack.pop() {
                for item in fs::read_dir(&folder).unwrap().flatten() {
                    let name = item.file_name().into_string().unwrap();
                    if name.starts_with('.') || name == "node_modules" {
                        continue;
                    }
                    let path = item.path();
                    paths.push(path.strip_prefix(&self.root).unwrap().display().to_string());
                    if item.file_type().unwrap().is_dir() {
                        stack.push(path);
                    }
                }
            }
            paths.sort();
            paths
        }

        /// Waits until `done` holds for the indexed paths; panics with both listings if it never does.
        fn settle(&self, done: impl Fn(&[String]) -> bool) {
            let start = Instant::now();
            loop {
                let indexed = self.indexed();
                if done(&indexed) {
                    return;
                }
                if start.elapsed() > Duration::from_secs(20) {
                    let disk = self.on_disk();
                    let missing: Vec<_> = disk.iter().filter(|path| !indexed.contains(path)).collect();
                    let extra: Vec<_> = indexed.iter().filter(|path| !disk.contains(path)).collect();
                    panic!("the index never caught up\nmissing: {missing:?}\nextra: {extra:?}");
                }
                std::thread::sleep(Duration::from_millis(5));
            }
        }

        fn matches_disk(&self) {
            let disk = self.on_disk();
            self.settle(|indexed| indexed == disk.as_slice());
        }
    }

    impl Drop for Tree {
        fn drop(&mut self) {
            let _ = fs::remove_dir_all(&self.root);
        }
    }

    #[test]
    fn walks_and_skips_hidden_and_excluded_names() {
        let tree = Tree::start("walk", |root| {
            fs::create_dir_all(root.join("Documents/old")).unwrap();
            fs::create_dir_all(root.join(".config/app")).unwrap();
            fs::create_dir_all(root.join("project/node_modules/pkg")).unwrap();
            fs::write(root.join("Documents/old/report.txt"), "").unwrap();
            fs::write(root.join("Documents/.hidden"), "").unwrap();
            std::os::unix::fs::symlink(root.join("Documents"), root.join("link")).unwrap();
        });
        assert_eq!(tree.indexed(), vec!["Documents", "Documents/old", "Documents/old/report.txt", "link", "project"]);
        let index = tree.shared.index.read().unwrap();
        let link = (0..index.len() as u32).find(|&id| index.name(id) == b"link").unwrap();
        assert!(!index.is_dir(link), "a symbolic link to a folder is not walked");
    }

    #[test]
    fn follows_files_and_folders_as_they_change() {
        let tree = Tree::start("live", |root| {
            fs::create_dir_all(root.join("a/b")).unwrap();
            fs::write(root.join("a/b/one.txt"), "").unwrap();
        });
        fs::write(tree.root.join("a/two.txt"), "").unwrap();
        fs::create_dir_all(tree.root.join("c/d/e")).unwrap();
        fs::write(tree.root.join("c/d/e/deep.txt"), "").unwrap();
        tree.matches_disk();
        fs::rename(tree.root.join("a/two.txt"), tree.root.join("c/three.txt")).unwrap();
        fs::remove_file(tree.root.join("a/b/one.txt")).unwrap();
        tree.matches_disk();
        // A file saved the way editors do it: written beside, then renamed over.
        fs::write(tree.root.join("c/three.txt.tmp"), "new").unwrap();
        fs::rename(tree.root.join("c/three.txt.tmp"), tree.root.join("c/three.txt")).unwrap();
        tree.matches_disk();
        fs::remove_dir_all(tree.root.join("c")).unwrap();
        tree.matches_disk();
        assert_eq!(tree.indexed(), vec!["a", "a/b"]);
    }

    #[test]
    fn a_renamed_folder_keeps_its_contents_and_stays_watched() {
        let tree = Tree::start("rename", |root| {
            fs::create_dir_all(root.join("old/inner")).unwrap();
            fs::create_dir_all(root.join("other")).unwrap();
            fs::write(root.join("old/inner/file.txt"), "").unwrap();
        });
        let before = tree.shared.index.read().unwrap().len();
        fs::rename(tree.root.join("old"), tree.root.join("other/new")).unwrap();
        tree.matches_disk();
        assert_eq!(tree.shared.index.read().unwrap().len(), before + 1, "only the folder itself is a new entry");
        fs::write(tree.root.join("other/new/inner/later.txt"), "").unwrap();
        fs::write(tree.root.join("other/new/top.txt"), "").unwrap();
        tree.matches_disk();
        assert!(tree.indexed().contains(&"other/new/inner/later.txt".to_string()));
    }

    #[test]
    fn a_folder_moved_out_of_sight_is_forgotten() {
        let tree = Tree::start("hide", |root| {
            fs::create_dir_all(root.join("docs/inner")).unwrap();
            fs::create_dir_all(root.join(".trash")).unwrap();
            fs::write(root.join("docs/inner/file.txt"), "").unwrap();
        });
        let watched = tree.shared.watched.load(Ordering::Relaxed);
        fs::rename(tree.root.join("docs"), tree.root.join(".trash/docs")).unwrap();
        tree.matches_disk();
        assert!(tree.indexed().is_empty());
        fs::write(tree.root.join(".trash/docs/inner/unseen.txt"), "").unwrap();
        fs::rename(tree.root.join(".trash/docs"), tree.root.join("back")).unwrap();
        tree.matches_disk();
        assert_eq!(tree.indexed(), vec!["back", "back/inner", "back/inner/file.txt", "back/inner/unseen.txt"]);
        assert_eq!(
            tree.shared.watched.load(Ordering::Relaxed),
            watched,
            "watches of the hidden folder were dropped and set again"
        );
    }

    #[test]
    fn a_restart_corrects_the_saved_index() {
        let root = std::env::temp_dir().join(format!("pentad-find-restart-{}", std::process::id()));
        let _ = fs::remove_dir_all(&root);
        fs::create_dir_all(root.join("keep")).unwrap();
        fs::write(root.join("keep/same.txt"), "").unwrap();
        fs::write(root.join("gone.txt"), "").unwrap();
        // What a previous run saved: `gone.txt` still there, `new.txt` not yet.
        let mut saved = Index::default();
        let home = saved.add_root(&root.display().to_string());
        let keep = saved.add(home, "keep", true);
        let same = saved.add(keep, "same.txt", false);
        saved.add(home, "gone.txt", false);
        saved.add(home, "stale", true);
        fs::remove_file(root.join("gone.txt")).unwrap();
        fs::write(root.join("keep/new.txt"), "").unwrap();

        let shared = Arc::new(Shared::new(saved));
        let options = Options { roots: vec![root.display().to_string()], exclude: Vec::new(), cache: None };
        let mut watcher = Watcher::new(options, Arc::clone(&shared));
        watcher.refresh();
        let index = shared.index.read().unwrap();
        let prefix = format!("{}/", root.display());
        let paths: Vec<String> =
            index.paths().iter().map(|path| path.strip_prefix(&prefix).unwrap().to_string()).collect();
        assert_eq!(paths, vec!["keep", "keep/new.txt", "keep/same.txt"]);
        assert!(index.is_alive(same), "entries that are still on disk keep their ids");
        drop(index);
        let _ = fs::remove_dir_all(&root);
    }

    #[test]
    fn many_changes_at_once_end_up_matching_the_disk() {
        let tree = Tree::start("churn", |root| fs::create_dir_all(root.join("base")).unwrap());
        // Three threads each run a fixed pseudo-random sequence of creates, renames and removals
        // over one small set of names, so folders keep changing hands while their events queue up.
        let churn = |seed: u64| {
            let base = tree.root.join("base");
            move || {
                let mut state = seed;
                let mut next = |bound: u64| {
                    state ^= state << 13;
                    state ^= state >> 7;
                    state ^= state << 17;
                    state % bound
                };
                for _ in 0..4000 {
                    let (a, b, c) = (format!("d{}", next(5)), format!("d{}", next(5)), format!("d{}", next(5)));
                    let file = format!("f{}.txt", next(30));
                    match next(10) {
                        0 => drop(fs::create_dir_all(base.join(&a).join(&b).join(&c))),
                        1 | 2 => drop(fs::write(base.join(&a).join(&file), "")),
                        3 => drop(fs::write(base.join(&a).join(&b).join(&file), "")),
                        4 => drop(fs::rename(base.join(&a), base.join(&b))),
                        5 => drop(fs::rename(base.join(&a).join(&b), base.join(&c))),
                        6 => drop(fs::rename(base.join(&a), base.join(&b).join(&c))),
                        7 => drop(fs::remove_dir_all(base.join(&a).join(&b))),
                        8 => drop(fs::rename(base.join(&a).join(&file), base.join(&b).join(&file))),
                        _ => drop(fs::remove_file(base.join(&a).join(&file))),
                    }
                }
            }
        };
        std::thread::scope(|scope| {
            for seed in [0x9E3779B97F4A7C15, 0xD1B54A32D192ED03, 0x2545F4914F6CDD1D] {
                scope.spawn(churn(seed));
            }
        });
        tree.matches_disk();
        let index = tree.shared.index.read().unwrap();
        let alive = (0..index.len() as u32).filter(|&id| index.is_alive(id) && index.is_dir(id)).count();
        drop(index);
        let start = Instant::now();
        while tree.shared.watched.load(Ordering::Relaxed) != alive && start.elapsed() < Duration::from_secs(5) {
            std::thread::sleep(Duration::from_millis(5));
        }
        assert_eq!(
            tree.shared.watched.load(Ordering::Relaxed),
            alive,
            "every folder left is watched, and nothing else"
        );
    }

    #[test]
    fn a_name_taken_by_another_folder_drops_the_old_binding() {
        let mut folders = Folders::default();
        folders.bind(7, (1, 100), 3);
        // A mount point lists the inode underneath, on the parent's device: not a different folder.
        folders.unbind_other(7, (2, 555));
        assert_eq!(folders.by_key.get(&(1, 100)), Some(&(7, 3)));
        folders.unbind_other(7, (1, 100));
        assert_eq!(folders.by_key.get(&(1, 100)), Some(&(7, 3)));
        // The parent now lists another folder under the entry's name; inode 100 may be reused.
        folders.unbind_other(7, (1, 200));
        assert!(folders.by_key.get(&(1, 100)).is_none());
        assert!(folders.key_of.get(&7).is_none());
        assert!(folders.by_watch.get(&3).is_none());
        assert_eq!(folders.bind(9, (1, 100), 4), None, "a new folder with the old inode displaces nothing");
    }

    #[test]
    fn reads_mount_points_with_escapes() {
        assert_eq!(unescape("/home/u/My\\040Drive\\134x"), "/home/u/My Drive\\x");
        assert_eq!(unescape("/plain"), "/plain");
    }
}
