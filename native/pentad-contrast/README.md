# pentad-contrast (experimental)

Pentad's palette contrast gate, written in [Rattle](https://github.com/anthropics/rattle), Anthropic's
Rust-like language whose contracts are proved down to the executable.

**Status: draft.** The code, the spec and the contracts are written but have not been compiled or
proved yet: building Rattle's compiler needs about 32 GiB of memory and several hours. Pentad does
not use this binary yet, and nothing in the shell depends on it.

## What it does

`contrastRules(tokens)` in `quickshell/logic/theme.mjs` lists every ink/fill pair a palette has to keep
and its APCA level. `pentad-contrast` reads those rules on standard input, one per line as
`INK FILL LEVEL` (`F2F4F1 0D0F0D 75`), and prints `ok` (exit 0) or `fail INDEX` for the first rule
that fails (exit 1). `--each` prints `pass` or `fail` for every rule.

## What the contracts claim

- `lightness_contrast` computes APCA's Lc (APCA-W3 0.0.98G-4g constants) exactly as `specs/Lib.antt`
  writes it, step by step in binary64, the same formula as `theme.mjs`.
- A NaN, or a share of light outside 0 to 1, makes the contrast unknown, and an unknown contrast
  fails every level. A palette can't pass by accident.
- `first_failure` returns `None` only if every rule passes, and `Some(i)` only if rule `i` fails and
  every rule before it passes.

What is not claimed: that the formula is APCA's (the spec copies it, nothing proves it against the
APCA paper), that `powf` gives the nearest float (its model is proved, the rounding is within a
part in 2^56), or anything about the CLI glue beyond memory safety.

## Building

```sh
# Rattle's compiler first: see rattle/README.md, "Building from source".
bazel build --override_module=rattle=/path/to/rattle-checkout/rattle //cli:pentad-contrast
node tools/rules.mjs ../.. --verdicts --random 20000 > /tmp/rules.txt   # JS verdicts to compare against
```
