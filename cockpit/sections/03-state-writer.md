# Section 03: the state writer, up to shadow mode (Phase 2)

Coordinator: "rust coordinator" (the name is in cockpit/COORDINATOR.md, *Now*). Report to it with SendMessage when done.

## Brief

**Goal.** `cockpit hook state <idle|running|permission|done|clear> [--shadow]` does
what `claude-record-state.sh` does, and runs in shadow mode beside it. **The swap is
not this section.** It is section 04, after three clean days of shadow runs.

**Contract.** `claude/hooks/sessions/SPEC.md`, the section for
`claude-record-state.sh`, plus that file's *The files this folder owns* table and its
folder-wide rules (every hook exits 0 and prints nothing; no hook runs without
`$TMUX_PANE`). The state-file format stays `state|epoch|pane|cwd` until Phase 5,
because bash still reads it. If the port has to change the contract, stop and report
`blocked`.

**The user writes:** the state writer in `cockpit/src/` (the `hook state` arm, and
whatever modules it grows into) and its tests. **You may write:** throwaway tooling the
user asks for, and the shadow comparison (see *Shadow mode*), outside the user's
modules unless they ask.

**Help level:** hints in steps. The user's shaky spot from section 01 is "the matching
syntax and rich enums", and this section is full of both, so lean into them rather
than around them: the state argument as an enum (clap's `ValueEnum`), what each state
does as a `match`.

**Concepts:** modules (Book ch. 7), `String` and collections (ch. 8), errors, `Result`
and `?` (ch. 9), plus `serde`/`serde_json` for the payload, `std::fs` with a temp file
and `rename` for the atomic write, `std::env` for `$TMUX_PANE` and `$HOME`, and
`std::process::Command` to hand off to `claude-notify.sh` and `claude-tab-label.sh`
(still bash; a timeout on each, as the rules say). Crates: `serde`, `serde_json` and
`anyhow` are agreed. Anything else, even a dev-dependency such as `tempfile`, is the
user's call: ask.

**Tests first, from the fixtures.** Section 02 ("rust 02 golden-fixtures") is
capturing `claude-record-state.sh`'s behaviour into `cockpit/tests/fixtures/` and will
message you when that part is in. Until then, read the spec and the bash with the
user and start on the chapters. Tests should run against a temporary status
directory, never `~/.claude/status/`.

**Things the bash does that are easy to miss:**

- The placeholder `println!`s from section 01 must go. A hook's stdout reaches the
  conversation; the spec requires no output at all.
- Every path exits 0, including bad JSON, an unknown state and no `$TMUX_PANE`. A
  Rust `main` that returns an `Err` exits 1: decide with the user where errors stop.
- No `session_id` means `unknown`, not an error.
- `clear` takes this pane's heartbeat (`hb/<pane number without %>`) as well.
- The notifier and labeller are only run if they exist and are executable.

**Shadow mode** (the plan's *Shadow mode before each swap*):

- `--shadow` writes the state file under `~/.claude/status/shadow/` instead, and
  performs **no** side effects on the real directory: no marker removal, no
  heartbeat removal, no notifier, no labeller. Record what it would have done as one line
  per action in `shadow/.actions` (decided 2026-12-18): the shadow run writes the
  `Vec<Action>` that `record(state, payload, env)` returns, and the comparison checks
  it.
- A comparison that says whether `shadow/` agrees with the real state files: the plan
  calls it `cockpit shadow-diff`. Ask the user whether that is a subcommand (you write
  its module, the user wires it in) or a throwaway script. Epochs from two processes
  can differ by a second or two, so allow that.
- **The user adds the shadow hook entries to `claude/settings.json`, not you.** Say
  exactly which lines to add. Two snags to raise before they do:
  preflight 7 checks that *every hook command names brew bash absolutely*, which a
  `~/.claude/bin/cockpit ...` entry fails, so that check needs a rule for the cockpit
  binary (with its `BROKEN-ON-PURPOSE` row); and preflight 7 reads `HEAD`'s
  `settings.json`, so it only sees the entries once they are committed.
- Shadow mode is a second spawn on each of these hook events. They fire once per
  turn, which is within the rules for a few days.

**Gate:**

- `bash tests/preflight.sh --quick` green, section 8 included, and
  `bash tests/mutation-test.sh cargo-test` killed.
- `cargo test` covers every fixture case from section 02, and `cargo fmt --check` and
  `cargo clippy` are clean. The user has had a review.
- `bash cockpit/promote.sh`, then, with `$TMUX_PANE` set and a payload on stdin,
  `~/.claude/bin/cockpit hook state running --shadow` prints nothing, exits 0, and
  writes only under `shadow/`.
- The user has added the shadow entries, and after a day of real sessions the
  comparison reports clean (or its differences are explained in the report).
- A line in `cockpit/LEARNING.md`'s log, by the user.

**Out of bounds:** editing `claude/settings.json` or `tmux/tmux.conf` yourself; every
script under `claude/hooks/` (the bash stays the live system); `cockpit/tests/fixtures/`
(section 02's); `claude/hooks/artifacts/`; any other session's uncommitted hunks.

You are a tutor and reviewer for this section, working with the user directly.
Follow the plan's "Learning Rust with Claude" loop. Read `cockpit/LEARNING.md` first.
When the gate passes, or you are blocked:

1. append the report below;
2. send the coordinator the three-line `SECTION 03 REPORT` message
   (`cockpit/COORDINATOR.md`, *Messages*).

Do not start another section, and do not make the swap.

## Report

<!-- the section session appends here: status; gate commands and their output tails;
files changed; one line learned (also in LEARNING.md's log); what is shaky; anything
the coordinator must decide -->
