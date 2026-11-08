# claude-cockpit

iTerm2 → tmux → Claude Code. A port of the Windows cockpit (Windows Terminal →
Zellij → Claude Code) described in `MAC-HANDOFF.md`.

Reference: the Windows repo, read-only, at `~/Source/TerminalSetup-windows/` — that
is `ed9a36d`, the tree `MAC-HANDOFF.md` describes. The current one (`51202a9`,
2026-09-24) arrived on 2026-09-26 and is at
`~/Source/TerminalSetup-windows-current/TerminalSetup/`; what it added is
**Catching up with Windows**, under Status.

Not to be confused with `~/projects/terminalSetup`, which is a smaller,
independently-built status indicator still installed and running on this
machine. It stays live until this repo replaces it. Its `DESIGN.md` carries
measured facts about *this* Mac's Claude Code TUI that the Windows repo does
not have — see "Conflicts with the handoff" below.

## Day-one measurements (2026-09-10)

The handoff's six verification steps. Later decisions cite these.

| # | Fact | Result |
|---|---|---|
| 1 | Alt reaches tmux as Meta | **yes** — `Esc a` from a client fires `bind -n M-a`. iTerm2's Option→`Esc+` setting is still the human half |
| 2 | `$TMUX_PANE` inside a popup | **EMPTY.** `tmux display -p '#{pane_id}'` there answers `%0`, the pane the popup covers |
| 3 | Root-table bindings while a popup is open | **they do not fire.** Two `M-a` presses, one popup; the second went to the popup |
| 4 | Popup geometry from formats | **`-w '#{pane_width}'` is rejected** — `height invalid`, exit 1. Numbers only, and the border costs 2 |
| 5 | `tmux list-panes -a -F` (full field set, 2 panes) | **~6ms** (10 runs in 49ms) |
| 6 | Process creation | **~2ms** `/usr/bin/true`, **~2.4ms** `bash -c true` |

Probes 1–4 were marked unrunnable for most of this build, on the reasoning that
`display-popup` needs an attached client and a client needs a keyboard. **That was
wrong**, and it is worth knowing exactly how — see "A client without a keyboard".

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
| bash | 5.3.15 (brew) | ≥5 from brew | ok — installed 2026-09-10 |
| tmux | 3.5a | ≥3.3 | ok |
| nvim | 0.11.4 | ≥0.11 | ok |
| nvim config | **LazyVim, the user's own** (NvChad until 2026-09-25) | the ported LazyVim tree | ⚠ see "the module cannot be found" |
| fzf | 0.66.0 | ≥0.44 | ok |
| delta | 0.19.2 | 0.19.2 | ok — upgraded 2026-09-10 |
| jq | 1.7.1-apple | current | ok |
| ripgrep | 15.1.0 | — | ok |
| fd | 10.5.0 | — | ok — installed 2026-09-10 |
| coreutils | present (`gtimeout`, `gstat`) | required | ok |
| CaskaydiaCove NF | installed | required | ok — 2026-09-10 |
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
   `Alt d` re-opens a fresh picker. **Built in Phase 4** — and the choice turned
   out to be forced rather than preferred: a tmux popup is modal and cannot be
   hidden, only closed.

### Settled in Phase 5

6. **`~/.config/nvim` is left alone.** It is the user's own **NvChad** — chadrc,
   copilot, lspconfig, conform, a real `lazy-lock.json` — and the answer taken on
   2026-09-10 was the first of the three offered: leave it, and port only the keymap
   and option *decisions* into `nvim/lua/claude/cockpit.lua`, which is **opt-in and
   installed by nothing**. `install.sh` still refuses to link over that path.

   The module carries two things. The `;` → `:` map, which is preference. And
   `[e`/`]e` to move a line, which is not: the usual binding for that is `Alt j/k`,
   and those are `bind -n` root bindings here, so the keys never reach nvim at all.
   It also carries the list of every Alt chord the multiplexer eats, and
   `require('claude.cockpit').check()` reports which of your own mappings can never
   fire. **`tests/preflight.sh` asserts that list against `tmux.conf` in both
   directions** — a key added to one and not the other is invisible until a keypress
   does the wrong thing.

   To opt in, one line at the end of `~/.config/nvim/init.lua`, with this repo's
   `nvim/lua` on the runtimepath:

   ```lua
   pcall(function() require('claude.cockpit').setup() end)
   ```

### Settled 2026-09-25

7. **`~/.config/nvim` is now LazyVim, still the user's and still not in this repo.**
   Of the two ways offered, the user took the standalone one: a LazyVim starter in
   `~/.config/nvim`, NvChad moved aside to `*.nvchad-20260925` under `~/.config`,
   `~/.local/share`, `~/.local/state` and `~/.cache` (rollback is renaming them back).
   Decision 6 otherwise stands: `install.sh` links nothing there, and the RPC module is
   still injected by `claude-edit.sh`. The config opts in to `claude.cockpit` from its
   own `lua/config/keymaps.lua`, and turns off flash's `;` so the `;` to `:` map lands.
   `[e`/`]e` there replace LazyVim's jump-to-error; `[d`/`]d` still jump diagnostics.

### Settled 2026-09-27

An interview on the direction after the Windows tree moved on. **Catching up with
Windows**, under Status, is ordered to match.

8. **Converge on Windows' behaviour, not its mechanisms.** A key or a picker should
   behave the same on both machines; how it is built stays tmux-native. The **Not
   ported** list under Catching up with Windows stands as written.
9. **Every session boots the system, and a second iTerm2 window is a plain shell.**
   The profile command becomes one script, `iterm/cockpit-window.sh`. With no `claude`
   session it creates one. With a `claude` that nobody is attached to it attaches.
   With a client already attached it is a login shell with no tmux at all.
   *Amended 2026-10-04 (decision 28):* this said a grouped session, and that was
   never built. The user chose a plain terminal instead. *Amended 2026-11-06:* the
   session it creates opens on the startup dashboard, in a window called `main`, so a
   reboot lands on what can be resumed. Booting `edit` on create is still unbuilt
   (**What still has no creator**). Still **no
   `session-created` hook**, for the reason given there. This ends the mirrored
   second window.
10. **The state record's tag is the server, not the session: `#{pid}.#{start_time}`.**
    Forced by 9. Measured 2026-09-27 on a `-f /dev/null` scratch server: a grouped
    session reports the same `#{pid}` and `#{start_time}` as `claude` and a different
    `#{session_name}`, so a tag that named the session would make every row written
    from `claude-2` look foreign to `claude`.
11. **The pickers become modal, exactly as on Windows**, opening in NORMAL. The iPad's
    13-inch Magic Keyboard has a real `Esc`, so the key the design leans on is there
    from both keyboards.
12. **`tab-aliases` stays as built.** The user does not start Claude below a repo
    root, so the case the spec's alias file exists for does not come up.
13. **Every permission prompt notifies**, still behind the foreground gate. The bar's
    marker stays once per state. The user is often on the iPad away from the pane, and
    a silent second prompt blocks the whole turn.
14. **Of Windows' suite tooling, only `tests/mutation-test.sh`**, built before the
    fixes so each lands with a mutation that runs. Split preflight, `--strict`,
    `docs-check.sh` and `INDEX.md` wait until preflight is long enough to need them.
15. **Manual rounds interleave with the backlog.** Round 5b goes with the hook-stdout
    fix, because it decides whether 13 can be seen at all. Round 2, then 5a, 5c and
    5d, go after the session tag, because the fixes before it change the hook paths
    Round 2 signs off.

### Settled 2026-09-27: the window manager

A second interview, after yabai was installed. `yabai/yabairc` and `skhd/skhdrc` are
linked into `~/.config` by `install.sh`; preflight 4c holds the lines below.

16. **Option is the key beside Space, and the keyboard's own switch puts it there.**
    The Keychron K2 HE in Windows mode sends Ctrl, Win, Alt along the bottom row,
    which macOS reads as Ctrl, Cmd, Opt. The Cmd/Opt swap once saved for it under
    System Settings is to be **restored to default**: measured the same day, the saved
    swap was not applied (`hidutil property --matching '{"ProductID":0xe20}' --get
    UserKeyMapping` read `(null)` while the pane showed it set), and if macOS re-applies
    it after a reconnect it undoes the switch. One mechanism, not two that cancel.
17. **skhd has three layers: Ctrl-Opt for the desktop, Meh (Ctrl-Opt-Shift) for
    warp, Hyper (Ctrl-Opt-Shift-Cmd) for swap and restarting yabai.** Option is the
    terminal's Meta layer (iTerm sends Esc+) and tmux binds it; skhd grabs globally,
    so any overlap silently takes a key from tmux. Preflight 4c refuses any chord of
    only Option and Shift. Set on 2026-10-27 for the Moonlander: its right middle
    thumb is Alt and drives tmux alone, adding the left green thumb (Ctrl) makes it
    the desktop, and Meh (the left red thumb) and Hyper (Esc/Hyper) are each one key,
    so the right hand stays on hjkl. Cmd-Opt was considered and refused: it takes
    as the Windows key. A Ctrl-Shift hold on the space bar was refused for the tmux
    prefix, Alt-Space, that it would share a key with. History: Ctrl-Opt until
    2026-10-11, then Opt-Shift, which was easier on the Keychron but cost
    Option-Shift+letter in every app; that types again.
18. **bsp everywhere, with gaps**; fixed-size and transient windows float by rule.
19. **SIP is partly off, for yabai's scripting addition, and the addition loads ONLY
    AFTER `yabai/patch-sa-abi.sh`.** Reversed on 2026-09-28; it was "SIP stays on".
    `csrutil enable --without fs --without debug --without nvram` plus the
    `-arm64e_preview_abi` boot argument, per yabai's wiki (MANUAL-TEST Round 6a, with
    the undo). Both are in effect: `csrutil status` reads "unknown (Custom
    Configuration)" with filesystem, debugging and NVRAM protections disabled, and
    `sysctl kern.bootargs` shows the flag. The
    sudoers rule works (`sudo -n yabai --load-sa` asks for no password).
    **But every injection failed** until 2026-09-30, in `/tmp/yabai_mk.err.log`:
    `could not spawn remote thread: (os/kern) protection failure` /
    `scripting-addition failed to inject payload into Dock.app!`. Measured
    2026-09-28 on macOS 15.7.4 with yabai 7.1.25, the latest; `killall Dock` (which
    fires yabairc's reload signal) fails the same way. `yabai -m window --opacity`
    answers "an error with the scripting-addition", so window dimming is inert.
    **`--load-sa` exited 0 the first time and had not worked**, so its exit code is
    not evidence. And **space focus works WITHOUT the addition** here: `yabai -m
    space --focus 2` switched space with the injection failing, so Ctrl-Opt-N
    following its window and a click on the bar switching space do not depend on it.
    An earlier version of this entry credited both to the addition; that was wrong.
    The fix is at the end of this entry. The sudoers rule
    is pinned to yabai's SHA-256, so every `brew upgrade yabai` needs Round 6a step 5
    re-run. No preflight check can see a stale rule: the file is root-only, and
    `sudo -n -l` approves any path for an admin account, so a check built on it
    passes regardless (tried 2026-09-28).
    **Fixed 2026-09-30:** the osax loader's arm64e slice is pointer-auth ABI v1 (caps
    `0x81`), Dock.app is v0 (`0x80`), and the kernel refuses v1 code into a v0
    process. Measured with `otool -f` on the loader and `otool -h` on the Dock.
    `yabai/patch-sa-abi.sh` changes the byte to `0x80` and re-signs
    (yabai issue #2686). After it, `sudo yabai --load-sa` injects and `yabai -m window
    --opacity 0.9` returns 0, so window dimming works. `--load-sa` puts back an
    unpatched loader whenever yabai's version changes, so **every `brew upgrade yabai`
    needs the patch re-run** as well as the sudoers rule.
20. **The mouse modifier is ctrl.** yabai takes modifier+click for itself: cmd would
    cost Cmd-click in the browser and iTerm, alt would cost iTerm's cursor move and
    block select, and the Keychron's Fn never reaches macOS at all.
21. **Raycast opens on Ctrl-Opt-Space, and skhd must not bind that chord.** Raycast's
    suggested Option-Space arrives through iTerm as tmux's `M-Space`. Cmd-Space was
    passed over because iPadOS keeps it for its own Spotlight, so it never reaches the
    Mac through Jump Desktop. Raycast keeps its hotkeys in its own store, not in this
    repo, so preflight cannot see them. Any hotkey added there follows decision 17:
    never Option or Option-Shift alone. Raycast's windows float by rule, and its window
    management commands stay unbound because yabai owns placement.
22. **sketchybar is the top bar, and the native menu bar autohides.** It shows the
    spaces (lit when focused, dotted when they hold windows), the front app, Wi-Fi, CPU
    and a clock; the space numbers are what macOS never shows for Ctrl-1..9. It is
    event-driven: one updater runs on space and app switches, on yabai's window signals,
    and on skhd's move-to-space chords, and Wi-Fi runs on sketchybar's `wifi_change`.
    The clock and CPU are the only timers, at 30s, and preflight 4d allows nothing
    faster. Wi-Fi shows the address, not the network name: from macOS 15 the SSID
    reads `<redacted>` to anything without Location Services (measured on 15.7.4,
    2026-09-30). Clicking a space switches to it (`yabai -m space --focus`, which
    works here without the scripting addition, 19). The palette is read once, at
    start: after a theme change, `sketchybar --reload`. The menu bar's autohide is a System Settings value, not a
    file here: Control Centre → Automatically hide and show the menu bar → Always.
    **With autohide off, the bar looks broken, not hidden.** The native menu bar covers
    it, and sketchybar skips updating an item that is not on screen
    (`updates=when_shown`), so every item stays empty: no spaces, no app, no clock.
    Measured on the first start, 2026-09-27.
23. **The focused window gets a border; title bars stay as each app draws them.**
    macOS has no setting for other apps' title bars. The tools that recolour them
    inject code into every app, and even with SIP off (19) they break on most macOS
    updates, so they were passed over. JankyBorders
    (`borders/bordersrc`) draws a 2pt `CT_ORANGE` border round the focused window in any
    app. Other windows get a transparent one, because a border is drawn outside the
    window and yabai's window_gap was 1, so borders on every window would overlap.
    The gap has been 5 since 2026-09-28, so that reason is gone; see Status. The
    palette is read at start: after a theme change, `brew services restart borders`.

### Settled 2026-09-29: the editor leaves tmux

A third interview, prompted by yabai: the editor gets more room as a window of its
own. **Built 2026-09-29, in six steps.** `claude-edit.sh` runs the server headless
and sets the window title. `claude-edit-window.sh` finds, opens and focuses the
window, for `Alt e` and every `claude-open.sh` caller. Inside the editor, `Alt e`,
and `Alt h` from the leftmost window, go back to the terminal
(`claude-edit-back.sh`). `Alt ,` and `Alt .`, in either window, set yabai's split
between them from the one stored percentage, with the same column clamp. A window
switch in tmux puts the editor on that window's repo (`claude-edit-follow.sh`, on
`session-window-changed`). The side views, `claude-split.sh` and the tmux half of
the divider are gone. The first real `Alt e` took 3.9s from nothing to the
dashboard, tiled east of tmux. **The Alt keys were confirmed by the user on
2026-09-30** ("alt commands work"). A real tmux window switch moving the editor has
not been reported either way.

24. **The editor is an iTerm2 window, and the views beside each conversation go.** One
    Neovim still, one tabpage per repo, but its server runs `--headless --listen` in
    tmux's `edit` window, and the only UI is `nvim --remote-ui` in an iTerm2 window with
    no tmux in it. Closing or losing that window costs no buffers; `Alt e` opens it
    again. Claude's panes go full width. With one UI attached, the min() grid (below)
    no longer arises. **A straight cutover**, with no mode switch: `git checkout` is
    the undo.
25. **It tiles beside the Claude window, on that window's space, and follows the
    conversation.** yabai bsp puts it east of the tmux window, and that is the
    layout on the iPad too. Switching tmux windows switches the editor to that
    repo's tabpage, driven by a tmux hook with one RPC per switch and a lock that
    exits: a window flip is a spawn rate.
26. **The keys keep their meaning and change their mechanism.** `Alt e` in tmux
    focuses the editor window (`yabai -m window --focus`), and `Alt e` in the editor
    focuses the terminal. Picker Enter and `Alt d` land in the editor window. `Alt h`
    at the editor's left edge crosses to the terminal, like tmux's focus-or-cross.
    The divider keys set yabai's split ratio from the one stored percentage. The
    editor-side maps go in the `claude` module that `claude-edit.sh` preloads, so
    `~/.config/nvim` stays untouched (decision 6).

**Measured 2026-09-29,** with a scratch headless server and one scratch window. The
window was closed afterwards.

- **A script can open the window.** `osascript -e 'tell application "iTerm2" to create
  window with default profile command "nvim --server <sock> --remote-ui"'` returned 0.
  It took **3.5s**, though an `osascript` round trip to iTerm is 0.14s. So the cost is
  the window, not AppleScript, which means `Alt e` must focus a live window and only
  create one when there is none. No Automation prompt appeared on this run.
- **The title reaches yabai.** The server's `set title titlestring=cockpit-editor`
  came through the remote-ui to iTerm, and `yabai -m query --windows` reported
  `"title":"cockpit-editor"`. That is how the scripts find the window.
- **The grid is the window's size:** `&columns x &lines` read 140x38, the size of the
  tile it opened into. There is no other UI to take a min() with.
- **macOS, not yabai, picks the space, and it picked the wrong one.** The tmux window
  window opened on **space 2**, splitting Chrome's tile. **So placement is explicit:**
  `yabai -m window <tmux> --insert east` and then `yabai -m window <editor> --space
  <tmux's space>`. Both returned 0 **without the scripting addition** (decision 19),
  and the window was on space 1 afterwards.
- **A space that is not on screen is not retiled,** so a window moved there reads back
  its old frame until someone looks. yabai's tree fields could not tell "beside tmux"
  because yabai's ratio is between siblings only, and a third tile would change what
  the divider keys resize. A second run, with tmux alone on space 1 and focused: the
  window opened in **278ms** and landed **east of tmux unaided**, 1272 + 1272 points.
  So the 3.5s above was the jump across spaces. `yabai -m window <tmux> --ratio
  abs:0.6` gave tmux 60% (1527 pt, 168 columns) and the editor 1017 pt at **111x77**,
  and nvim resized with it. `yabai -m window --focus <tmux>` took the keyboard back.
  All of it worked without the scripting addition. Confirmed by `screencapture -x`.

### Settled 2026-10-03: the keys sheet

27. **`Ctrl-Opt-/` shows every window-management chord in a panel in the middle of
    the screen, from any app,** with no terminal open (the user's case: in Chrome,
    and the resize keys forgotten). The same chord, any key, a click, or switching
    away closes it, and so does 120s without any of those. `/` is the `?` key.
    - **Nothing on it is typed twice.** `skhd/keys-sheet.sh` reads the chords from
      `skhdrc` at every press, the mouse from `yabairc`'s `mouse_modifier`, and
      Ctrl-1..N from macOS's own hotkey plist. What it adds is the English for each
      yabai command; a command it has no English for shows as `? <command>`, and
      preflight 4c fails on that and on any chord the sheet drops.
    - **The window is JXA, `osascript -l JavaScript skhd/keys-panel.js`:** a Cocoa
      panel, accessory policy (no Dock icon), on every space including full-screen
      ones. yabai does not see it, so it is not tiled. It needs nothing installed or
      built. `skhd/keys.sh` is the toggle, a `mkdir` lock that exits, and a
      `gtimeout 130` backstop.
    - **`$.NSEventMaskAny` is a trap.** The bridge gives it as the string
      `"9223372036854775807"`, which becomes 2^63 as a double, a mask matching no
      event. The first build's loop received nothing, not even its own activation,
      and so never got the keyboard. That looked exactly like macOS 14's activation
      rules refusing a background process, and an applet launched with `open` was
      tried before the constant was looked at. `Number.MAX_SAFE_INTEGER` is the mask.
      The bridge also has no `initWithString:` for `NSAttributedString` here; the
      panel styles an `NSTextView` by range instead.
    - **skhd had stopped reloading.** The instance running since 2026-09-28 never
      picked up the new line, and `skhd --reload` answered `could not open pid-file`.
      `skhd --restart-service` fixed it. It happened again on 2026-10-27, after the
      move to Ctrl-Opt: the old chords still fired until the restart. If an skhdrc
      edit does nothing, restart the service, then press a chord that changed.

### Settled 2026-10-04: app keys and the second window

28. **A second iTerm2 window is plain zsh, and the apps have skhd keys.** Asked
    by the user, who chose every option below in an interview.
    - **The mirror was the profile command, not tmux.** The *Claude Copilot*
      profile still ran `tmux new -A -s claude`, so every window attached the same
      session. It now runs `iterm/cockpit-window.sh` (decision 9 as amended).
      Preflight 1b reads the default profile's command out of iTerm's plist,
      because this went unset for weeks while decision 9 described the fix.
    - **`display-message -t '=claude'` is a trap.** It takes a *pane* target.
      Measured on 3.5a with `claude` attached, it printed an empty line and exited
      0. Read as "nobody attached", that would have given the mirror back.
      `=claude:` prints `1`. A scratch server confirmed the other two branches.
      app or launches it, and goes to its space if it is elsewhere. No yabai rule
      pins any of them. `Return` opens a plain iTerm window from any app
      (`skhd/plain-window.sh`), and never the cockpit, even when the cockpit has no
      window. It took 0.3s here, and a `mkdir` lock that exits keeps a held chord to
      one window.
    - **Send-to-space is two modifiers and N, not three,** (Ctrl-Opt-N; Opt-Shift-N from 2026-10-11 to 10-27), because the user found
      three modifiers and a number too far a reach. They also reported that the old
      binding moved the window and did not follow it. That could not be reproduced:
      from a shell, and through `zsh -c` with launchd's bare environment, the same
      line followed every time, with the moved window focused. So `skhd/to-space.sh`
      follows twice over (space focus, then the window by id) and logs every press
      to `~/.cache/cockpit-to-space.log`. **The next real press that fails to follow
      is the evidence; read that log before guessing.**
    - **Meh-h / Meh-l carry a window across spaces** (`skhd/warp-or-space.sh`,
      2026-11-08). They warp as before; with no window that way the window goes to
      the space beside, and east of the last space a new one is made. A window alone
      in the last space makes no new one, so a held key cannot pile up empty spaces.
      West of the first does nothing. It reuses `to-space.sh`, so these presses are
      in the same log.
    - **Ctrl-Opt-G flips the gaps between 10 and 5** (`skhd/gaps.sh`, 2026-10-05; Opt-Shift-G from 2026-10-11 to 10-27).
      10 suits the desk monitor and 5 suits the iPad. It was built as a key on the
      belief that the iPad was Jump Desktop streaming the one display. **It is not:**
      the iPad is a Sidecar display of its own (display 2, 1376x1032 points, west of
      the monitor, holding space 4 alone), so per-display gaps are possible and not
      built. It reads the current size back from yabai, so there is no
      state file to drift, and a yabai restart goes back to yabairc's 10.
    - **Ctrl-Opt-H showed the desktop from space 4, the iPad** (2026-10-08). yabai
      listed the Claude window there as `is-visible: false`, so focus-west found no
      window on that display and focused the display itself. The wallpaper took that
      as a click, and macOS's *Click wallpaper to reveal desktop* was at its default,
      Always, so every window swept aside. The user set it to **Only in Stage
      Manager**, and the key then worked as expected. Preflight 4c holds it there
      (`EnableStandardClickToShowDesktop` must be an explicit 0).

### Settled 2026-10-25: the hooks are sorted into folders

29. **`claude/hooks/` has five folders, each with a `SPEC.md`.** The user asked
    for this and chose the grouping: `lib/`, `fleet/`, `pickers/`, `review/` and
    `editor/`. Each spec says what its scripts are supposed to do: how they are
    called, what they read and write, and what must hold. `claude/hooks/SPEC.md`
    is the index, and it sets the one rule for paths. A sibling in the same
    folder is `${BASH_SOURCE[0]%/*}/`, and anything in another folder is
    `${BASH_SOURCE[0]%/*/*}/<folder>/`. Stripping two components gives the hooks
    root without a `..`.
    - **`~/.claude/hooks` is still the one symlink**, so `install.sh` didn't
      change. Every outside caller now names the folder: `tmux.conf`,
      `settings.json`, sketchybar, borders and `skhd/keys.sh`.
    - **The rigs copy the tree, not a glob.** `phase5-test.sh` copied
      `hooks/*.sh` flat, and that glob matches nothing now, so it uses `cp -R`.
    - **Running Claude sessions picked up the new hook paths without a
      restart.** The session that made the move started before it, yet its state
      file kept updating, and the old paths no longer exist. tmux was a different
      case: its bindings named the old paths until `tmux source-file
      ~/.config/tmux/tmux.conf`.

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

## macOS / tmux gotchas measured here

Each of these contradicts or corrects something the handoff says. All measured on
this machine, 2026-09-10.

- **`~/.config/tmux/tmux.conf` beats `~/.tmux.conf`.** With both present on tmux
  3.5a the XDG path wins. The handoff says to symlink `~/.tmux.conf`; on a machine
  that already has an XDG config — this one does — that link is a silent no-op.
  `install.sh` targets the XDG path.
- **`pane-border-lines rounded` is not a valid value at any tmux version.** The
  handoff lists it as a reason tmux must be ≥ 3.3. Typed at a prompt it answers
  `unknown value: rounded` and exits 1; inside a config file the option is left at
  `single` and *the parse does not abort*. `rounded` is valid for **popup** borders
  only. Panes and popups match by colour instead, which was the actual goal. This
  is why preflight checks that every `set` reads back as written, rather than only
  that the file loads.
- **`/bin/true` does not exist on macOS.** It is `/usr/bin/true`. The handoff's
  fork-cost one-liner otherwise times 100 failed path lookups.
- **`sed` is aliased to GNU `gsed` in the interactive shell here.** So `sed -i` at
  the prompt behaves the GNU way, while the same line inside a script gets BSD
  `/usr/bin/sed` and needs `-i ''`. Scripts must not rely on the alias; the test
  rig uses `perl -pi -e`, which is the same either way.
- **`display-popup` needs an attached client.** It answers `no current client` and
  exits non-zero without one. A client *can* be attached from a non-interactive
  session after all — see below — which is what unblocked day-one probes 1–4.

## The working marker, measured here

The one fact in the handoff that could not be ported. It was measured against
Claude Code **2.1.267**; this machine runs **2.1.236** and the TUI differs.
Re-derived from 115 one-second captures of two live turns, 2026-09-10.

| Pattern | Missed working | False positives |
|---|---|---|
| the handoff's regex | 24 / 57 | 0 / 56 |
| + `· N shells still running` | 13 / 57 | 0 / 56 |
| + the bare spinner row (**shipped**) | **8 / 57** | 0 / 56 |

Two markers the Windows tree has never seen: the bare first-second spinner
(`✢ Tomfoolering…`, before the counter appears), and **`· N shells still
running`** — the only thing separating `✻ Baked for 13s · 1 shell still running`
(working) from `✻ Worked for 5s` (done). `esc to interrupt` appeared in **zero** of
115 frames; it is kept in the pattern only so a Claude Code upgrade does not
silently lose it.

**The eight residual misses are one continuous stretch, and they are the finding.**
During plain text streaming the TUI shows *no marker at all* — the row is simply
absent. So no pattern can reach zero, and the screen can never be the working
signal on its own:

| | heartbeat | screen | |
|---|---|---|---|
| streaming | fresh | silent | working |
| thinking | stale | loud | working |
| interrupted | stale | silent | **demote** |

Hooks promote; the screen may only demote, and only when the heartbeat agrees.
Each witness covers the other's blind spot. That is what the `MessageDisplay`
heartbeat buys, and it is a knowing exception to rule 5 taken with the number in
hand: **~11ms per bash-5 hook here against ~70ms on the machine the rule came
from**, and nothing at all when nothing is working.

Matched with bash's own `[[ =~ ]]`, not `grep` — `grep` on this machine resolves
to **ugrep 7.8.4**, while a hook under tmux's environment could get BSD
`/usr/bin/grep` instead. Bash's ERE is one engine, spawns no process, and scored
identically on the same 115 frames.

## Two more things the handoff assumes that are not true here

- **Claude Code 2.1.236 sets no terminal title that reaches tmux.** Measured across
  a whole turn: `#{pane_title}` stayed at the shell's own hostname while
  `#{pane_current_command}` did change to `claude`. The settings schema has
  `terminalTitleFromRename`, so the feature exists — it appears to postdate this
  build, and homebrew-cask has no newer one. Discovery does not need it (it keys on
  the state file and the command name, which fixes their finding 11 by
  construction).

  **This was also recorded as blocking Phase 5's tab labelling. It is not, and the
  correction is worth more than the original finding.** The terminal title is one
  possible source for a topic; the *transcript* is another, and this repo was
  already reading it — `claude-launcher.sh` builds every RESUME row by pulling the
  first user message out of `~/.claude/projects/<encoded-cwd>/<session>.jsonl`, and
  `claude-status.sh` writes the session id as its own state file's name. Those two
  facts together name the file from inside a hook. `claude-tab-label.sh` does
  exactly that, and the source turns out to be the better one: a title is whatever
  the TUI last drew, while the first user message is **fixed for the life of the
  conversation** — which is the property a tab label actually needs.
- **tmux escapes control characters in `-F` output.** A raw US (0x1f) separator
  comes back as the four literal characters `\037`, so a non-printable field
  separator is not available. The useful half: a tab inside a window name or path
  is escaped too, so a real tab can never appear *inside* a field — tab-splitting
  is safe as long as no empty field sits in the middle. Field order in
  `claude-live-panes.sh` is load-bearing for exactly this reason.

## The dash trap

Claude Code encodes a cwd into a project-directory name by replacing every
non-alphanumeric character with a dash. On this machine every cwd starts with `/`,
so **every project directory name starts with a dash**:

```
/Users/mk/projects/DevDash  ->  -Users-mk-projects-DevDash
```

Two commands in the launcher take those names as relative paths, and both read the
first one as an option bundle and failed into `2>/dev/null`:

| | symptom |
|---|---|
| `ls -t "${globs[@]}"` | `all` empty, so the RESUME group silently did not exist |
| `grep -m1 -H ... "${missing[@]}"` | every file cached as having no title — and a *negative* cache entry is remembered, so it stayed broken |

Both take `--` now. On the Windows machine the encoded names began with a drive
letter (`C--Source-Code-...`), so neither could ever fire there. `tests/pickers-test.sh`
builds its fixture with dash-leading directory names for exactly this reason.

## The locale trap

**`tmux list-panes -F` sanitises its output according to the locale.** Measured
2026-09-10, same tmux 3.5a, same format, same server:

```
LC_ALL=C          ->  %0_claude_claude_/Users/mk/projects/x_
LC_CTYPE=C.UTF-8  ->  %0<TAB>claude<TAB>claude<TAB>/Users/mk/projects/x<TAB>
```

Under `C`, a tab in the format comes back as an **underscore** — so the whole row
reads as one field, discovery matches nothing, and the bar draws `· claude idle`
with a live instance on screen. No error anywhere.

This is the production case, not a corner: **a tmux popup and a `#()` status command
inherit the tmux *server's* environment**, and nothing guarantees that carries a
locale. `claude-lib.sh` and `claude-fleet-update.sh` therefore set `LC_ALL=C.UTF-8`
themselves — which the working-marker regex needed anyway, since it anchors on a
multibyte glyph and needs character rather than byte semantics.

`tests/hooks-test.sh` runs discovery under `LC_ALL=C` and `POSIX` and asserts it
still returns rows.

**A related rule for anyone editing this repo, agent or otherwise: no file here may
contain a literal tab.** The tooling that maintains it turns a real tab in a command
string into an underscore — the same transformation, which meant every attempt to
reproduce the tmux bug was corrupted in the same way as the bug. Write `$'\t'`. This
is the local equivalent of the Windows repo's NO-BACKSLASH rule, and for the same
reason: a character that does not survive the boundary it is written through.

## A client without a keyboard

`tmux attach` needs a real terminal on its stdin, and neither a pipe nor a file will
do — which is why four of the six day-one probes sat unrun and every popup was left
to a human. `script -q /dev/null tmux attach` looks like the answer and is not: it
fails with `tcgetattr/ioctl: Operation not supported on socket`, because `script`
itself wants a tty to copy *from*.

**`expect` is the answer, and it ships with macOS.** `spawn` allocates a pty and
becomes that terminal; `stty_init` sets the size before the spawn, so the client
attaches at the size asked for rather than 80x24. `tests/attach-client.exp` is nine
lines. And `send -- "\033a"` puts a real `Alt-a` in front of tmux **as a key press
from a client**, so it goes through the key tables — which `tmux send-keys` never
does, because that writes into a pane's tty and no binding ever sees it.

Four things fell out of it immediately, all measured 2026-09-10 against tmux 3.5a:

- **`display-popup` does not format-expand its shell-command.** From a real key
  press, `display-popup -E "... '#{pane_id}' ..."` delivered the literal four
  characters `#{pane_id}`. So the pane id every picker binding passes **never
  arrives**, and `claude-resolve.sh` was right to validate rather than trust it: the
  argument is discarded and the client is asked instead, which answers with the pane
  the popup covers. The bindings keep the argument — it costs nothing and would start
  working if tmux ever expands it — but it is inert today, and the fallback is the
  only live path.
- **`$TMUX_PANE` is not set inside a popup at all.** Empty, not wrong — so anything
  that read it would have got the empty string rather than a misleading answer.
- **A popup is modal, confirmed.** With one open, a second `M-a` did not fire the
  binding; the key went to the popup. That is what the `alt-a:abort` toggles inside
  fzf are for, and they are load-bearing rather than belt-and-braces.
- **Popup geometry is numbers, not formats**, and this is a correction to the
  handoff's Phase 4 recipe rather than a detail. `-w '#{pane_width}' -h
  '#{pane_height}'` exits 1 with `height invalid`. Fixed numbers work; `100%` works;
  and **the border costs two rows and two columns** — `-w 80 -h 49` gave the command
  inside a 78x47 terminal, and `-w 100% -h 100%` on a 200x50 client gave 198x48. A
  height larger than the client is refused outright (`height too large`), so
  `pane_height + 2` is not available for a full-height pane. Phase 4 has to read the
  geometry with `display -p` and pass integers.

## The editor is one Neovim, and the centre line is global

*History since 2026-09-29 (decision 24).* There are no views now: the host is headless
and the editor's own iTerm2 window is its one UI, so the `min()` below no longer
arises. The measurement stays because it is the reason for that shape, and
`tests/editor-test.sh` section 14 still runs it.

One `nvim --listen` in a window called `edit`, one tabpage per repo, and a
`--remote-ui` **view** of it beside every conversation. Measured here 2026-09-10 on a
scratch tmux server, two real panes:

| | `&columns` on the server |
|---|---|
| the host alone, in a 200-column pane | 200 |
| plus a view in a 60-column pane | **60** — and the host pane drew 60 of its 200 |
| the view's pane resized to 100 | 100 |
| the view's pane killed | **200 again** |

The TUI has no multigrid, so the server draws ONE grid at `min()` across every
attached UI. That is why the centre line is global: a narrow view drags every other
window's editor down with it, so there is one stored percentage and a press moves
every view.

**The last row is where this parts company with the Windows tree.** There the shrink
was *sticky* — closing a narrow UI re-raised nothing, and a whole apparatus existed to
reap orphaned 80x24 UIs and nudge the host back up through a temporary sibling pane.
tmux resizes every pane it owns, so a UI that never learns its size does not arise
here, and killing the narrow view restored the grid unaided. No reaper, no nudge, no
`_split_settle`.

## Three things about a Neovim socket on macOS

All measured 2026-09-10.

1. **A stale socket file makes `--listen` fail.** SIGKILL the server and the file
   stays; the next `--listen` exits 1 with `address already in use` on stderr. The
   file alone cannot say which case it is, and the probe can:
   `--remote-expr 1` exits **0** against a live server and **2** with
   `E247 ... connection refused` against a corpse. Stale is removed; **live is never
   evicted** — sending `:qa` to a socket nobody has verified is a stranger's editor
   away. `claude-edit.sh` takes a private name instead, records it, and removes its
   own socket on the way out so the stale path stays rare.

2. **The path is truncated at 104 bytes, silently.** `sun_path` is 104 on macOS and
   nvim does not check: given a 115-byte path it bound a socket at the first 104
   characters — a stray socket named after a *truncated parent directory* — and said
   nothing. It still worked, because the client truncates identically, so `ls` of the
   path you asked for reports nothing there while everything behaves. 34 bytes here,
   so it is a guard rather than a live problem; a long `$HOME` walks into it.

3. **`require('claude')` cannot be found on the runtimepath**, because the tree the
   handoff assumes is not the config that is live. `~/.config/nvim` is the user's own
   **NvChad**, `install.sh` refuses to clobber a real directory, and the editor still
   has to work. So `claude-edit.sh` injects the module before any config runs:

   ```
   nvim --cmd "lua package.preload['claude'] = loadfile(vim.env.CLAUDE_NVIM_LUA)"
   ```

   `package.preload` is `package.loaders[1]`, and neither thing a user config does to
   the module system touches it — lazy.nvim's `performance.rtp.reset` rewrites the
   runtimepath, and `vim.loader.enable()` replaces loaders 2 and 3. Verified against
   the real config: the server answered `require('claude').ping()` with NvChad fully
   loaded. The path travels in the **environment**, so no repo path has to survive a
   layer of Lua quoting.

## The symlink trap, found by its own test

`:tcd` stores the **resolved** path. A repo named `/var/folders/.../one` comes back
from `getcwd()` as `/private/var/folders/.../one`, so the module's own tabpage lookup
could not match the tabpage it had just set, and every open on that repo made another
one. `mktemp -d` produces exactly such a path — and so does anything under `/tmp`.
`norm()` resolves before comparing now, and `tests/editor-test.sh` asserts that a
second open of the same repo does **not** add a tabpage.

## What Phase 3 does not need, and the numbers that are why

*History since 2026-09-29 (decision 24).* The divider rows describe the tmux views,
which are gone; the divider is now yabai's ratio (`ew_ratio` in
`claude-edit-window.sh`). So is the zoom that put a view away. The pane-list and
`@claude-role` rows still hold.

**362 lines of code against 674** for the same six scripts, and none of the
difference is cleverness:

| Windows | here |
|---|---|
| `list-panes --json` ~500ms, so `claude-open.sh` cached the editor pane id, a per-tab view id, and a session tag on each, with a stale-record fallback for every one | ~6ms, so it asks every time. Nothing to invalidate, and the fast and slow paths cannot disagree about where Enter lands |
| the editor found by matching its command line, plus a marker file per helper | `@claude-role`, a tmux **pane option** — lives and dies with the pane, readable in one `list-panes -a`, no cleanup path to get wrong |
| `resize` only had increase/decrease, so the divider stepped toward a target, capped the steps, and reconciled the drift | `resize-pane -x N` is absolute. One call per view per press, landing on the number — and it works on a window the client is not looking at, in a session with **no client attached at all** |
| a clamped UI never re-raised itself | it does. See the table above |
| `Alt e` ran in a floating **pane**, so the resolver had to be taught to step past it | `run-shell -b` runs no pane at all |

Two tmux facts the shape rests on, both measured: `select-pane` on a pane in another
window exits 0 and does **not** bring that window forward — so the pair is
`select-window` then `select-pane`, and `select-window` takes a pane id, which is why
there is no window lookup. And `select-pane` **lifts a zoom** on the way in
(`window_zoomed_flag` 1 → 0), which is what lets `Alt e` put the editor away with a
zoom instead of a close.

## The review panel is the pane, which is how it follows the centre line

*Since 2026-09-29 (decision 24)* the conversation pane is the whole terminal window,
and yabai sets that window's width. The popup still asks the pane, so it still
follows without storing anything; "the editor stays readable beside it" is now true
of a separate window.

`Alt d` puts a popup over Claude's pane and stops there, so the editor stays readable
beside it. The handoff's recipe for that is

```
display-popup -E -x P -y 0 -w '#{pane_width}' -h '#{pane_height}'
```

and it does not work — **display-popup does not format-expand its size arguments**.
Driven from a real key press: `height invalid`, exit 1. So `claude-diff-popup.sh`
reads the geometry with one `display -p` and passes integers, and `Alt d` is bound to
`run-shell -b`, which *does* expand `#{pane_id}`.

**That accident is a simplification.** On the Windows machine the float knew nothing
about panes, so the panel's width was computed from the stored divider percentage and
the keybind's own literal percentages had to be kept in step with it — a pair preflight
had to pin. Here the conversation pane *is* Claude's side of the window, because
`claude-divider.sh` set it, so asking the pane is asking the centre line. Nothing
stores the panel's width and nothing can drift.

Two numbers to know. **The border costs two rows and two columns**: `-w 120 -h 49`
over a 120x49 pane gives the picker a 118x47 terminal. Asking for pane+2 to compensate
is not available — a popup taller than the client is refused outright (`height too
large`), and a full-height pane is already the client minus the status bar. And **a
popup is modal**: with one open no root binding fires, measured by sending two real
`Alt-d` presses through an attached client. That is why the second press has to be
`alt-d:abort` *inside* fzf, and why Enter is shape (a) — it opens the files, moves the
keyboard into the editor, and closes, because there is no third option where the
picker steps aside and stays alive.

## delta, and the flag that turned out not to need a decision

The preview passes `--syntax-theme ansi` over the top of this machine's
`delta.syntax-theme = Dracula`, because a command-line flag beats a config value
(measured: the same diff hashes identically through the config and through an explicit
`--syntax-theme Dracula`, and differently through `ansi`). The *layout* is left alone —
side-by-side is this user's own setting in this user's own diff tool.

`--max-line-length` is the wrap fix, and it looked as though it would have to be
conditional on that layout. A 400-character line, delta 0.19.2:

| | widest row | characters shown |
|---|---|---|
| unified, flag passed | 100 | 89 — truncated to fit |
| unified, flag omitted | **410** | 400 — overflows a 100-column pane |
| side-by-side, 82 columns | 82 | 204 either way — **identical** |
| side-by-side, 118 columns | 118 | 312 either way — **identical** |
| side-by-side, 200 columns | 200 | 378 with, 558 without |

delta's own `--wrap-max-lines` truncation reaches the line first at every width this
panel actually has, so the flag is inert in side-by-side and essential in unified. The
mode detection it would have needed — `delta --show-config`, 26ms on every press — was
built, measured, and then deleted. The two only part company on a preview wider than
about 190 columns holding a line longer than the flag's value.

**delta reads `~/.gitconfig` through `$HOME`**, not through `GIT_CONFIG_GLOBAL` — which
is how `tests/review-test.sh` pins the mode for its own assertions, and worth knowing
before writing a test whose result depends on whose machine it runs on.

## The trap that only a popup could hide

`claude-changed-files.sh` is **sourced**, so it sees the calling script's arguments as
its own — and its first line is "a repo was given, `cd` to it". `claude-diff.sh`'s `$1`
is a **pane id**: it `cd`-ed to `%0`, failed, and `exit 0`-ed out of the command
substitution. `files` came back empty, and the picker drew *"No changes"* over a dirty
tree, with nothing on stderr, because the failure is a deliberate `|| exit 0` inside
the helper.

On screen that is indistinguishable from a correct empty state. And this script only
ever runs inside a popup, which is not a pane — so there was nothing to `capture-pane`
and no output to read. It was found by tracing the script from inside the popup, and
it is why `claude-diff.sh` now clears its own positional parameters with `set --`
before sourcing anything, and why the picker has a `CLAUDE_DIFF_DRYRUN` that prints
the rows it would show.

## What still has no creator

**Nothing builds `edit` at session start.** iTerm2 runs `iterm/cockpit-window.sh`,
which creates `claude` with `tmux new -A` and makes window 1 `main`, running the
launcher's `CLAUDE_LAUNCHER_STARTUP=1` dashboard (since 2026-11-06). Every path through
the editor creates the `edit` window on demand and places it after `main`, so this
costs one extra `Alt e` on a fresh session rather than a missing feature.

**A reboot is not restored.** Claude processes die with the tmux server and nothing
saves the layout. The dashboard is the way back: Enter on a RESUME row runs
`claude --resume <id>` in a new window. `openClaude` in `~/.zshrc` also creates
`claude` and is not ours to change, so a session it creates starts on a plain shell.

A `session-created` hook was the obvious fix and was **rejected**: `tmux -L <sock>
new-session` in `tests/pickers-test.sh` and `tests/editor-test.sh` loads the user's
own config, so the hook would fire on every scratch server and spawn editors inside
the test rigs. The session layout belongs with the iTerm2 profile command, which is
Round 0 of `MANUAL-TEST.md`.

## Theme

**Outback Dusk**, sampled from the desktop wallpaper on 2026-09-28: a eucalyptus
ridge over a river at sunset. It replaced Tokyo Night Storm **role for role**. Every
`CT_` name in `claude/hooks/lib/claude-theme.sh` kept its job and changed its hex, so no
consumer had to change. The background is the dusk over the far ranges, body text is
ghost-gum bark, focus is the high sky, attention is the sun on the horizon, error is
the red cliffs, success is eucalyptus leaf and yellow is wattle.

Contrast against the terminal background: body 12.2:1, `CT_DIM` 5.1:1 (it has to
stay readable, see the note in `claude-theme.sh`), the weakest accent (red) 4.8:1,
and `CT_COMMENT` 2.7:1, which is where Tokyo Night had it too (text nobody needs to
read).

`claude-theme.sh` is the source. The files that restate the colours are listed in its
header and checked by preflight section 4. **iTerm2 is the one copy preflight cannot
see**, because it lives in iTerm's own preferences as a colour preset called
*Outback Dusk*, applied to the *Claude Copilot* profile. This is its table, and the
durable form of it:

| # | name | hex |
|---|---|---|
| 0 | Black | `#16151f` |
| 1 | Red | `#e5634d` |
| 2 | Green | `#a6c06a` |
| 3 | Yellow | `#f2c94c` |
| 4 | Blue | `#6f9ef2` |
| 5 | Magenta | `#bc9ae8` |
| 6 | Cyan | `#76c3db` |
| 7 | White | `#c8bba4` |
| 8 | Bright Black | `#645e82` |
| 9 | Bright Red | `#f07e6a` |
| 10 | Bright Green | `#bad283` |
| 11 | Bright Yellow | `#f7d873` |
| 12 | Bright Blue | `#8fb5f6` |
| 13 | Bright Magenta | `#ceb4f0` |
| 14 | Bright Cyan | `#97d4e6` |
| 15 | Bright White | `#ecdfc8` |
| | Background Color | `#211f30` |
| | Foreground Color | `#ecdfc8` |
| | Bold Color | `#ecdfc8` |
| | Cursor Color | `#f5993f` |
| | Cursor Text Color | `#211f30` |
| | Selection Color | `#4a3f6e` |
| | Selected Text Color | `#ecdfc8` |
| | Link Color | `#76c3db` |
| | Cursor Guide Color | `#2c2940` |
| | Badge Color | `#f5993f` |

**Neovim follows it too, from the user's side of the fence.** At the user's request
(2026-09-28), their own `~/.config/nvim/lua/plugins/colorscheme.lua` reads
`claude-theme.sh` at startup, parses the `CT_NAME='#hex'` lines, and registers them
as a tokyonight style called `outback`, so every plugin's highlights are derived from
this palette. The file is theirs and nothing in the repo installs it. Keep those
assignments one per line, or nvim quietly falls back to tokyonight storm.
`CT_PINK` (keywords) and `CT_TEAL` (hints) were added to the palette for it.

**btop** has `btop/themes/outback-dusk.theme`, which uses only palette hexes, so preflight
section 4 checks it like tmux.conf. `install.sh` links the *themes directory*, not
`btop.conf`: btop rewrites its config on every exit, so a linked config would mean btop
writing into the repo. The one line that selects the theme, `color_theme =
"outback-dusk"`, lives in the user's `~/.config/btop/btop.conf`.

The bright variants are the base colours lifted toward white. Black is darker than the
background so that an ANSI-black cell still reads as a cell.

## Status

**Cut over on 2026-09-10.** `~/.config/tmux/tmux.conf`, `~/.claude/settings.json`,
`~/.claude/hooks`, `~/.claude/themes` and — since Phase 5 —
`~/.claude/statusline-command.sh` are symlinks into this repo;
`~/projects/terminalSetup`'s wiring is removed and its repo untouched. `~/.config/nvim`
is deliberately **not** linked — it is the user's own NvChad, `install.sh` refuses to
clobber a real directory, and the editor does not need it linked (decision 6 above).
Since 2026-09-27 `~/.config/yabai` and `~/.config/skhd` are links too (decisions
16-20), and `~/.config/sketchybar` and `~/.config/borders` (22, 23). Raycast (21) is
installed but configured in its own store, not here.

Backup: `~/cockpit-cutover-backup-20260910-101625/`, plus `tmux.conf.pre-cockpit`,
`settings.json.pre-cockpit` and `statusline-command.sh.pre-cockpit` beside their live
paths. Rollback is in `MANUAL-TEST.md`.

### Where a new session picks up

Phases 0–6 are built and committed. What is left is **verification by a human**, two
questions that are the user's to answer, and — since 2026-09-26 — **a port backlog**:
the Windows tree moved on by 38 commits after `MAC-HANDOFF.md` was written, and this
repo was specified from the older copy. That backlog is **Catching up with Windows**
below; nothing in it is blocked.

Read this list before writing anything new. The verification debts are older than any
feature idea and far more likely to find something — Round 2 has now proved that
twice, once by existing at all and once by finding a live bug the whole suite could
not reach.

#### Do these, in this order

Since 2026-09-27 the manual rounds below interleave with **Catching up with
Windows** rather than all coming first (decision 15); that list says where each goes.

1. **`bash tests/preflight.sh`.** It runs its own checks plus the five suites —
   several minutes, because two of those suites drive a real keyboard. It prints its
   own pass count; this file does not restate it, and neither should you. It was
   clean with nothing skipped at the end of Phase 6.

2. **THE OLDEST DEBT: finish the two-instance acceptance run.** Outstanding since
   Phase 1, and every phase since has added to what it covers. The pieces are each
   verified — the renderer draws `👀 2` against two real Claude sessions, discovery
   finds both and excludes a plain shell — but the full
   `👀 2 → ●1 👀 1 → ✅ label` cycle through this repo's own `settings.json` has
   never been signed off end to end. It is **Round 2** of `MANUAL-TEST.md`, and since
   Phase 5 it exercises the tab labeller in passing: the `✅ <window>` breadcrumb now
   names a window called `<repo>: <topic>` rather than just `<repo>`.

   **It has been started, and it immediately earned its keep.** A hand-run on
   2026-09-12 found the `clip()` defect — `CLIP="$CLIP…"` unbraced, which aborted the
   Stop hook under `set -u` and stopped the bar updating. That line was **unreachable
   by every check in the repo**, because clipping needs two named instances and every
   rig rendered one. It is fixed, with a two-instance rig and a repo-wide lint; see
   `tests/BROKEN-ON-PURPOSE.md`.

   **Round 2's boxes are still unticked, and that is deliberate** — Rounds 0 and 1
   are ticked, Round 2 is not. An assistant cannot attest to a check a human
   performed, so nobody but the user should tick them. Do not read the empty boxes as
   "never run"; read them as "not signed off".

3. **Phase 5's manual rounds, 5a–5d of `MANUAL-TEST.md`, are unrun.** Round 5b is the
   one that needed something changed rather than fixed. Its first run, on 2026-09-27,
   found that `osascript` banners are attributed to Script Editor, and Script Editor
   never appears in this Mac's Notifications list, so every banner was silently
   dropped. The banner is now iTerm2's own (OSC 9, written to the client's tty), and
   the rest of 5b is still to be ticked. Round 5c asks a judgement only eyes can answer — whether 24
   characters of tab topic is the right width.

#### The desktop layer, open as of 2026-09-29

yabai, skhd, Raycast, sketchybar and borders (decisions 16–23) are built, committed
and running. The threads left open, in the order they matter:

1. **`yabai/yabairc`'s 5-point gaps are the user's own change** (from 2 and 1), made
   live on 2026-09-28 and committed with this list. Keep them.
2. **Every `brew upgrade yabai` needs two things re-run** by hand, in a real pane:
   MANUAL-TEST Round 6a step 5 (the sudoers hash) and `sudo yabai/patch-sa-abi.sh &&
   sudo yabai --load-sa` (decision 19). Until both are done, window dimming stops.
3. **Borders, for the user to choose.** With the gap at 5 there is room to outline
   inactive windows. Proposed: the focused window's border at 3pt `CT_ORANGE`, and the
   others at 2pt `CT_BORDER` in place of today's transparent colour. `bordersrc` and
   decision 23 say why it was transparent. Show a screenshot before committing.
4. **Theme changes need the bar and borders restarted.** Both read the palette only at
   start. Done for Outback Dusk on 2026-09-29 (`sketchybar --reload`,
   `brew services restart borders`).
5. **For the user, in apps' own settings, not files here:** iTerm2's title and tab bar.
   The recommendation given was Profiles → Window → Style **No Title Bar**, plus
   Appearance → Tabs, untick "show tab bar even when there is only one tab", then close
   the spare `⌘2` tab. Chrome's frame colour (Customize Chrome → a custom colour,
   `CT_BG_DARK`). VS Code: five settings that slim its chrome were offered, but
   `~/Library/Application Support/Code/User/settings.json` is the user's own, like
   `~/.config/nvim`, and nothing was written. **Ask before editing it.** Colour
   overrides there would be one more copy of the palette, which preflight cannot see.
6. **MANUAL-TEST Round 6a step 7 is unticked.** Ctrl-Opt-N following its window,
   and a click on a space in the bar, both need a real key and a real click.
   Screenshots work: `screencapture -x` after the user granted Screen Recording on
   2026-09-28.
7. **The editor's window (decisions 24–26), open threads.**
   - **The Alt keys work**, reported by the user on 2026-09-30. **Still unreported:**
     a real tmux window switch moving the editor's tabpage (`claude-edit-follow.sh`),
     which is checked only against a real nvim and a stubbed tmux.
   - **MANUAL-TEST Round 3b was rewritten for the window on 2026-09-30**, at the
     user's request ("update docs as required"), and Round 3c's four lines that
     assumed the editor beside Claude in tmux were adjusted. The rude-kill step now
     reads `pkill -9 -f 'nvim --headless --listen'`: the old pattern stopped matching
     when the server went headless. No box was ticked; that is the user's.
   - **The window uses iTerm2's default profile** with its command replaced. A
     dedicated profile, with its own title bar and colours, was mentioned and not made.
   - **The column total is read before the window opens**, because tmux is half as
     wide a moment later. The rig cannot see that race; `BROKEN-ON-PURPOSE.md` says so.

#### Catching up with Windows

**Where this came from.** `MAC-HANDOFF.md` and `~/Source/TerminalSetup-windows/` are
the Windows repo at `ed9a36d` (2026-09-10). The user supplied the current tree on
2026-09-26; it is `51202a9` (2026-09-24), kept at
`~/Source/TerminalSetup-windows-current/TerminalSetup/`. The older copy is its direct
ancestor, so the 38 commits between them are the whole difference. Each item below
was checked against *this* repo's code before it was listed — none is here on the
strength of the Windows docs alone. The Windows record for each is named so the
reasoning is read there rather than restated here.

In the order settled 2026-09-27 (decisions 8–15 above). The Windows item each came
from is kept in brackets, because the Windows records are cited by it.

1. **`tests/mutation-test.sh`** (was 10; decision 14). **Built 2026-09-27.** On
   Windows it keeps every deliberate breakage as a runnable script, where
   `BROKEN-ON-PURPOSE.md` here keeps it as prose. It is seeded from the entries the
   items below will touch. **Each item below adds its check's mutation to it, and is
   not done until `bash tests/mutation-test.sh` shows that mutation `killed`.** It is
   not part of preflight: its baselines alone run four suites. How the rig was itself
   broken is at the end of `BROKEN-ON-PURPOSE.md`. The rest of Windows' suite
   tooling — preflight split one file per section with `preflight.sh N...`,
   `--strict` counting skips, `docs-check.sh`, an `INDEX.md` — was built at 2,700
   lines of preflight, and this one is 438. Not yet.
2. **The fleet bar's markup goes into every conversation** (was 1). Found on Windows in
   the Claude Code binary (`history/2026-09-23-phase-2.md`, *What Claude Code actually
   does with a hook*): **a `SessionStart` or `UserPromptSubmit` hook's stdout is added
   to the conversation.** `claude-fleet-update.sh --refresh` prints the bar, and it is
   in both here — so every prompt carries `#[fg=#7aa2f7,bold]●1#[default]` into the
   model's context, visible in any session as `UserPromptSubmit hook success: …`. The
   bar itself is drawn from `~/.claude/status/.rendered` by the status line's `#()`,
   so that stdout feeds nothing. **Built 2026-09-27**, at the source rather than in
   `settings.json`: the updater prints nothing on any path. `hooks-test.sh` section 9
   runs the two events' commands out of `settings.json` and fails on any stdout.
   **Still to do: run `MANUAL-TEST` Round 5b** (decision 15).
3. **The launcher's groups run LIVE, NEW, RESUME on Windows** (was 2; `97bf4e9`,
   2026-09-13; Windows `README.md`, the `Alt s` row). Here they run LIVE, RESUME, NEW.
   NEW is one row per repo and a fixed length, RESUME grows with every repo ever
   opened, so NEW first keeps the row you press to start work at the same offset.
   `claude-launcher.sh` builds the groups in three blocks; the change is their order.
   **Since 2026-10-11 `Alt s` shows NEW alone** (the user's request); the three
   groups survive only on the startup dashboard, which `iterm/cockpit-window.sh` has
   opened since 2026-11-06.
4. **Bound every preview call** (was 3; Windows phase 1, item 4). Same shape here as
   there before the fix: the switcher's `--preview` runs `capture-pane` with no timeout
   on every cursor move, and `claude-launcher-preview.sh` and `claude-diff-preview.sh`
   run `git` with none. fzf's kill misses a preview's children. On Windows the diff
   preview also refuses to *seal* a render cut short (status 124) into its cache —
   `claude-diff-preview.sh` has the same cache and needs the same rule.
5. **The stale-lock reap races** (was 4; Windows phase 1, item 3). `claude_lock` in
   `claude-lib.sh` is the Windows code before the fix: it checks the age and then
   removes the lock in two steps, so B sees it stale, A reaps it and takes a fresh
   one, and B's `rmdir` removes A's. The fix is a reaper lock, `<lock>.reap`, with the
   age asked again inside it. Reaping by rename does **not** close it — measured
   there.
6. **The state record carries no session** (was 5; Windows phase 1, item 2). A state
   file here is `running|epoch|%0|cwd`, the Windows format before the fix. tmux pane
   ids restart at `%0` with every server, so a killed server's leftover row can lend a
   live pane its state or cwd — the same aliasing that made `tests/pickers-test.sh`
   list its own scratch pane as a live Claude on 2026-09-26. Windows added the session
   as field five, readers skip a foreign row and trust an untagged one, and the full
   refresh prunes rows untouched for 7 days, once a day. **Deploy the readers before
   the writer** — an old reader folds a fifth field into the cwd. **The tag is
   `#{pid}.#{start_time}`** (decision 10): the server, never the session name, because
   item 7's grouped sessions share one server under two names.
   **Then run `MANUAL-TEST` Round 2, and 5a, 5c and 5d** (decision 15).
7. **Every session boots the system, and a second window is a grouped session** (was
   7; Windows `c389c91`, *Every zellij session boots an editor*; decision 9). The
   iTerm2 profile command becomes one script that boots `main` and `edit` only when it
   creates `claude`, attaches when nobody is attached, and otherwise makes a grouped
   session with `destroy-unattached on`. Windows paid for booting from the wrong place:
   its modal rig's throwaway session booted a second editor into the **live** status
   directory and took over the user's editor record
   (`history/2026-09-11-shared-pipe-record.md`). That is why the creator is the
   profile command and not a `session-created` hook, and why item 6 comes first.
   Closes **What still has no creator**; `MANUAL-TEST` Round 0's command line changes
   with it. **Half done 2026-10-04 (decision 28):** the profile command is
   `iterm/cockpit-window.sh`, and a second window is a plain shell, not a grouped
   session. `main` boots on create since 2026-11-06; `edit` is still to do.
8. **The pickers are modal** (was 6; `7912260`; Windows `README.md`, *The pickers are
   modal*; decision 11). A picker opens in NORMAL mode: `hjkl` move and open, `i` or
   `/` start filtering, `g`/`G`, `d`/`u`, `q` closes, `space` marks in the review
   picker, and the prompt reads `claude ● ` in normal and `claude > ` in insert. Two
   things to carry over rather than rediscover: **`unbind(esc)` leaves the key inert
   rather than restoring abort**, so a two-meaning `Esc` needs `transform`, which is
   one process per `Esc`; and `h` at the launcher's top level is deliberately inert,
   because `Esc` there can drop to a bare shell. It meets `ct_fzf_close_bind` here,
   which is already a `transform` on the picker's own key.
9. **Every permission prompt notifies** (not from Windows; decision 13). Markers are per
   session per state, so today a second permission prompt in one turn is silent. Keep
   the bar's marker once per state and the foreground gate as they are; only the
   banner fires every time.
10. **Measure the per-prompt cost, then decide on one process per hook event** (was 8;
    Windows phases 1 and 2: `claude-hook.sh <event>`, `--prompt`). There it was 1943ms
    → 357ms per prompt. The same `--refresh` costs **~76ms** here (five runs,
    2026-09-26), and each event starts two or three brew bash processes. Take the
    number after items 2–6 have changed the hook paths; port only if it justifies it.
    The rule in `CLAUDE.md` applies — most of the Windows caching is absent here on
    purpose.
11. **The ref jumper** (was 9; Windows `NEXT-SESSION.md` item 6): scrape `path:line` out
    of the Claude pane, list them in fzf, open the editor on the line. Every piece
    exists here already — `capture-pane`, the pickers, `claude-open.sh`.
12. **Ideas from Claude Code's own `/diff` panel** (was 9; Windows `NEXT-SESSION.md` item
    4): a test-and-generated-file noise filter in `claude-changed-files.sh` behind an
    fzf toggle; diff bases (uncommitted, branch via `git merge-base`, session) cycled
    with `ctrl-b`, where only the session base is real work because it needs a
    baseline commit written at `SessionStart`; and the pre-session split, near-free
    once that baseline exists.

**Not ported, and why** — so nobody ports them by accident:

- **The grid, the divider's clamp repair and `claude-regrid.sh`'s rebuild** — zellij
  and conhost resizing one Neovim grid to the smallest UI. The Mac's views have
  their own measured behaviour (*The editor is one Neovim* above).
- **`Alt d` as a panel that hides and comes back with its diff intact.** A tmux popup
  is modal and can only be closed (decision 5).
- **`Alt ?` floating**, **`Alt f`**, and **the status bar's per-tab poll** — zellij
  layouts and zjstatus. Here every picker is already a popup, and the bar is one
  `#()` for the whole server.
- **The toast relay, `claude-notify.ps1`, the P/Invoke foreground check, the
  credential scripts, `sync-configs.ps1`** — Windows and two-user specifics. The Mac
  equivalents are `claude-notify.sh` and `claude-is-foreground.sh`.
- **Build and run from the editor, C# highlighting, `:CsSolution`** — decision 4.
- **`.pane_command` flicker, orphaned shells after a pane closes** — zellij on
  Windows. Neither has been seen here, and neither has been looked for; if a closed
  pane is ever found to leave its shell, Windows' `GOTCHAS.md` has the account.

#### Waiting on the user, not on anyone's keyboard

Nothing, since 2026-09-27. The two questions that were here — `tab-aliases` and
repeated permission prompts — are decisions 12 and 13 above.

#### Closed — do not reopen without asking

Here because knowing *why* something is closed is what stops it being redone.

- **The status line's branch.** Phase 6 built the hybrid: branch by builtin on every
  render, dirty marker behind the 3s cache. This was the one code item in the old
  list that needed no opinion. See **Phase 6** below.
- **The dead `automatic-rename off`** in `claude-launcher.sh` is gone, re-measured
  before it was touched. The measurement is in `tests/BROKEN-ON-PURPOSE.md` and the
  trap in taking it is worth knowing: a scratch tmux server **loads this repo's own
  `tmux.conf`** and reports a global default of `off` that is this repo's setting,
  not tmux's. Use `-f /dev/null`.
- **The shell bullet, and it needed no code.** `MAC-HANDOFF.md` asked for exactly one
  thing — *"Take only `zoxide init` — and not `--cmd cd`, because every hook uses
  plain `cd`."* Checked 2026-09-11: `~/.zshrc:22` already reads
  `eval "$(zoxide init zsh)"` without `--cmd cd`. Satisfied by the user's own config
  before this repo existed. `~/.zshrc` stays theirs.
- **`~/.config/nvim`** is the user's NvChad and is deliberately not linked. Settled
  in Phase 5; see the decisions section above.
- **`tokyonightstorm.itermcolors`** was untracked in the repo root and was deleted on
  the user's instruction (2026-09-11). iTerm2 keeps its own copy of an imported
  scheme, so the file was a spare; the ANSI-16 table is in the **Theme** section
  above, which is the durable form. **Do not re-add it.**

#### Two standing rules

- **`MAC-HANDOFF.md` is history, not instructions.** It is the specification all six
  phases were built from, and it was unreadable from this machine for the whole of
  Phases 0–5 — which is why several of its answers were re-derived here by
  measurement, and why a few of its claims turned out to be wrong on this hardware.
  It carries a banner saying so. Read it for reasoning; where it and the code
  disagree, the phase write-ups below say which is right and why.
- **`MANUAL-TEST.md` is the user's, not yours.** It has shrunk to what genuinely
  needs a finger. Do not add to it anything `tests/attach-client.exp` could drive —
  four of the six day-one probes sat unrun on exactly that assumption and all four
  turned out to be answerable. And do not tick its boxes on the user's behalf.

#### On committing here

`git status` between pieces of work is expected to be dirty. The repo **is** the
machine: every change is live the moment it is saved, so committing is bookkeeping
rather than deployment, and `git checkout` is the undo. History is linear on `main`.

**Phase 6 is built: the status line's branch by builtin, the dirty marker by cached
git.** `MAC-HANDOFF.md` asks for builtins here and Phase 5 deviated for a reason the
spec does not cover — the dirty marker, which no builtin can see. The two halves are
split rather than traded off: **the branch is read from `.git/HEAD` on every render**
and forks nothing, walking up for `.git` and following a worktree's or a submodule's
`gitdir:` file, absolute or relative; **only dirtiness stays behind the 3-second
cache**, because only dirtiness needs a process.

Three things follow, and the third is the one worth having:

- **The branch is never stale.** It used to ride the same three-second cache, so a
  checkout showed the old name for up to three seconds.
- **A `git` that times out no longer takes the branch with it.** The two answers had
  one failure mode; now they have their own.
- **A directory that is not a repo forks nothing at all.** This is the real win. The
  old shape had to spawn a `git` to *discover* it was not in a repo, and then cache
  that miss to stop doing it on every render — a cache that existed only to paper
  over a question builtins answer for free. The walk answers it with stats.

The cost on a miss is unchanged: one `git`, now `status --porcelain=v2` without
`--branch`, which is the flag that made it resolve HEAD and the upstream.

**The rig changed shape with it, and that is the part that took the work.**
`tests/phase5-test.sh` section A used to hand the script `/w/repo` — a path that does
not exist — and let a stubbed `git` answer both halves. A branch reader that reads
*files* cannot be tested through a path with no files at it, so the fixtures are real
directories with hand-written `.git` files, in the shapes a real `git worktree add`
and `git submodule add` were checked to produce: a worktree's `gitdir:` is
**absolute**, a submodule's is **relative**. It is **68 assertions** now, and running
the new suite against the *previous* implementation fails 14 of them.

Three findings, all in `tests/BROKEN-ON-PURPOSE.md`:

1. **A real defect, found by a new check on its first run.**
   `read -r _head < "$gitdir/HEAD" 2>/dev/null` does not silence the failure it looks
   like it silences — **redirections are applied left to right**, so the open fails
   and prints *before* `2>` has moved stderr anywhere. A status line that writes to
   stderr writes it wherever Claude Code sends that, which is nowhere anyone looks.
   `2>/dev/null` goes **first**, at both reads.
2. **One new check was inert**, and it is the second failure mode in `CLAUDE.md`
   again. The relative-`gitdir:` check ran from the directory that *holds* the `.git`
   file, where "resolve against the file's directory" and "resolve against the cwd"
   are the same string — the mutation changed real code and nothing observable. It
   runs one directory deeper now. The assertion was fine; the **fixture** could not
   tell the two states apart.
3. **The rig destroyed a subject.** The stale-cache check read its cache file without
   testing it existed, so a missing file aborted the script and a mutation aimed at a
   *later* check never ran — while the one failure on screen pointed elsewhere. Third
   mode, and it cost a real mutation before anyone noticed.

**Phase 5 is built and committed.** `claude/statusline-command.sh`,
`claude/hooks/fleet/claude-notify.sh`, `claude/hooks/fleet/claude-tab-label.sh`,
`claude/hooks/fleet/claude-is-foreground.sh`, the seam in `claude-status.sh` that reaches
the notifier and the labeller, and `nvim/lua/claude/cockpit.lua`.
`tests/phase5-test.sh` was 61 assertions over five rigs at the end of Phase 5 — a stubbed `git` for what
the status line re-spawns, a recording stub for which of `osascript`/`lsappinfo` the
notifier calls and which it does **not**, a real tmux server for a window really
renamed, a stubbed tmux for the fleet updater's retraction, and the hook itself for
the seam. Every one has been broken on purpose;
`tests/BROKEN-ON-PURPOSE.md` has all 47, plus the three that were inert first and
what each of them turned out to be hiding.

**The status line is a port, not a redesign.** Same layout, same fields, same bars
as the `~/.claude/statusline-command.sh` that predates this repo — that design is
the user's. What changed is what it cost: **eleven processes a render down to one**,
measured at **81ms → 22ms** over twenty renders. Six `jq` became one `@tsv` row;
three `git` became zero warm behind a 3-second TTL cache; `whoami`, `hostname` and
up to three `bc` became builtins. The old file is at
`~/.claude/statusline-command.sh.pre-cockpit`.

Phase 6 split that last one further — see **Phase 6** below. The branch no longer
rides the cache at all, and **a directory that is not a repo now costs zero
processes** rather than one per three seconds.

**Three things Phase 5 found while building, before the handoff turned up.**

1. **`statusLine` was running under whatever `bash` was on the PATH.** Preflight's
   "every hook command names brew bash absolutely" walked `.hooks` only, so
   `statusLine.command` sat outside it for the whole of Phases 0–4 reading `bash
   ~/.claude/statusline-command.sh`. Invoking a script by name ignores its shebang,
   and `bash` without brew first is **3.2** — where `printf -v` into a named
   variable and character-wise `${x:0:n}` do not behave. Nothing had broken only
   because nothing under `statusLine` had needed bash 5 yet. Both the setting and
   the check are fixed.
2. **A tab label is a format string, and the topic is user text.** `rename-window`
   **format-expands its argument** — renaming to `topic #{session_name} #S` stores
   `topic i i` — and `tmux.conf` draws the stored name through `#W`, where a
   `#[fg=red]` in it is applied as **style** rather than shown. The topic is the
   first thing typed into a session, so a prompt could put tmux's state into a tab
   or restyle the status bar. `#(shell command)`, the form that would be a real
   command injection, is **not** executed — `topic #(touch /tmp/PWNED)` stored
   `topic ` and the file never appeared. `claude-tab-label.sh` doubles every `#`,
   which makes all three inert, and `tests/phase5-test.sh` asserts it against a real
   server.
3. **`rename-window` already turns `automatic-rename` off.** Measured on 3.5a: `show
   -wv` reads `on` before the call and `off` after. `new-window -n <name>` does the
   same at creation, and `tmux.conf` sets it off globally on top of both — so
   `claude-launcher.sh:283` is dead too, and is left alone only because it is Phase 2
   code with its own suite. The tab labeller's copy is gone. **It was found by a
   mutation that could not make its check fail**, which is the strongest case for
   `BROKEN-ON-PURPOSE.md` this repo has produced.

**`MAC-HANDOFF.md` arrived after Phase 5 was built, and reading it found three more
things.** It had been unreadable from this machine throughout, so the phase was built
from the README's own notes; the spec turned out to disagree in three places and to
be right in all three.

4. **The notifier deduped per session, and the spec says per session *per state*.**
   With one marker per session, a `permission` notification consumed it and the
   `done` that followed was suppressed — so you were told the thing had stopped to
   ask you something and never told it had finished. Approving a permission prompt
   fires no `UserPromptSubmit`, so nothing cleared the marker in between: the two
   collided in the ordinary case, not a corner one. Markers are now
   `notify-<sid>-<state>`. **A second permission prompt in the same turn is still
   silent** — that is the spec's behaviour, kept as specified, but it is worth
   revisiting since an unanswered prompt blocks the turn.
5. **`claude-is-foreground.sh` never existed, and its absence quietly disabled half
   of a Phase 1 rule.** The handoff defines "viewed" as *done, its pane is the active
   pane of the active window, **and** iTerm2 is frontmost*.
   `claude-fleet-update.sh` has had a seam for that helper since Phase 1 written as
   `[ ! -x "$fg" ] || "$fg"` — so with the file missing the guard was simply true, and
   a focused pane counted as viewed **with the whole terminal behind a browser**.
   Nothing failed; a `✅` you had never seen just stopped being shown. The helper is
   built now, `claude-notify.sh` shares it instead of carrying its own copy, and the
   guard requires it. It has **three** exit codes, not two, because its two callers
   degrade in opposite directions: the notifier notifies when it cannot tell, the
   fleet updater declines to mark viewed when it cannot tell.
6. **The status line's branch was a deviation, taken deliberately — and Phase 6
   closed it.** The spec says builtins — walk up to `.git`, follow a worktree's
   `gitdir:` file — and no `git` process at all. Phase 5 ran one
   `git status --porcelain=v2 --branch` behind a 3-second TTL cache instead, because
   **the Mac status line this replaced showed a dirty marker and builtins cannot see
   dirtiness**. That kept the user's feature at one process per repo per three
   seconds, and priced the free half at the expensive half's rate. The hybrid is
   built now; see **Phase 6**.

**Two smaller deviations, both written down rather than fixed.** The spec wants the
alias resolved from a `tab-aliases` file (one `alias path-component` per line,
initials for anything unlisted, resolved deepest-first up the cwd because a session's
cwd is not always a repo root) and capped at 22 with an ellipsis; this takes the alias
from the **window's own name** and caps the topic at 24 with no ellipsis. The window
name is what preserves the launcher's `~2` disambiguation and makes relabelling
idempotent, so it is not obviously worse — but it has no answer for a session started
deep inside a repo. And the spec runs the label reconcile inside
`claude-live-panes.sh`, on the hook path; this runs it from `claude-status.sh` behind
a once-per-session marker, which is fewer spawns.

**Not verified: whether the notification actually appears, and how any of it reads.**
The notifier's gates are driven against stubs, but that a macOS notification banner
is really drawn — and that the Notification permission is granted for whatever posts
it — is a thing only eyes can settle. Same for whether 24 characters of topic is the
right tab width and whether the ported status line reads well in truecolor. Rounds
5a–5d of `MANUAL-TEST.md`. **Round 5b is the one most likely to need something
granted rather than fixed:** the banner is posted through `osascript`, so macOS
attributes it to Script Editor, and if notifications are off for that the gates will
all behave correctly and nothing will appear. *(2026-09-27: worse than that. Script
Editor was never listed at all, so there was nothing to grant. The banner is iTerm2's
OSC 9 now; see `claude-notify.sh`.)*

**Phase 4 is built and pinned.** `claude-diff-popup.sh` (the geometry),
`claude-diff.sh` (the picker), `claude-diff-preview.sh` (delta, cached),
`claude-changed-files.sh`, and `Alt d`. `tests/review-test.sh` is 29 assertions over
four rigs, and the last one drives the whole gesture **at a real keyboard**: `Alt d`
draws the picker (read off the client's own pty, because a popup cannot be
capture-paned), `Alt d` again closes it, `Tab Tab Tab Enter` puts three files in the
editor in the order they were marked with the first on screen, and the next key
proves the popup is gone. A repo path containing both a single quote and parentheses
opens correctly, which the Windows version documented as a known break. All fifteen
checks have been broken on purpose — two of them turned out to be inert first, and
`tests/BROKEN-ON-PURPOSE.md` says why.

**Not verified: how it reads.** 118 columns of side-by-side delta is a judgement for
your eyes — Round 3c of `MANUAL-TEST.md`.

**Phase 3 is built and pinned.** `claude-edit.sh`, `claude-edit-attach.sh`,
`claude-open.sh`, `claude-split.sh`, `claude-edit-toggle.sh`, `claude-divider.sh`,
`nvim/lua/claude/init.lua`, and `Alt e` / `Alt .` / `Alt ,`. `tests/editor-test.sh`
runs four rigs, 63 assertions: the argv-to-expression path with no tmux at all; a
recording tmux stub for the calls that must **not** happen; a live nvim for the
module and the socket; and the whole flow on a real server with a **real attached
client** — no editor, `Alt e`, the window lands after `main`, the file is on screen,
the view attaches as a second UI at 79 of 200 columns, and `Alt e` again zooms it
away without closing it. Every check has been broken on purpose and watched to fail;
`tests/BROKEN-ON-PURPOSE.md` records all fourteen.

**Not verified: the keys themselves, and how it feels.** The scripts are driven
directly and the bindings are asserted to be in the root table, but `Alt e` has not
been pressed by a finger. That is Round 3b of `MANUAL-TEST.md`, and the
`:qa`-then-`Alt e` rebuild is the step worth doing first — it is the case that was
unrecoverable on the Windows machine.

**Phase 2 is built and pinned.** `Alt a` switcher, `Alt s` launcher with the
two-level RESUME, `Alt /` menu (`Alt ?` until 2026-10-11), the repo scan and the
popup bindings. The launcher builds its rows in **65ms** warm, against 604ms on
the Windows machine, and the drill reaches a worktree's conversations — the case
that read as a lost session there.

The resolver is ~30 lines against 380, because a tmux popup is not a pane and so
cannot be mistaken for the pane it covers. Every binding passes `#{pane_id}`, and
the resolver **validates** it rather than trusting it, because whether tmux
format-expands a `display-popup` command is verification step 2 and that still
cannot be run without an attached client.

**The popup wrapper is now measured too, and it changed two things.**
`tests/pickers-test.sh` still drives the real fzf in a real *pane*, because that is
where the picker logic lives — but with a client attachable (see "A client without a
keyboard") the popup itself was finally exercised, and it says the `#{pane_id}` those
bindings pass **never arrives**: `display-popup` does not expand formats in its
shell-command. The resolver validates rather than trusts, so the pickers have always
been taking the fallback and the fallback is right. Popup *geometry* is numbers only,
which is a correction Phase 4 has to build around rather than a detail.

**Phase 1 is built and pinned.** Hooks, state files, discovery, the fleet renderer,
the Stop breadcrumb, `settings.json`. `tests/hooks-test.sh` drives a recording tmux
stub, because the claims that matter are about calls that must *not* happen.

**Not yet done: the two-instance acceptance run end to end.** The individual pieces
are each verified — the renderer draws `👀 2` against two real Claude sessions, and
discovery finds both and excludes a plain shell — but a full
`👀 2 → ●1 👀 1 → ✅ label` cycle through this repo's own `settings.json` has not
been observed. Isolating it behind `CLAUDE_CONFIG_DIR` kept failing for unrelated
reasons (lost auth, a turn that ended in 0s), and running it for real means
cutting over from `~/projects/terminalSetup`. **That is the first item after
cutover**, not something to assume.

**Phase 0 is built and pinned.** `tmux/tmux.conf`, `claude/hooks/lib/claude-theme.sh`,
`install.sh`, `tests/preflight.sh`, and `tests/BROKEN-ON-PURPOSE.md` — the record of
every check being made to fail on purpose.

**Preflight is clean, with nothing skipped.** The skips that used to sit here were
carriers Phase 5 had not built; both are resolved — `claude/statusline-command.sh`
exists, and `nvim/lua/plugins/colorscheme.lua` never will, so it is out of the
carrier list rather than skipped forever. The four prerequisites preflight used to
fail on are installed:

```bash
brew install bash fd && brew upgrade git-delta && brew install --cask font-caskaydia-cove-nerd-font
```

`install.sh` refuses to do anything until brew bash exists, because every script
here names it by absolute path in its shebang.

That was the end of Phase 0. **Every bullet it listed as next has since been built or
settled**, and none is still open: the Claude Code TUI theme in Phase 0 itself,
labels and notifications and the status line in Phase 5, the status line's branch in
Phase 6, and the LazyVim tree — "the first thing here that has to decide what to do
about a config the user already owns" — decided in Phase 5 by not touching it. The
shell was the last of them and it needed no code: `~/.zshrc` already ran
`zoxide init zsh` without `--cmd cd`, which is the only thing that bullet asked for.
The pickup list at the top of this section records it as closed.
