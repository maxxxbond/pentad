//! Matching and ranking.
//!
//! A query is a few words. An entry matches when every word is found in its name or in the name
//! of a folder above it, and at least one word is in its own name: "pentad readme" finds
//! `README.md` inside `pentad/`. Words are matched as written (after lower-casing) with one SIMD
//! scan of the whole name buffer per word. When that finds little, a second pass accepts words
//! whose letters appear in order starting at a word ("rprt" finds `report.txt`).

use crate::index::{mask_of, Index, NONE};
use memchr::memmem::Finder;
use std::cmp::Ordering;
use std::collections::BinaryHeap;
use std::time::Instant;

const MAX_TERMS: usize = 8;
const MAX_QUERY_CHARS: usize = 256;
/// The fuzzy pass runs only when exact matching found fewer results than this.
const FUZZY_BELOW: usize = 10;
const FUZZY_MIN_CHARS: usize = 3;
const _: () = assert!(MAX_TERMS <= u8::BITS as usize);

// What one word is worth by where it sits in the name.
const WHOLE: f32 = 100.0;
const STEM: f32 = 88.0;
const PREFIX: f32 = 70.0;
const WORD: f32 = 45.0;
const INSIDE: f32 = 25.0;
const IN_PATH: f32 = 12.0;
const FUZZY: f32 = 18.0;

pub struct Query {
    terms: Vec<Vec<u8>>,
    folders_only: bool,
}

pub struct Found {
    pub id: u32,
    pub score: f32,
}

pub struct Outcome {
    /// Best first, at most the requested limit.
    pub found: Vec<Found>,
    /// How many entries matched in all.
    pub total: usize,
    /// The time budget ran out before every name was looked at.
    pub partial: bool,
}

impl Query {
    /// Words are split at spaces and slashes; a trailing slash asks for folders only.
    pub fn parse(text: &str) -> Option<Query> {
        if text.chars().count() > MAX_QUERY_CHARS {
            return None;
        }
        let folders_only = text.trim_end().ends_with('/');
        let mut terms: Vec<Vec<u8>> = Vec::new();
        for word in text.split(|c: char| c.is_whitespace() || c.is_control() || c == '/') {
            let term = word.to_lowercase().into_bytes();
            if term.is_empty() || term == b"~" || terms.contains(&term) {
                continue;
            }
            terms.push(term);
            if terms.len() == MAX_TERMS {
                break;
            }
        }
        let letters: usize = terms.iter().map(|term| String::from_utf8_lossy(term).chars().count()).sum();
        (letters >= 2).then_some(Query { terms, folders_only })
    }
}

struct Rated {
    score: f32,
    length: usize,
    id: u32,
}

impl Ord for Rated {
    /// Greater is better: a higher score, then a shorter name, then the older entry.
    fn cmp(&self, other: &Rated) -> Ordering {
        self.score.total_cmp(&other.score).then(other.length.cmp(&self.length)).then(other.id.cmp(&self.id))
    }
}
impl PartialOrd for Rated {
    fn partial_cmp(&self, other: &Rated) -> Option<Ordering> {
        Some(self.cmp(other))
    }
}
impl PartialEq for Rated {
    fn eq(&self, other: &Rated) -> bool {
        self.cmp(other) == Ordering::Equal
    }
}
impl Eq for Rated {}

/// The best `limit` candidates seen so far.
struct Top {
    limit: usize,
    heap: BinaryHeap<std::cmp::Reverse<Rated>>,
}

impl Top {
    /// The score a candidate must beat to get in.
    fn floor(&self) -> f32 {
        match self.heap.peek() {
            Some(worst) if self.heap.len() >= self.limit => worst.0.score,
            _ => f32::MIN,
        }
    }
    fn offer(&mut self, rated: Rated) {
        if self.heap.len() < self.limit {
            self.heap.push(std::cmp::Reverse(rated));
        } else if let Some(mut worst) = self.heap.peek_mut() {
            if rated > worst.0 {
                worst.0 = rated;
            }
        }
    }
}

fn separator(byte: u8) -> bool {
    matches!(byte, b' ' | b'_' | b'-' | b'.' | b'(' | b'[' | b'+' | b',')
}

/// A word starts at `at`: after a separator, where digits turn into letters, or at a capital
/// that follows a small letter in the name as written (`shown`, when it lines up byte for byte).
fn word_start<'a>(folded: &[u8], shown: impl FnOnce() -> &'a [u8], at: usize) -> bool {
    if at == 0 {
        return true;
    }
    let (previous, current) = (folded[at - 1], folded[at]);
    if separator(previous) || (previous.is_ascii_digit() && !current.is_ascii_digit()) {
        return true;
    }
    // Looking up the original case can require a scan for the end of the name.
    let shown = shown();
    shown.len() == folded.len() && shown[at].is_ascii_uppercase() && shown[at - 1].is_ascii_lowercase()
}

/// What an occurrence of a word of `length` bytes at `at` is worth.
fn worth_at<'a>(folded: &[u8], shown: impl FnOnce() -> &'a [u8], length: usize, at: usize) -> f32 {
    if at == 0 {
        match folded.get(length) {
            None => WHOLE,
            Some(b'.') if !folded[length + 1..].contains(&b'.') => STEM,
            _ => PREFIX,
        }
    } else if word_start(folded, shown, at) {
        WORD
    } else {
        INSIDE
    }
}

/// What `term` is worth in this name, or None when the name does not contain it.
fn placed(folded: &[u8], shown: &[u8], term: &[u8], finder: &Finder) -> Option<f32> {
    let mut best: Option<f32> = None;
    for at in finder.find_iter(folded) {
        let worth = worth_at(folded, || shown, term.len(), at);
        if best.is_none_or(|known| worth > known) {
            best = Some(worth);
        }
        if worth >= WORD {
            break;
        }
    }
    best
}

fn char_length(lead: u8) -> usize {
    match lead {
        0xC0..=0xDF => 2,
        0xE0..=0xEF => 3,
        0xF0..=0xFF => 4,
        _ => 1,
    }
}

/// The byte offset of `letter` (one character) in `text`.
fn find_letter(text: &[u8], letter: &[u8]) -> Option<usize> {
    match letter {
        [byte] => memchr::memchr(*byte, text),
        _ => text.windows(letter.len()).position(|window| window == letter),
    }
}

/// Fits the letters of `term` after its first one, which sits at `start`: each at its nearest
/// place, or, with `by_words`, at the start of a later word when the nearest is inside one.
/// Gives the points and how many letters were skipped inside words, or None when one is missing.
fn fit(folded: &[u8], shown: &[u8], term: &[u8], start: usize, by_words: bool) -> Option<(f32, f32)> {
    let first = char_length(term[0]).min(term.len());
    let mut score = if start == 0 { 8.0 } else { 6.0 };
    let mut skipped = 0.0;
    let (mut at, mut wanted) = (start + first, first);
    while wanted < term.len() {
        let letter = &term[wanted..(wanted + char_length(term[wanted])).min(term.len())];
        let gap = find_letter(&folded[at..], letter)?;
        let mut cursor = at + gap;
        if by_words && gap > 0 && !word_start(folded, || shown, cursor) {
            let mut later = cursor + letter.len();
            while let Some(offset) = find_letter(&folded[later..], letter) {
                later += offset;
                if word_start(folded, || shown, later) {
                    cursor = later;
                    break;
                }
                later += letter.len();
            }
        }
        score += if cursor == at {
            5.0
        } else if word_start(folded, || shown, cursor) {
            3.0
        } else {
            skipped += gap as f32;
            (3.0 - gap as f32 * 0.5).max(0.5)
        };
        at = cursor + letter.len();
        wanted += letter.len();
    }
    Some((score, skipped))
}

/// How well the letters of `term` appear in order in the name, 0 to 1. The first letter must
/// start a word; later ones follow on, start a later word, or skip letters inside a word, at
/// most as many as the term is long: "rprt" finds `report`, "sphost" finds `SpotlightHost`,
/// and "pentad" does not find `panel-screenshot-readme`. Short names fit better than long ones.
fn subsequence(folded: &[u8], shown: &[u8], term: &[u8], letters: f32) -> Option<f32> {
    let first = &term[..char_length(term[0]).min(term.len())];
    let mut best: Option<f32> = None;
    let mut start = 0;
    while let Some(offset) = find_letter(&folded[start..], first) {
        start += offset;
        if word_start(folded, || shown, start) {
            // What does not fit from here does not fit from a later start either.
            let Some(near) = fit(folded, shown, term, start, false) else { break };
            for (score, skipped) in [Some(near), fit(folded, shown, term, start, true)].into_iter().flatten() {
                if skipped <= letters {
                    let compact = 0.6 + 0.4 * (term.len() as f32 / folded.len() as f32).min(1.0);
                    let value = (score / (letters * 5.0 + 3.0) * compact).clamp(0.05, 1.0);
                    if best.is_none_or(|known| value > known) {
                        best = Some(value);
                    }
                }
            }
        }
        start += first.len();
    }
    best
}

/// Shorter names and shallower paths win; folders get a small head start.
fn adjusted(index: &Index, id: u32, sum: f32, terms: usize, covered: usize, length: usize) -> f32 {
    sum / terms as f32 + 10.0 * (covered as f32 / length.max(1) as f32).min(1.0) - index.depth(id).min(12) as f32 * 1.5
        + if index.is_dir(id) { 2.0 } else { 0.0 }
}

/// What one search works with and adds up.
struct Pass<'a> {
    index: &'a Index,
    query: &'a Query,
    finders: Vec<Finder<'a>>,
    top: Top,
    total: usize,
    partial: bool,
    looked: usize,
    deadline: Instant,
}

/// Reuse SIMD matching, but bound the bytes searched between checks even
/// when no name matches. Preserve find_iter's non-overlapping hit order
/// when a needle crosses the end of a chunk.
const SCAN_CHUNK: usize = 256 * 1024;

fn scan_hits(haystack: &[u8], finder: &Finder, deadline: Instant, mut visit: impl FnMut(usize)) -> bool {
    let length = finder.needle().len();
    debug_assert!(length > 0);
    let mut offset = 0;
    while offset < haystack.len() {
        if Instant::now() >= deadline {
            return false;
        }
        let end = offset.saturating_add(SCAN_CHUNK.max(length)).min(haystack.len());
        let mut last_end = offset;
        for at in finder.find_iter(&haystack[offset..end]) {
            let at = offset + at;
            visit(at);
            last_end = at + length;
        }
        if end == haystack.len() {
            return true;
        }
        offset = last_end.max(end.saturating_sub(length - 1));
    }
    true
}

const KNOWN: u16 = 1 << 15;

impl Pass<'_> {
    fn usable(&self, id: u32) -> bool {
        self.index.is_alive(id) && self.index.parent(id) != NONE && (!self.query.folders_only || self.index.is_dir(id))
    }

    /// Counts a name that is being looked at; true once the time is up.
    fn late(&mut self) -> bool {
        self.looked += 1;
        if self.looked & 2047 == 0 && Instant::now() >= self.deadline {
            self.partial = true;
        }
        self.partial
    }

    /// Puts a match on the list unless it cannot make it; depth is a walk up the tree, so it is
    /// only worked out for names that can.
    fn offer(&mut self, id: u32, sum: f32, covered: usize) {
        self.total += 1;
        let terms = self.query.terms.len();
        if sum / terms as f32 + 12.0 > self.top.floor() {
            let length = self.index.folded(id).len();
            let score = adjusted(self.index, id, sum, terms, covered, length);
            self.top.offer(Rated { score, length, id });
        }
    }

    /// One word: a single scan. Hits arrive name by name, so the best place of the word is kept
    /// while the hits stay in one name, and the name is rated when the next one begins.
    fn one_word(&mut self) {
        let index = self.index;
        let length = self.query.terms[0].len();
        let finder = self.finders[0].clone();
        let mut cursor = 0;
        let mut open: Option<(u32, f32)> = None;
        let complete = scan_hits(index.haystack(), &finder, self.deadline, |hit| {
            let id = index.owner(hit, &mut cursor);
            match open {
                Some((current, worth)) if current == id => {
                    if worth < WORD {
                        let better = worth_at(index.folded(id), || index.name(id), length, hit - index.start(id));
                        open = Some((id, worth.max(better)));
                    }
                    return;
                }
                Some((current, worth)) => self.offer(current, worth, length),
                None => {}
            }
            open = None;
            if !self.usable(id) {
                return;
            }
            open = Some((id, worth_at(index.folded(id), || index.name(id), length, hit - index.start(id))));
        });
        self.partial |= !complete;
        if let Some((current, worth)) = open {
            self.offer(current, worth, length);
        }
    }

    /// Several words: one scan per word marks the names that contain it; then every marked name
    /// is checked for the words it lacks in the folders above it. `have` gets a bit per word
    /// found in each name.
    fn many_words(&mut self, have: &mut [u8]) {
        let index = self.index;
        let terms = &self.query.terms;
        // One-letter words are too common to scan for unless nothing longer was typed.
        let long = terms.iter().any(|term| term.len() >= 2);
        let short: Vec<usize> = (0..terms.len()).filter(|&at| long && terms[at].len() < 2).collect();
        for (at, finder) in self.finders.iter().enumerate() {
            if short.contains(&at) {
                continue;
            }
            let mut cursor = 0;
            let complete = scan_hits(index.haystack(), finder, self.deadline, |hit| {
                have[index.owner(hit, &mut cursor) as usize] |= 1 << at;
            });
            if !complete || Instant::now() >= self.deadline {
                self.partial = true;
                return;
            }
        }
        let all = ((1u16 << terms.len()) - 1) as u8;
        // Per folder: KNOWN once worked out, then a bit per word in its name or a name above it.
        let mut above = vec![0u16; index.len()];
        let mut chain = Vec::new();
        // Most names contain none of the terms. Skip empty blocks with a wide comparison.
        const BLOCK: usize = 64;
        let blocks = have.chunks(BLOCK).enumerate().filter(|(_, block)| *block != [0; BLOCK]);
        for (id, mut got) in blocks.flat_map(|(block, bytes)| (block * BLOCK..).zip(bytes.iter().copied())) {
            let id = id as u32;
            if got == 0 || !self.usable(id) {
                continue;
            }
            if self.late() {
                return;
            }
            // With no short terms the masks alone can reject a name before we read it.
            if !short.is_empty() {
                let folded = index.folded(id);
                for &at in &short {
                    if self.finders[at].find(folded).is_some() {
                        got |= 1 << at;
                    }
                }
            }
            let missing = all & !got;
            if missing != 0 {
                // The words of the folders above, from the nearest one already worked out. The
                // root's own name is its full path and never counts.
                let mut folder = index.parent(id);
                let mut words = loop {
                    if folder == NONE || index.parent(folder) == NONE {
                        break 0;
                    }
                    if above[folder as usize] != 0 {
                        break above[folder as usize] & !KNOWN;
                    }
                    chain.push(folder);
                    folder = index.parent(folder);
                };
                while let Some(folder) = chain.pop() {
                    words |= u16::from(have[folder as usize]);
                    for &at in &short {
                        if self.finders[at].find(index.folded(folder)).is_some() {
                            words |= 1 << at;
                        }
                    }
                    above[folder as usize] = words | KNOWN;
                }
                if words as u8 & missing != missing {
                    continue;
                }
            }
            let folded = index.folded(id);
            let shown = index.name(id);
            let (mut sum, mut covered) = (missing.count_ones() as f32 * IN_PATH, 0);
            for (at, term) in terms.iter().enumerate() {
                if got & 1 << at != 0 {
                    sum += placed(folded, shown, term, &self.finders[at]).unwrap_or(INSIDE);
                    covered += term.len();
                }
            }
            self.offer(id, sum, covered);
        }
    }

    /// Words whose letters appear in order. `have` says which words each name holds as written
    /// (empty for a single word, where such names were all found already and are in `exact`).
    fn loosely(&mut self, have: &[u8], exact: &[u32]) {
        let index = self.index;
        let terms = &self.query.terms;
        let letters: Vec<f32> = terms.iter().map(|term| String::from_utf8_lossy(term).chars().count() as f32).collect();
        if !letters.iter().any(|&count| count >= FUZZY_MIN_CHARS as f32) {
            return;
        }
        let wanted = terms.iter().fold(0, |mask, term| mask | mask_of(term));
        for id in 0..index.len() as u32 {
            if id & 2047 == 0 && Instant::now() >= self.deadline {
                self.partial = true;
                return;
            }
            if index.mask(id) & wanted != wanted || !self.usable(id) || exact.contains(&id) {
                continue;
            }
            if self.late() {
                return;
            }
            let folded = index.folded(id);
            let shown = index.name(id);
            let (mut sum, mut loose, mut matched) = (0.0, 0, true);
            for (at, term) in terms.iter().enumerate() {
                if have.get(id as usize).is_some_and(|got| got & 1 << at != 0) {
                    sum += placed(folded, shown, term, &self.finders[at]).unwrap_or(INSIDE) * 0.5;
                } else if let Some(quality) = (letters[at] >= FUZZY_MIN_CHARS as f32)
                    .then(|| subsequence(folded, shown, term, letters[at]))
                    .flatten()
                {
                    sum += FUZZY * quality;
                    loose += 1;
                } else {
                    matched = false;
                    break;
                }
            }
            // With no loosely matched word the exact pass has already seen this name.
            if matched && loose > 0 {
                self.offer(id, sum, 0);
            }
        }
    }
}

/// The best `limit` entries for the query. Stops at `deadline` with what it has.
pub fn search(index: &Index, query: &Query, limit: usize, deadline: Instant) -> Outcome {
    let mut pass = Pass {
        index,
        query,
        finders: query.terms.iter().map(|term| Finder::new(term.as_slice())).collect(),
        top: Top { limit: limit.max(1), heap: BinaryHeap::with_capacity(limit + 1) },
        total: 0,
        partial: false,
        looked: 0,
        deadline,
    };
    if index.len() > 0 && Instant::now() >= deadline {
        pass.partial = true;
    } else if index.len() > 0 {
        let mut have = Vec::new();
        if query.terms.len() == 1 {
            pass.one_word();
        } else {
            have = vec![0u8; index.len()];
            pass.many_words(&mut have);
        }
        if pass.total < FUZZY_BELOW && !pass.partial {
            let exact: Vec<u32> = pass.top.heap.iter().map(|entry| entry.0.id).collect();
            pass.loosely(&have, &exact);
        }
    }
    let mut rated: Vec<Rated> = pass.top.heap.into_iter().map(|entry| entry.0).collect();
    rated.sort_by(|a, b| b.cmp(a));
    Outcome {
        found: rated.into_iter().map(|entry| Found { id: entry.id, score: entry.score }).collect(),
        total: pass.total,
        partial: pass.partial,
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::time::Duration;

    fn sample() -> Index {
        let mut index = Index::default();
        let home = index.add_root("/home/u");
        let docs = index.add(home, "Documents", true);
        index.add(docs, "Tax report 2026.pdf", false);
        index.add(docs, "report.txt", false);
        let deep = index.add(docs, "old", true);
        index.add(deep, "report.txt", false);
        index.add(deep, "unreported.txt", false);
        index.add(home, "Reports", true);
        let project = index.add(home, "pentad", true);
        index.add(project, "README.md", false);
        index.add(project, "SpotlightHost.qml", false);
        index.add(project, "звіт за рік.odt", false);
        index
    }

    fn names(index: &Index, text: &str) -> Vec<String> {
        let Some(query) = Query::parse(text) else { return vec!["<refused>".into()] };
        let deadline = Instant::now() + Duration::from_secs(5);
        search(index, &query, 10, deadline).found.iter().map(|item| index.path(item.id).display().to_string()).collect()
    }

    #[test]
    fn chunk_boundaries_preserve_nonoverlapping_hits() {
        let size = SCAN_CHUNK * 3 + 17;
        let mut haystack = vec![b'x'; size];
        for &at in &[0, SCAN_CHUNK - 2, SCAN_CHUNK + 1, SCAN_CHUNK * 2 - 1, size - 5] {
            haystack[at..at + 4].copy_from_slice(b"aaaa");
        }
        for needle in [b"aa".as_slice(), b"aaa", b"aaaa", b"xxa", b"zz"] {
            let finder = Finder::new(needle);
            let expected: Vec<_> = finder.find_iter(&haystack).collect();
            let mut actual = Vec::new();
            assert!(scan_hits(&haystack, &finder, Instant::now() + Duration::from_secs(5), |hit| actual.push(hit)));
            assert_eq!(actual, expected);
        }
    }

    #[test]
    fn expired_budget_reports_partial_even_when_no_name_matches() {
        let index = sample();
        for text in ["zzzzz", "zzzzz missing", "report"] {
            let query = Query::parse(text).unwrap();
            let expired = Instant::now() - Duration::from_millis(1);
            let result = search(&index, &query, 10, expired);
            assert!(result.partial, "{text}");
            assert!(result.found.is_empty(), "{text}");
        }
        let empty = Index::default();
        assert!(!search(&empty, &Query::parse("test").unwrap(), 10, Instant::now()).partial);
    }

    #[test]
    fn ranks_whole_then_stem_then_prefix_then_word_then_inside() {
        let index = sample();
        assert_eq!(
            names(&index, "report"),
            vec![
                "/home/u/Documents/report.txt",
                "/home/u/Documents/old/report.txt",
                "/home/u/Reports",
                "/home/u/Documents/Tax report 2026.pdf",
                "/home/u/Documents/old/unreported.txt"
            ]
        );
        assert_eq!(names(&index, "reports")[0], "/home/u/Reports");
    }

    #[test]
    fn every_word_must_match() {
        let index = sample();
        assert_eq!(names(&index, "tax 2026"), vec!["/home/u/Documents/Tax report 2026.pdf"]);
        assert!(names(&index, "tax 2025").is_empty());
    }

    #[test]
    fn words_may_match_folders_above() {
        let index = sample();
        assert_eq!(names(&index, "pentad readme"), vec!["/home/u/pentad/README.md"]);
        assert_eq!(
            names(&index, "old report"),
            vec!["/home/u/Documents/old/report.txt", "/home/u/Documents/old/unreported.txt"]
        );
        // Slashes split words like spaces, and the root's own path never counts.
        assert_eq!(names(&index, "pentad/readme"), vec!["/home/u/pentad/README.md"]);
        assert!(names(&index, "home readme").is_empty());
    }

    #[test]
    fn all_eight_terms_count_across_empty_blocks_and_the_last_partial_block() {
        let mut index = Index::default();
        let root = index.add_root("/test");
        let folder = index.add(root, "archive", true);
        for n in 0..150 {
            index.add(folder, &format!("item-{n}"), false);
        }
        let file = "aa-bb-cc-dd-ee-ff-gg";
        index.add(folder, file, false);
        index.add(root, file, false);
        let expected = vec![format!("/test/archive/{file}")];
        assert_eq!(names(&index, "aa bb cc dd ee ff gg archive"), expected);
        assert_eq!(names(&index, "archive aa bb cc dd ee ff gg"), expected);
    }

    #[test]
    fn a_trailing_slash_asks_for_folders() {
        let index = sample();
        assert_eq!(names(&index, "report/"), vec!["/home/u/Reports"]);
    }

    #[test]
    fn capitals_inside_a_name_start_words() {
        let index = sample();
        assert_eq!(names(&index, "host"), vec!["/home/u/pentad/SpotlightHost.qml"]);
        let Some(query) = Query::parse("host") else { unreachable!() };
        let found = search(&index, &query, 10, Instant::now() + Duration::from_secs(5)).found;
        assert!(found[0].score > INSIDE + 10.0, "a camel-case word start ranks as a word, not as text inside one");
    }

    #[test]
    fn matches_outside_ascii() {
        let index = sample();
        assert_eq!(names(&index, "ЗВІТ"), vec!["/home/u/pentad/звіт за рік.odt"]);
        assert_eq!(names(&index, "рік звіт"), vec!["/home/u/pentad/звіт за рік.odt"]);
    }

    #[test]
    fn letters_in_order_match_when_little_else_does() {
        let index = sample();
        assert_eq!(
            names(&index, "rprt"),
            vec![
                "/home/u/Reports",
                "/home/u/Documents/report.txt",
                "/home/u/Documents/old/report.txt",
                "/home/u/Documents/Tax report 2026.pdf"
            ]
        );
        assert_eq!(names(&index, "sphost"), vec!["/home/u/pentad/SpotlightHost.qml"]);
        assert_eq!(names(&index, "звт"), vec!["/home/u/pentad/звіт за рік.odt"]);
        assert!(names(&index, "xqzv").is_empty());
    }

    #[test]
    fn removed_entries_are_not_found() {
        let mut index = sample();
        let docs = index.child(index.roots[0], "Documents").unwrap();
        index.remove(docs);
        assert_eq!(names(&index, "report"), vec!["/home/u/Reports"]);
    }

    #[test]
    fn refuses_queries_that_are_too_short_or_too_long() {
        assert!(Query::parse("a").is_none());
        assert!(Query::parse(" / ~ ").is_none());
        assert!(Query::parse(&"a".repeat(257)).is_none());
        assert!(Query::parse("a b").is_some());
    }

    #[test]
    fn counts_every_match_but_keeps_the_best() {
        let mut index = Index::default();
        let home = index.add_root("/home/u");
        for number in 0..500 {
            index.add(home, &format!("note-{number}.txt"), false);
        }
        index.add(home, "note.txt", false);
        let query = Query::parse("note").unwrap();
        let outcome = search(&index, &query, 5, Instant::now() + Duration::from_secs(5));
        assert_eq!(outcome.total, 501);
        assert_eq!(outcome.found.len(), 5);
        assert_eq!(index.name(outcome.found[0].id), b"note.txt");
        assert!(!outcome.partial);
    }
}
