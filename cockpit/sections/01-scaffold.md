# Section 01: scaffold (Phase 1)

Coordinator: "Cockpit coordinator handover". Report to it with SendMessage when done.

## Brief

**Goal.** Write a `cockpit` crate that builds, has one test, and answers
`--version` from the promoted binary.

**Contract.** None yet. This piece replaces no script.

**The user writes:** `cockpit/Cargo.toml` and `cockpit/src/main.rs`. Each one
already holds the steps, the reasons and the links as comments.

**You may write:** nothing in those two files unless the user asks. Explain things,
answer compiler errors, and review the result.

**Help level:** hints in steps, unless the user says otherwise at the start.

**Concepts:** Cargo and the manifest (Book ch. 1.3), `struct` (ch. 5), `enum` and
`match` (ch. 6, only for the optional subcommand slot), derive and attributes
(appendix C), tests (ch. 11.1). clap derive tutorial, chapters 1 and 3.

**Gate:**

- `bash tests/preflight.sh`: section 8 says `ok cargo test: test result: ok`.
  Nothing else has gone red that wasn't red before.
- `bash cockpit/promote.sh` succeeds.
- `~/.claude/bin/cockpit --version` prints `cockpit 0.1.0`.
- `cargo fmt --check` and `cargo clippy` are clean, and the user has had a review.
- One or two lines in `cockpit/LEARNING.md`'s log, written by the user.

**Out of bounds:** `claude/settings.json`, `tmux/tmux.conf`,
`claude/hooks/artifacts/` (another session), and any other session's uncommitted
hunks.

You are a tutor and reviewer for this section, working with the user directly.
Follow the plan's "Learning Rust with Claude" loop. Read `cockpit/LEARNING.md`
first. When the gate passes, or you are blocked:

1. append the report below;
2. send the coordinator the three-line `SECTION 01 REPORT` message
   (`cockpit/COORDINATOR.md`, *Messages*).

Do not start another section.

## Report

<!-- the section session appends here: status; gate commands and their output tails;
files changed; one line learned (also in LEARNING.md's log); what is shaky; anything
the coordinator must decide -->

### Report (2026-12-16, session "rust 01 scaffold")

**Status: done.** Every gate line passes.

Gate, as run by the section session:

- `bash tests/preflight.sh`: `57 passed, 0 failed, 0 skipped`. Section 8:
  `ok cargo test: test result: ok. 1 passed; 0 failed`. The baseline at the start of
  the section was `56 passed, 0 failed, 1 skipped` (section 8 skipping), so nothing
  else changed.
- `bash cockpit/promote.sh`: run by the user. `~/.claude/bin/cockpit` installed
  2026-12-16 12:03, with no `cockpit.prev` because this was the first promote.
- `~/.claude/bin/cockpit --version` prints `cockpit 0.1.0`.
- `cargo fmt --check` clean, `cargo clippy` clean (no warnings), user reviewed in
  this session.
- `cockpit/LEARNING.md` log: one line, by the user.

Files changed:

- the user's: `cockpit/Cargo.toml` (`[package]`, clap 4.6.10 with `derive`),
  `cockpit/Cargo.lock` (new, untracked), `cockpit/src/main.rs`, `cockpit/LEARNING.md`.
- the session's: `tests/mutation-test.sh` (row `cargo-test`, killed in the rig, 1 of 1),
  `tests/BROKEN-ON-PURPOSE.md` (2026-12-16 entry, including a hand-run mutation showing
  the test catches a `-h` clash that `cargo build` and `cockpit bar` miss), and this
  report.

What the user built goes past the brief, on purpose: `cockpit hook state
<idle|running|permission|done|clear> [--shadow]` and `cockpit bar [--refresh]`, as a
nested clap subcommand tree, dispatched by one nested pattern and an inner `match`.
The arms only `println!` placeholders.

Learned (also in LEARNING.md): enum variants are reached by matching on them, not with
`.`; a struct pattern's `field: x` binds a variable rather than naming a type; trait
methods (`parse`, `command`) need the trait in scope.

Shaky, in the user's own words: "the matching syntax and rich enums".

For the coordinator:

1. **Commit.** Nothing is committed yet. A section-01 commit is `cockpit/Cargo.toml`,
   `cockpit/Cargo.lock`, `cockpit/src/main.rs`, the user's log line in
   `cockpit/LEARNING.md`, and the session's hunks in `tests/mutation-test.sh` and
   `tests/BROKEN-ON-PURPOSE.md`. `cockpit/COORDINATOR.md`, this file's header hunk and
   `claude/settings.json` hold others' changes.
2. **The placeholder `println!`s must go in Phase 2.** A hook's stdout goes into the
   conversation, so `hook state` has to print nothing once settings.json points at it.
   The `--shadow` and `--refresh` flags are parsed and ignored.
3. `src/main.rs` still holds part of the guide comments (steps 2 to 4), between the
   code and the test. That's the user's call.
4. The `cargo-test` mutation's anchor is `    cmd: Cmd,` in `Cli`. If that field is
   renamed, the rig reports the row as INERT (anchor found 0 times) rather than
   passing it silently.
