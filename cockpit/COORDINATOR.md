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

Coordinator: "rust coordinator" (the name is in cockpit/COORDINATOR.md, *Now*). Report to it with SendMessage when done.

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

0. Run as **"rust coordinator"** (`claude -n 'rust coordinator'`, or `/rename rust coordinator`).
   Section briefs report to that name, so it must not change between coordinators. If
   the previous coordinator is still running under it, ask the user to `/exit` it first.
1. Run `bash tests/preflight.sh`, `git status` and `ListAgents`. Note in the ledger
   who else is working, and on what.
2. Read the plan doc. Check that the ledger agrees with it and with
   `cockpit/LEARNING.md`, and fix the ledger if it doesn't.
3. Tell the user where things stand in a few lines, and propose the next section.

---

## Ledger

*Updated by the coordinator. Newest state at the top of each list.*

### Now

- **Coordinator:** "rust coordinator" (renamed from "Cockpit coordinator takeover";
  took over 2026-12-17 after a /clear). Handover written 2026-12-18: see *Handover
  state* below before doing anything.
  Taken over again 2026-12-18 by a fresh session under the same name: quick preflight
  green (with the new rule), ledger checked against the plan doc (rev 22, six
  suggestions still pending) and agrees.
- **Phase:** 2, the state writer. Phase 0's fixture chore is done (section 02).
- **Open sections:**
  - 03 state writer, session "s3 rust port" (was "rust 03 state-writer"), tmux claude:@2.%2 on 2026-12-24
    (a fresh session opened 2026-12-19: the first, claude:@8.%16, was low on context; its
    Report is the handover). **The first session paused 2026-12-18**
    (SECTION 03 REPORT, paused: the user stopped for the evening, resumes at `Payload` from
    stdin; record() done, cargo test 9 passed, clippy clean, one fmt diff for the user).
    Its Report lists 8 pieces of bash awkwardness for Phase 5 to drop (among them the
    user wants the heartbeat named `hb/%9`): carry them into the Phase 5 brief. Tutoring; the
    user writes the code. It ends at shadow mode running; the swap is 04, after three
    clean days. Its brief fixes the shadow format: `--shadow` writes the
    `Vec<Action>` from `record(state, payload, env)` to `shadow/.actions` (told to 03 by
    message on 2026-12-18).
    **Status 2026-12-24:** `record()` is committed (fa8cc3f). `Payload::parse` (serde) and
    its tests are in the working tree, uncommitted, last edited 2026-12-21. It does not
    compile yet: the session-id check matches a `String` against characters, and
    `String::new` is given an argument. So preflight 8 is red until the user finishes it;
    nothing else in `--quick` is. After it: the cwd's escaping, the real `Env`, the early
    exits, performing the actions, then shadow. Shadow
    needs six entries (SessionStart idle, UserPromptSubmit running, Notification
    permission_prompt permission, Notification idle_prompt done, Stop done, SessionEnd
    clear), each `~/.claude/bin/cockpit hook state <s> --shadow`. Preflight 7
    accepts them since fa8cc3f.
    The user's open choices: errors (swallow, exit 0, log?), tempfile dev-dep,
    shadow-diff subcommand or script, fixture cases clap disagrees with.
- **Waiting on the user:** writing the state writer (03); adding the shadow hook
  entries to settings.json when 03 says which; MANUAL-TEST Round 2 (the Phase 0 gate, before 04);
  accepting or rejecting the six plan-doc suggestions of 2026-12-18; the Zellij spike's
  iPad boxes (Round 4a).
- **Zellij spike:** open since 2026-12-19, session "Zellij spike measurement", brief at
  `docs/handoff-zellij-spike.md` (measurement only, nothing live). **Paused** 2026-12-20,
  now in session "Zellij spike chunks 3-5". 1a and 2 to 5 committed (b0fd97f, e53d847,
  1980507). Open: 1b (the user's iPad boxes, MANUAL-TEST
  Round 4a) and plugin bars (zjstatus or our own: needs an install, so the user's yes).
  **For the `Multiplexer` trait** (details in macos-traps.md, *Zellij*): all five methods
  work, about 25ms a call (tmux 7ms). Key state on `$ZELLIJ_SESSION_ID` plus pane id.
  Test `$ZELLIJ` before `$TMUX`, since `$TMUX_PANE` leaks in. No role field. A missing pane
  or tab exits 0, so check output. Two panes can read is_focused. `#` doubling is tmux only.
  Claude Code reports its own state to Zellij, Esc included: Phase 4 should ask whether the
  Zellij adapter needs the heartbeat and screen check at all.
- **Blocked by others:** nothing. The Alt v/archive work landed (decisions 41, 42) and
  so did the subagent fix (decision 45, 6b08d85), so the archive's port can be scheduled
  between Phases 7 and 8. What its port must copy is under *Decisions*, 2026-12-18.
- **Other sessions (2026-12-18):** "archive subagents" (claude:@9.%19, idle, its work is
  done: the user can `/exit` it). "Mutation test suite in Claude cockpit" (Remote
  Control, offline: unknown scope, ask the user before touching mutation-test.sh's
  rows). "Mac mini access from MacBook Air" (Claude Desktop) and several cloud sessions
  are not this repo. "rust 02" and "rust 01" have gone.

### Sections

| NN | Section | Phase | Status | Session | Commit |
|---|---|---|---|---|---|
| 00 | Scaffold tooling: promote.sh, preflight 8, decision 39, guide comments | 1 | done (2026-12-13, by Claude) | (setup session) | 4dc1fd6 |
| 01 | Scaffold: Cargo.toml and main.rs with `--version` | 1 | done, verified (2026-12-16) | rust 01 scaffold (claude:@6.%12) | ffbb3f2 |
| 02 | Golden fixtures: record-state, `.rendered`, picker rows | 0 | done (2026-12-17) | rust 02 golden-fixtures (claude:@7.%15) | 39791b7 |
| 03 | State writer, up to shadow mode | 2 | open (2026-12-17) | s3 rust port (claude:@2.%2) | fa8cc3f (part) |

Proposed next:

- **04, state writer swap:** after three clean shadow days and MANUAL-TEST Round 2.
  The user edits settings.json; the shadow entries come out in the same edit.
- Then Phase 3: the `Multiplexer` trait and the `cockpit hook <event>` dispatcher,
  with the four small hooks (heartbeat, turn-ended, tab label, notify) as its steps.
  Measure on the Mac first (see the 2026-12-18 caveat). Probably several sections:
  split it when 04 closes.

### Handover state (2026-12-18, "rust coordinator")

(Superseded: everything below went into fa8cc3f, 2026-12-19.) Committed in 8ccbce8: this file, 03's brief and the spike brief. Uncommitted since: this
file (03's status) and 03's brief (the correction that preflight 7's brew-bash check
reads the WORKING settings.json, not HEAD). Both are the coordinator's. Everything from the 2026-12-17 handover
is done and committed: a0ea04a (tooling), 31c0e2e (bash bug fixes, decision 44),
39791b7 (fixtures, closes 02). `main` was pushed to origin by the "archive subagents"
session along with 6b08d85; the user was told.

For the next coordinator, in order:

1. Run `bash tests/preflight.sh` (or `--quick`), `git status` and `ListAgents`, and
   fix *Now* if it has drifted.
2. Done: the user committed both, with 03's record() and the preflight rule, in fa8cc3f.
2b. **First job, agreed by the user on 2026-12-18:** **done, committed by the user in fa8cc3f**
   (`tests/preflight.sh` 7 `hook_cmd_ok` + its own cases; mutation rows `hook-bare-bash`,
   `hook-rule-cockpit`, `hook-rule-target`; BROKEN-ON-PURPOSE 2026-12-18 entry). Mutations: 3 killed, 0 not. write preflight 7's rule for the
   cockpit binary. A hook command passes if it starts with `/opt/homebrew/bin/bash ` OR
   with `~/.claude/bin/cockpit ` (the promoted binary only, never `cockpit/target`;
   written like the existing `~/.claude/hooks/...` paths). `tests/preflight.sh` about
   line 501. Add a mutation row (e.g. drop the cockpit branch, with a fixture
   settings.json carrying one cockpit entry, and see it fail), and a
   BROKEN-ON-PURPOSE entry. It must land before the user adds 03's six shadow entries
   (listed under *Now*, 03). Show the diff; the user says when to commit.
3. Wait for messages: SECTION 03 REPORT, ZELLIJ SPIKE REPORT. Do not poll.
4. If the user accepts the plan-doc suggestions, check the doc reads well (Phase 5b's
   list number shows as 7 while the label says 5b, which is fine, the list was already
   offset by Phase 0).
5. Open questions that are the user's:
   - Whether to lay the plan-doc suggestions for the Zellij path: the `Multiplexer`
     trait in Phase 3, the Zellij adapter moved from Phase 8 to right after Phase 4,
     and the Mac switched to Zellij last, as a config change. Recommended to the user
     on 2026-12-18, not yet agreed, so not laid.
   - The rest of the structure review, not adopted yet: archive before the status
     line; dropping `claude-turn-ended.sh` and the bar's rate-gated mode; a stale state
     file on a reused live pane (%18) still counts as an instance until Phase 5's store.
   - The plan still says "Cargo workspace"; it is a single package. Offered, not asked.
   - One repo for home and work: the user's call with their employer. The work fork is
     never read or copied (see *Decisions*, 2026-12-18).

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
- Golden fixtures: done (section 02, 39791b7).
- MANUAL-TEST Round 2 not signed off (the user's).
- `docs/status.md` item 7 (commit the clarity pass) looks stale: `7850caa` did it.
  Mention it to the user; it isn't ours to fix unasked.

### Decisions made along the way

- 2026-12-13: a single package, not a workspace, until a second crate exists
  (guide comment in `Cargo.toml`). `promote.sh` instead of `just`. Round 2 gates the
  first swap, not the scaffold.
- 2026-12-15: the plan gains "Alt v and the artifact archive", a phase between 7 and
  8. Sections are separate named sessions, not in-process subagents (this file).
- 2026-12-17: the plan doc's stale lines fixed at the user's request (rev 16): the Alt v
  phase says that work landed (seven scripts, preview deleted, brief gone), `just
  promote` became `promote.sh` (live and rollback bullets, Phase 1), and the `just`
  open question carries its answer.
- 2026-12-18, from the user's talk-through of the structure review
  (https://claude.ai/artifact/6AoeKLmwrW3aWewCNAZpWw). **Goal:** code the user understands
  and can maintain, resilient, without the bash bugs, so they can check in on agents
  across repos, see what each did and navigate its diffs. **Adopted:**
  1. One `cockpit hook <event>` process per event, running state, notify, label,
     archive, bar in that order. Each step runs on its own, so one failure does not stop
     the bar. 03's `fn record(state, payload, env) -> Vec<Action>` is the first step;
     its shadow run writes the actions to `shadow/.actions`.
  2. One typed Fleet model for the bar and the pickers, written as `fleet.json`. Hook
     state wins; the screen can only demote.
  3. A status store at `status/sessions/<sid>.json` with a version, a server tag and
     `transcript_path`; dead servers pruned; `flock`, not mkdir locks (a change to
     CLAUDE.md's lock rule for the Rust side: needs a decision when it lands). Already
     in bash: a session id with a slash is unknown, and the SessionEnd bar takes one pane
     list (decision 44).
  4. **Proposed, not placed yet:** a `layers` module keyed by session id.
     `Snapshot { kind, tree, at }`, `Layer { seq, author: Claude | You, from, to, label,
     file_order, shared_with }`. The dispatcher snapshots after recording state
     (private git index: `add -A`, `write-tree`, at session start, each prompt and each
     Stop); labelling (Haiku) stays a separate guarded child. Fleet carries the last
     layer's label and file count for Alt a. Close the reference setup's gaps: key
     tests, and a ref for each snapshot tree so `git gc` cannot drop it.
  **Constraint:** the reference for 1, 3 and the layers idea is the user's work setup
  (private fork, Zellij). It is work code: reimplement the idea, never copy from it, and
  no session reads it into this repo.
  **Caveat (the user, 2026-12-18):** these ideas were written for Windows, Zellij and
  PowerShell. On this Mac they are hypotheses, the same lesson as MAC-HANDOFF.md. Each
  phase that adopts one starts with a "measure on the Mac first" step, and its result
  goes into docs/macos-traps.md before code depends on it. Known differences: spawn cost
  (about 6ms here, about 500ms there, so the dispatcher is for isolation, not speed);
  tmux capture-pane is not Zellij's dump-screen; a tmux server is not a Zellij session
  (what the server tag means); there is no `flock` command on macOS (Rust's File::lock is
  fine, but it is a CLAUDE.md rule change, and bash and Rust must never share a lock of
  the other kind); PowerShell background jobs are not detached children (the labeller
  falls under the spawn-rate rules); layers feed this repo's existing tmux review panel.
