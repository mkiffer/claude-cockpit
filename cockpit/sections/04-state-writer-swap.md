# Section 04: the state writer swap (Phase 2)

Coordinator: "rust coordinator" (the name is in cockpit/COORDINATOR.md, *Now*). Report to it with SendMessage when done.

## Brief

**Goal.** `cockpit hook state` becomes the live state writer, and
`claude-record-state.sh` stays in the repo as the way back. Shadow mode then goes.

**Contract.** `claude/hooks/sessions/SPEC.md`, the section for `claude-record-state.sh`.
What the hook does is unchanged; only what runs it changes.

**Before the swap, all of these:**

- Three clean days since the promote that carried the logging (2026-12-29 13:13), so not
  before 2027-01-01 13:13. A real difference that needs a code fix and a new promote
  restarts the count.
- `~/.claude/status/.shadow-diff.log` has checks from each of those days, with no
  difference left unexplained. Run `bash cockpit/shadow-diff.sh` a few times a day. A run
  in the middle of a hook can report a false difference: run it again.
- `~/.claude/status/shadow/.trace.log` shows all five states: idle, running, permission,
  done, clear.
- `~/.claude/status/.cockpit.log` is absent, or every line in it is explained.
- MANUAL-TEST Round 2 is done by the user (the fleet bar, on the bash).
- Section 03's final report is in its file.

**Step 1, the swap. The user edits `claude/settings.json`.** Six bash entries become the
binary, and the six `--shadow` entries come out in the same edit:

| Event | New command |
|---|---|
| SessionStart | `~/.claude/bin/cockpit hook state idle` |
| UserPromptSubmit | `~/.claude/bin/cockpit hook state running` |
| Notification, `permission_prompt` | `~/.claude/bin/cockpit hook state permission` |
| Notification, `idle_prompt` | `~/.claude/bin/cockpit hook state done` |
| Stop | `~/.claude/bin/cockpit hook state done` |
| SessionEnd | `~/.claude/bin/cockpit hook state clear` |

Every other entry stays as it is and in its place. Commit this edit on its own, so that
undoing it is one revert. The way back is the bash entries, not `promote.sh --rollback`.

**Step 2, check what shadow mode never ran.** Shadow only wrote the state file. The
notifier, the labeller and the marker and heartbeat removals have run in tests with stub
scripts, never from the binary in a real session. In a new session, with the user:

- a finished turn in a window they are not looking at sends one notification, not two;
- a permission wait shows in the fleet bar and notifies;
- the first prompt names the tab;
- `/exit` removes the state file and the heartbeat;
- the fleet bar reads as it did in Round 2, and `.cockpit.log` has gained nothing.

A session that was already open may still run the old entries: find out, and restart it if so.

**Step 3, remove shadow mode. After the swap has held for a day.** The user takes out
the `--shadow` flag, `apply_in_shadow`, `trace_log` and their tests; the session deletes
`cockpit/shadow-diff.sh`. The error log stays. Then rerun the gate and promote. Only then
ask the user whether to delete `~/.claude/status/shadow/` and `.shadow-diff.log`.

**The user writes:** the settings edit and the Rust removal. **You may write:** the docs:
the event table and script section in `sessions/SPEC.md`, the hook diagram in `README.md`,
`docs/status.md`, a new decision under the next free number, and the
`BROKEN-ON-PURPOSE.md` rows for checks that went.

**Keep:** `claude-record-state.sh`, its tests and its mutation rows. They guard the way back,
and `cockpit/tests/capture.sh` records the fixtures from it.

**Help level:** hints in steps. **Concepts:** little is new. Removing code and letting the
compiler and clippy find what is now unused is the lesson.

**Gate:**

- `bash tests/preflight.sh` (the full run) green, and `bash tests/mutation-test.sh cargo-test`
  killed. `cargo fmt --check` and clippy clean.
- `claude/settings.json` names the binary six times, with no `--shadow` and no
  `claude-record-state.sh`.
- Step 2 is confirmed by the user, and again after step 3's promote for the notification and
  the tab label.
- A line in `cockpit/LEARNING.md`'s log, by the user.

**Out of bounds:** editing `claude/settings.json` or `tmux/tmux.conf` yourself; changing any
script under `claude/hooks/`; `cockpit/tests/fixtures/`; adding the `Interrupt` and
`StopFailure` hooks (that needs its own decision once shadow has ended).

You are a tutor and reviewer for this section, working with the user directly.
Follow the plan's "Learning Rust with Claude" loop. Read `cockpit/LEARNING.md` first.
When the gate passes (or you are blocked), append the report below, then send
the coordinator the three-line SECTION 04 REPORT message. Do not start another section.

## Report

<!-- the section session appends here: status; gate commands and their output tails;
files changed; one line learned (also in LEARNING.md's log); what is shaky; anything
the coordinator must decide -->
