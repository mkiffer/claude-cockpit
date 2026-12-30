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
    clean days. Two answers from the user on 2026-12-26 are in its brief: bad arguments
    exit 0, and shadow compares state files only (no `shadow/.actions`, which 03 was told
    to write on 2026-12-18). 03 has not been messaged: it must re-read the brief.
    **Status 2026-12-28: in shadow mode since 17:27 that day.** The code is committed and on
    origin (983e05a to ad4d17f). The user added the six entries to settings.json
    (uncommitted) and promoted the build. Verified by the coordinator: quick preflight
    green, the cargo-test mutation killed, fmt and clippy clean, the promoted binary
    silent with exit 0 on bad arguments and bad JSON, writing only under `shadow/`.
    `bash cockpit/shadow-diff.sh` reported no differences after two hours. It sees only
    the files that exist when it runs, so run it several times a day while sessions are
    in different states, permission included. **The clock restarts:** the user agreed on
    2026-12-28 to add logging first (03's brief, *Logging*: an error log for good, a trace
    line per shadow run and a shadow-diff history until the swap). The three clean days
    count from the promote that carries it.
    **Status 2026-12-29: the logging is in and promoted at 13:13, so the three days end
    2027-01-01 13:13 at the earliest.** Commits 66e4cf1, 6499bf9 and 4584b10, on origin,
    with the user's LEARNING.md lines. Verified by the coordinator: quick preflight green,
    the cargo-test mutation killed, fmt and clippy clean, and the promoted binary logs bad
    calls without the payload's text. Still missing: 03's final report.
    **2026-12-31: the user ended the shadow run**, a day before the three were up. All
    shadow-diff runs clean (none made on 2026-12-30), no `.cockpit.log`, no `permission` in
    the trace: 04's step 2 checks that state first. The six shadow entries stay until the swap.
  - 05 `Multiplexer` trait, session "rust 05 multiplexer", tmux claude:@6.%8, opened
    2026-12-29 with the user's go.
- **Waiting on the user:** their go on 04's brief (`cockpit/sections/04-state-writer-swap.md`, written 2026-12-29);
  MANUAL-TEST Round 2 (the Phase 0 gate, before 04);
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
  2026-12-30: newer commands checked (macos-traps.md, *Newer commands*), at the user's
  request by way of another session. The plan and 05's brief stand. For the Phase 4b brief:
  the adapter runs the CLI and parses it, like tmux, and the trait's methods need no plugin.
  Ids come as `terminal_1` or `1`: convert in the adapter. 0.46.2 is out, 0.46.1 installed.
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
| 03 | State writer, up to shadow mode | 2 | shadow run ended by the user 2026-12-31, clean; final report owed | s3 rust port (claude:@2.%2) | fa8cc3f, 983e05a to ad4d17f, 66e4cf1 to 4584b10 |
| 04 | State writer swap, then shadow mode removed | 2 | brief written, not open | | |
| 05 | `Multiplexer` trait and tmux adapter | 3 | open (2026-12-29); promote nothing from it before 04's swap | rust 05 multiplexer (claude:@6.%8) | |

Proposed next:

- **04, state writer swap:** after MANUAL-TEST Round 2 and 03's final report
  (the shadow run is over, 2026-12-31).
  The user edits settings.json; the shadow entries come out in the same edit.
- **05, the `Multiplexer` trait and tmux adapter (Phase 3), does not wait for 04** (asked
  for by the user, 2026-12-29). Nothing from it is promoted before 04's swap, because that
  would replace the build under test. It starts with `current_pane` and `list_panes`.
  `set_title` comes with the tab label section and `server_id` with Phase 5.
- Then the rest of Phase 3: the `cockpit hook <event>` dispatcher, with the four small
  hooks (heartbeat, turn-ended, tab label, notify) as its steps. Measure on the Mac first
  (see the 2026-12-18 caveat). Split it into sections when 04 and 05 close.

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
   - Accept or reject the plan-doc suggestions for the phase order agreed on 2026-12-26
     (*Decisions*), laid the same day beside the six older ones.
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
- 2026-12-26, **PROPOSED, not decided:** other coding agents in the cockpit. The user asked
  for the coordinator to know the plan; they have not signed off its design choices.
  Write-up (private to the user): https://claude.ai/artifact/4LeMJLHAgh1WL9grCqxjt4. It
  comes from docs and forum posts: nothing was tested on this Mac.
  - **Agents:** Codex CLI first, then Gemini CLI, then Copilot CLI: their hooks are close to
    Claude's, so each needs a small adapter. opencode needs a short TypeScript plugin.
    Cursor's CLI hooks are reported unreliable. Aider can only say it is waiting.
  - **Design:** a small trait (`Agent` or `AgentAdapter`, name not settled) turns one hook's
    JSON into the cockpit's own event, or `None` to ignore it. State writing,
    `plan_actions` and `apply_actions` never know which agent fired. The hook prints
    nothing and exits 0, so it never answers another agent's permission prompt.
  - **Phase 3:** `cockpit hook [--agent claude] <event>`, Claude by default, its parsing
    behind one `normalise` function. No other agent yet.
  - **Phase 5:** the store's record gains an agent field, `AgentState` gains `Error`.
  - **New Agents phase**, after 5 and before layers, one section per agent, in shadow mode.
  - It assumes the phase order agreed on 2026-12-26 (next entry).
  - To check when it is picked up: the sample adapter drops an event with no session id or
    cwd, where today's contract writes `unknown` or an empty cwd.
  - Section 03 is unchanged. First point it matters: the Phase 3 briefs.
- 2026-12-26, **AGREED by the user: the phase order.** Zellij adapter right after Phase 4,
  Phase 6 before Phase 5, layers (5b) last. At the user's request
  it is in the plan doc as three suggestions, not yet accepted: the order itself, a
  Phase 4b for the Zellij adapter, and `cockpit resolve-pane` in Phase 6. Phases keep
  their numbers. In full: 2, 3 (now with the
  `Multiplexer` trait), 4, Zellij adapter, 6, 5, [Agents, if adopted], 7, archive,
  Zellij UI and the Mac switch, 8 Windows, 5b. The user agreed to the three moves; the
  place of the later items is the review's proposal. The findings, from the "Rust port
  architecture review" session (2026-12-23/24), page private to the user:
  https://claude.ai/artifact/HaWdgPHrerjhZAfrCPDP2X
  1. **Zellij after 4:** the user wants Zellij on the Mac and Windows both, so the adapter
     can be tested on this Mac at once instead of waiting for Windows.
  2. **6 before 5:** Phase 5 waits until no bash reads the state files, but the diff
     picker, editor toggle and artifact scripts stay in bash and reach them through
     `claude-resolve-pane.sh`. So Phase 6 also adds `cockpit resolve-pane`.
  3. **Layers last:** a new feature inside a port. `git add -A` snapshots would store
     untracked files that are not ignored, possibly secrets, and their refs would leave
     with `git push --mirror`.
  **Proposed by the same review, NOT agreed:** share the Fleet code rather than a `fleet.json`; archive step last in
  the dispatcher; a dirty flag for the bar; tmux as rollback only. Measure iPad keys
  (Round 4a) before any Zellij UI work.
- 2026-12-26, **AGREED by the user, two more of that review's proposals:** every
  `cockpit hook` exits 0 even on bad arguments (clap exits 2, which blocks the prompt on
  UserPromptSubmit); and shadow compares state files only, with the actions covered by
  the fixture tests. 03's brief has both. The first holds for the Phase 3 dispatcher too.
- 2026-12-27, **AGREED by the user: the `Interrupt` and `StopFailure` hooks replace the
  screen scrape and `capture()`; the heartbeat stays.** In the plan doc as one suggestion
  (Phases 3 and 4, the trait), not yet accepted. For the Phase 3 and 4 briefs:
  - From the review's tests on Claude Code 2.1.357: `Interrupt` fires on Esc or Ctrl+C
    mid-turn and on Esc at a permission prompt; `StopFailure` fires on an API error, with
    no `Stop`. `Interrupt` sets idle.
  - **Decided by the user, 2026-12-27:** `StopFailure` sets a new error state, not done.
    Neither hook goes into the live bash until section 03's shadow run is over, so the
    bash does not change while it is being compared. Whether to add them to the bash
    after that, or only in the port, is to be asked then.
  - The error state is new to everything that reads a state: the `AgentState` enum, the
    bar and the picker rows. While bash still reads the state files, it must know the
    new word too. Settle that in the Phase 3 brief.
  - The heartbeat stays because two cases leave Claude working while the hooks say idle
    or permission: a message queued with Enter, then Esc (no new `UserPromptSubmit`), and
    an approved permission (nothing fires until `Stop`). Correcting them from a fresh
    heartbeat is **untested**: test it first.
  - A stale heartbeat must not demote on its own: it is also stale while Claude thinks
    (`still_working` in claude-fleet-bar.sh uses the screen to tell those apart).
  - Phase 4's gate cannot be an exact match: the fleet-bar fixtures where a silent screen
    demotes a pane (`running-stale-heartbeat-screen-silent`,
    `running-no-heartbeat-screen-silent`, `scrape-cap`, and check
    `running-heartbeat-garbage`) record the behaviour being dropped. Picker rows scrape
    too (claude-instance-rows.sh), so Phase 6 has the same question.
  - The pickers' previews also call `capture-pane`, to show the pane. They stay in bash
    and are not part of this.
- 2026-12-26, a naming decision passed on from the user's voice call: `record()` in
  `state.rs` becomes `plan_actions()`. It only works out a `Vec<Action>` and returns it,
  and "record" sounds like it writes something. It pairs with an `apply_actions` step that
  performs them, so the side effects live in one place. The user makes the rename when
  they get to it. Until then, `record(state, payload, env)` here and in 03's brief means
  this function.
- 2026-12-18, from the user's talk-through of the structure review
  (https://claude.ai/artifact/6AoeKLmwrW3aWewCNAZpWw). **Goal:** code the user understands
  and can maintain, resilient, without the bash bugs, so they can check in on agents
  across repos, see what each did and navigate its diffs. **Adopted:**
  1. One `cockpit hook <event>` process per event, running state, notify, label,
     archive, bar in that order. Each step runs on its own, so one failure does not stop
     the bar. 03's `fn record(state, payload, env) -> Vec<Action>` is the first step;
     its shadow run writes the state file only (changed 2026-12-26).
  2. One typed Fleet model for the bar and the pickers, written as `fleet.json`. Hook
     state wins. (The screen no longer demotes: agreed 2026-12-27.)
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
