# mac-desktop-dotfiles

A personal macOS setup, published for reference. It is one Mac's window manager,
keyboard and bar, and the decisions below were measured on that Mac: read them for
the reasoning rather than as instructions for yours.

**`install-desktop.sh` replaces config paths with symlinks into this repo.** It links
`~/.config/yabai`, `~/.config/skhd`, `~/.config/sketchybar`, `~/.config/borders` and
`~/.config/btop/themes`, so an edit here is live at once. It refuses to overwrite a
real file or directory at any of those paths, and repoints a link that is not its own
only with `--force`.

**This Mac's own app keys are not in the repo.** `skhd/local.skhdrc` and
`yabai/local.yabairc` are gitignored; skhdrc loads the first and yabairc sources the
second (decision 28). Make your own from the examples, then edit them:

```bash
cp skhd/local.skhdrc.example skhd/local.skhdrc
cp yabai/local.yabairc.example yabai/local.yabairc
```

Without them nothing breaks: the keys they hold are simply absent, and
`install-desktop.sh` says which file is missing.

This is the desktop half of `claude-cockpit`, split out of it in 2026-11. The decision
numbers are that README's, kept as they were, so a comment that says "decision 22"
still finds its entry. `DESKTOP-MANUAL-TEST.md` holds the checks that need a human.

## Decisions

### Settled 2026-09-27: the window manager

A second interview, after yabai was installed. `yabai/yabairc` and `skhd/skhdrc` are
linked into `~/.config` by `install-desktop.sh`; preflight 4c holds the lines below.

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
    Chrome's DevTools, Finder's move and Hide Others, and Cmd reaches a remote-desktop
    app as the Windows key. A Ctrl-Shift hold on the space bar was refused for the tmux
    prefix, Alt-Space, that it would share a key with. History: Ctrl-Opt until
    2026-10-11, then Opt-Shift, which was easier on the Keychron but cost
    Option-Shift+letter in every app; that types again.
18. **bsp everywhere, with gaps**; fixed-size and transient windows float by rule.
19. **SIP is partly off, for yabai's scripting addition, and the addition loads ONLY
    AFTER `yabai/patch-sa-abi.sh`.** Reversed on 2026-09-28; it was "SIP stays on".
    `csrutil enable --without fs --without debug --without nvram` plus the
    `-arm64e_preview_abi` boot argument, per yabai's wiki (DESKTOP-MANUAL-TEST Round 6a, with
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
    - **Keys (skhdrc, *apps*):** `b` Chrome, `c` Claude desktop, `v` a VPN client,
      `w` a remote-desktop app, `s` System Settings, each `/usr/bin/open -a`: it focuses the
      app or launches it, and goes to its space if it is elsewhere. No yabai rule
      pins any of them. `Return` opens a plain iTerm window from any app
      (`skhd/plain-window.sh`), and never the cockpit, even when the cockpit has no
      window. It took 0.3s here, and a `mkdir` lock that exits keeps a held chord to
      one window.
    - **This Mac's own app keys live in gitignored local files** (2026-11-29, so the
      repo can be public without naming the apps this Mac runs). `v` and `w` are in
      `skhd/local.skhdrc`, which skhdrc pulls in with `.load "local.skhdrc"` in its
      *apps* section; the VPN client's float rule is in `yabai/local.yabairc`, which
      yabairc sources if it is readable. Each has a committed `.example` with
      placeholder apps. From skhd 0.3.9's `parse.c`: a relative `.load` is read from
      the directory of the path skhd opened skhdrc by, `~/.config/skhd`, the link
      into this repo; a **missing** file costs one warning in skhd's log and nothing
      else, so a fresh clone needs no empty one; but a loaded file that does **not
      parse** frees the whole mode map, every chord in skhdrc with it. So preflight
      4c holds the local files, when they exist, to skhdrc's rules plus one more:
      every line is a comment or a plain chord. The keys sheet reads the local file
      at the `.load`, so its chords stay in the *apps* section.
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

## Theme

The palette is the cockpit's **Outback Dusk**; `claude-cockpit`'s README has the
whole table. sketchybar, borders, btop and the keys sheet take it from
`lib/desk-lib.sh`, a copy of the `CT_` lines in the cockpit's
`claude/hooks/lib/claude-theme.sh`, so that the desktop works without the cockpit
installed. Preflight 4f compares the copy with `~/.claude/hooks/lib/claude-theme.sh`
when that file exists, and skips when it does not.

**btop** has `btop/themes/outback-dusk.theme`, which uses only palette hexes, so preflight
section 4f checks it against `lib/desk-lib.sh`. `install-desktop.sh` links the *themes
directory*, not `btop.conf`: btop rewrites its config on every exit, so a linked config
would mean btop writing into the repo. The one line that selects the theme, `color_theme =
"outback-dusk"`, lives in the user's `~/.config/btop/btop.conf`.

## The lock screen

Seen 2026-10-05. With the Mac at the lock screen, loginwindow turns on secure keyboard
entry. skhd then exits at start (`/tmp/skhd_$USER.err.log`: "secure keyboard entry is
enabled by ... 'loginwindow'! abort..") and launchd keeps respawning it, so preflight
says "skhd is not running". At the same time `yabai -m query --spaces` and
`--displays` printed only `[`, even after a yabai restart, while single queries
(`--space 1`, `--display`) still worked. Unlocking fixed both with no other change.
Found 2026-10-08: the iPad is a Sidecar display (display 2, west of the monitor,
space 4), and the first broken `--displays` output had an empty entry before the
monitor, so Sidecar connecting or dropping may be the real cause of the empty lists
rather than the lock. **If skhd is down or yabai's lists are empty, check the skhd log
for the secure-input line and unlock before debugging further.**

## Status

Since 2026-09-27 `~/.config/yabai` and `~/.config/skhd` are links (decisions
16-20), and `~/.config/sketchybar` and `~/.config/borders` (22, 23). Raycast (21) is
installed but configured in its own store, not here.

### The desktop layer, open as of 2026-09-29

yabai, skhd, Raycast, sketchybar and borders (decisions 16–23) are built, committed
and running. The threads left open, in the order they matter:

1. **`yabai/yabairc`'s 5-point gaps are the user's own change** (from 2 and 1), made
   live on 2026-09-28 and committed with this list. Keep them.
2. **Every `brew upgrade yabai` needs two things re-run** by hand, in a real pane:
   DESKTOP-MANUAL-TEST Round 6a step 5 (the sudoers hash) and `sudo yabai/patch-sa-abi.sh &&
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
6. **DESKTOP-MANUAL-TEST Round 6a step 7 is unticked.** Ctrl-Opt-N following its window,
   and a click on a space in the bar, both need a real key and a real click.
   Screenshots work: `screencapture -x` after the user granted Screen Recording on
   2026-09-28.
