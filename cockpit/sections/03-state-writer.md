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
- **Bad arguments exit 0 too** (the user, 2026-12-26), for every `cockpit hook`
  command. clap's `parse()` exits 2 on a bad argument, and on UserPromptSubmit Claude
  Code reads 2 as "block this prompt". So the hook path needs `try_parse`, and prints
  nothing. Errors go to a log file: see *Logging* below.
- No `session_id` means `unknown`, not an error.
- `clear` takes this pane's heartbeat (`hb/<pane number without %>`) as well.
- The notifier and labeller are only run if they exist and are executable.

**Shadow mode** (the plan's *Shadow mode before each swap*):

- `--shadow` writes the state file under `~/.claude/status/shadow/` instead (`clear`
  removes it there), and performs **no** side effects on the real directory: no marker removal, no
  heartbeat removal, no notifier, no labeller.
- **Shadow compares the state files only** (the user, 2026-12-26; this replaces the
  `shadow/.actions` file of 2026-12-18, so do not write one). The bash keeps no list of
  actions to compare with. The fixture tests cover the actions instead: `cargo test`
  checks the `Vec<Action>` for each fixture case.
- A comparison that says whether `shadow/` agrees with the real state files: the plan
  calls it `cockpit shadow-diff`. Ask the user whether that is a subcommand (you write
  its module, the user wires it in) or a throwaway script. Epochs from two processes
  can differ by a second or two, so allow that.
- **The user adds the shadow hook entries to `claude/settings.json`, not you.** Say
  exactly which lines to add. Two snags to raise before they do:
  preflight 7 checks that *every hook command names brew bash absolutely*, which a
  `~/.claude/bin/cockpit ...` entry fails, so that check needs a rule for the cockpit
  binary (with its `BROKEN-ON-PURPOSE` row); and that check reads the *working*
  `settings.json` (only the autoMode check reads `HEAD`), so the rule must land before
  the user adds the entries, or preflight goes red at once.
- Shadow mode is a second spawn on each of these hook events. They fire once per
  turn, which is within the rules for a few days.

**Logging** (the user, 2026-12-28). Today every error is dropped (`let _ =` in
`apply.rs`, the silent return in `main.rs`). The user writes `src/log.rs`, one small
function and no logging crate; the session may update `shadow-diff.sh`.

- **Errors, permanent.** One line per failure in `~/.claude/status/.cockpit.log`: a bad
  hook argument; JSON that does not parse; a missing or unsafe session id; a failed write
  or rename; a notifier or labeller that will not start or times out. A `NotFound` when
  removing a marker, heartbeat or state file is normal: do not log it.
- **A trace line per shadow run, temporary.** Time, state argument, session id, pane, and
  what was done. It goes when shadow mode goes (section 04).
- **`shadow-diff.sh` keeps a history.** Each result is also appended, with the time, to a
  dot file in the status directory.
- **Rules.** Nothing on stdout. A log that cannot be written is ignored, and the hook
  still exits 0. The dot name matters: scripts loop over `status/*`, which skips it. Open
  in append mode and write each entry as one short line in one write, because sessions
  overlap. Cap the size. Never log the prompt or the raw JSON.
- **Watch for:** `tests/record_state.rs` runs the binary against the fixtures, so a case
  with bad JSON may now leave a log file the fixture does not list. Do not edit the
  fixtures: leave the log out of that comparison and test it separately. The new check
  needs its `BROKEN-ON-PURPOSE` entry.
- **The three clean days restart at the next promote.** Rerun the gate first.

**Gate:**

- `bash tests/preflight.sh --quick` green, section 8 included, and
  `bash tests/mutation-test.sh cargo-test` killed.
- `cargo test` covers every fixture case from section 02, actions included, and `cargo fmt --check` and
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

### 2026-12-18: paused (the user stopped for the evening)

**Status: paused.** The gate has not been run. The user resumes tomorrow, from
`Payload` parsing.

**Done so far.**
- The `println!`s are gone. `src/state.rs` (new) holds `AgentState` (moved from
  `main.rs`), `Payload`, `Env`, `Action` and a pure
  `record(state, payload, env) -> Vec<Action>`.
- Every `Action` variant carries its data: sid, state, timestamp, pane, cwd. `running`
  pushes `RunLabeller` only without a label marker, and `clear` strips a leading `%`
  for the heartbeat.
- `main.rs` builds `Payload` and `Env` from placeholders, marked `// TODO`, and
  ignores the actions. Nothing is performed yet.
- `cockpit hook state running` prints nothing and exits 0.
- The user wrote `record()`. At the user's request, Claude wrote the 8 tests in
  `state.rs` (one per behaviour, each naming its fixture) and the TODO placeholder
  block in `main.rs`. The tests were mutation-checked on a scratch copy: they fail
  against the unfixed `record()`, and pass against a corrected one.

**Gate commands, current tails.**
- `cargo test`: `test result: ok. 9 passed; 0 failed`.
- `cargo clippy --all-targets`: no warnings.
- `cargo fmt --check`: one diff (a trailing space and `}],` in `record`'s `Clear`
  arm). The user's to run.
- Not yet run: preflight, `mutation-test.sh cargo-test`, `promote.sh`, shadow.

**Files changed.** `cockpit/src/main.rs`, `cockpit/src/state.rs` (untracked). Nothing
is committed.

**Learned.** Moving versus `Copy` (`String` moves into an action; `AgentState` and
`u64` copy); `match` and `if` blocks as expressions; a borrow ends at its last use,
so the `None` arm can move `pane_id`. The user has not yet written the log line in
`LEARNING.md`.

**Shaky.** Ownership and borrowing, and `Option` matching syntax (an attempt mixed
`expect`, `=>` outside a match, and `.to_string()` on an `Option`). It is improving
quickly with the compiler's errors.

**Next.** `Payload` from stdin with serde (`invalid-json`, `json-not-an-object`,
`numeric-session-id`, `session-id-with-slash`), then the real `Env`, the early exits,
the performer, and shadow.

**Still the user's to decide.** Where errors stop; `tempfile` as a dev-dependency or
not; `shadow-diff` as a subcommand or a throwaway script; whether to match the
fixture cases clap disagrees with (`extra-arguments`, and the directories created
before an early exit).

**For the coordinator: bash awkwardness the port must copy, which Phase 5 could drop.**
The user asked for these to be noted. None is a change for 03: the brief forbids
changing the contract, and shadow mode needs the Rust to agree with the bash. Each
one is a special case that exists only because of the bash. If Phase 5 drops them,
everything that reads the files is being rewritten anyway.

1. **The heartbeat file name drops the pane's `%`.** The heartbeat is `hb/9`, but the
   state file and every tmux call use `%9`. `%` is a legal file name character on
   macOS and Windows. The user would like `hb/%9`, i.e. `$TMUX_PANE` as given, so no
   strip anywhere. It touches claude-heartbeat.sh, claude-fleet-bar.sh,
   claude-record-state.sh, lib/claude-lib.sh and lib/SPEC.md,
   statusline-notify-label-test.sh, doctor.sh and the fixtures.
2. **Two writers remove one heartbeat.** On SessionEnd, `record-state clear` and
   `fleet-bar --session-end` both remove `hb/<pane>`. One owner would do.
3. **The `@tsv` escaping is in the state-file format.** A backslash in the cwd is
   doubled, and a newline or tab becomes a literal `\n` or `\t`, both in the file
   and in the notifier's and labeller's arguments. So the Rust must reimplement jq's
   escaping. The JSON store (Phase 5) removes this naturally, and the notifier and
   labeller should get the raw cwd.
4. **The status directories are created on paths that do nothing.** `claude_dirs` runs
   before the no-`$TMUX_PANE` and unknown-state exits, so a hook that does nothing
   still creates `markers/`, `hb/` and `locks/` (fixtures `no-tmux-pane`,
   `unknown-state`, `no-argument`).
5. **Lax arguments.** Extra arguments are ignored (`extra-arguments`), and an unknown
   state exits 0. clap rejects the first and exits 2 on the second, so the Rust needs
   `try_parse` handling to agree. No hook passes either, so the contract could simply
   stop promising them.
6. **The legacy notify name.** `clear`, `idle` and `running` also remove the bare
   `markers/notify-<sid>`, "because an older build wrote it". After the cutover
   nothing writes it, so the sweep could drop it.
7. **"Label once" is checked twice.** Both record-state and the labeller check
   `label-<sid>`. In the Rust, `record()` decides from a fact passed in through
   `Env`. Whether the `cockpit hook <event>` label step should own the check instead
   was discussed with the user. The decision for now is to keep it in `record()`, so
   the performer only performs what it is told and `.actions` stays accurate.
8. **A number is a valid session id.** `{"session_id":42}` writes `status/42`, because
   of jq's `@tsv`. It is harmless, but it forces `serde_json::Value` handling where
   `Option<String>` would otherwise do. Phase 5 could reject it, and Claude Code
   always sends a string.
