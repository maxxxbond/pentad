//! pentad-find: a live file name index for Pentad's Spotlight.
//!
//! `pentad-find serve [--root DIR]... [--exclude NAME]... [--cache FILE]` walks the roots (the
//! home folder by default) into memory, follows changes with inotify, and answers one JSON
//! request per stdin line with one JSON reply per stdout line, in the protocol of
//! tools/pentad_spotlight.py --serve: {"id":n,"request":{...}} -> {"id":n,"result":{...}}.
//! Hidden files and folders and the excluded names are skipped. The index is saved to the
//! cache file so the next start answers at once while it refreshes in the background.

mod index;
mod watch;

use serde_json::{json, Value};
use std::io::{self, BufRead, Read, Write};
use std::path::PathBuf;
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{Arc, RwLock};
use watch::{folder_label, Options, Shared, Watcher};

const MAX_RESULTS: usize = 60;
const REQUEST_LIMIT: usize = 1024 * 1024;

fn usage() -> ! {
    eprintln!("Usage: pentad-find serve [--root DIR]... [--exclude NAME]... [--cache FILE]");
    std::process::exit(2);
}

fn parse(args: &[String]) -> Options {
    let mut options = Options { roots: Vec::new(), exclude: Vec::new(), cache: None };
    let mut rest = args.iter();
    while let Some(arg) = rest.next() {
        let value = || -> String { usage() };
        match arg.as_str() {
            "--root" => options.roots.push(rest.next().cloned().unwrap_or_else(value)),
            "--exclude" => options.exclude.push(rest.next().cloned().unwrap_or_else(value)),
            "--cache" => options.cache = Some(PathBuf::from(rest.next().cloned().unwrap_or_else(value))),
            _ => usage(),
        }
    }
    options.roots.retain(|root| root.starts_with('/'));
    if options.roots.is_empty() {
        if let Some(home) = std::env::var_os("HOME").and_then(|home| home.into_string().ok()) {
            options.roots.push(home);
        }
    }
    options
}

fn search(shared: &Shared, query: &str, home: &std::path::Path) -> Result<Value, &'static str> {
    let terms: Vec<String> = query.split_whitespace().take(8).map(str::to_lowercase).collect();
    if terms.is_empty() || query.chars().count() > 256 || terms.concat().chars().count() < 2 {
        return Err("ValueError");
    }
    let found: Vec<(PathBuf, String, bool)> = {
        let index = shared.index.read().unwrap();
        index
            .search(&terms, MAX_RESULTS)
            .iter()
            .map(|item| {
                let entry = &index.entries[item.id as usize];
                (index.path(item.id), entry.name.to_string(), entry.dir)
            })
            .collect()
    };
    let mut files = Vec::new();
    for (path, name, _) in found {
        // A file removed a moment ago may still be listed; stat drops it and gives size and date.
        let Ok(info) = std::fs::metadata(&path) else { continue };
        let modified = info
            .modified()
            .ok()
            .and_then(|time| time.duration_since(std::time::UNIX_EPOCH).ok())
            .map(|time| time.as_millis() as u64)
            .unwrap_or(0);
        files.push(json!({
            "path": path.to_string_lossy(), "name": name, "folder": folder_label(&path, home),
            "directory": info.is_dir(), "size": info.len(), "modified": modified,
        }));
    }
    Ok(json!({
        "ok": true, "files": files,
        "complete": shared.complete.load(Ordering::Relaxed), "live": shared.live.load(Ordering::Relaxed),
    }))
}

fn handle(shared: &Shared, request: &Value, home: &std::path::Path) -> Value {
    match request.get("operation").and_then(Value::as_str) {
        Some("files") => match request.get("query").and_then(Value::as_str) {
            Some(query) => search(shared, query, home).unwrap_or_else(|reason| json!({ "ok": false, "reason": "io", "message": reason })),
            None => json!({ "ok": false, "reason": "io", "message": "ValueError" }),
        },
        Some("status") => {
            let count = shared.index.read().unwrap().alive();
            json!({ "ok": true, "count": count, "complete": shared.complete.load(Ordering::Relaxed),
                    "live": shared.live.load(Ordering::Relaxed) })
        }
        _ => json!({ "ok": false, "reason": "io", "message": "Unsupported operation" }),
    }
}

fn serve(options: Options) {
    let home = std::env::var_os("HOME").map(PathBuf::from).unwrap_or_else(|| PathBuf::from("/"));
    let shared = Arc::new(Shared {
        index: RwLock::new(index::Index::default()),
        complete: AtomicBool::new(false),
        live: AtomicBool::new(true),
        dirty: AtomicBool::new(false),
    });
    let cache = options.cache.clone();
    let signature = options.signature();
    let watcher = Watcher::new(options, Arc::clone(&shared));
    std::thread::spawn(move || watcher.run());

    let stdin = io::stdin();
    let mut input = stdin.lock();
    let stdout = io::stdout();
    let mut line = Vec::new();
    loop {
        line.clear();
        match input.by_ref().take(REQUEST_LIMIT as u64 + 1).read_until(b'\n', &mut line) {
            Ok(0) | Err(_) => break,
            Ok(_) => {}
        }
        if line.len() > REQUEST_LIMIT && !line.ends_with(b"\n") {
            // Oversized: skip to the next line; the client times the request out.
            let mut skipped = Vec::new();
            if input.read_until(b'\n', &mut skipped).unwrap_or(0) == 0 {
                break;
            }
            continue;
        }
        if line.iter().all(u8::is_ascii_whitespace) {
            continue;
        }
        let message: Value = serde_json::from_slice(&line).unwrap_or(Value::Null);
        let id = message.get("id").and_then(Value::as_u64);
        let result = match (id, message.get("request")) {
            (Some(_), Some(request)) if request.is_object() => handle(&shared, request, &home),
            _ => json!({ "ok": false, "reason": "io", "message": "ValueError" }),
        };
        let reply = json!({ "id": id, "result": result });
        let mut out = stdout.lock();
        if writeln!(out, "{reply}").and_then(|_| out.flush()).is_err() {
            break;
        }
    }
    // stdin closed: the shell let go. Keep what changed for the next start.
    if let Some(cache) = cache {
        if shared.dirty.load(Ordering::Relaxed) && shared.complete.load(Ordering::Relaxed) {
            let _ = shared.index.read().unwrap().save(&cache, &signature);
        }
    }
}

fn main() {
    let args: Vec<String> = std::env::args().skip(1).collect();
    match args.first().map(String::as_str) {
        Some("serve") => serve(parse(&args[1..])),
        _ => usage(),
    }
}
