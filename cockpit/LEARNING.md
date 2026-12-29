# Learning log

One or two lines per piece: what it was, what was new, and what is still shaky. A
new session reads this to see where you are, so be honest about the shaky parts.
Work is run section by section from `COORDINATOR.md` (its ledger is the state).
The plan is the **Cockpit Rust migration plan** in your Claude Docs. A section
session gets its brief from `sections/NN-*.md`. Paste the doc's *Brief for an
agent* only into a session you start by hand, outside the coordinator.

## Where things are

- **Phase:** 1, scaffold and basics.
- **Yours to write:** `Cargo.toml` and `src/main.rs`. Each one holds the steps, the
  reasons and the links as comments.
- **Not yet: Alt v and the archive.** `claude/hooks/artifacts/` is still being
  changed by other sessions (`docs/handoff-altv-archive.md`, decision 41). The plan
  ports the archive hook and the list between Phases 7 and 8, starting once that
  handoff file has been deleted. Until then, don't take fixtures or contracts from
  those scripts.
- **Already written (throwaway tooling):** `promote.sh`, `.gitignore`, preflight
  section 8, and decision 39 in `docs/decisions.md`.

## Phase 1 checklist

- [ ] Book chapters 1 to 9 (`rustup doc --book` works offline). Chapters 1–6 are
      enough to write Phase 1. Chapters 7–9 (modules, collections, errors) are
      what Phase 2 leans on.
- [ ] `Cargo.toml`: `[package]` table, then `cargo add clap --features derive`.
- [ ] `src/main.rs`: hello world, then a clap struct with `--version`.
- [ ] One test (`cargo test`). Preflight section 8 runs it from then on.
- [ ] `cargo fmt`, `cargo clippy`, then ask for a review.
- [ ] `bash promote.sh`, then `~/.claude/bin/cockpit --version`.
- [ ] Commit `Cargo.toml`, `Cargo.lock` and `src/`. Then write the log entry below.

## Tooling already here

rustc and cargo 1.91, clippy, rustfmt, rust-docs and rust-analyzer are installed.
`hyperfine` (Phase 7) and `just` are not. The plan's open question about `just` is
answered by `promote.sh`, so it isn't needed. LazyVim has a `lang.rust` extra that
wires up rust-analyzer, but `~/.config/nvim` is yours, and nothing in this repo
turns it on.

## Log
- Added the first of the shell commands to main.rs. Still getting used to the matching syntax and rich enums.
- Added state and apply. State records which actions each state (idle, running etc. will apply) and then apply runs the actions -- error handling and more matching.
- shadow runs them in parallel to the bash until it is decided that they are safe. 
- added logging to track failures

