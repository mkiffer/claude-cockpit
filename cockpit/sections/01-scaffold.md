# Section 01: scaffold (Phase 1)

Coordinator: *(the coordinator fills in its ListAgents name when it opens this
session).* Report to it with SendMessage when done.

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
