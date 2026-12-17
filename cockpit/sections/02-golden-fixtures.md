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
