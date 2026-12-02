//! pentad-find: a live file name index for Pentad's Spotlight.
//!
//! `pentad-find serve [--root DIR]... [--exclude NAME]... [--cache FILE]` keeps the names of
//! every file and folder under the roots (the home folder by default) in memory, follows changes
//! with inotify, and answers one JSON request per stdin line with one JSON reply per stdout
//! line, in the protocol of tools/pentad_spotlight.py --serve:
//! {"id":n,"request":{...}} -> {"id":n,"result":{...}}.
//!
//! Requests:
//! - {"operation":"files","query":"tax 2026","limit":60} -> {"ok":true,"files":[{path, name,
//!   folder, directory, size, modified, score}], "total", "partial", "complete", "live"}.
//!   Files come best first. `total` counts every match; `partial` says the time budget cut the
//!   search short.
//! - {"operation":"status"} -> {"ok":true,"protocol":2,"count","watched","complete","live",
//!   "truncated"}.
//!
//! Hidden files and folders, the excluded names and network mounts are skipped. The index is
//! saved to the cache file, so the next start answers from it at once and corrects it in the
//! background.

mod index;
mod search;
mod watch;

use serde_json::{json, Value};
use std::io::{self, BufRead, Read, Write};
use std::path::{Path, PathBuf};
use std::sync::atomic::Ordering;
use std::sync::Arc;
use std::time::{Duration, Instant, SystemTime, UNIX_EPOCH};
use watch::{folder_label, Options, Shared, Watcher};

const PROTOCOL: u32 = 2;
const DEFAULT_RESULTS: usize = 60;
const MAX_RESULTS: usize = 200;
const REQUEST_LIMIT: usize = 1024 * 1024;
/// A search gives up looking at more names after this long and answers with what it has.
const SEARCH_BUDGET: Duration = Duration::from_millis(60);
/// Size and date come from the disk; on a slow disk only this much time is spent asking.
const STAT_BUDGET: Duration = Duration::from_millis(40);
/// More candidates than results are looked up, so recently changed files can move up.
const EXTRA_CANDIDATES: usize = 36;
const RECENT_BONUS: f32 = 12.0;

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

/// Up to RECENT_BONUS for a file changed today, fading to nothing over about a year.
fn recency(modified: u64, now: u64) -> f32 {
    let days = now.saturating_sub(modified) as f32 / 86_400_000.0;
    (RECENT_BONUS * (1.0 - (days + 1.0).log10() / 2.5)).max(0.0)
}

fn files(shared: &Shared, text: &str, limit: usize, home: &Path) -> Result<Value, &'static str> {
    let query = search::Query::parse(text).ok_or("ValueError")?;
    let started = Instant::now();
    let (candidates, total, partial) = {
        let index = shared.index.read().unwrap();
        let outcome = search::search(&index, &query, limit + EXTRA_CANDIDATES, started + SEARCH_BUDGET);
        let candidates: Vec<(PathBuf, String, f32)> = outcome
            .found
            .iter()
            .map(|item| (index.path(item.id), String::from_utf8_lossy(index.name(item.id)).into_owned(), item.score))
            .collect();
        (candidates, outcome.total, outcome.partial)
    };
    // Outside the lock: a file removed a moment ago may still be listed; stat drops it and gives
    // size and date.
    let now = SystemTime::now().duration_since(UNIX_EPOCH).map(|time| time.as_millis() as u64).unwrap_or(0);
    let stat_until = Instant::now() + STAT_BUDGET;
    let mut found = Vec::with_capacity(candidates.len());
    for (path, name, score) in candidates {
        if found.len() >= limit.min(20) && Instant::now() >= stat_until {
            break;
        }
        let Ok(info) = std::fs::metadata(&path) else { continue };
        let modified = info
            .modified()
            .ok()
            .and_then(|time| time.duration_since(UNIX_EPOCH).ok())
            .map(|time| time.as_millis() as u64)
            .unwrap_or(0);
        found.push((score + recency(modified, now), path, name, info.is_dir(), info.len(), modified));
    }
    found.sort_by(|a, b| b.0.total_cmp(&a.0));
    found.truncate(limit);
    let files: Vec<Value> = found
        .into_iter()
        .map(|(score, path, name, directory, size, modified)| {
            json!({
                "path": path.to_string_lossy(), "name": name, "folder": folder_label(&path, home),
                "directory": directory, "size": size, "modified": modified, "score": (score as f64 * 10.0).round() / 10.0,
            })
        })
        .collect();
    Ok(json!({
        "ok": true, "files": files, "total": total, "partial": partial,
        "complete": shared.complete.load(Ordering::Relaxed), "live": shared.live.load(Ordering::Relaxed),
    }))
}

fn invalid(message: &str) -> Value {
    json!({ "ok": false, "reason": "io", "message": message })
}

fn handle(shared: &Shared, request: &Value, home: &Path) -> Value {
    match request.get("operation").and_then(Value::as_str) {
        Some("files") => {
            let limit = match request.get("limit") {
                None => DEFAULT_RESULTS,
                Some(limit) => match limit.as_u64() {
                    Some(limit @ 1..) => (limit as usize).min(MAX_RESULTS),
                    _ => return invalid("ValueError"),
                },
            };
            match request.get("query").and_then(Value::as_str) {
                Some(query) => files(shared, query, limit, home).unwrap_or_else(invalid),
                None => invalid("ValueError"),
            }
        }
        Some("status") => {
            let count = shared.index.read().unwrap().alive();
            json!({
                "ok": true, "protocol": PROTOCOL, "count": count, "watched": shared.watched.load(Ordering::Relaxed),
                "complete": shared.complete.load(Ordering::Relaxed), "live": shared.live.load(Ordering::Relaxed),
                "truncated": shared.truncated.load(Ordering::Relaxed),
            })
        }
        _ => invalid("Unsupported operation"),
    }
}

fn serve(options: Options) {
    let home = std::env::var_os("HOME").map(PathBuf::from).unwrap_or_else(|| PathBuf::from("/"));
    let cache = options.cache.clone();
    let signature = options.signature();
    // The saved index is read before the first request is, so even that one has answers.
    let saved = cache.as_deref().and_then(|cache| index::Index::load(cache, &signature)).unwrap_or_default();
    let shared = Arc::new(Shared::new(saved));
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
            _ => invalid("ValueError"),
        };
        let reply = json!({ "id": id, "result": result });
        let mut out = stdout.lock();
        if writeln!(out, "{reply}").and_then(|_| out.flush()).is_err() {
            break;
        }
    }
    // stdin closed: the shell let go. Keep what changed for the next start.
    if let Some(cache) = cache {
        let index = shared.index.read().unwrap();
        if shared.complete.load(Ordering::Relaxed) && index.revision() != shared.saved.load(Ordering::Relaxed) {
            let _ = index.save(&cache, &signature);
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

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn recent_files_get_a_fading_bonus() {
        let day = 86_400_000;
        let now = 1_000 * day;
        assert_eq!(recency(now, now), RECENT_BONUS);
        assert!(recency(now - 7 * day, now) < recency(now - day, now));
        assert_eq!(recency(now - 400 * day, now), 0.0);
        assert_eq!(recency(now + day, now), RECENT_BONUS, "a date in the future counts as now");
    }
}
