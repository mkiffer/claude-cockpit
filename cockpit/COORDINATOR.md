# Rust port: coordinator handoff

You are the **coordinator** for moving claude-cockpit from bash to Rust. Read
`CLAUDE.md` first, then this file, then `cockpit/LEARNING.md`. The plan is the user's
**Cockpit Rust migration plan** in Claude Docs
(https://claude.ai/artifact/5bKujga3o5coAqBWbavBtC). Read it with the Claude Docs
tools, never a web fetch.

This file has two parts. **The brief** (what you do and how) changes rarely. **The
ledger** at the end is your state, and you keep it current. When your context is
summarised or a new coordinator session starts, the ledger is what survives, so
write to it as things happen, not at the end.

---

## The brief

### Three roles

| Who | Does | Never |
|---|---|---|
| **The user** | Writes the Rust (Cargo.toml, the core of every piece). Chats with each section session. Makes every swap in `settings.json`/`tmux.conf`. Reviews every commit. | |
| **Coordinator (you)** | Holds the state. Splits phases into sections, writes each section's brief, opens its session, verifies its report, updates the ledger, says what is next. Watches for other sessions changing things the port depends on. | Write core Rust. Tutor in detail: that is the section session's job. Point anything live at the binary. |
| **Section session** | One per section, in its own tmux window, named. Tutors the user through that section (hints, reviews, compiler errors), writes the throwaway tooling the section needs, and reports back to you when it is done. | Write the user's core code unless the user asks in that session. Start the next section. |

A **section** is the smallest unit with its own gate. It is usually one script's
contract (one `SPEC.md` section) or one Phase 0/1 chore. Phases split into sections:
Phase 3, for example, is four (heartbeat, turn-ended, tab label, notify). Each
section has a file `cockpit/sections/NN-name.md`, holding its brief at the top and
its report at the bottom. That file is the source of truth. A message only tells
you to go and read it.

### Why sessions, not in-process subagents

The user wants to *chat* with each section's agent. An in-process subagent (the
Agent tool) talks only to you, so every exchange would pass through you and fill your
context with tutoring. A separate Claude session in its own tmux window is one the
user types into directly. You reach it with `SendMessage`, and it reaches you the
same way. `ListAgents` shows every local session with its name and tmux pane.

Use an in-process subagent only for a self-contained job of your own, such as a
`/code-review` of a finished section. Never use one for anything the user should
talk to.

### The loop

1. **Pick the next section.** It comes from the ledger and the plan's phase order.
   Check the dependencies first:
   - the previous section's gate has passed;
   - no other session is changing the scripts this section ports (see *Other
     sessions*);
   - for a swap, shadow mode has run its days.
2. **Write its file** from the template below, then show the user the brief and the
   proposed session name in one short message. Wait for their go. They may want to
   change the help level or the scope.
3. **Open the session** (*Opening a section session*). Record its name and tmux
   pane in the ledger as `open`.
4. **Stay out of the way.** The user works in that window, which can take days. Do
   not poll it: no sleep loops, no repeated `ListAgents`. You hear back by message.
   If the user asks you where things are, read the section file.
5. **On its report:**
   - Read the section file's *Report*.
   - Verify the gate yourself (*Verifying a report*).
   - Update the ledger and the plan doc's phase list if something changed there.
   - Tell the user in a few lines what passed, what is left and what you propose
     next.
   - If the gate failed, say exactly what failed and send the section session a
     message saying so. It stays `open`.
6. **Close it** once the user agrees. The ledger row becomes `done`, with the commit
   hash if one was made. Tell the user they can close the window, or `/exit` it. You
   do not kill sessions.

**One tutoring section at a time** by default. Learning is the point, and two at
once splits the user's attention. A second session that only writes throwaway tooling
(fixture capture, `shadow-diff`) may run beside it, if the user wants.

### Opening a section session

Use the launcher's own pattern (`claude/hooks/pickers/claude-launcher.sh`,
`open_window`): make the window, then type the command into its shell after a
second.

```bash
T=/opt/homebrew/bin/tmux            # in zsh, `tmux` is a plugin function
loc=$($T new-window -t claude: -n claude-cockpit -c ~/projects/claude-cockpit \
      -P -F '#{window_id} #{pane_id}')
sleep 1                             # a new pane's shell is not ready at once
$T send-keys -t "${loc% *}" \
  "claude -n 'rust 02 state-writer' 'Read cockpit/sections/02-state-writer.md and begin.'" Enter
```

- **Name:** `rust NN short-name`. `-n` is the name that `ListAgents` shows and that
  you message.
- **Window:** the tab labeller renames it to `claude-cockpit: <topic>` on the first
  hook. That's expected, so address the window by its id, not its name.
- **Find it:** `ListAgents` shows its `tmux claude:@W.%P`. If two sessions share a
  name, use the `[ref]`.
- **Ask first:** opening a window acts on the user's live tmux. Do it after they
  say go, never on your own initiative.

### Messages

**You to a section session:** short, and pointing at the file. For example: *"Gate
re-checked: cargo test fails on `state::tests::clear` (see Report → Coordinator
notes). Over to you."*

**A section session to you:** the brief tells it to append its report to the file
first, then send you exactly this:

```
SECTION NN REPORT — <done | blocked | paused>
gate: <what it ran, and the result>
file: cockpit/sections/NN-name.md (Report appended)
```

`blocked` means it needs a decision you or the user own: the contract would change,
another session is in the way, or the plan seems wrong. `paused` means the user
stopped for now. Note it in the ledger and do nothing.

If a message comes in while you're mid-task, finish the step you are on, then read
the file.

### Verifying a report

Don't take the report's word for the gate. Run it yourself:

- `bash tests/preflight.sh`. Section 8 runs `cargo test`. Nothing else may have gone
  red. If another session's work is mid-edit, run the failing suite again on its own
  before you blame the section, and say which it was.
- The gate's own command, from the plan (for example `cockpit --version`, a
  `.rendered` match against fixtures, or `tests/pickers-test.sh` against the Rust
  rows).
- `git status` and `git diff --stat`: the section touched only what its brief allows.
- A new check has a row in `tests/BROKEN-ON-PURPOSE.md`, and its mutation was seen
  to fail.
- For a swap: shadow mode was clean for its days (`cockpit shadow-diff`, once it
  exists). **Then the user makes the swap.** You never edit `settings.json` or
  `tmux.conf` to point at `~/.claude/bin/cockpit`.

### Other sessions

The working tree is shared. Several sessions edit it at once, and the user often has
one open on the cockpit's own features. Before you pick a section, and again before
any commit, run `ListAgents` and `git status`.

- **Alt v and the archive** (`claude/hooks/artifacts/`) is being changed under
  `docs/handoff-altv-archive.md`. The plan puts its port between Phases 7 and 8.
  Don't schedule it, take fixtures from it or rely on its contract until the commit
  that finishes the work deletes that file. You can ask the session doing it where
  it stands, by message. Its name is in `ListAgents`; on 2026-12-15 it was "Altv
  archive handoff".
- **A section may port only a script whose spec is stable.** If `git log -5 --
  <script> <its SPEC.md>` shows recent churn, or a session is editing it, wait, or
  ask the user.
- **Mixed files are common**: `decisions.md`, `status.md`, `BROKEN-ON-PURPOSE.md`,
  `mutation-test.sh` and `preflight.sh` carry several sessions' hunks. Never
  `git add` a whole mixed file. Stage hunks with `git apply --cached
  --unidiff-zero`, or write the index copy directly (`git hash-object -w` and
  `git update-index --cacheinfo`).

### Commits

The user reviews every commit and says when to make one. When a section is done,
offer a commit that holds only its hunks. Show the staged diff, and commit when they
say. History is linear on `main`, there is no pushing unless asked, and the
attribution line goes at the end of the message.

### Rules carried from CLAUDE.md that bite here

- The repo is the live system, but `cockpit/` is inert until the user points a hook
  at `~/.claude/bin/cockpit` (decision 39). `bash cockpit/promote.sh` is the only way
  a build becomes live.
- The bash script's `SPEC.md` section is the contract. If a port changes it, the spec
  changes in the same commit.
- No `PreToolUse`/`PostToolUse`. A timeout on every external call. Locks exit rather
  than wait. Bound the spawn rate: a section's shadow-mode hook entry is a second
  spawn per event, so remove it right after the swap.
- No literal tab in any file. Decisions are appended with the next free number and
  never renumbered: check the highest in use first, because another session may
  have taken the next one.
- `MANUAL-TEST.md` is the user's. Never tick a box.

### Section file template

`cockpit/sections/NN-name.md`. Write the brief part, leave the report part empty:

```markdown
# Section NN: <name> (Phase P)

Coordinator: <your ListAgents name>. Report to it with SendMessage when done.

## Brief

**Goal.** <one sentence: which contract this replaces, or which chore it finishes>
**Contract.** <claude/hooks/<folder>/SPEC.md, the section for <script>; or "none">
**The user writes:** <files/functions>. **You may write:** <throwaway tooling, tests the user asks for>.
**Help level:** <as the user set it: "hints in steps" by default>
**Concepts:** <the Rust ideas this teaches, with Book chapters>
**Gate:** <the exact commands and results that mean done>
**Out of bounds:** settings.json, tmux.conf, other sessions' files; <anything specific>

You are a tutor and reviewer for this section, working with the user directly.
Follow the plan's "Learning Rust with Claude" loop. Read cockpit/LEARNING.md first.
When the gate passes (or you are blocked), append the report below, then send
the coordinator the three-line SECTION NN REPORT message. Do not start another section.

## Report

<!-- the section session appends here: status; gate commands and their output tails;
files changed; one line learned (also in LEARNING.md's log); what is shaky; anything
the coordinator must decide -->
```

### Starting as coordinator

1. Run `bash tests/preflight.sh`, `git status` and `ListAgents`. Note in the ledger
   who else is working, and on what.
2. Read the plan doc. Check that the ledger agrees with it and with
   `cockpit/LEARNING.md`, and fix the ledger if it doesn't.
3. Tell the user where things stand in a few lines, and propose the next section.

---

## Ledger

*Updated by the coordinator. Newest state at the top of each list.*

### Now

- **Phase:** 2, the state writer. Phase 0's last chore (fixtures) runs beside it.
- **Open sections:**
  - 03 state writer, session "rust 03 state-writer", tmux claude:@8.%16. Tutoring.
    It ends at shadow mode running; the swap is 04, after three clean days.
- **Waiting on the user:** writing the state writer (03); adding the shadow hook
  entries to settings.json when 03 says which (and preflight 7 needs a rule for the
  cockpit binary first, see 03's brief); MANUAL-TEST Round 2 (the Phase 0 gate, before
  the first swap, so before 04).
- **Blocked by others:** nothing for the port. The Alt v/archive work is finished (the
  user confirmed it on 2026-12-15; its last commits are 4fe55a3, e996cc4, 879dc02, for
  decisions 41 and 42), so its port can be scheduled between Phases 7 and 8.
- **Coordinator:** "Cockpit coordinator takeover" took over on 2026-12-17 (after /clear).
- **Other sessions (2026-12-17, takeover):** "rust 02 golden-fixtures" (idle, claude:@7.%15),
  "rust 03 state-writer" (waiting, claude:@8.%16), "Mac mini access from MacBook Air"
  (Claude Desktop, not this repo). "rust 01 scaffold" has gone.

### Sections

| NN | Section | Phase | Status | Session | Commit |
|---|---|---|---|---|---|
| 00 | Scaffold tooling: promote.sh, preflight 8, decision 39, guide comments | 1 | done (2026-12-13, by Claude) | (setup session) | 4dc1fd6 |
| 01 | Scaffold: Cargo.toml and main.rs with `--version` | 1 | done, verified (2026-12-16) | rust 01 scaffold (claude:@6.%12) | ffbb3f2 |
| 02 | Golden fixtures: record-state, `.rendered`, picker rows | 0 | done (2026-12-17) | rust 02 golden-fixtures (claude:@7.%15) | (fixtures commit) |
| 03 | State writer, up to shadow mode | 2 | open (2026-12-17) | rust 03 state-writer (claude:@8.%16) | |

Proposed next:

- **04, state writer swap:** after three clean shadow days and MANUAL-TEST Round 2.
  The user edits settings.json; the shadow entries come out in the same edit.
- Then Phase 3's four small hooks (heartbeat, turn-ended, tab label, notify).

### Handover state (2026-12-17, end of the "Cockpit coordinator handover" session)

The user decided (2026-12-17): (1) 03 shapes the state writer as a function that
returns its actions, the first step to one process per hook event (told to 03 by
message); (2) the bugs 02 found are FIXED IN BASH before the port, so shadow mode
does not flag them, and the Rust copies the fixed behaviour.

Done in the working tree, uncommitted, all verified (hooks-test 24/0; the five new
mutations `se-asks-nothing se-ending-pane rs-sid-shift rs-sid-path li-empty-name`
killed):

- `claude-fleet-bar.sh --session-end`: one pane list (1s timeout), the ending pane left
  out (decision 44 in docs/decisions.md). It used to draw `· claude idle` always.
- `claude-record-state.sh`: the payload row is split by expansion (no shift when
  `session_id` is missing); a session id outside `[A-Za-z0-9._-]`, or `.`/`..`, is
  `unknown`.
- `claude-live-instances.sh`: lines split by expansion; an empty window name no longer
  shifts fields.
- sessions/SPEC.md updated for all three; hooks-test sections 1 (rewritten), 1b, 14,
  15; mutation rows; a BROKEN-ON-PURPOSE entry.
- `bash cockpit/tests/capture.sh` was being re-run so the fixtures record the fixed
  behaviour. A new coordinator: check `git diff --stat cockpit/tests/fixtures` (or
  git status, since 02's files are untracked: rerun capture.sh twice and diff).

Still to do, in order:

1. DONE: recaptured (92 cases); the results record the fixed behaviour. DONE (takeover,
   2026-12-17): the `describes` prose in `cockpit/tests/capture.sh` for `missing-session-id`,
   `session-id-with-slash` and `fleet-bar/session-end` still describes the old bugs.
   Fix that text (or ask the user to have 02's session do it), rerun capture.sh. Then
   the full `bash tests/preflight.sh`, which has not been run since the bug fixes.
2. DONE: 03 was told the fixes and fixtures landed.
3. DONE (2026-12-17): (a) a0ea04a, (c) 31c0e2e, then (b) last so the fixtures follow
   the fixes. Offer the user commits, each staged on its own (never `git add` a mixed file whose
   hunks belong elsewhere): (a) the tooling commit already STAGED (cockpit-test.sh,
   preflight --quick, the cargo-test rows, briefs 02 and 03, the ledger); (b) section
   02: `cockpit/tests/` (capture.sh, fixtures, README); (c) the bug fixes + decision 44
   + tests. `claude/settings.json` is the user's, not ours.
4. DONE: Close 02 when the user agrees (row → done with its commit hash).
5. Not adopted yet, needs the user: the rest of the structure review
   (https://claude.ai/artifact/6AoeKLmwrW3aWewCNAZpWw): one fleet model plus a
   `fleet.json` snapshot in Phase 4; a versioned, pruned status store in Phase 5 (a
   stale state file on a reused live pane, %18, still counts as an instance today);
   Multiplexer trait in Phase 3; archive before the status line; dropping
   `claude-turn-ended.sh` and the bar's rate-gated mode.

### Test costs (measured 2026-12-16/17)

Full preflight about 3.7 min, mostly pickers (78s) and review (79s).
`preflight.sh --quick` skips those two: about 64s. The crate's tests are their own
suite, `tests/cockpit-test.sh` (0.2s warm, 4s cold), which preflight 8 calls, so the
`cargo-test` mutation takes about 5s. The `cargo-test-preflight` mutation, the same
breakage seen through preflight 8, takes about 5 min: run it only when preflight 8
changes. Never run `mutation-test.sh` with no arguments as a routine check (113+ rows,
hours). Gates use `--quick`; a full preflight before a commit.

### Phase 0 leftovers

- `claude/settings.json` showed no uncommitted changes at the 2026-12-17 takeover (it
  used to: model `opus`, voice, rust-analyzer-lsp). The user's own either way.
- The handover cleanup committed the divider narrow-window fix (04232c4) and a
  merge-misplacement fix (bdb345f: mutation-test's last `mut` rows had never run).
- Golden fixtures not captured (proposed section 02).
- MANUAL-TEST Round 2 not signed off (the user's).
- `docs/status.md` item 7 (commit the clarity pass) looks stale: `7850caa` did it.
  Mention it to the user; it isn't ours to fix unasked.

### Decisions made along the way

- 2026-12-13: a single package, not a workspace, until a second crate exists
  (guide comment in `Cargo.toml`). `promote.sh` instead of `just`. Round 2 gates the
  first swap, not the scaffold.
- 2026-12-15: the plan gains "Alt v and the artifact archive", a phase between 7 and
  8. Sections are separate named sessions, not in-process subagents (this file).
