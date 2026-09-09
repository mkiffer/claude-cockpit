# claude-cockpit

iTerm2 → tmux → Claude Code. A port of the Windows cockpit (Windows Terminal →
Zellij → Claude Code) described in `MAC-HANDOFF.md`.

Reference: the Windows repo, read-only, at `~/Source/TerminalSetup-windows/`.

Not to be confused with `~/projects/terminalSetup`, which is a smaller,
independently-built status indicator still installed and running on this
machine. It stays live until this repo replaces it. Its `DESIGN.md` carries
measured facts about *this* Mac's Claude Code TUI that the Windows repo does
not have — see "Conflicts with the handoff" below.

## Day-one measurements (2026-09-10)

The handoff's six verification steps. Later decisions cite these.

| # | Fact | Result |
|---|---|---|
| 1 | Alt reaches tmux as Meta | **not yet run** — needs a keyboard |
| 2 | `$TMUX_PANE` inside a popup | **not yet run** — `display-popup` needs an attached client |
| 3 | Root-table bindings while a popup is open | **not yet run** — needs a keyboard |
| 4 | Popup geometry from formats | **not yet run** — needs an attached client |
| 5 | `tmux list-panes -a -F` (full field set, 2 panes) | **~6ms** (10 runs in 49ms) |
| 6 | Process creation | **~2ms** `/usr/bin/true`, **~2.4ms** `bash -c true` |

Windows comparison: `list-panes --json` ~500ms, process creation ~70ms.

**Consequence of 5 and 6.** The caches that existed only to avoid a 500ms pane
list go: `.pane-tabs`, `.instances`, `.ctrl-bytes`, and the "sourced, not run"
contortions. Kept regardless: `.rendered` (the bar must be a `cat`),
`.resume-titles` (real work on any OS), the `git-refresh-<window>` breadcrumb.

macOS has no `/bin/true`; it is `/usr/bin/true`. The handoff's step 6 one-liner
fails silently-ish under zsh otherwise.

## Environment as measured

| Tool | Here | Handoff expects | |
|---|---|---|---|
| claude | **2.1.236** | 2.1.267 | ⚠ spinner row changed at 2.1.259 |
| bash | **3.2.57 only** | ≥5 from brew | ⚠ brew bash not installed |
| tmux | 3.5a | ≥3.3 | ok |
| nvim | 0.11.4 | ≥0.11 | ok |
| fzf | 0.66.0 | ≥0.44 | ok |
| delta | **0.18.2** | 0.19.2 | ⚠ `--max-line-length` behaviour pinned to 0.19 |
| jq | 1.7.1-apple | current | ok |
| ripgrep | 15.1.0 | — | ok |
| fd | **missing** | — | ⚠ |
| coreutils | present (`gtimeout`, `gstat`) | required | ok |
| CaskaydiaCove NF | **not installed** | required | ⚠ |
| dotnet | 10.0.102, no solutions on disk | — | dropped, see decisions |

## Decisions taken 2026-09-10

Beyond the handoff's own "do not re-litigate" list.

1. **New repo, old one keeps running.** `~/projects/terminalSetup` stays
   installed and functional until this replaces it, then is uninstalled by the
   procedure in its own README.
2. **Repo root: `~/projects`.** `CLAUDE_REPO_ROOTS=~/projects`, plus
   `<repo>/.claude/worktrees/*/`. At least one worktree exists today
   (`DevDash/.claude/worktrees/fix-eslint-and-ci`).
3. **Prefix: `Alt Space`.** Parity with Windows. Displaces the current
   `C-Space`, and `M-h`/`M-l` (today bound to prev/next-window) become the
   pane-focus-or-cross keys.
4. **No C#.** `nvim/lua/plugins/csharp.lua` and `after/queries/c_sharp/` are
   not ported. The SDK is installed but no `.sln`/`.csproj` exists under
   `~/projects`. MANUAL-TEST round 7 is skipped.
5. **`Alt d` Enter: shape (a) — opens and closes.**
   `enter:execute-silent(claude-open.sh <repo> {+2})+abort`, with
   `claude-open.sh` selecting the view so the keyboard lands in the editor.
   `Alt d` re-opens a fresh picker.

## Conflicts with the handoff, found on this machine

Both are TUI facts measured here against claude 2.1.236, and both are recorded
in `~/projects/terminalSetup/DESIGN.md` (see its 2026-09-06 addendum).

1. **`esc to interrupt` never appears.** Absent from every capture, idle and
   working alike, because a custom `statusLine` is configured — which it is, in
   `~/.claude/settings.json`. Half of the handoff's working-marker regex is
   therefore dead here.
2. **The spinner is not present for the whole turn.** It shows while the model
   is thinking and vanishes once output starts streaming. A detector that
   treats "no spinner" as "not working" reports idle through most of a long
   turn.

The existing repo's answer: hooks are authoritative and may only *promote*; the
spinner may only *demote*, and only when the heartbeat is also stale — because
streaming keeps the heartbeat fresh while showing no spinner, and thinking
shows a spinner while going silent. Each condition covers the other's blind
spot. That correction is worth carrying into this port, and the marker regex
must be re-measured against whatever `claude` version is current here.

## Status

Phase 0 not started. Blocked on the Windows reference repo, which the handoff
makes a precondition for every phase.
