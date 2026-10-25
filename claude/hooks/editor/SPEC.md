# editor: the one Neovim, and its window

**Purpose.** An editor beside the conversation, always showing the repo you're
looking at.

The design is README decisions 24–26:

- There is **exactly one Neovim** for the whole tmux session. It runs
  **headless** in a tmux window named `edit`, whose pane has
  `@claude-role editor`, with **one nvim tabpage per repo**.
- Its only screen is an **iTerm2 window titled `cockpit-editor`**, running
  `nvim --remote-ui`, which yabai tiles beside the terminal.
- Closing that window ends only the UI. The server and its buffers live on.
- Everything talks to the server over the socket recorded in
  `~/.claude/status/edit-sock`, by calling into `nvim/lua/claude/init.lua`. That
  module is injected with `--cmd package.preload`, never installed into the
  user's own `~/.config/nvim` (`CLAUDE.md`).

**The desktop gate.** Anything that touches yabai or iTerm2 first checks
`ew_desktop`: is this tmux server the user's default socket? On a test server
(`tmux -L ...`) the desktop is never touched, and the editor is just the tmux
`edit` window. This is what keeps the rigs from opening real windows
(`mutation-test.sh` also stubs yabai and osascript to `/usr/bin/false` in every
copy).

**Library form.** `claude-open.sh`, `claude-edit-window.sh` and
`claude-divider.sh` each run their function when executed, and **only define
it** when sourced. They source one another, each guarded by `*_LOADED`.

Every entry point takes its own `claude_lock` and exits if that lock is busy:
`open`, `edit-window`, `edit-back`, `edit-follow` and `divider`.

---

## claude-open.sh

**Supposed to:** be the **single entry** to the editor: bring it to the front, in
a given repo, optionally on given files.

- **Run as:**
  - `claude-open.sh [--origin %N] <repo> [file...]`.
  - Or sourced, then `claude_open ...`.
  - Called by Alt e (`claude-edit-toggle.sh`), by Alt d's Enter
    (`review/claude-diff.sh`), and by the tests.
- **Files:** relative paths are resolved against the repo. At most
  `CLAUDE_OPEN_MAX` (50) are opened; past that, a note says how many were left
  out.
- **`CLAUDE_OPEN_DRYRUN=1`:** prints the exact RPC expression and does nothing.
  Every quote in a repo or file name is doubled for Vimscript.
- **When the editor exists** (a pane with `@claude-role editor`):
  1. Record `--origin` as `edit-origin` = `pane|window`.
  2. RPC `require('claude').open(repo, files, note)`.
  3. Bring its window forward with `claude_edit_window`.
  4. Off the desktop, select the tmux `edit` window instead.
- **When it doesn't exist:**
  - It needs an attached client; with nobody looking, it creates nothing.
  - It creates the `edit` window running
    `claude-edit.sh <repo> <files...>`, and places it just after `main`.
  - On the desktop it's created in the background (`-d`), and the iTerm2 window
    is then opened onto it.

## claude-edit.sh

**Supposed to:** be the `edit` window's pane command, which hosts the one
headless Neovim.

- **Run as:** `claude-edit.sh [repo] [file...]`, **only by `claude-open.sh`**,
  which is the one thing that decides an editor is missing.
- **On start:**
  - Sets `@claude-role editor` on its pane, so that discovery, the review panel
    and `claude-open.sh` all recognise it.
  - Finds `nvim/lua/claude/init.lua` from the **physical** repo root
    (`cd -P <hooks root>/../..`), because `~/.claude/hooks` is a symlink. It
    exports this as `CLAUDE_NVIM_LUA`, and `CLAUDE_EDIT_BACK` as
    `claude-edit-back.sh`'s path.
- **Socket:**
  - The socket is `~/.claude/status/edit.sock`.
  - The path must be **at most 103 bytes**. macOS silently truncates a unix
    socket path at 104, so a longer path is refused with an explanation.
  - If a socket already exists and **answers**, use `edit-<pid>.sock` instead.
    If it exists and doesn't answer, it's stale: remove it.
  - The socket in use is recorded in `edit-sock`.
- **Runs:**
  `nvim --headless --listen <sock> --cmd <preload> -c 'set title titlestring=cockpit-editor' -c "lua require('claude').desktop()" <files>`.
- **On exit:** removes its socket, and removes `edit-sock` only if it still names
  that socket.

## claude-edit-toggle.sh (Alt e in tmux)

**Supposed to:** bring the editor forward in this pane's repo, or go back from it.

- **Run as:** `claude-edit-toggle.sh [pane_id]`, from `bind -n M-e run-shell -b`.
  It resolves the pane with `lib/claude-resolve.sh`.
- **In the `edit` window:** go back to the `edit-origin` pane. Failing that, go
  to its window. Failing that, go to `main`.
- **Anywhere else:**
  `claude_open --origin <pane> <repo>`. The repo is passed only if it has a
  `.git`; otherwise the editor opens with no repo.

## claude-edit-window.sh

**Supposed to:** find the editor's iTerm2 window, or open it beside the
terminal, and focus it.

- **Run as:** `claude-edit-window.sh`, or sourced, then `claude_edit_window`.
- **Returns:** `1` off the desktop (the caller falls back to tmux) · `2` the
  window couldn't be created · `0` otherwise, including when the lock was busy.
- **Finding windows:** one `yabai query --windows`, filtered with `jq`:
  - **The editor** is the iTerm2 window whose title starts with
    `cockpit-editor`.
  - **The terminal** is the focused iTerm2 window that isn't the editor, or else
    the first one.
  - The terminal's yabai id is recorded in `edit-term`, for
    `claude-edit-back.sh`.
- **Creating the window:**
  - Tell yabai to insert east of the terminal.
  - Open the iTerm2 window through AppleScript, with
    `claude-edit-attach.sh` as its command. The path is refused if it contains
    whitespace, a quote or a backslash.
  - Wait up to 1s for yabai to report the new window's space, and move it to
    the terminal's space if needed.
  - Apply the divider ratio.
- **`ew_ratio PCT [TOTAL]`:**
  - Sets yabai's split so the terminal gets PCT% of the width.
  - Only when both windows are on the same space.
  - PCT is clamped by `div_clamp`, and flipped if the terminal is yabai's
    second child.
  - The whole width is worked out in terminal columns, from tmux's window width
    and the two frames.
- **Helpers other scripts use:** `ew_desktop`, `ew_scan`, `ew_yabai`, `ew_num`
  and `ew_ratio`.

## claude-edit-attach.sh

**Supposed to:** be the command the editor's iTerm2 window runs. It attaches a UI
to the one Neovim, and **never starts another**.

- **Run as:** the iTerm2 window's command, created by `claude-edit-window.sh`.
- **Does:** reads `edit-sock`, then `nvim --server <sock> --remote-ui`. It retries
  once a second, up to `CLAUDE_ATTACH_TRIES` (20) times, because the server may
  still be starting.
- **On giving up:** explains that Alt e rebuilds the editor, then `exec $SHELL`.
  The window stays open, so the message can be read.

## claude-edit-back.sh (Alt e inside the editor)

**Supposed to:** move focus from the editor's window back to the terminal.

- **Run as:** `claude-edit-back.sh`, started detached by Neovim. That covers
  Alt e, and Alt h at the left edge, mapped in `nvim/lua/claude/init.lua`
  through `$CLAUDE_EDIT_BACK`. tmux never sees these keys in that window.
- **Does:** focuses the yabai window recorded in `edit-term`. Failing that, it
  rescans and focuses the terminal it finds.

## claude-edit-follow.sh

**Supposed to:** keep the editor on the repo of whatever window you've switched
to.

- **Run as:** `claude-edit-follow.sh <session_id>`, from tmux's
  `session-window-changed` hook. The argument must look like `$N`.
- **Gates:** it does nothing off the desktop, or when there's no live socket,
  or when another follow holds the lock.
- **Does:** reads the session's current window name and pane path.
  - `main` and `edit` are skipped.
  - Otherwise it walks up from the path to the nearest `.git` and RPCs
    `require('claude').open(repo, [], '')`.
  - Then it re-reads, **up to three rounds**, so a quick run of window switches
    ends on the last window rather than the first. It stops as soon as the repo
    stops changing.

## claude-divider.sh (Alt . and Alt ,)

**Supposed to:** move the centre line between the terminal and the editor's
window, and remember where it was left.

- **Run as:**
  - `claude-divider.sh right`: the terminal gains `CLAUDE_DIV_STEP_PCT` (5%).
  - `claude-divider.sh left`: the editor gains 5%.
  - `claude-divider.sh apply`: re-apply the stored split without changing it.
  - Or sourced, defining `div_read`, `div_write`, `div_clamp` and
    `claude_divider`.
- **State:** `~/.claude/status/divider` holds the percentage, by default
  `CLAUDE_DIV_DEFAULT_PCT` (60). It's written only by `right` and `left`, after
  clamping.
- **Clamp:** the terminal keeps at least `CLAUDE_DIV_MIN_LEFT` (110) columns and
  the editor at least `CLAUDE_DIV_MIN_ED` (60). Both bounds are rounded inward
  to a whole step. If the screen is too narrow for both, the editor's minimum
  wins.
- **Unknown action:** a message on stderr, and exit 2. Off the desktop, nothing.
