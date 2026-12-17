# Section 02: golden fixtures (Phase 0's last chore)

Coordinator: "Cockpit coordinator handover". Report to it with SendMessage when done.

## Brief

**Goal.** Capture what the bash scripts produce today, as fixed files under
`cockpit/tests/fixtures/`, so each Rust port is tested against the bash behaviour
rather than against someone's memory of it. Every later phase reads these.

**Contract.** None changes. The fixtures *record* contracts: `claude/hooks/sessions/SPEC.md`
(`claude-record-state.sh`, `claude-fleet-bar.sh`) and `claude/hooks/pickers/SPEC.md`
(the row sources). Read the bash, not just the spec: where they disagree, capture what
the bash does and put the disagreement in your report.

**The user writes:** nothing. This is throwaway tooling (the plan's "Learning Rust
with Claude": Claude writes fixture capture). **You may write:** a capture script
(suggested: `cockpit/tests/capture.sh`, brew bash, rerunnable), the fixtures, and
`cockpit/tests/fixtures/README.md` saying what each case is and how its files are laid
out. Nothing under `cockpit/src/`, which is the user's.

**Help level:** none needed; explain what you captured when the user asks.

**Order, because section 03 is waiting on the first part:**

1. **`claude-record-state.sh`**, first. One case per behaviour in its SPEC section and
   per edge the bash has: each of the five states; `clear` removing the state file,
   the `notify-<sid>*` and `viewed-<sid>` markers and the pane's heartbeat; `idle` and
   `running` removing notify and viewed markers; `done`/`permission` calling the
   notifier, `running` calling the labeller only without a `label-<sid>` marker (stub
   both and record their argv); no `$TMUX_PANE` (writes nothing); an unknown state;
   empty stdin, invalid JSON and a missing `session_id` (`unknown`); a `cwd` holding
   `|`, a tab and a newline (`jq @tsv` escapes the last two: capture what the bash
   really writes). For each case: argv, stdin, env, the status directory before and
   after, and the stub calls. **When these are in, message "rust 03 state-writer"**
   with one line saying where they are and how the README describes them.
2. **`.rendered`** from `claude-fleet-bar.sh --refresh` and `--session-end`, over a
   handful of state-file sets (all four states, a stale `running` with and without a
   heartbeat, the `viewed` marker, two sessions in one window). Use a recording tmux
   stub, as `tests/hooks-test.sh` does. This is Phase 4's reference.
3. **Picker rows** from the row sources in `claude/hooks/pickers/` (instances, repos,
   launcher), from the same kind of fixed inputs. This is Phase 6's reference.

Skip the artifact scripts: the plan says rig E (`tests/artifacts-test.sh`) already
holds their inputs.

**Volatile fields.** Epochs, temp paths and pids differ every run. Normalise them in the
capture (a placeholder such as `{epoch}`, documented in the README) so a rerun gives
byte-identical fixtures, and say in the README what a Rust test should check in their
place (for example: an epoch within the run's window).

**Gate:**

- `bash cockpit/tests/capture.sh` run twice in a row leaves `git status --short
  cockpit/tests/fixtures/` showing no difference between the two runs.
- It runs entirely against a temporary `HOME` and a stub tmux: the live
  `~/.claude/status/` is untouched (compare a listing of it before and after).
- `cockpit/tests/fixtures/README.md` describes each case and the layout.
- `bash tests/preflight.sh --quick` is as green as before you started. If you add a
  check (for example a `--check` mode that fails when the bash drifts from the
  committed fixtures), it gets a `tests/BROKEN-ON-PURPOSE.md` row and a
  `tests/mutation-test.sh` row, seen killed. Ask the user before wiring anything into
  preflight, which is already slow.

**Out of bounds:** every script under `claude/hooks/` (capture only, never change the
bash), `claude/settings.json`, `tmux/tmux.conf`, `cockpit/src/`, `claude/hooks/artifacts/`,
and any other session's uncommitted hunks. No literal tab in any file you write,
fixtures included: write the tab case's payload with `$'\t'` and store it escaped or
as JSON.

Follow `CLAUDE.md`. When the gate passes, or you are blocked:

1. append the report below;
2. send the coordinator the three-line `SECTION 02 REPORT` message
   (`cockpit/COORDINATOR.md`, *Messages*).

Do not start another section.

## Report

<!-- the section session appends here: status; gate commands and their output tails;
files changed; what the bash does that the spec does not say; anything the
coordinator must decide -->

**Status: done** (2026-12-17, session "rust 02 golden-fixtures").

**Gate.**

- `bash cockpit/tests/capture.sh` run twice in a row: `captured 92 cases` both times,
  and `diff -r` of the two fixture trees is empty (byte-identical).
- Temporary `HOME` under `env -i`, a copy of `claude/hooks/` with the lib's
  `CLAUDE_TMUX=` line pointed at a recording stub (the `hooks-test.sh` method). A
  `ls -laR ~/.claude/status` before and after the runs: no fixture name (`fx-*`,
  `unknown`, `escape`) appears. The differences are live sessions' own markers,
  this session's `dirty-…` entries among them.
- `cockpit/tests/fixtures/README.md`: the layout, the per-case JSON schema, the
  placeholders and what a Rust test should check in their place. Its case list is
  regenerated by `capture.sh` from each fixture's `describes`.
- `bash tests/preflight.sh --quick`: `55 passed, 0 failed, 2 skipped`, the same as
  before I started. `grep -rP '\t' cockpit/tests/` finds no literal tab.
- No check added (no `--check` mode), so no BROKEN-ON-PURPOSE or mutation row, and
  nothing is wired into preflight.

**Files (all new, all under `cockpit/tests/`):** `capture.sh`;
`fixtures/README.md`; `fixtures/record-state/` (40 cases), `fixtures/fleet-bar/`
(35), `fixtures/picker-rows/` (17: instance rows in all four flag combinations,
live-instances, repos, launcher `--rows` for Alt s, the dashboard, drills and the
title cache). Section 03 was messaged when record-state landed.

**What the bash does that the spec does not say:**

1. **`claude-fleet-bar.sh --session-end` always draws `· claude idle`.** The spec
   says it "draws from state files alone". It sets `live_instances=""`, and the
   counting loop walks that list, so state files are never consulted
   (`fleet-bar/session-end`). Every SessionEnd blanks the bar until the next hook.
   It looks like a bug, but the coordinator should decide whether Phase 4 copies it
   or fixes it.
2. **No `session_id` but a `cwd` shifts fields.** jq prints `<TAB>cwd`; TAB is IFS
   whitespace, so `read` drops the empty field and the cwd becomes the sid. The
   write fails (stderr: no such directory), and `done` still calls the notifier
   with `sid=/work/alpha` and an empty cwd (`record-state/missing-session-id`). A
   relative cwd *does* write a state file named after it
   (`missing-session-id-relative-cwd`). This is the trap `CLAUDE.md` describes for
   `-F` formats, in the one place it was not guarded against.
3. **The session id is used as a path unchecked:** `../escape` writes
   `~/.claude/escape` (`session-id-with-slash`).
4. **"No `$TMUX_PANE` writes nothing" is not quite true:** `claude_dirs` runs
   before the check, so `markers/`, `hb/` and `locks/` are created. The same goes
   for an unknown state.
5. **`clear` does not remove `label-<sid>`.** The spec lists what `clear` removes
   and leaves this out, so it is consistent, but say so explicitly for the port.
6. **The tab and newline cases:** `@tsv` writes them as two characters each
   (`\t`, `\n`), and `read -r` keeps both, so the state file and the notifier get
   the escaped text. A backslash comes through doubled. A *raw* tab inside a JSON
   string is invalid JSON and is treated as empty stdin (`cwd-raw-tab`).
7. **An empty window name** collapses in `claude-live-instances.sh`'s tab read, so
   the pane's path is drawn as its name (`fleet-bar/window-name-empty`). The
   comment there says `@claude-role` is "the one field that can be empty", but
   `#{window_name}` can be empty too.
8. **A `#` in a window name reaches `.rendered` unescaped** (`name-with-hash`):
   `fix #12 #[fg=red]` is written as is, inside the markup.
9. **Two state files for one pane with the same epoch:** the first in glob order
   wins (`-gt`, not `-ge`).

**For the coordinator to decide:** item 1, copy or fix, before Phase 4. Items 2, 3
and 7 are pre-existing bash bugs that the port will meet in section 03 and Phase 4.
I changed no bash. Whether the Rust copies or fixes them is a contract question.

**Coordinator notes (2026-12-17).** Gate re-run by the coordinator: capture.sh 92
cases, byte-identical, no tabs. The user chose to fix items 1, 2, 3 and 7 in bash
before the port (decision 44, commit 31c0e2e), so shadow mode does not flag them and
the Rust copies the fixed behaviour. The fixtures were recaptured after the fixes,
and the `describes` text for those cases now states the fixed behaviour. Items 4, 5,
6, 8 and 9 are unchanged bash behaviour, recorded as is for the port.
