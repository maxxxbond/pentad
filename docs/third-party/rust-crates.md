# Rust crates in pentad-find

`native/pentad-find` (Spotlight's live file index) is built with cargo from crates.io; `Cargo.lock` pins
the versions. No crate source is vendored in this repository, but the built `pentad-find` binary contains
code from the crates below, all under licenses compatible with GPL-3.0-only. Their license texts ship in
each crate's source, which cargo downloads into `~/.cargo/registry` during the build.

| Crate | Version | License |
| --- | --- | --- |
| inotify, inotify-sys | 0.11.5, 0.1.8 | ISC |
| libc | 0.2.191 | MIT or Apache-2.0 |
| bitflags | 2.13.2 | MIT or Apache-2.0 |
| serde_json, serde_core | 1.0.154, 1.0.229 | MIT or Apache-2.0 |
| itoa | 1.0.19 | MIT or Apache-2.0 |
| memchr | 2.8.3 | Unlicense or MIT |
| zmij | 1.0.23 | MIT |

Build-time only (not in the binary): serde, serde_derive, proc-macro2, quote, syn, unicode-ident.
