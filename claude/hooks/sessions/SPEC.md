# sessions: session state, the fleet bar, notifications, tab labels

**Purpose.** Know what every running Claude Code instance is doing, show that in
tmux's status bar (the "fleet bar"), and tap you on the shoulder when one you are
not looking at needs you.

Claude Code's hooks call this folder; tmux never does. `claude/settings.json` is
the wiring:

| Event | Commands |
|-------|----------|
| `SessionStart` | `claude-record-state.sh idle`, `claude-fleet-bar.sh --refresh` |
| `UserPromptSubmit` | `claude-record-state.sh running`, `claude-fleet-bar.sh --refresh` |
| `MessageDisplay` | `claude-heartbeat.sh` |
| `Notification` (`permission_prompt`) | `claude-record-state.sh permission` |
| `Notification` (`idle_prompt`) | `claude-record-state.sh done` |
| `Notification` (any) | `claude-fleet-bar.sh --refresh` |
| `Stop` | `claude-record-state.sh done`, `claude-turn-ended.sh`, `claude-fleet-bar.sh --refresh` |
| `SessionEnd` | `claude-record-state.sh clear`, `claude-fleet-bar.sh --session-end` |

**Rules for the whole folder:**

- **A hook prints nothing on stdout, on every path.** Claude Code adds
  SessionStart and UserPromptSubmit stdout to the conversation. `hooks-test.sh`
  runs every command in `settings.json` and fails on any output.
- **Every hook exits 0.** A hook that fails must not disturb the session.
- **No hook runs outside tmux.** Without `$TMUX_PANE` there is no pane to report
  on, so the hook exits immediately.
- **No `PreToolUse`/`PostToolUse`.** They fire once per tool call (preflight
  section 5).

## The files this folder owns (`~/.claude/status/`)

| File | Writer | Format | Readers |
|------|--------|--------|---------|
| `<session-id>` | `claude-record-state.sh` | `state\|epoch\|pane\|cwd`, one line, replaced atomically | `claude_read_session_states` (`lib/claude-lib.sh`), and through it everything that lists instances |
| `hb/<pane-number>` | `claude-heartbeat.sh` | epoch seconds | `claude-fleet-bar.sh` |
| `markers/notify-<sid>-<state>` | `claude-notify.sh` | empty, created only if absent | the notifier (dedupe), the fleet bar (clears it) |
| `markers/viewed-<sid>` | `claude-fleet-bar.sh` | empty | rows and bar: "done, and you've seen it" |
| `markers/label-<sid>` | `claude-tab-label.sh` | empty | itself and `claude-record-state.sh`: label once |
| `turn-ended-<window-number>` | `claude-turn-ended.sh` | `epoch pid random` | `tests/doctor.sh` |
| `.rendered` | `claude-fleet-bar.sh` | tmux markup | `tmux.conf` status-right: `cat`, nothing else |
| `.next-update` | `claude-fleet-bar.sh` | epoch of next allowed run | itself (rate gate) |

`state` is one of `idle`, `running`, `permission` or `done`. Nothing iterates
`CLAUDE_STATUS_DIR/*` for session files itself: `claude_parse_state_file` and
`claude_read_session_states` in `lib/claude-lib.sh` decide what a state file is,
by its shape. Anything new in this directory that is not a state file should be a
subdirectory or a dotfile, or at least must not have a pane id as its third
`|`-separated field. (`git-refresh-<window>`, the breadcrumb's old name, is
rejected by shape, so stale ones are harmless.)

---

## claude-record-state.sh

**Supposed to:** record this session's state, and hand off to the notifier and
the tab labeller at the right moments.

- **Run as:** `claude-record-state.sh <idle|running|permission|done|clear>`, with the
  hook payload JSON on stdin. It reads `.session_id` and `.cwd` with one `jq`,
  and uses `unknown` when there is no session id. A missing session id never
  moves the cwd into its place.
- **A session id must be a plain file name:** only `[A-Za-z0-9._-]`, and not `.`
  or `..`. Anything else (a `/`, a space) is treated as no session id, so
  `unknown`. The id names files in the status directory, so this keeps every write
  inside it.
- **Writes:** for anything but `clear`, `CLAUDE_STATUS_DIR/<sid>` as
  `state|now|$TMUX_PANE|cwd`, through a temp file and `mv`.
- **`clear`:** removes the state file, every `notify-<sid>*` marker, the
  `viewed-<sid>` marker and this pane's heartbeat.
- **`idle` or `running`:** removes the notify and viewed markers, so the next
  `done` notifies again.
- **`done` or `permission`:** runs `claude-notify.sh <state> <sid> <cwd>` if it
  exists and is executable.
- **`running` with no `label-<sid>` marker yet:** runs
  `claude-tab-label.sh <sid> <cwd>`.
- An unknown state argument is a silent exit 0.

## claude-heartbeat.sh

**Supposed to:** write one number, the time now, to `hb/<pane-number>`, and
nothing else.

- **Run as:** the `MessageDisplay` hook. That is the one hook that fires more
  than once per turn, so it **sources nothing and forks nothing**: `printf` to a
  file and exit.
- **Why it exists:** Esc fires no `Stop`, so an interrupted pane says `running`
  forever. A fresh heartbeat is what lets the updater trust `running`. A stale
  one, together with a screen that shows no spinner, lets it demote (see below).

## claude-turn-ended.sh

**Supposed to:** leave a breadcrumb that a turn ended in this window. **It opens
nothing.** The review panel opens only on Alt d.

- **Run as:** the `Stop` hook.
- **Writes:** `turn-ended-<window-number>` = `epoch pid random`, using builtins
  only.

## claude-fleet-bar.sh

**Supposed to:** be the **single writer** of `.rendered`, the fleet summary that
tmux's status bar `cat`s.

- **Run as:**
  - `claude-fleet-bar.sh`: rate-gated. It does nothing if run again within
    `MIN_PERIOD` (4s).
  - `--refresh` or `--force`: skips the gate. Every hook uses this.
  - `--session-end`: skips the gate, makes no client check and no scrape, and
    gives `claude-live-instances.sh` 1s instead of 5s. It removes this pane's
    heartbeat and leaves this pane out of the bar, whether or not its state file
    has been cleared yet. This one has the tightest time budget (decision 44).
- **Order is load-bearing:** the rate gate runs **before anything is sourced**,
  using builtins only, so a gated call costs no file read and no fork. Everything
  after the gate comes from `lib/` (palette, `claude_working`, the state reader);
  the script keeps no copies.
- **Then:** takes `claude_lock fleet`, exiting if it's held; lists live instances
  with `claude-live-instances.sh`; and reads each pane's newest state with
  `claude_read_session_states`.
- **Counting each live pane:**
  - **`running`** stays running if its heartbeat is at most `HEARTBEAT_GRACE`
    (10s) old. Otherwise its screen is scraped, up to `MAX_SCRAPE` (8) per run. If
    the scrape shows no working spinner, the pane is **demoted** to idle. The
    screen may only ever demote, never promote. Past the scrape cap, the hooks'
    word stands.
  - **`permission`** shows the window name in orange.
  - **`done`, not yet viewed,** shows the window name in green, up to
    `DONE_CAP` (4), then `+N`.
  - **Anything else**, including done-and-viewed, counts as idle.
- **Marking viewed:** if the focused pane is `done`, or still has a notify
  marker, and the terminal is in front (`claude-terminal-frontmost.sh`), write
  `viewed-<sid>` and clear its notify markers.
- **Draws:** `●N` running (`CT_BLUE`), then `👀 N` idle (`CT_CYAN`), then each
  permission name (`CT_ORANGE`), then each done name (`CT_GREEN`). Names are
  clipped so the whole segment stays within `FLEET_COLS` (54). With nothing to
  show it draws `· claude idle` (`CT_COMMENT`). The file is replaced atomically.
- **Prints nothing.** (`mutation-test.sh` `hook-stdout` proves the check
  catches it.)

## claude-live-instances.sh

**Supposed to:** list every live Claude Code instance, one per line:
`<pane_id>\t<window_name>\t<cwd>`. An empty window name is written as `claude`,
and never shifts the other fields.

- **Called by:** `claude-fleet-bar.sh` and `claude-instance-rows.sh`, and
  `tests/doctor.sh`.
- **What counts as an instance:**
  1. **A state file names the pane.** This is authoritative, and wins even when
     the pane's command is not `claude`.
  2. **No state file, but the pane's command is `claude` or `node`.**

  A pane with any `@claude-role` (the editor, a tool pane) is **never** an
  instance. A title that merely contains "claude" is **not** a signal.
- **State:** from `claude_read_session_states`.
- **cwd:** from the newest state file for that pane, or the pane's current path.
- **One `list-panes -a` call**, with `@claude-role` as the last `-F` field.

## claude-instance-rows.sh

**Supposed to:** turn the live instances into picker rows with a resolved status,
read through `claude_read_session_states` and `claude_working`.

- **Run as:**
  - `claude-instance-rows.sh`: tab-separated `pane emoji project window when`.
  - `--switcher`: the display fields pre-padded for the Alt a list.
  - `--no-scrape`: status from state files alone, with no `capture-pane` at all.
    The pickers use this for their first draw, then `start:reload` without it.
- **Status:**
  - A screen scrape that shows a working spinner gives `●` "working". At most 8
    scrapes, and never for a pane whose state is `done` or `idle`.
  - Otherwise: `✋` "needs approval", `✅` "done", or `👀` "idle". Done-and-viewed
    is shown as idle.
  - "when" becomes `Ns`, `Nm` or `Nh ago` once the state file has a timestamp.
- **Called by:** `pickers/claude-switcher.sh` and `pickers/claude-launcher.sh`.

## claude-terminal-frontmost.sh

**Supposed to:** say whether a terminal app is the frontmost application.

- **Exit:** `0` a known terminal is in front · `1` something else is · `2`
  couldn't tell.
- **Prints:** the frontmost bundle id, when known.
- **Terminals:** `CLAUDE_NOTIFY_TERMINALS` (iTerm2, Terminal, Ghostty, WezTerm,
  Alacritty by default).
- Uses `lsappinfo`, each call with a 2s timeout. No AppleScript, so no
  permission prompt.

## claude-notify.sh

**Supposed to:** post a desktop notification when an instance you are **not**
looking at finishes or asks permission, and stay silent when you are looking.

- **Run as:** `claude-notify.sh <done|permission> <session-id> <cwd>`, **only by
  `claude-record-state.sh`**. It is not registered in `settings.json`, and must never
  be: a second `Stop` hook would cost a second process every turn, for a
  hand-off that `claude-record-state.sh` does with a builtin test.
- **Once per session per state:** creates `markers/notify-<sid>-<state>` with
  noclobber. If it already exists, exit. `claude-record-state.sh` clears it on the
  next `idle` or `running`.
- **Visible means silent.** If this pane is the active pane of the active window
  of an attached session **and** a terminal is frontmost, exit without notifying.
  The gates run cheapest first: marker, then one tmux call, then
  `claude-terminal-frontmost.sh`. The foreground check runs only when the pane is
  on screen.
- **Notify:**
  - The text is `✋ <repo> needs permission` or `✅ <repo> finished`, with any
    non-printable character replaced by `?` (`mutation-test.sh` `notify-sanitize`).
  - It goes out as an OSC 9 escape, written to the **most recently active**
    client's tty. iTerm2 turns that into a macOS notification.
  - `permission` also plays `Ping.aiff`. `done` is silent.
  - Both are backgrounded and detached, with timeouts.

## claude-tab-label.sh

**Supposed to:** rename this instance's tmux window to `<alias>: <topic>` once,
where topic is the start of the session's first prompt.

- **Run as:** `claude-tab-label.sh <session-id> <cwd>`, by `claude-record-state.sh` on
  `running` until it succeeds.
- **Reads:** `~/.claude/projects/<cwd with every non-alphanumeric as ->/<sid>.jsonl`,
  the first `"type":"user"` line. One `grep -m1` and one `jq`, both with a
  timeout; the title comes from `prompt_title` in `lib/claude-prompt-title.jq`,
  shared with the launcher.
- **Alias:** whatever the window name had before its first `:`, else the cwd's
  basename, else `claude`.
- **Topic:** at most 24 characters. Local-command sessions get no label.
- **Must double every `#`** before `rename-window`. The name is format-expanded
  on the way in and drawn as style on the way out (tmux fact 4 in `CLAUDE.md`).
- **Writes:** `markers/label-<sid>` only after the rename succeeds.
