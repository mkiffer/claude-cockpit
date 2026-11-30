> **Copied into this repo on 2026-09-11. It is history, not instructions.** This is
> the specification Phases 0-5 were built from. It was written on the Windows machine
> before any of this existed, so where it disagrees with the code, the code is
> usually right, and `docs/macos-traps.md` (*Where the handoff was wrong*) says why.
> It describes a tab label taken from Claude Code's terminal title (that title does
> not reach tmux on 2.1.236), `pane-border-lines rounded` (not a valid value at any
> tmux version), and a `~/.tmux.conf` symlink (the XDG path wins on this machine).
> Read it for the reasoning and the shopping list, not as a checklist. Deliberate
> deviations are in `docs/decisions.md`, *Porting from Windows*. Script names here are
> the Windows ones and this repo's names before the 2026-11 renames
> (`docs/history/renames.md`).
>
> It lived only in the Windows repo and was unreadable from this machine for the
> whole of Phases 0-5, which is why several of its answers were re-derived by
> measurement here.

# Mac handoff — rebuild the Claude cockpit on macOS with iTerm2 and tmux

> Paste this into a fresh Claude Code (Opus) session on the Mac. It is written to stand on its
> own, but it describes scripts that live in the Windows repo, and you will need to read them.
> Get that repo onto the Mac first — see "Before you start".
>
> Written 2026-09-10 from the Windows repo at commit `839f1e7`. Versions there: zellij 0.45.1,
> Neovim 0.12.5, fzf 0.74.3, delta 0.19.2, jq 1.8.2, Claude Code 2.1.267.

---

I have a Windows terminal environment built around running several Claude Code instances at once
and being able to see, reach and review all of them. I want the same thing on my Mac. On Windows
it is Windows Terminal → Zellij → Claude Code, with a set of Alt-keyed helper panes driven by bash
scripts and Claude Code hooks. On the Mac it will be **iTerm2 → tmux → Claude Code**, same
scripts where they port, rewritten where they touch the multiplexer.

Two things about how I work, before anything else:

- **Tell me before fixing anything you find.** I would rather know than have it quietly corrected.
- **Measured, not assumed.** The Windows repo's culture is that every design claim carries the
  measurement that forced it, and every decision is pinned by a test that was then broken on
  purpose to prove it can fail. Carry that over. Where this document says "verify", that is a
  fact I expect to be true on the Mac but have not measured there.

---

## What you are building

```
iTerm2 (one window)  -->  tmux session "claude"
  CaskaydiaCove NF          |
  Tokyo Night Storm         +-- window "main"      the launcher: LIVE / RESUME / NEW
  Option key = Esc+         +-- window "edit"      ONE Neovim, run as a server, a tabpage per repo
                            +-- window "<alias>: <topic>"   a Claude pane + a permanent editor split
                            +-- window "<alias>: <topic>"   (one window per repo, labelled by topic)
                                 ^ tmux status bar: fleet summary = a single `cat` of a cache

Claude Code --hooks--> ~/.claude/status/<session_id>     state|epoch|pane|cwd
                              |
                              +--> claude-live-panes.sh    discovery: which panes hold a Claude
                              +--> claude-fleet-update.sh  renders the status-bar cache
                              +--> claude-git-refresh.sh   Stop hook: a per-window breadcrumb
```

The keys, all Alt-based (Option on the Mac, sent as Esc+):

| Key | Opens | Behaviour I want kept |
|---|---|---|
| `Alt a` | switcher (popup) | fzf list of every live Claude instance with a live preview of its screen; Enter jumps; a working instance shows `●`, arriving a beat after the list |
| `Alt s` | launcher (popup) | LIVE rows (jump), RESUME rows (one per repo *family*, Enter drills into that repo's conversations including git worktrees, Esc goes back up), NEW rows (start `claude` in a fresh window for that repo). Enter acts and the picker closes |
| `Alt d` | review (popup over Claude's side) | changed + untracked files with git status column, delta preview, `Tab` marks, `ctrl-a` marks all, Enter opens every marked file in **this window's** editor split in ONE RPC (cap 50), `ctrl-r` reloads, Esc closes, `Alt d` again closes |
| `Alt e` | editor | from the conversation: make sure this window has its editor split, push this repo into it, focus it. From inside the split: zoom the conversation so the editor goes off screen. On `main`: bring the `edit` window forward. Rebuilds the editor if `:qa` killed it |
| `Alt .` / `Alt ,` | centre line | move the Claude/editor divider right / left in **every** repo window at once, clamped so Claude keeps ≥110 content columns and the editor ≥60 |
| `Alt ?` | menu (popup) | every binding grouped Navigation / Toggles / Modes; Enter **runs** it |
| `Alt h/j/k/l` | — | pane focus; `h`/`l` cross to the previous/next window when no pane is left in that direction |
| `Alt Space` | prefix | everything else hangs off it: `c` new window, `x` close pane, `z` zoom, `,` rename, `tab`/`[` next/prev window, `s` scroll (copy-mode), `Q` quit, `d` detach |

The theme is **Tokyo Night Storm everywhere** — terminal palette, tmux, Neovim, all four fzf
pickers, delta, the Claude Code TUI theme and the Claude Code status line. One palette file is
the source of truth and the other carriers are kept in step by hand and by a test.

---

## Decisions already made — do not re-litigate

1. **tmux, not zellij.** Zellij is one `brew install` away and would make this a near-verbatim
   port, but I use tmux on this machine and I want the result to be tmux. The multiplexer layer
   is a rewrite; the rest ports. If, after Phase 1, tmux turns out to lack something the design
   genuinely needs, say so with the measurement and we will talk — but the default is tmux.

2. **On the Mac, the repo is the source of truth and the live paths are symlinks into it.** This
   REVERSES the Windows model. On Windows symlinks need admin, so the repo is a mirror that a
   sync script copies live files into, and half the traps in that repo's `CLAUDE.md` exist
   because of it ("editing the repo changes nothing", "stage by path after a sync"). On the Mac
   `ln -s` works, so: `~/.tmux.conf`, `~/.config/nvim`, `~/.claude/hooks`,
   `~/.claude/statusline-command.sh`, `~/.claude/themes` and `~/.claude/settings.json` all point
   into the repo. One `install.sh` creates the links. There is no sync script.

3. **Keep the architecture: hooks write, the bar reads.** The status bar is a `cat` of a cache
   file. The cache is written by Claude Code hooks — events, not a timer. `PreToolUse` and
   `PostToolUse` hooks are **not used**; `Stop` fires once per turn and is the trigger for
   anything per-turn. On Windows this was learned by crashing the machine twice (process-spawn
   pile-up under MSYS, where a process creation costs ~70ms). On macOS a fork+exec is ~1ms and
   the crash risk is essentially nil — but the design is still right: a PreToolUse hook fires on
   every tool call across every agent, and a status bar that computes is a status bar that
   drifts under load. Keep the five rules as hygiene, not as fear:
   atomic `mkdir` lock; the lock **exits** rather than queues; a timeout on every external call;
   hot consumers read a cache; bound the spawn *rate*, not just the work (a poll loop in a
   long-lived pane is a spawn rate; so is a render hook).

4. **One Neovim for the whole session, run as a server.** Every repo window's editor split is a
   `nvim --server <sock> --remote-ui` **view** onto it — shared buffers, tabpages, LSP clients
   and undo history, no second LazyVim boot. This is a Neovim design constraint, not a Windows
   one, and it has a measured consequence (see "Portable facts": the `min()` grid).

5. **Read-only review. No lazygit.** The review panel lists, previews and opens. It never stages,
   commits or pushes.

6. **Tabs (windows) label themselves** from Claude Code's own terminal title, as
   `<alias>: <slug>`, and **a window name is a display label, not identity**. Identity is the
   pane's cwd and the hook state file. `main` and `edit` are never renamed — they are targets.

7. **Alt-based keys, `Alt Space` prefix, Ctrl belongs to the applications.** Neovim's `Ctrl s`,
   `Ctrl h`, `Ctrl o`, `Ctrl b`; fzf's `Ctrl n`/`Ctrl p`. tmux only ever takes its prefix, so
   this is mostly free on tmux — but do not bind anything on Ctrl.

8. **Only the editor tiles. Every chooser floats** (tmux popups). A tiled pane that lives for
   seconds reflows the Claude TUI twice per press and halves a pane whose own diff panel needs
   110 columns. The review panel floats **over Claude's side of the window and stops at the
   centre line**, so the editor split stays readable beside it.

---

## Ask me these first

Do not guess these. Ask, then proceed.

1. **Where are my repos on the Mac?** On Windows it is `C:/Source Code` (one directory, one repo
   per subdirectory, plus git worktrees under `<repo>/.claude/worktrees/`). The launcher scans
   that root. `CLAUDE_REPO_ROOTS` in `claude-repos.sh` takes a `;`-separated list.
2. **Do I have .NET / C# work on this Mac?** If not, drop `configs/nvim/lua/plugins/csharp.lua`
   and `after/queries/c_sharp/` entirely. If yes, it needs `dotnet tool install --global
   roslyn-language-server --prerelease` and its `SOLUTION_PINS` table rewritten for Mac paths.
3. **Prefix: `Alt Space` (parity with Windows) or tmux's default `C-b`?** My instinct is
   `Alt Space`, but it is a taste call and it is my fingers.
4. **`Alt d` behaviour on Enter** — see the review-panel section for the one place where a tmux
   popup cannot do what a zellij float did. Two options; pick with me.
5. **Separate repo or a `mac/` directory in the Windows repo?** I lean separate (see "Repo
   layout"), because the Windows repo's root `CLAUDE.md` is loaded into every session and is
   full of Windows-only damage rules.

---

## Before you start

### Get the Windows repo onto the Mac

It has **no remote** — only a local `master`. I will either push it to a private remote and give
you the URL, or copy it over. Put it somewhere read-only-in-spirit, e.g.
`~/Source/TerminalSetup-windows/`. You read from it; you do not edit it.

**Read, in this order:**

1. `README.md` — all of it. Architecture, the five rules and the two crashes, the keys, the
   theme, the C# section (skip if no dotnet), and the **Windows gotchas list** at the foot. Much
   of that list is Windows-only, but each entry says *why*, and a third of them are portable
   facts wearing Windows clothes — I have pulled those out below.
2. `NEXT-SESSION.md` — the "Traps that have already cost time" section only. The rest is the
   open-items list for the Windows machine.
3. `configs/zellij/config.kdl` — the **comments above the keybinds**. That is where the reasoning
   for floats vs tiles, geometry, and the prefix lives.
4. `configs/zellij/layouts/claude.kdl` — the status bar, the `main` tab, the `edit` tab.
5. `claude/hooks/claude-lib.sh` then `claude-theme.sh`, `claude-fleet-update.sh`,
   `claude-live-panes.sh`, `claude-focused.sh`. Then each feature's scripts as you reach its phase.
6. `configs/nvim/lua/claude/init.lua` — the RPC entry point. Portable as-is.
7. `tests/preflight.sh` — skim the section banners to see what was pinned and how. The
   `tests/*-test.sh` rigs show the recording-stub pattern.

**Do not read `HandoffContext/`.** Every file there carries a ⛔ banner. It is history, some of it
written as orders to an agent whose work shipped weeks ago.

### Install

```bash
xcode-select --install                     # treesitter compiles parsers; needs a C compiler
brew install bash tmux neovim fzf git-delta jq ripgrep fd coreutils zoxide
brew install --cask font-caskaydia-cove-nerd-font
# Claude Code however you normally install it; note the version.
```

Requirements and why:

| Tool | Need | Why |
|---|---|---|
| bash | **≥ 5, from brew** | macOS ships bash 3.2. Every script uses `declare -A`, `mapfile`, `printf -v`, `${x,,}`, `${x^^}`, `printf '%(%s)T'`, `$EPOCHREALTIME`, `read -d ''`. None of that exists in 3.2. Point every shebang and every tmux/settings.json command at `$(brew --prefix)/bin/bash` **by absolute path** — hooks and tmux `#()` commands do not reliably inherit your shell's PATH |
| tmux | ≥ 3.3 | `display-popup` (3.2) with `-b`/`-s`/`-S`/`-T` (3.3), `popup-border-lines`, `pane-border-lines rounded`, pane user options (`set -p @x`) |
| neovim | ≥ 0.11 | `vim.o.winborder`; `--remote-ui` |
| fzf | ≥ 0.44 | `--with-shell`, `start:` event, `{+n}` |
| delta, jq | current | the diff preview; every hook parses JSON |
| coreutils | — | `gtimeout` (macOS has **no `timeout`**), `gstat` (BSD `stat` has no `-c`). See gotchas |

### iTerm2

- **Profiles → Keys → General → Left Option key: `Esc+`.** This is the single most important
  setting. Without it `Option-a` types `å` and nothing here works. (Right Option too, if you
  want both.)
- **Profiles → Keys → Key Mappings:** iTerm2's default profile maps `⌥←`/`⌥→` to send `ESC b` /
  `ESC f`. If you bind `Alt Left/Right` in tmux, remove those or they never arrive. The Windows
  config binds Alt-arrows to pane focus, but see "Portable facts" — Claude Code wants
  `Alt Up/Down` itself, and `Alt h/j/k/l` cover the same ground. My recommendation: do not bind
  Alt-arrows at all.
- **Font:** CaskaydiaCove Nerd Font. Windows uses size 10; you will want ~12–13 on a Retina
  display.
- **Colours:** Tokyo Night Storm. `folke/tokyonight.nvim` ships `extras/iterm/tokyonight_storm.
  itermcolors`, but check its 16 ANSI values against the table in the Theme section below — the
  Windows scheme is the reference and the extras file may differ on the bright colours. The
  ANSI-16 table matters more than it looks: delta runs with `--syntax-theme ansi`, git's colours
  are ANSI, and so is anything a script paints with `\033[3Xm`. On Windows, defining this scheme
  brought all of those on-theme without touching a script.
- **Do NOT use iTerm2's tmux integration (`tmux -CC`).** It renders tmux windows as native tabs
  and panes: no status bar, no popups, none of this works. Run tmux normally inside one iTerm2
  window.
- Profile command: `$(brew --prefix)/bin/tmux new -A -s claude` with the working directory set
  to the repo root. `-A` attaches if the session exists.
- **General → Selection → "Applications in terminal may access clipboard"** on, and
  `set -s set-clipboard on` in tmux, so copy works through tmux via OSC 52.
- Report terminal type `xterm-256color`; tmux sets `default-terminal tmux-256color` with an RGB
  override.

### Verify on day one, before writing a line

These are the facts the whole port rests on. Each is a one-liner.

```bash
# 1. Alt reaches tmux as Meta. In a tmux pane:
tmux bind -n M-a display-message 'M-a arrived'      # then press Option-a
tmux bind -n M-Space display-message 'M-Space arrived'

# 2. What $TMUX_PANE is inside a popup. Everything about "which pane am I asking about"
#    depends on this being the pane the popup was opened over.
tmux display-popup -E 'echo "TMUX_PANE=$TMUX_PANE"; tmux display -p "active=#{pane_id}"; read'

# 3. Root-table bindings while a popup is open. I expect keys go to the popup and tmux
#    bindings do NOT fire, which is why the Alt d / Alt a "press again to close" toggles
#    have to live INSIDE fzf as `alt-d:abort`. Confirm.
tmux display-popup -E 'read'                          # then press Option-a; did the popup close?

# 4. Popup geometry from formats, for the review panel "over Claude's side":
tmux display-popup -E -x P -y 0 -w '#{pane_width}' -h '#{pane_height}' 'tput cols; tput lines; read'

# 5. How fast the pane list is. On Windows `list-panes --json` was ~500ms and half the
#    scripts exist to avoid calling it. If this is <20ms, two whole caches go away (below).
time tmux list-panes -a -F '#{pane_id} #{window_id} #{window_name} #{pane_current_path} #{pane_title}'

# 6. Process creation cost. On Windows ~70ms busy; it dictated everything.
time (for i in $(seq 100); do /bin/true; done)
```

Record the answers at the top of the Mac repo's README. They are the Mac equivalents of the
measurements that shaped the Windows design, and later decisions cite them.

---

## Zellij → tmux translation

Every `zellij action` the scripts use, and what replaces it. Counts are call sites in the
Windows hooks.

| zellij | calls | tmux | Notes |
|---|---|---|---|
| `list-panes --json` | 9 | `tmux list-panes -a -F '<fields>'` | Use `-F` with a tab-separated format, not JSON. Fields: `#{pane_id} #{window_id} #{window_name} #{pane_current_path} #{pane_current_command} #{pane_title} #{pane_active} #{window_active} #{pane_width} #{pane_height} #{@claude-role}`. **`#{pane_current_path}` updates live on macOS** (zellij's `.pane_cwd` was frozen at spawn) — but keep the hook state file's cwd as authoritative anyway; a shell's cwd is not always Claude's |
| `list-tabs -s` | 5 | `tmux list-windows -F '#{window_id} #{window_name} #{window_active}'` | |
| `list-clients` | 7 | `tmux list-clients -F '#{client_tty} #{session_name}'`; `tmux display -p '#{pane_id}'` for the active pane | "No client attached → stand down" stays: several scripts refuse to create panes nobody is looking at |
| `focus-pane-id N` | 11 | `tmux select-window -t %N \; select-pane -t %N` | a pane id is a valid window target; the first call switches window, the second focuses. Selecting a pane in a zoomed window unzooms it — same as zellij, and `Alt e`'s return trip relies on it |
| `dump-screen --pane-id N [--ansi]` | 4 | `tmux capture-pane -p -t %N [-e]` | `-e` keeps escapes for the switcher preview |
| `new-pane -d right --cwd P --no-focus -- cmd` | 8 | `tmux split-window -h -d -c P -t %N -l 40% 'cmd'` | **The zellij "float trap" does not exist here** — `split-window -t` targets a pane explicitly and a popup is not in the layout. `claude-split.sh`'s `_split_anchor` and "verify the id it printed" dance can go |
| `new-pane --floating …` (keybinds) | — | `tmux display-popup -E -b rounded -w 70% -h 70% -x C -y C 'cmd'` | `-E` closes on exit. Modal: keyboard is in the popup until it exits |
| `new-tab -n name -c path` | 4 | `tmux new-window -n name -c path` | then `tmux set -w automatic-rename off` on it |
| `write-chars "claude"` + `write 13` | 3 | `tmux send-keys -t %N 'claude' Enter` | target the pane explicitly; the launcher's `sleep 1` "let the shell settle" stays |
| `rename-tab --tab-id N` | 3 | `tmux rename-window -t @N 'name'` | |
| `close-pane -p N` | 3 | `tmux kill-pane -t %N` | |
| `resize increase/decrease left -p N` | 9 | `tmux resize-pane -t %N -x <cols>` | **Absolute.** zellij only steps, so `claude-divider.sh` has a reconcile loop that reads widths back and steps toward a target. On tmux the whole of `div_apply` is one `resize-pane -x` per view |
| `toggle-fullscreen` | 1 | `tmux resize-pane -Z -t %N` | |
| `move-tab left --tab-id N` | 1 | `tmux move-window -t 1 -s @N` / `swap-window` | the `edit` window lives at index 1, after `main` |
| `go-to-tab-name main` | 1 | `tmux select-window -t main` | |
| `focus-last-pane` | 1 | `tmux last-pane` | |
| `hide-floating-panes`, `change-floating-pane-coordinates`, `show-floating-panes`, `are-floating-panes-visible` | 3 | — | **Gone.** These exist because a zellij float's visibility is per-tab state that survives leaving the tab. A tmux popup is modal and exits |
| helper marker files (`~/.claude/status/helpers/<pane>`) | — | `tmux set -p -t %N @claude-role <name>`; read as `#{@claude-role}` | **Pane user options replace every marker file.** A marker keyed by pane id had a whole stale-marker failure mode (pane ids restart per session; a leaked marker names somebody else's pane). An option dies with its pane. The editor: `@claude-role=editor`; a view: `@claude-role=editor-view`; a Claude pane could carry `@claude-session=<sid>` written by the SessionStart hook |
| `$ZELLIJ_PANE_ID` (bare integer) | — | `$TMUX_PANE` (`%12`) | keep the `%` — tmux commands take it directly. The Windows code strips a `terminal_` prefix in places; drop all of that |
| `$ZELLIJ_SESSION_NAME` | — | `tmux display -p '#S'` or `${TMUX##*,}` | markers were session-tagged because pane ids restart per session. tmux pane ids are unique for the life of the *server*, so most session tagging can go too |

Status-bar markup: **zjstatus copied tmux's syntax.** `#[fg=#7aa2f7,bold]●1#[default]` is exactly
what tmux's `status-right` expects, so the `.rendered` cache drops straight in:

```tmux
set -g status-interval 5
set -g status-right '#(cat ~/.claude/status/.rendered)'
set -g status-right-length 60
```

tmux runs `#()` via `sh -c`, so that is two spawns every 5 seconds. On the Mac that is nothing.
It still must never be the updater itself.

### What simplifies (measure before deleting)

Half of `claude-lib.sh` and most of the complexity in the pickers exists to avoid a ~500ms
`list-panes`. If verification step 5 says `tmux list-panes -a -F` is a few milliseconds:

- **`.pane-tabs` (the pane→window map) goes.** Ask tmux.
- **`.instances` probably goes.** `claude-instance-rows.sh` can call `claude-live-panes.sh` live
  on every `Alt a`/`Alt s`. Keep the `--no-scrape` first draw + `start:reload` second phase — the
  `capture-pane` per instance for the working marker is still per-pane work worth deferring.
- **`.ctrl-bytes` goes.** It cached five control characters because `awk` cost 30ms. Write
  `$'\t'` and `$'\033'` like a normal person; there is no tool-boundary backslash problem on a
  file you edit in place.
- **The "sourced, not run" contortions** (`. script` inside `$(…)`, functions defined-when-sourced
  with `BASH_SOURCE` guards, one shared pane list across five sourced files) were there to save
  bash start-ups at 70–100ms each. Keep the ones that make the code clearer; drop the ones that
  only saved a fork.
- **The render cache in `claude-diff-preview.sh`** — measure a delta render first. Probably keep;
  it is small and correct.
- **Keep `.resume-titles`.** One `grep -m1 -H` over forty session files plus a `jq` is real work
  on any OS, and a title never changes once written.
- **Keep `.rendered`.** The bar must be a `cat`.
- **Keep the `git-refresh-<window>` breadcrumb** the Stop hook writes. `doctor.sh` reports it as
  "last turn end", which is how you tell a hook fired at all. It costs nothing.
- **Keep `edit-origin`, `divider`, `markers/viewed-*`, `markers/notify-*`.**
- **`edit-pipe` → `edit-sock`** (the Unix socket path nvim actually bound). **`edit-pane` and
  `edit-view-<tab>` → pane options.**
- **`panel-<tab>` goes** with the floating layer.

---

## What falls away on macOS — do not port

- Everything in PowerShell: `claude-status.ps1` (becomes a 20-line bash script),
  `claude-notify.ps1`, `claude-notify-clear.ps1`, `claude-is-foreground.ps1`,
  `setup-relay-mainuser.ps1`, `load-user-fonts.ps1`, `desktopScript/`, the PS profile.
- **The toast relay.** It exists because on Windows Claude Code runs as a sandboxed second user
  nested in the main user's RDP session and cannot raise notifications. On the Mac,
  `osascript -e 'display notification "…" with title "…"'` from the hook does it directly.
  The "suppress while I am looking at the terminal" check becomes
  `osascript -e 'tell application "System Events" to name of first application process whose frontmost is true'`
  (expect `iTerm2`; the first run prompts for Automation permission). Claude Code also has a
  built-in `preferredNotifChannel: iterm2` setting that uses OSC 9 — try it, but I expect tmux
  not to forward it; the hook is the reliable path.
- `sync-configs.ps1` and the whole mirror model — see decision 2.
- `MSYS_NO_PATHCONV`, `MSYS2_ARG_CONV_EXCL`, `cygpath`, `PROGRA~1` 8.3 paths, `scoop/shims` on
  PATH, `bin/bash.exe` vs `usr/bin/bash.exe`, `.exe` anywhere, `C:/` ↔ `/c/` conversions,
  `${var//$CR/}` CR-stripping after every `jq` (jq on Windows emits CRLF; on Mac it does not).
- **The NO-BACKSLASH rule** on `claude-lib.sh` and `claude-tab-label.sh`, and every runtime-built
  control character. Those exist because files were being written through a tool boundary that
  collapsed one level of escaping. Edit files in place; write normal bash.
- The `windows.lua` Neovim plugin spec (zig as the treesitter compiler; mason `PATH = "append"`).
- The `default_shell` block in `config.kdl` — tmux uses `$SHELL`. Keep your zsh for interactive
  panes; the hook scripts are bash by shebang.
- `session_serialization false` — tmux has no resurrection unless you install a plugin. Do not.
- The Windows Terminal `Alt+Space` → `ESC space` passthrough action. iTerm2's Esc+ does the job.
- `Alt f` (zellij's floating-pane toggle) has no equivalent and nothing needs it.

---

## Portable facts that look Windows-shaped but are not

Each of these cost a session on Windows. None of them is about Windows.

- **Neovim draws ONE grid, sized to the `min()` width and `min()` height of every attached UI,
  and the shrink is sticky.** Measured against a live server: a 198×38 host beside a 98×28
  `--remote-ui` view gave a 98×28 grid, `nvim_list_uis()` reported *both* at 98×28, widening the
  view to 248 gave 198×28 (so `min()` per dimension, not last-attach-wins), closing the narrow
  view re-raised nothing, and two equal-sized views produced byte-identical screen dumps. Three
  consequences: the views are **mirrors** (a split cannot show a different repo from another
  split, which is why `Alt e` pushes the repo in over RPC every time); a narrow view drags every
  other view down; and so the centre line is **global**, one stored target, every view resized
  together. Also: the `edit` window's own nvim UI (channel 1) is alone in its window and never
  gets a resize event from a split resize, so once clamped it caps the grid however wide the
  splits get. The fix is to give it a sibling for a moment (`split-window -d` then `kill-pane`)
  on every divider press. And **orphaned 80×24 UIs**: a `--remote-ui` that never received a
  resize keeps nvim's default and pins the grid; evict with `chanclose()`, never channel 1.
- **`nvim --server … --remote-expr` exits 2 for a dead socket AND for an expression error.** The
  exit status cannot tell "no editor" from "your Lua threw". So the pane lookup — not the
  socket — is the creation gate for the editor, and `lua/claude/init.lua` pcalls everything and
  never raises. Also: pass `--headless` or the client boots a whole TUI it then discards
  (1217ms vs 129ms on Windows; the ratio will hold).
- **`vim.cmd({ cmd = "drop", args = { path } })` does not escape a space.** Use
  `vim.fn.fnameescape`. `:tcd` survives the same mistake because it takes the rest of the line,
  which makes the bug look intermittent.
- **`bufadd`, not `bufload`, for the multi-file open.** Fifty files off one keypress must not
  attach fifty LSP clients.
- **Claude Code's `Stop` hook does NOT fire on an interrupt (Esc).** A state file saying
  `running` may be an hour old. The working marker is read off the screen because of this.
- **The working marker.** Claude Code's spinner row currently prints
  `· Concocting… (8s · ↓ 293 tokens · thought for 1s)`; a finished row prints
  `✻ Cooked for 18s · done 8:24 AM`; an interrupted one `⎿  Interrupted · What should Claude do
  instead?`. The regex that matches the first and neither of the others is
  `… [(][0-9][0-9hm ]*s[ )]|attempt [0-9]+ · esc to interrupt`. The `h` is because the elapsed
  formatter goes `Ns` → `Nm Ns` → `Nh Nm Ns`. **This is a Claude Code TUI fact and changes with
  versions**: it was `esc to interrupt` until 2.1.259. Re-verify against whatever version is on
  the Mac by capturing a pane mid-turn. Two copies exist (`claude-lib.sh`,
  `claude-fleet-update.sh`, the latter deliberately sourcing nothing); preflight asserts they
  agree and both match the fixture lines.
- **The tab label comes from Claude Code's terminal title, resolved in the binary as
  `sessionTitle ?? aiSessionTitle ?? agentTitle ?? haikuTitle ?? "Claude Code"`.** `/rename`
  sets the first, so it outranks the live topic with no logic on our side. The title carries an
  animated status glyph on the front; strip everything up to the first ASCII alphanumeric before
  comparing, or "it changed" is true on every hook event and the rename fires on every hook
  event. Own window only, only on change, never `main`/`edit`, never when two Claude panes share
  a window. `"Claude Code"` and `"claude"` are sentinels — refuse to write them. Look for
  answers in the Claude Code binary before writing them (`strings` it; the settings schema is
  greppable by its `.describe(` help text).
- **Claude Code's `SessionEnd` hooks get 1500ms total** (`SESSION_END_HOOK_TIMEOUT_MS_DEFAULT`
  in the binary; every other event gets 60000). A full fleet refresh was cancelled on every exit.
  The `--session-end` path drops the instance's own row from the cache and re-renders without
  asking tmux anything.
- **Claude Code's own `/diff` panel needs 110 columns in the Claude pane** and takes
  `min(45%, 90, cols − 70)` of them. That is the divider's floor, and why the review panel floats
  rather than tiles as a third pane.
- **Claude Code uses `Alt Up`/`Alt Down`** (2.1.260's diff-panel file list; it survives on
  Windows only because it carries `ctrl+↑/↓` too). Anything bound at the multiplexer on those
  keys is dead inside Claude Code. Check `~/.claude/keybindings.json` against `tmux.conf`.
- **A conversation belongs to a cwd, not a repo.** Claude Code keys `~/.claude/projects/` by the
  encoded cwd (every non-alphanumeric character → `-`: `/Users/m/Source/foo` →
  `-Users-m-Source-foo`). A session started in a git worktree lives in its own directory and
  `claude --resume` from the main repo never lists it. That is why RESUME is two levels grouped
  by repo *family*, why `claude-repos.sh` emits a third "owner" column for worktrees, and why it
  tests `-e .git` not `-d .git` — **a worktree's `.git` is a file**. A conversation's title is
  its first `"type":"user"` message and never changes.
- **`git status --porcelain` quotes any path containing a space.** Use `-z` and
  `read -r -d ''`. And `git diff HEAD` cannot see an untracked file at all, which is why the list
  is `git status --porcelain=v1 -uall --no-renames -z` and the preview does `git diff --no-index
  /dev/null <path>` for `??` rows.
- **fzf hides its preview below a minimum width rather than shrinking it.** Every picker needs a
  breakpoint layout: `right:65%,<80(up:70%),border-left`. Otherwise a narrow pane reads as "the
  diff is blank".
- **fzf's `start:reload(cmd)` draws the stdin list FIRST and replaces it when `cmd` finishes.**
  That is the two-phase shape: rows at once, the screen scrape a beat later. One bounded spawn
  per draw.
- **fzf's `{+2}` expands to field 2 of every marked row, each single-quoted, and falls back to
  the cursor row when nothing is marked.** So single-file and multi-file Enter are one code path.
  `clear-selection` explicitly after `execute-silent`, or stale marks re-open files on the next
  Enter. `--multi` belongs to the review picker only.
- **fzf substitutes `{1}` single-quoted already** — wrapping it in double quotes too hands git a
  path with quotes in it and the preview renders blank at every width.
- **Every fzf preview runs in `$SHELL -c`.** Your login shell is zsh and the previews `.`-source
  bash scripts with arrays. Pass `--with-shell "$(brew --prefix)/bin/bash -c"` on every picker.
  (On Windows this flag existed for a different reason; the flag stays, the reason changes.)
- **fzf kills a preview whose row the cursor has left, but the git/delta children may finish
  anyway.** Every render writes its own file and seals it with a sentinel line; a reader takes
  the first sealed, fresh file. (On Windows the kill did not reach children at all; on Mac it
  usually will. The sentinel is still correct.)
- **delta 0.19 does not wrap in unified mode at any `--width`.** The terminal wraps instead,
  across the line-number gutter. `--max-line-length=$((w − 9))` truncates with `→`; the 9 was
  measured. `--hunk-header-decoration-style=none` because the hunk rule ignores `--width`.
- **`bash`'s `-nt` compares whole seconds** — fine as a cache validator (a same-second change
  reads as "not newer" and forces a re-render, a false miss), wrong as a change detector.
- **`read` returns 1 at EOF having assigned the value.** Files written with `printf '%s'` and no
  trailing newline made `read x < f || continue` skip every marker. Check the value, not the
  status. (On the Mac, just write trailing newlines and this goes away.)
- **Bash has one EXIT trap.** Scripts that are sourced into a caller holding a lock must register
  with a shared cleanup list, not install their own `trap … EXIT`. `exec` skips the trap and
  leaks the lock.
- **The empty-state contract for every picker:** "any key refreshes, Esc or q closes." It used
  to be three different behaviours across three pickers.

---

## Build order

Each phase ends with something I can use, and with its decisions pinned in `tests/preflight.sh`.
Read the Windows scripts named in each phase before writing the Mac ones; the comments carry the
reasoning and most of it is not repeated here.

### Phase 0 — base

`tmux.conf`, theme, prefix, focus keys, borders. Nothing Claude-specific yet.

```tmux
set -g default-terminal "tmux-256color"
set -as terminal-features ",xterm-256color:RGB"
set -sg escape-time 10          # or every ESC-prefixed Alt key and every Esc in nvim lags
set -g focus-events on
set -g mouse on
set -s set-clipboard on
set -g base-index 1
set -g renumber-windows on
set -g allow-rename off
set -g automatic-rename off      # window names are ours
set -g status-interval 5
set -g status-justify centre
# theme -- every hex from claude-theme.sh
set -g status-style 'bg=#1f2335,fg=#c0caf5'
set -g status-left '#[fg=#7aa2f7,bold] #S '
set -g window-status-format '#[fg=#565f89] #W '
set -g window-status-current-format '#[fg=#c0caf5,bg=#364a82,bold] #W '
set -g status-right '#(cat ~/.claude/status/.rendered)'
set -g status-right-length 60
set -g pane-border-lines rounded
set -g pane-border-style 'fg=#414868'
set -g pane-active-border-style 'fg=#7aa2f7'
set -g popup-border-lines rounded
set -g popup-border-style 'fg=#7aa2f7'
set -g message-style 'bg=#292e42,fg=#c0caf5'
# prefix (ask me: M-Space or C-b)
unbind C-b
set -g prefix M-Space
bind M-Space send-prefix
# focus: hjkl, crossing windows at the edge like zellij's MoveFocusOrTab
bind -n M-h if -F '#{pane_at_left}'   'previous-window' 'select-pane -L'
bind -n M-l if -F '#{pane_at_right}'  'next-window'     'select-pane -R'
bind -n M-j select-pane -D
bind -n M-k select-pane -U
```

Then the prefix table (`c` new-window, `x` kill-pane with confirm, `z` resize-pane -Z, `,`
rename, `Tab`/`]` next, `[` previous, `s` copy-mode, `d` detach, `Q` confirm kill-server,
`"`/`%` splits, `n` a resize table). `Alt +`/`-`/`=` as ordinary focused-pane resize — **left
alone on purpose**; the review panel needs them and a global key would take that away.

Pin: `tmux -f tmux.conf -L preflight start-server \; kill-server` parses clean; the theme hexes
in the conf match `claude-theme.sh`; no `bind -n C-*` anywhere; `status-right` mentions `cat`
and no `bash`.

### Phase 1 — hooks and the fleet bar

Read: `claude/settings.json`, `claude-status.ps1`, `claude-fleet-update.sh`,
`claude-live-panes.sh`, `claude-lib.sh` (the lock and the working regex).

**`claude-status.sh`** replaces the PowerShell. Reads the hook JSON on stdin, writes
`~/.claude/status/<session_id>` as `state|epoch|$TMUX_PANE|cwd` via temp-and-rename, deletes it
on `clear`. States: `idle` (SessionStart), `running` (UserPromptSubmit), `permission`
(Notification/permission_prompt), `done` (Notification/idle_prompt and Stop), `clear`
(SessionEnd). On `done`/`permission` it hands off to the notifier; on `idle`/`running`/`clear` it
retracts a standing notification and drops the `viewed` marker.

**`settings.json`** hooks, absolute paths, brew bash:

| Event | Hooks |
|---|---|
| `SessionStart` | status `idle`; fleet `--refresh` |
| `UserPromptSubmit` | status `running`; fleet `--refresh` |
| `Notification` matcher `permission_prompt` | status `permission` |
| `Notification` matcher `idle_prompt` | status `done` |
| `Notification` (no matcher) | fleet `--refresh` |
| `Stop` | status `done`; `claude-git-refresh.sh` (breadcrumb only); fleet `--refresh` |
| `SessionEnd` | status `clear`; fleet `--session-end` |
| `PreToolUse` / `PostToolUse` | **absent. Preflight fails if they appear.** |

Also in settings.json: `"statusLine": {"type":"command","command":"~/.claude/statusline-command.sh"}`,
`"theme": "custom:tokyonight-storm"`. Copy the other keys I have (`effortLevel`, `tui`, etc.)
only if they make sense on the Mac.

**`claude-fleet-update.sh`** renders the bar. Contract: `●N` running (blue `#7aa2f7`),
`👀 N` idle-or-viewed (cyan `#7dcfff`), `✋name` per instance needing approval (orange
`#ff9e64`), `✅name` per done-not-yet-viewed instance, capped at 4 with `✅+N` (green
`#9ece6a`), `· claude idle` when nothing (`#565f89`). Names are the window labels, clipped to a
column budget (`FLEET_COLS=54`, min 6 per name — zjstatus's tab list *vanished* when the row
overflowed; tmux truncates, so this matters less, but keep the budget). "Viewed" means: the
instance is `done`, its pane is the active pane of the active window, and iTerm2 is frontmost.
Rate gate (`MIN_PERIOD=4`, skipped for `--refresh`), mkdir lock that exits, `timeout` on every
call, scrape cap 8, `--session-end` path that asks tmux nothing.

**`claude-live-panes.sh`** discovers instances: one row `<pane>\t<label>\t<cwd>` per live
Claude pane. Signals: a hook state file naming the pane (authoritative), the pane title looking
like Claude Code's. **Fix Windows finding 11 while you are here**: on Windows any title
containing "claude" counted, and a Git Bash shell in the home directory (`MINGW64:/c/Users/
mk_claude`) was mistaken for an instance. Require the state file, or the TUI's own title shape
(`✳ …` / `Claude Code`), not a substring. Exclude panes carrying `@claude-role`. The tab
reconcile (`claude-tab-label.sh`, portable as-is once the no-backslash contortions are
removed) runs here on the hook path.

Pin: the two working-regex copies agree and match the fixture rows; the bar command is a `cat`;
`--session-end` makes no tmux calls (recording stub); settings.json has no Pre/PostToolUse.

Done when: two Claude sessions in two windows, bar shows `👀 2`, prompt one → `●1 👀 1` within a
turn, let it finish → `✅ <label> 👀 1`, look at it → `👀 2`.

### Phase 2 — the pickers

Read: `claude-theme.sh`, `claude-switcher.sh`, `claude-instance-rows.sh`, `claude-launcher.sh`,
`claude-repos.sh`, `claude-launcher-preview.sh`, `claude-menu.sh`, `claude-helper-init.sh`
(to see what it did; most of it goes), `claude-focused.sh` (same).

**`claude-theme.sh`** is portable as-is: `CT_*` hexes, `ct_setfg`, `CLAUDE_FZF_OPTS` (reverse,
`--border=none`, pointer `▌`, marker `▐`, the colour map, `ctrl-/` toggle-preview, `ctrl-d`/
`ctrl-u` preview paging), `CLAUDE_FZF_PREVIEW='right:65%,<80(up:70%),border-left'`,
`ct_empty_state`. **zellij owned the outer frame; now tmux's popup border does.** Pickers still
draw no border of their own.

**The resolver question** — "which pane am I asking about, and what repo is it?" — was 380
lines on Windows because a helper pane was itself a pane and had to be stepped past. In a popup
it is (verify step 2) `$TMUX_PANE`, then the newest state file naming that pane for the cwd,
falling back to `#{pane_current_path}`. Write it small. Keep the `--client` shape (answer for
the attached client's active pane, exit non-zero when nobody is attached).

**Switcher (`Alt a`)**: `display-popup -E -w 70% -h 70%`. Rows `<pane>\t<emoji>  <project>
<window> <when>` from instance rows; preview `capture-pane -e -p -t {1}`; `start:reload` with the
scrape; Enter → select-window+select-pane, exit. `alt-a:abort` inside fzf so a second press
closes it. Empty state waits for a key, no timeout.

**Launcher (`Alt s`, and the `main` window's pane at startup)**: the same popup from `Alt s`; at
startup it *is* the `main` window's pane and Esc there drops to a shell (`exec $SHELL`) rather
than closing. Rows: `focus|<pane>` LIVE, `family|<repo>` RESUME top level (name, count, newest
title), `resume|<repo>|<sid>` in a drill, `back` in a drill, `new|<path>` NEW. Enter on `new` →
`new-window -n <basename> -c <path>` (a `~2` suffix if the name is taken — always create, never
navigate to an existing one; that was a bug), `send-keys 'claude' Enter`, then build the editor
split (Phase 3). `resume` → same with `claude --resume <sid>`. Title cache in `.resume-titles`,
rewritten from everything on disk not from the window on screen. `claude-repos.sh` scans the
roots I give you plus `<repo>/.claude/worktrees/*/`, `-e .git`, third column = owner for a
worktree. Seed the bar once on startup (`fleet-update --refresh &`).

**Menu (`Alt ?`)**: the key table in one heredoc, `kind|payload|group|keys|label`; `tmux`
rows run `tmux <payload>` after `last-pane`; `back` rows run a picker script in place. Drop the
`git-pane-auto` toggle row — that feature was removed on Windows on 2026-09-10 (the review pane
no longer opens itself at turn end; `Alt d` is the only way in).

Pin: both choosers exit after acting; `--no-scrape` first draw paired with `start:reload`; the
`--rows` child does not seed the bar or draw a picker; RESUME rows against a canned
`~/.claude/projects` fixture with a worktree in it.

### Phase 3 — the editor

Read: `claude-edit.sh`, `claude-open.sh`, `claude-edit-toggle.sh`, `claude-split.sh`,
`claude-edit-attach.sh`, `claude-divider.sh`, `configs/nvim/lua/claude/init.lua`, and the
README section "The editor is a split in every repo tab, and the centre line is global".

**`edit` window** (created by the launcher at session start, index 1): runs `claude-edit.sh`,
which is `nvim --listen ~/.claude/status/edit.sock [files…]` with the pane tagged
`@claude-role=editor` and the socket path recorded in `edit-sock`. **Unix sockets: a stale
socket file after a crash makes `--listen` fail with "address already in use"** (Windows named
pipes had the same failure for a different reason). Before listening: if the file exists and
`nvim --headless --server <sock> --remote-expr 1` fails, remove it. If it succeeds, something
holds it — take a private name and record it, do not evict.

**`lua/claude/init.lua`** — `require('claude').open(repo, files, note)`: find the tabpage whose
`:tcd` is `repo` or claim a free one (dashboard / empty), `tcd`, `bufadd` every file in order,
`drop` the first, `stopinsert`, notify `note`. Portable as written. Keep `checker.enabled=false`
in `lazy.lua` (it forks `git fetch` per plugin on a timer inside a pane that lives all day).

**`claude-open.sh [--origin %N] [--pane %N] <repo> [file…]`** — the single entry to the
editor. Find the editor pane by `@claude-role`; with no `--pane`, **prefer an `editor-view` in
the origin's own window**, fall back to the `edit` window (Enter in the review picker used to
walk you to another window while the file was already on screen beside you — that was the
sharpest regression the split introduced). Record `edit-origin`. One `nvim --headless --server
<sock> --remote-expr "v:lua.require('claude').open('<repo>', ['f1','f2'], '<note>')"` for all
files (cap 50; the note says what was dropped). Focus. If there is no editor and a client is
attached: `new-window -n edit -c <repo> claude-edit.sh <repo> <files…>`, move it to index 1.
mkdir lock that exits.

**`claude-split.sh`** — ensure this window has an editor split: `split-window -h -d -c <repo>
-t <conversation pane> -l <cols>` running `claude-edit-attach.sh`, tag it `editor-view`, then
put it on the stored divider target. Refuses `main`, `edit`, no client attached, and **no
`edit` window** (a view onto a dead socket used to skip the creation gate and make the editor
unrebuildable). **`claude-edit-attach.sh`** is `nvim --server <sock> --remote-ui`, retried once
a second for 20s while the server boots, then a shell with a message telling you to `exit` it
and press `Alt e`.

**`Alt e`** (`claude-edit-toggle.sh`, run via `display-popup` or `run-shell -b`): in the `edit`
window → go back to `edit-origin`'s pane, or its window, or `main`. In a view → `resize-pane -Z`
the conversation (zoom, not close: a closed view would drag every other view's width down via
`min()`, and `select-pane` lifts the zoom for free on the way back). Elsewhere → resolve repo
(`git rev-parse --show-toplevel` on the cwd), `claude_split`, `claude_open --pane <view>
<repo>`; if the split refused for want of an editor, `claude_open` rebuilds it and then the
split is built by window id and focused.

**`Alt .` / `Alt ,`** (`claude-divider.sh right|left|apply`): stored Claude percentage in
`~/.claude/status/divider`, default 60, step 5, clamped from the live window width so Claude
keeps ≥110 content columns and the editor ≥60. `apply` = for every `editor-view` pane,
`resize-pane -t %N -x <want>` (absolute — the Windows reconcile loop goes away). Then the
edit-window nudge, unconditionally (split + kill), unless no window has a view. Lock that exits.
**The key points the way the line moves**: `,` is `<`, `.` is `>`. The actions are named
`left`/`right`, not "wider"/"narrower" — that ambiguity cost a real bug.

Pin: the view is a view (two UIs on the server after attach, `nvim_list_uis()`); the divider
against a recording stub asserts which panes were resized and that one already on target was
not touched; `Alt e` focuses before it zooms (order matters — zoom acts on the client's focused
pane); Enter's lookup prefers the origin window's view down both the fast and slow paths;
`claude_split` refuses with no editor and the rebuild then builds one.

### Phase 4 — the review panel

Read: `claude-diff.sh`, `claude-diff-preview.sh`, `claude-changed-files.sh`, and the README
sections "Read-only diff review" and the `Alt d` row under "Keys".

`display-popup -E -x P -y 0 -w '#{pane_width}' -h '#{pane_height}'` (verify step 4) — over
Claude's side, stopping at the centre line, editor visible beside it. Rows `XY\tpath` from
`claude-changed-files.sh` (`git status --porcelain=v1 -uall --no-renames -z`, tracked first
then untracked). `--multi`, `--delimiter=$'\t' --with-nth=1.. --nth=2 --tabstop=4`,
`ctrl-a:toggle-all`, `ctrl-r:reload(…)+execute-silent(rm cache)+refresh-preview`. Preview
sourced into fzf's bash with `{1} {2}`: `??` → `git diff --no-index --color=always /dev/null
path`, else `git diff HEAD --color=always -- path`, piped to
`delta --paging=never --line-numbers --hunk-header-decoration-style=none --dark --syntax-theme ansi
--line-numbers-zero-style '#565f89' --line-numbers-left-style '#414868' --line-numbers-right-style
'#414868' --max-line-length=$((w-9)) --width=$w`. Per-picker render cache keyed on
width/status/path, sealed with a sentinel, removed on exit. Not-a-repo → an error screen, any
key closes. No changes → `ct_empty_state`.

**The one thing a popup cannot do.** On Windows, Enter opened the marked files in the split and
*hid* the float without killing it — a focus move takes the floating layer down — so `Alt d`
brought the same picker back with its diff intact, and the keyboard landed in the editor. A tmux
popup is modal and cannot be hidden, only closed. Two shapes; ask me:

- **(a) Enter opens and closes.** `enter:execute-silent(claude-open.sh <repo> {+2})+abort`, with
  `claude-open.sh` also `select-pane`-ing the view so that when the popup closes you are in the
  editor. `Alt d` re-opens a fresh picker (~0.3s; the render cache is per-picker so the first
  diff re-renders). This is the closest to the Windows *feel*.
- **(b) Enter opens and stays.** `enter:execute-silent(…)+clear-selection+reload(…)`; the file
  appears in the split beside the popup while you keep reviewing; Esc closes; `Alt e` to go and
  edit. Cheaper, and the diff is never lost — but you cannot type in the editor while the popup
  is up.

Either way: `alt-d:abort` inside fzf so `Alt d` closes it, `esc:abort`, and the popup must never
loop.

Pin: geometry by value; `--multi` here and nowhere else; the Enter binding carries `{+2}` and
`clear-selection`; the cap through the real argument path (`CLAUDE_OPEN_DRYRUN` prints the
expression without an editor); what actually lands in the editor against a canned fixture repo
(three files marked → three listed buffers in that order, first in the window).

### Phase 5 — labels, notifications, TUI theme, status line, shell

- **Tab labels** are already in Phase 1's `claude-live-panes.sh`. `tab-aliases` file:
  `alias path-component` per line, initials for anything unlisted, resolved deepest-first up
  the cwd (a session's cwd is not always a repo root). Cap 22 with an ellipsis.
- **Notifications**: `claude-notify.sh` from `claude-status.sh` on `done`/`permission`, deduped
  per session per state via `markers/notify-<sid>`, suppressed when iTerm2 is frontmost,
  `osascript display notification`. `claude-notify-clear.sh` is a no-op on macOS (there is no
  API to retract a notification) — keep the marker logic, drop the retraction.
- **Claude Code TUI theme**: `claude/themes/tokyonight-storm.json` is portable byte-for-byte.
  `/theme` in Claude Code only writes a stub; the 70-odd override keys were read out of the
  binary and bad keys are dropped silently. `settings.json` names it `custom:tokyonight-storm`.
- **Status line**: `claude/statusline-command.sh` is portable — one `jq`, builtins for the
  branch (walks up to `.git`, follows a worktree's `gitdir:` file), truecolor SGR copied from
  the palette. It carries **no fleet segment**, deliberately: the bar renders that, and two
  renderers on two clocks disagreed on screen.
- **Shell**: `.bashrc` here is Windows junk (MSBuild, MSYS vars). Take only `zoxide init` — and
  not `--cmd cd`, because every hook uses plain `cd`. Your zsh stays your zsh.
- **Neovim**: `options.lua` (`winborder = "rounded"`, wrap, relativenumber, undofile),
  `keymaps.lua` (`;` → `:`; `[e`/`]e` move-line because `Alt j/k` belong to the multiplexer),
  `flash.lua` (the `:` half of the swap — flash owns `f/t/;/,` and a plain mapping silently does
  nothing), `colorscheme.lua` (tokyonight storm, floats `normal`), `ui.lua` (noice
  `lsp_doc_border`), `dashboard.lua` (the IDE header — every line padded to 19 columns, do not
  strip trailing spaces). Drop `windows.lua`. `csharp.lua` per your answer to question 2.

### Phase 6 — tests and doctor

Port the *shape* of `tests/preflight.sh`, not its 2700 lines: tool presence and versions;
`bash -n` every script; tmux.conf parses in a scratch server; settings.json has the hooks it
should and not the two it must not; the bar is a `cat`; the working regex copies agree and match
the fixture rows; the theme hexes in every carrier agree with `claude-theme.sh` (tmux.conf, the
fleet updater, the statusline, the diff preview's delta flags, `colorscheme.lua`, the TUI theme
json); `claude-tab-label.sh` unit cases (marker stripped, sentinels refused, deepest-first alias,
cap); `claude-open.sh` dry-run → expression, including the cap; the recording-`tmux`-stub rigs
for the divider, the split builder and the two toggles. The pattern for a stub: a `tmux` script
first on PATH that appends its argv to a log and answers canned output for `list-panes` /
`display`; the test asserts on the log — the claims that matter are mostly about calls that
must **not** happen. **Then break each thing on purpose and watch the check fail.** A check that
cannot fail reads as coverage and is worse than none. Preflight prints its own count; never
hardcode that number anywhere.

`tests/doctor.sh`: tmux panes with roles, state files with ages, locks, the breadcrumbs, the bar
cache. `tests/reset.sh`: clear locks and stale markers. `tests/make-fixture.sh`: a throwaway
dirty repo with two modified and one untracked file. Then a `MANUAL-TEST.md` for what needs a
keyboard — the Windows one's rounds 1–6, 8 and 9 translate directly; skip 7 unless dotnet.

---

## macOS, tmux and iTerm2 gotchas I expect (verify each)

- **`/bin/bash` is 3.2.** Covered above; it is the first thing that will bite.
- **No `timeout`, no `flock`, BSD `stat`/`sed`/`date`.** `gtimeout` and `gstat` from coreutils,
  or a `timeout()` wrapper in `claude-lib.sh` that prefers `gtimeout`. For the lock age, store an
  epoch *inside* the lock directory and read it with `read` — no `stat` at all. `sed -i` needs
  `''`. `grep -m1 -H`, `ls -t`, `awk printf %c` are fine on BSD.
- **Hook PATH.** Claude Code launched from an iTerm2 shell inherits that shell's PATH; a tmux
  server started from the same shell too; but do not rely on it — absolute paths to brew bash in
  `settings.json` and `tmux.conf`, and `brew --prefix` differs between Apple Silicon
  (`/opt/homebrew`) and Intel (`/usr/local`). Detect once in `install.sh` and template it.
- **`escape-time`.** Default 500ms makes every `Alt` key and every `Esc` in Neovim lag; set 10.
- **Popups are modal.** No tmux binding fires while one is open (verify step 3). Toggles live in
  fzf. `run-shell -b` for the sub-second scripts (`Alt .`/`Alt ,`) that need no UI at all.
- **Unix socket path length** is 104 bytes. `~/.claude/status/edit.sock` is fine; anything under
  a long `$TMPDIR` may not be.
- **APFS is case-insensitive by default** — the Lua `norm()` lowercasing stays right.
- **`osascript` Automation prompt** on first use from a hook; approve it once.
- **Claude Code's `pane_current_command`** may be `claude` (native binary) or `node` (npm). Do
  not discover instances by command name.
- **The `Notification` hook** fires for every notification kind; the two matchers are exact
  strings.
- **tmux `#{pane_active}` is per window and `#{window_active}` per session** — same trap as
  zellij's `is_focused` being true once per tab. The active pane is the one with both.
- **`display-popup` inherits the tmux server's environment**, not your current shell's. If you
  export something in `.zshrc` and expect a popup script to see it, it won't. Everything a
  script needs is derived inside the script.

---

## Repo layout on the Mac

I lean towards a new repo (say `~/Source/claude-cockpit/`) with the Windows one cloned beside
it as read-only reference, rather than a `mac/` directory inside the Windows repo: the Windows
repo's root `CLAUDE.md` is loaded into every Claude Code session and is entirely about not
damaging a Windows machine. Your call after asking me.

```
claude-cockpit/
  CLAUDE.md               constraints and pointers only — never summaries. Say: symlinked
                          install, no Pre/PostToolUse, verify with preflight, measured not assumed
  README.md               the system, the day-one measurements, the keys, the theme, the gotchas
  install.sh              creates the symlinks; idempotent; refuses to clobber a real file
  tmux/tmux.conf
  nvim/                   LazyVim tree (→ ~/.config/nvim)
  claude/
    settings.json         (→ ~/.claude/settings.json)
    statusline-command.sh
    themes/tokyonight-storm.json
    hooks/                (→ ~/.claude/hooks)
      claude-lib.sh  claude-theme.sh  claude-status.sh  claude-fleet-update.sh
      claude-live-panes.sh  claude-tab-label.sh  tab-aliases  claude-git-refresh.sh
      claude-focused.sh  claude-instance-rows.sh  claude-switcher.sh  claude-launcher.sh
      claude-launcher-preview.sh  claude-repos.sh  claude-menu.sh
      claude-diff.sh  claude-diff-preview.sh  claude-changed-files.sh
      claude-edit.sh  claude-edit-attach.sh  claude-open.sh  claude-split.sh
      claude-edit-toggle.sh  claude-divider.sh  claude-notify.sh
  tests/
    preflight.sh  doctor.sh  reset.sh  make-fixture.sh  fixtures/  *-test.sh
  MANUAL-TEST.md
```

`~/.claude/status/` is runtime state, gitignored, not in the repo. Claude Code writes to
`settings.json` itself (`/theme`, `/model`); through the symlink that lands in the repo, which
is fine — commit it or not.

---

## Theme reference

`claude-theme.sh` is the source of truth. Carriers on the Mac: iTerm2's profile (the ANSI-16
table), `tmux.conf`, `nvim/lua/plugins/colorscheme.lua`, `claude-fleet-update.sh` (copies the
five chip colours — it sources nothing so its rate gate stays ahead of every statement),
`statusline-command.sh` (copies five SGRs — it runs on every TUI render), `claude-diff-preview.sh`
(three delta flags), `claude/themes/tokyonight-storm.json`. Preflight asserts they agree.

```
bg      #24283b    fg        #c0caf5    comment  #565f89   (inert dim)
bg_dark #1f2335    fg_dark   #a9b1d6    dim      #737aa2   (READABLE dim -- #808080 was logged unreadable)
bg_hl   #292e42    fg_gutter #3b4261    border   #414868   (unfocused frame)
blue    #7aa2f7    cyan      #7dcfff    magenta  #bb9af7
green   #9ece6a    yellow    #e0af68    orange   #ff9e64
red     #f7768e    black     #1d202f    selection #364a82
```

Roles: blue focus/primary, cyan info/prompt, magenta pointer, green success, orange attention,
red error.

iTerm2 ANSI-16, as the Windows scheme defines it: black `#1d202f`, red `#f7768e`, green
`#9ece6a`, yellow `#e0af68`, blue `#7aa2f7`, magenta `#bb9af7`, cyan `#7dcfff`, white `#a9b1d6`;
bright black `#414868`, bright red/green/yellow/blue/magenta/cyan the same as normal, bright
white `#c0caf5`. Background `#24283b`, foreground `#c0caf5`, selection `#364a82`, cursor
`#c0caf5`.

---

## Open items on Windows worth fixing as you port

From `NEXT-SESSION.md`. Do not port these bugs.

- Discovery treats any pane title containing "claude" as an instance (finding 11) — fix in
  Phase 1.
- `reset.sh` clears the editor's state files while the editor is live and misses `edit-pane`
  (finding 4) — with pane options there is nothing to clear.
- `make-fixture.sh` does not reset an existing fixture (finding 5) — `git clean -fd` first.
- The measurement rigs hard-code pane ids (finding 6) — take them as arguments.
- `spawn-count.sh alts` still says `expect 5` — the Mac rig should compare, not assert a number.

---

## Done looks like

1. `bash tests/preflight.sh` ends clean, and I have watched at least one check fail when its
   subject was broken on purpose.
2. Open iTerm2 → one tmux session, `main` shows the launcher, `edit` holds a Neovim on the
   dashboard, the bar reads `· claude idle`.
3. `NEW` on a repo → a window labelled by its alias, `claude` running on the left, an editor
   view on the right at 60/40, the bar reads `👀 1`. After the first prompt the window relabels
   to `<alias>: <topic>`.
4. A second repo the same way. `Alt a` lists both with live previews; Enter jumps.
5. Prompt one and switch to the other: `●1` on the bar. Let it finish: `✅ <label>`. A macOS
   notification arrives if iTerm2 is not frontmost. Look at it: `👀`.
6. `Alt d` in a dirty repo: the popup over Claude's side, the editor still visible, a delta
   diff; `Tab` three rows, Enter, three buffers in the split in that order; `Alt d` again closes.
7. `Alt e` in and out; `:qa` in the editor kills every view and the `edit` window; `Alt e`
   rebuilds all of it.
8. `Alt ,` twice: every window's divider moves; a new window arrives at the new target; the
   clamp holds at both ends.
9. `Alt s` → RESUME → a repo → its conversations including one from a worktree → Enter resumes
   it in a new window.
10. `Ctrl s` saves in Neovim. `Ctrl n`/`Ctrl p` move in every picker. Nothing on Ctrl reaches
    tmux except the prefix, if you chose `C-b`.

Report each of these as run, not as read.
