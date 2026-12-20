// SPDX-License-Identifier: GPL-3.0-only

//! pentad-contrast: reads contrast rules on standard input, one per line as `INK FILL LEVEL` (two hex
//! colours without `#` and an APCA level), and checks them with the proved gate.
//!
//! With no argument it prints `ok` and exits 0 if every rule passes, or prints `fail INDEX` (the first
//! failing rule, counted from 0) and exits 1. With `--each` it prints `pass` or `fail` for every rule.
//! A line it can't read is an error: it prints `error LINE` and exits 2.
//!
//! This file is glue in Rattle's Rust dialect: it is proved memory safe, but has no contract. The
//! contracts are on the library, `contrast`.

use contrast::{first_failure, passes, Rgb, Rule};
use std::io::{self, BufRead, Write};

fn hex_digit(byte: u8) -> Option<u8> {
    match byte {
        b'0'..=b'9' => Some(byte - b'0'),
        b'a'..=b'f' => Some(byte - b'a' + 10),
        b'A'..=b'F' => Some(byte - b'A' + 10),
        _ => None,
    }
}

fn color(text: &str) -> Option<Rgb> {
    let bytes = text.as_bytes();
    if bytes.len() != 6 {
        return None;
    }
    let mut channels = [0u8; 3];
    for i in 0..3 {
        channels[i] = hex_digit(bytes[2 * i])? * 16 + hex_digit(bytes[2 * i + 1])?;
    }
    Some(Rgb { r: channels[0], g: channels[1], b: channels[2] })
}

fn rule(line: &str) -> Option<Rule> {
    let mut words = line.split_ascii_whitespace();
    let ink = color(words.next()?)?;
    let fill = color(words.next()?)?;
    let level: u8 = words.next()?.parse().ok()?;
    if words.next().is_some() {
        return None;
    }
    Some(Rule { ink, fill, level })
}

fn main() -> u8 {
    let each = std::env::args().nth(1).as_deref() == Some("--each");
    let mut rules = Vec::new();
    let mut index = 0;
    for line in io::stdin().lock().lines() {
        let Ok(line) = line else { return 2 };
        if line.trim().is_empty() {
            continue;
        }
        match rule(&line) {
            Some(rule) => rules.push(rule),
            None => {
                println!("error {index}");
                return 2;
            }
        }
        index += 1;
    }
    let mut out = io::stdout().lock();
    if each {
        for &rule in &rules {
            let _ = writeln!(out, "{}", if passes(rule) { "pass" } else { "fail" });
        }
        return 0;
    }
    match first_failure(&rules) {
        None => {
            let _ = writeln!(out, "ok");
            0
        }
        Some(index) => {
            let _ = writeln!(out, "fail {index}");
            1
        }
    }
}
