# claude-cockpit

A macOS terminal set up for running several Claude Code sessions at once and keeping
track of all of them: iTerm2 → tmux → Claude Code, with Claude Code hooks, fzf
pickers and a Neovim editor per window. It is one Mac's personal setup, published for
reference. Everything here was measured on that Mac, so read
[docs/decisions.md](docs/decisions.md) for the reasoning rather than copying it
wholesale.

It started as a port of a Windows setup (Windows Terminal → Zellij → Claude Code).
The specification it was built from is kept in
[docs/history/MAC-HANDOFF.md](docs/history/MAC-HANDOFF.md); where that document and
the code disagree, the code is right.

## What it does

- **A fleet bar.** tmux's status bar shows every Claude instance in the server:
  `●2` working, `👀 3` idle, a window name in orange when it is waiting on a
  permission prompt, and in green when it has finished and you have not looked at it
  yet. It is drawn from files the hooks write, so the bar itself never computes.
- **Pickers**, each an fzf popup over the current pane:
  - **Alt a** jumps to any live instance, with a live preview of its screen.
  - **Alt s** starts Claude in a repo, in a new window.
  - **Alt /** lists every key with its hint (the `-N` notes in `tmux.conf`), and Enter presses it.
  - A new session opens on a **startup dashboard** that also lists past
    conversations per repo, so `claude --resume` is one Enter away after a reboot.
- **Diff review, Alt d.** A read-only list of the repo's changed files with a delta
  preview, laid exactly over Claude's pane. Tab marks files and Enter opens them in
  the editor.
- **Live-DOM artifacts, Alt v / Alt V.** Opens HTML and SVG artifacts — both `.html`/
  `.svg` files in the repo and fenced ```` ```html ```` / ```` ```svg ```` blocks from
  the active conversation transcript — in a native macOS `WKWebView` window styled in
  the cockpit palette. Pages run offline (decision 31). It floats over the iTerm2 window and
  docks left or right beside the editor (decision 32). Every page published with the
  Artifact tool or the claude-artifacts MCP server is archived in a private repo, `~/projects/claude-artifacts`, and
  Alt v offers it, from any session, in a small title-only picker (decisions 33 and 42),
  rather than Claude Code opening it in the browser (decision 43). It reloads on save and takes Option chords (`Alt v`/`Alt h` back
  to iTerm2, `Alt e` into Neovim, `Alt [`/`Alt ]` to cycle).
- **An editor per window, Alt e.** The first Alt e in a window splits a Neovim off
  on the right of the conversation. Alt e moves the keyboard between the two, and
  **Alt ,** / **Alt .** move the centre line in every window at once. The editor
  closes with its window.
- **A status line** for Claude Code: `user@host  cwd  branch*` on the left, model,
  context and usage bars on the right. Warm, a render costs one process.
- **Notifications.** When an instance you are not looking at finishes or asks for
  permission, iTerm2 posts a macOS banner. Nothing is posted for the pane in front
  of you.
- **Tab labels.** Each Claude window is renamed `<repo>: <topic>`, the topic being
  the start of the session's first prompt.
- **One palette, Catppuccin Mocha**, shared by tmux, fzf, delta, the status line and a
  Claude Code TUI theme ([docs/theme.md](docs/theme.md)).

## Requirements

- An Apple Silicon Mac with Homebrew at `/opt/homebrew`. Every script's shebang is
  `#!/opt/homebrew/bin/bash` (bash 5; macOS ships 3.2), and `install.sh` stops if
  that is not where brew bash lives.
- iTerm2 and Claude Code.
- `brew install bash tmux fzf jq coreutils git-delta neovim ripgrep fd` and
  `brew install --cask font-caskaydia-cove-nerd-font`. `coreutils` provides
  `gtimeout` and `gstat`, which the scripts use in place of `timeout` and `stat`.
- The tests also use `expect`, `perl` and `python3`, which ship with macOS.
- In iTerm2 (MANUAL-TEST.md Round 0 has the full list):
  - Profiles → Keys → Left Option key: **Esc+**. Without it no Alt key reaches tmux.
  - Profiles → General → Command: `<repo>/iterm/cockpit-window.sh`. It creates or
    attaches the `claude` session, and gives a second window a plain shell.
  - General → Selection → *Applications in terminal may access clipboard*, for
    copying through OSC 52.
  - Do **not** turn on tmux integration (`tmux -CC`); it has no status bar and no
    popups.

## Install

```bash
git clone <this repo> ~/projects/claude-cockpit
cd ~/projects/claude-cockpit
./install.sh
bash tests/preflight.sh
```

`install.sh` creates five symlinks into the repo, plus `~/.claude/status`:

| Live path | Repo path |
|---|---|
| `~/.config/tmux/tmux.conf` | `tmux/tmux.conf` |
| `~/.claude/hooks` | `claude/hooks` |
| `~/.claude/settings.json` | `claude/settings.json` |
| `~/.claude/themes` | `claude/themes` |
| `~/.claude/statusline-command.sh` | `claude/statusline-command.sh` |

So the repo is the live system: an edit here takes effect on the next keypress or
hook, and `git checkout` is the undo. The script is idempotent. It refuses to replace
a real file or directory at any of those paths (move it aside, say to
`<path>.pre-cockpit`, and re-run), and repoints a symlink that is not its own only
with `--force`. It links nothing into `~/.config/nvim`, which stays your own config
(decision 6).

tmux uses the XDG path because, with both present, `~/.config/tmux/tmux.conf` beats
`~/.tmux.conf`. After changing `tmux.conf`, reload with `Alt Space r`.

**Rolling back** is in [MANUAL-TEST.md](MANUAL-TEST.md), *Rolling back*: remove the
links and move the `.pre-cockpit` files back.

## Keys

Alt is Option sent as `Esc+`. Nothing is bound on Ctrl, which belongs to the
applications.

| Key | Does |
|---|---|
| Alt h / l | focus the pane left / right; past the last pane, the previous / next window |
| Alt j / k | focus the pane below / above |
| Alt a | jump to a Claude instance |
| Alt s | start Claude in a repo |
| Alt / | every key with its hint; Enter presses it |
| Alt d | review changed files (press again, or Esc, to close) |
| Alt v / Alt V | Live-DOM HTML & SVG artifact viewer / artifact picker |
| Alt e | this window's editor, and back |
| Alt , / Alt . | move the centre line left / right, in every window |
| Alt Space | the prefix |

After the prefix: `c` new window in this directory, `"` and `%` split, `x` kill the
pane, `z` zoom, `,` rename the window, `Tab` or `]` next window, `[` previous, `s`
copy mode (vi keys; `y` copies through OSC 52), `d` detach, `Q` kill the server, `r`
reload `tmux.conf`, and `n` a resize mode where `hjkl` or the arrows repeat until
`Esc`.

Inside a picker: it opens in normal mode, where `j`/`k` move; `i` or `/` starts
filtering and `Esc` stops; a second `Esc` closes. `ctrl-r` reloads. In Alt d, `Tab`
marks a file, `ctrl-a` marks all and Enter opens the marks.

Alt Up and Alt Down are left unbound, because Claude Code uses them.

## How it works

```
Claude Code hooks (claude/settings.json)
  │
  ├─ every event ────────► sessions/claude-record-state.sh ──► ~/.claude/status/<session-id>
  │                          │                                   state|epoch|pane|cwd
  │                          ├─ done, permission ► claude-notify.sh    (iTerm2 banner)
  │                          └─ first prompt ────► claude-tab-label.sh (window name)
  ├─ MessageDisplay ─────► claude-heartbeat.sh ──► status/hb/<pane>
  ├─ Stop ───────────────► claude-turn-ended.sh ─► status/turn-ended-<window>
  └─ every event ────────► claude-fleet-bar.sh  ─► status/.rendered
                             reads state files, heartbeats, the live pane list
                                                          │
tmux status-right:  #(cat ~/.claude/status/.rendered)  ◄──┘   every 5s
```

- **State.** Each hook records the session's state (`idle`, `running`, `permission`,
  `done`) in one file per session. `claude-fleet-bar.sh` is the only writer of
  `.rendered`, and tmux only `cat`s it. A turn interrupted with Esc fires no `Stop`
  hook, so a `running` whose heartbeat has gone stale is checked against the pane's
  screen and demoted if no spinner shows. The screen may only demote, never promote
  ([docs/macos-traps.md](docs/macos-traps.md), *The working marker*).
- **Pickers.** tmux opens a `display-popup` running a script in `claude/hooks/pickers/`.
  The popup does not pass the pane it was opened over, so
  `lib/claude-resolve-pane.sh` asks the tmux client instead. Instance rows come from
  `sessions/claude-instance-rows.sh`.
- **Review.** `review/claude-diff-popup.sh` measures Claude's pane and opens a popup
  of exactly that size, running `claude-diff-picker.sh`; previews are delta, cached
  per file.
- **Editor.** `editor/claude-editor-toggle.sh` builds a pane running
  `nvim --listen <socket>`; the socket and the pane's role are tmux pane options, so
  they disappear with the pane. Files are sent with `nvim --remote-expr` to the module
  in `nvim/lua/claude/init.lua`, which is injected with `--cmd package.preload`
  rather than installed, so any Neovim config works.
- **Status line.** One `jq` per render reads the payload. The branch comes from
  `.git/HEAD` with shell builtins; only the dirty marker runs `git`, cached for 3s.

Hooks fire often, so the scripts keep to a few rules: every external call has a
timeout, locks exit rather than wait, hot paths read files rather than start
processes, and no `PreToolUse` or `PostToolUse` hook is ever registered, because
those fire on every tool call. `CLAUDE.md` has the full list, and
`claude/hooks/SPEC.md` is the map of every script's contract.

## Layout

```
claude/
  settings.json            Claude Code settings: the hooks, the status line, the theme, env
  statusline-command.sh    the status line
  themes/                  Catppuccin Mocha for Claude Code's TUI
  hooks/                   everything tmux and the hooks run; SPEC.md in each folder
    lib/                   sourced only: paths, locale, palette, state reader, lock, pane resolver
    sessions/              the hooks: state, heartbeat, fleet bar, notifications, tab labels
    pickers/               Alt a, Alt s, Alt / and the startup dashboard
    review/                Alt d
    artifacts/             Alt v and Alt V: Live-DOM HTML & SVG viewer; the artifact archive
    editor/                Alt e, Alt , and Alt .
tmux/tmux.conf             the tmux layer: options, bar, bindings
webview/                   claude-webview.swift, the native WKWebView host
iterm/cockpit-window.sh    the iTerm2 profile command
nvim/lua/claude/           init.lua, the editor's RPC module; cockpit.lua, opt-in keymaps
nvim/extras/dashboard/     an opt-in dashboard header for LazyVim
install.sh                 makes the symlinks
tests/                     preflight, the suites, the mutation rig, doctor
docs/                      decisions, macOS traps, theme, status, history
MANUAL-TEST.md             the checks that need a person at the keyboard
CLAUDE.md                  rules for anyone (or any agent) editing the repo
```

## Tests

```bash
bash tests/preflight.sh       # everything checkable without a person; several minutes
bash tests/mutation-test.sh   # breaks each check's subject in a scratch copy
bash tests/doctor.sh          # live state at a glance; -w redraws every 2s
```

Preflight checks the tools and versions, the iTerm2 profile command, that every
script parses, the tmux config, the palette, the hooks' rules, and then runs the five
suites (`hooks`, `pickers`, `editor`, `review`, `statusline-notify-label`). Two of
those attach a real tmux client through `expect` and press real keys
(`tests/attach-client.exp`, `tests/press-keys.exp`). Each suite runs on a scratch
tmux server or a copy of the tree, so none of them touches the live system.

The mutation rig proves the checks can fail, and `tests/BROKEN-ON-PURPOSE.md` records
every check being broken on purpose. `doctor.sh` is for when something looks wrong:
it separates "this is broken" from "this state is stale". `MANUAL-TEST.md` holds what
only a person can check, such as whether a banner appears or a width reads well.

## Documentation

- [docs/decisions.md](docs/decisions.md): the numbered decisions; code comments
  cite them by number.
- [docs/macos-traps.md](docs/macos-traps.md): facts measured on this Mac that the
  design rests on.
- [docs/theme.md](docs/theme.md): the palette and the iTerm2 colour table.
- [docs/status.md](docs/status.md): what is built, what is open, and what is
  closed.
- [docs/history/](docs/history/): the original handoff, the build phases and the
  2026-11 renames.

## Companion repo

The window manager, hotkeys, menu bar, window border and btop theme (yabai, skhd,
sketchybar, borders) were split out on 2026-11-29 into **mac-desktop-dotfiles**, with
its own installer and tests. It carries its own copy of the palette, and its
preflight compares the copy with this repo's `claude/hooks/lib/claude-theme.sh` when
both are installed. Neither repo needs the other to work.

## Licence

MIT; see [LICENSE](LICENSE).
