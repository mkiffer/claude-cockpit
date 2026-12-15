# editor: one Neovim per window, in a pane beside it

**Purpose.** Each tmux window has its own editor, on the right of its
conversation, so what you edit stays with the conversation it belongs to.

The design is decision 30 in `docs/decisions.md`, which replaced 24–26:

- **Every window may own one editor.** That includes conversations, `main` and
  plain shells. It is a **pane** in that window, split off the pane you pressed
  from, on its right, running an ordinary (not headless) `nvim`.
- **It is built lazily**, by the first Alt e or Alt d Enter in that window, and it
  **dies with the window**: tmux hangs it up. `:qa` closes just the pane.
- **The pane says what it is** through two pane options:
  - `@claude-role editor`, which discovery, the review panel and `claude-editor-open.sh`
    all recognise;
  - `@claude-edit-sock`, the socket that nvim listens on.

  A third, `@claude-edit-origin`, holds the pane Alt e goes back to.
  The option names keep `edit` although the scripts are `claude-editor-*`:
  running editor panes carry them, so renaming them would orphan every open editor.
  There's no state file: these options live and die with the pane.
- **Opens are routed by origin.** A file is opened in the editor of the window
  the request came from, and never in another window's editor.
- Everything talks to an editor by calling into `nvim/lua/claude/init.lua` over its
  socket. That module is injected with `--cmd package.preload` and is never
  installed into the user's own `~/.config/nvim` (`CLAUDE.md`).

Nothing here touches yabai or iTerm2. The editor used to be an iTerm2 window, and
that machinery has gone (`claude-edit-window.sh`, `-attach`, `-back` and
`-follow`, along with the `session-window-changed` hook).

**Library form.** `claude-editor-open.sh` and `claude-divider.sh` run their function
when executed and **only define it** when sourced. Each is guarded by
`*_LOADED`. `claude-editor-open.sh` sources `claude-divider.sh` for the width of a new
pane.

Each entry point takes its own `claude_lock` and exits if it's busy: `open` and
`divider`.

---

## claude-editor-open.sh

**Supposed to:** be the **single entry** to the editors. It brings a window's
editor forward, optionally on given files, and builds it first if that window
has none.

- **Run as:**
  - `claude-editor-open.sh [--origin %N] <repo> [file...]`.
  - Or sourced, then `claude_open ...`.
  - Called by Alt e (`claude-editor-toggle.sh`), by Alt d's Enter
    (`review/claude-diff-picker.sh`), and by the tests.
- **Files:** relative paths are resolved against the repo. At most
  `CLAUDE_OPEN_MAX` (50) are opened; past that, a note says how many were left
  out.
- **`CLAUDE_OPEN_DRYRUN=1`:** prints the exact RPC expression and does nothing
  else. Every quote in a repo or file name is doubled for Vimscript.
- **Gates:**
  - With no client attached it does nothing.
  - With no `--origin`, the client's active pane is the origin.
  - It needs the `open` lock.
- **The origin's window decides.** It makes one `list-panes -a` pass, with the
  role last, to find the origin's window and width and every editor pane. Only an
  editor **in the origin's window** counts.
- **When that window has an editor:**
  1. Record the origin as the editor's `@claude-edit-origin`, unless the origin
     *is* the editor.
  2. If there are files or a note, send the RPC
     `require('claude').open(repo, files, note)` to the editor's
     `@claude-edit-sock`. Plain Alt e sends nothing.
  3. `select-window`, then `select-pane`, on the editor.
- **When it doesn't:**
  - `split-window -h -t <origin> -l <cols>` running
    `claude-editor-pane.sh <repo> <files...>`, in `<repo>`. The new pane takes the
    keyboard.
  - `<cols>` is `div_editor_cols` of the stored centre line against the window's
    width. If tmux refuses that width (the origin is narrower than the window),
    it splits again with no `-l`.
  - Then **one** tmux call sets the new pane's `@claude-role editor` and
    `@claude-edit-origin`. The role is set here, inside the lock, so a second
    press can't split off a second editor before `claude-editor-pane.sh` has started.

## claude-editor-pane.sh

**Supposed to:** be an editor pane's command, which runs that window's Neovim.

- **Run as:** `claude-editor-pane.sh [repo] [file...]`, **only by `claude-editor-open.sh`**.
- **Arguments:** with no files it opens `.`, the repo directory. That shows the
  file explorer of whatever config is loaded.
- **On start:**
  - Sets `@claude-role editor` on `$TMUX_PANE`.
  - Finds `nvim/lua/claude/init.lua` from the **physical** repo root
    (`cd -P <hooks root>/../..`), because `~/.claude/hooks` is a symlink. It
    exports this as `CLAUDE_NVIM_LUA`, unless the caller set it already.
- **Socket:**
  - `~/.claude/status/edit-<tmux server pid>-<pane number>.sock`. Pane numbers
    are reissued by every tmux server, and the pid keeps two live servers apart.
    Outside tmux it's `edit-<own pid>.sock`.
  - The path must be **at most 103 bytes**. macOS silently truncates a unix
    socket path at 104, so a longer path is refused with an explanation.
  - If the file exists and **answers**, it isn't evicted, and
    `edit-…-<own pid>.sock` is used instead. If it exists and doesn't answer,
    it's stale and is removed.
  - The socket in use is recorded as the pane's `@claude-edit-sock`.
- **Runs:**
  `nvim --listen <sock> --cmd <preload> --cmd "lua require('claude').setup()" <files>`.
  It isn't `exec`'d.
- **On exit:** removes its socket. The pane then closes.

## claude-editor-toggle.sh (Alt e in tmux)

**Supposed to:** move the keyboard between a window's conversation and its
editor.

- **Run as:** `claude-editor-toggle.sh [pane_id]`, from `bind -n M-e run-shell -b`.
  It resolves the pane with `lib/claude-resolve-pane.sh`. Alt e is a root-table key,
  so it reaches this script from the editor pane too.
- **In an editor pane** (`@claude-role editor`): select its `@claude-edit-origin`,
  if that pane still exists **in this window**. Otherwise select the first pane in
  the window with no role. Nothing is ever built from here.
- **Anywhere else:** `claude_open --origin <pane> <repo>`, where the repo is the
  enclosing work tree or, failing that, the pane's cwd. No window is refused.

## claude-divider.sh (Alt . and Alt ,)

**Supposed to:** move the line between every conversation and its editor, and
remember where it was left.

- **Run as:**
  - `claude-divider.sh right [width]`: Claude gains `CLAUDE_DIV_STEP_PCT` (5%).
  - `claude-divider.sh left [width]`: the editor gains 5%.
  - `claude-divider.sh apply [width]`: re-apply the stored line without changing
    it.
  - Or sourced, defining `div_read`, `div_write`, `div_clamp`,
    `div_editor_cols` and `claude_divider`.
  - The bindings pass `#{window_width}` as `width`. Without it, the first
    editor's window width is used.
- **State:** `~/.claude/status/divider` holds Claude's percentage, by default
  `CLAUDE_DIV_DEFAULT_PCT` (60). Only `right` and `left` write it, after clamping
  against `width`.
- **Does:**
  - Makes one `list-panes -a` pass, then **one** tmux call that chains
    `resize-pane -t <editor> -x <cols>` for every editor pane.
  - Each editor's `<cols>` comes from `div_editor_cols` against **its own**
    window's width: Claude gets pct% clamped for that window, the border takes 1,
    and the editor gets the rest.
  - **With no editor anywhere, it does nothing** and doesn't move the stored
    number either.
  - It never runs on a window resize. tmux keeps the split roughly in
    proportion, and the next key press or new editor sets it exactly again.
- **Clamp:** the terminal keeps at least `CLAUDE_DIV_MIN_LEFT` (110) columns and
  the editor at least `CLAUDE_DIV_MIN_ED` (60). Both bounds are rounded inward to
  a whole step. If the window is too narrow for both (under 171 columns at the
  defaults), Claude's floor drops to `CLAUDE_DIV_MIN_LEFT_NARROW` (40) so the keys
  still move the line; if even that does not fit, the editor's minimum wins.
- **At the limit:** a `right` or `left` press that cannot move the line shows a
  tmux `display-message` saying so. Only at the limit, so it adds no call to a
  press that moves the line.
- **Unknown action:** a message on stderr, and exit 2.
