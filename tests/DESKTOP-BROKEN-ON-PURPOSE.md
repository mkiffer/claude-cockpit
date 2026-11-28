# The desktop's checks, broken on purpose

The desktop's half of `tests/BROKEN-ON-PURPOSE.md`, split out on 2026-11-29 with the
checks themselves: preflight 4c (the window manager), 4d (the bar), 4e (the focus
border) and 4f (the desktop's palette and library) moved from `tests/preflight.sh` to
`tests/desktop-preflight.sh`, section numbers kept, and their rig rows from
`tests/mutation-test.sh` to `tests/desktop-mutation-test.sh`, names kept.

**The entries below are moved, not rewritten,** so their dates and wording are the
ones they were written with. Where one says `tests/mutation-test.sh`, the row is in
`tests/desktop-mutation-test.sh` now. Where one says preflight for 4c-4f, it is
`tests/desktop-preflight.sh`. Where one says the preflight baseline is red on 1b or
6c, that was the cockpit's preflight, which these checks shared until the split; the
desktop's baseline has neither.

| Check | Mutation | Failure seen |
|---|---|---|
| one palette, btop (4f since 2026-11-29, against `lib/desk-lib.sh`) | `cpu_box` `#4a4566` → `#4a4567` in btop/themes/outback-dusk.theme | `has #4a4567, which is not in claude-theme.sh` (now `... not in lib/desk-lib.sh`) |

## 2026-11-29 — the split: sections 1 and 2, copied

`tests/desktop-preflight.sh` carries a copy of the cockpit's section 1, cut to the
tools the desktop calls (brew bash, jq, gtimeout, the font), and of section 2 (parse,
no literal tab, no unbraced expansion before a glyph), scoped to yabai/ skhd/
sketchybar/ borders/ btop/ lib/ and the desktop's own `tests/desktop-*` files. The
cockpit's section 2 now walks everything else through one `cockpit_find`. A copy that
lints the wrong files is the "applied and changed nothing" mode, so both sides were
broken at once, in one `rsync -a` scratch copy, every change confirmed with `cmp`, and
both preflights run there. Each named only its own side's files:

| Check | Mutation | Desktop preflight | Cockpit preflight |
|---|---|---|---|
| every script parses | `if then fi` appended to `sketchybar/plugins/cpu.sh` and to `claude/hooks/lib/claude-theme.sh` | `parse: sketchybar/plugins/cpu.sh` | `parse: claude/hooks/lib/claude-theme.sh` |
| no literal tab | a tab appended to `skhd/keys.sh`, `tests/desktop-mutation-test.sh` and `claude/hooks/fleet/claude-status.sh` | `literal tabs in: skhd/keys.sh tests/desktop-mutation-test.sh` | `literal tabs in: claude/hooks/fleet/claude-status.sh` |
| no unbraced expansion before a glyph | `X="$DESK_X` + ellipsis appended to `lib/desk-lib.sh`, `X="$CL_X` + ellipsis to `claude/hooks/fleet/claude-notify.sh` | `lib/desk-lib.sh:103: ...` | `claude/hooks/fleet/claude-notify.sh:204: ...` |
| gtimeout present | the desktop preflight run with `PATH=/usr/bin:/bin` | `gtimeout missing` | (not run) |

On the unmutated tree the two parse counts add up to the cockpit's old count plus the
two new `tests/desktop-*.sh` files, so no script is linted twice or by neither. None of
these is a rig row. Section 2's subject is every file, which a one-anchor row cannot
name, and section 1's is the machine's PATH, which a scratch copy does not hold.
`jq` was not broken: this Mac's `/usr/bin/jq` is Apple's, so taking brew off PATH
leaves one.

## 2026-09-27 — preflight 4c, the window manager

| Check | Mutation | Failure seen |
|---|---|---|
| yabairc is executable | `chmod -x yabai/yabairc` in a scratch copy, confirmed `! -x` before the run | `yabai/yabairc is not executable` |
| no skhd chord on the Meta layer | `ctrl + alt - h` → `alt - h` | `skhdrc binds the terminal's Meta layer: alt - h` |
| yabai by absolute path | `: /opt/homebrew/bin/yabai --restart-service` → `: yabai --restart-service` | `skhdrc calls yabai relative to PATH` |
| mouse modifier leaves clicks alone | `mouse_modifier ctrl` → `cmd` | `mouse_modifier cmd takes a click the terminal or browser uses` |
| the live layout is the file's | `layout bsp` → `float` | `yabai's live layout is 'bsp', yabairc sets 'float'` |

**The first row is by hand because the rig mutates text, not modes.** The scratch
copy is made with `rsync -a`, which keeps the bit, so the unmutated copy passes it.

The other four are rows in `tests/mutation-test.sh` (`skhd-meta`, `skhd-relpath`,
`yabai-mouse`, `yabai-layout`), all four killed on 2026-09-27. The baseline needs
skhd running, and skhd needs Accessibility, a click in System Settings.
`yabai-layout` also needs yabai running: with it stopped the check
skips, and the rig reports that as WRONG, correctly.

### 2026-10-03 — 4c, the keys sheet

| Check | Mutation | Failure seen |
|---|---|---|
| every chord has English | skhdrc `-m space --rotate 90` → `-m space --mirror y-axis` | `keys sheet has no English for: yabai -m space --mirror y-axis` |
| no chord dropped | keys-sheet.sh `0x2C) printf '/' ;;` → `0x2C) ;;` | `keys sheet shows 25 of skhdrc's 26 chords` |

The second one drops a single key, not every key. A check that only noticed an
empty sheet would pass it. Both are rows in `tests/mutation-test.sh` (`keys-raw`,
`keys-drop`).

### 2026-10-04 — 1b, the iTerm2 profile, and the app keys

The two 1b rows of this entry stay in `tests/BROKEN-ON-PURPOSE.md`, with 1b.

| Check | Mutation | Failure seen |
|---|---|---|
| every app chord has English | keys-sheet.sh `*"/usr/bin/open -a "*)` → `*"/usr/bin/open -a XX"*)` | `keys sheet has no English for: /usr/bin/open -a "Google Chrome"` |

This row is `keys-app` in `tests/desktop-mutation-test.sh`.

### 2026-10-08 — 4c, a wallpaper click does not reveal the desktop

| Check | Mutation | Failure seen |
|---|---|---|
| reveal-on-click is off | a scratch plist with `EnableStandardClickToShowDesktop` true, via `PREFLIGHT_WM_PLIST` | `macOS reveals the desktop on a wallpaper click (1), and a yabai focus can be one` |
| ... and unset is not off | a scratch plist without the key | `... (unset, so Always) ...` |

The live setting, 0 since the user changed it, passed. The subject is macOS's own
preference, which the rig's scratch copy does not contain, so neither row is in
`tests/mutation-test.sh`.

### 2026-10-11 — 4c, skhd moves to Opt-Shift

The Meta-layer rule was "no chord of only alt and shift". With every chord now
Opt-Shift it became "no bare alt, and no alt+shift on a key whose shifted character
tmux binds", the list read from tmux.conf. The Claude menu moved from `M-?` to `M-/`
on the same day, so that list is empty today and the second half guards the next
binding. Each mutation was made in an `rsync -a` scratch copy, confirmed to differ,
and preflight run there:

| Check | Mutation | Failure seen |
|---|---|---|
| no bare-alt chord | skhdrc `alt + shift - h` → `alt - h` | `skhdrc binds the terminal's Meta layer: alt - h` |
| no alt+shift on a key tmux binds shifted | tmux.conf `bind -n M-a display-popup` → `M-B` | `skhdrc binds the terminal's Meta layer: alt + shift - b` |
| ... and the tmux list was read at all | tmux.conf `bind -n M-h if` → `M-y` | `read no M- bindings from tmux.conf, where M-h is one` |

All three are rows in `tests/mutation-test.sh` (`skhd-meta`, its anchor moved;
`skhd-shifted`; `skhd-mkeys`). The rig cannot score them yet, because preflight's
baseline is red on 1b (above).

### 2026-10-27 — 4c, skhd moves to Ctrl-Opt, Meh and Hyper

With no chord on Opt-Shift any more, the rule went back to "no chord of only alt and
shift", and the tmux.conf reading went with it: there is no shifted exception left
to read for. So `skhd-mkeys` was deleted, its subject gone, and `skhd-shifted` now
mutates skhdrc instead of tmux.conf. Each mutation was made in an `rsync -a` scratch
copy, confirmed to differ with `cmp`, and preflight run there:

| Check | Mutation | Failure seen |
|---|---|---|
| no bare-alt chord | skhdrc `ctrl + alt - h` → `alt - h` | `skhdrc binds the terminal's Meta layer: alt - h` |
| no alt+shift chord | skhdrc `ctrl + alt - b : ` → `alt + shift - b : ` | `skhdrc binds the terminal's Meta layer: alt + shift - b` |
| ... and skhd's own names pass | skhdrc `ctrl + alt + shift - h : ` → `meh - h : ` | none: `none of 36 bindings is only alt and shift`, as it should |

The third is the check's other side: `meh` and `hyper` are words, not `ctrl`, and a
rule that read them as alt-only would refuse a valid file. The first two are rows in
`tests/mutation-test.sh` (`skhd-meta`, `skhd-shifted`). Preflight's baseline is red
on 6c, the editor's stale-socket test, which fails the same with this change stashed.

### 2026-11-29 — 4c, this Mac's own app keys go local

The app keys and the window rule that name this Mac's own apps moved to
`skhd/local.skhdrc` and `yabai/local.yabairc`, which git ignores. skhdrc `.load`s the
first and yabairc sources the second (README decision 28). 4c now holds the local
files, and their committed `.example`s, to skhdrc's rules. A rig row cannot name a
file a clone lacks, or the apps it holds, so the rows break the examples. The rule
code is the same loop either way:

| Check | Mutation | Failure seen |
|---|---|---|
| no Meta-layer chord, in the example | `ctrl + alt - v : ` → `alt - v : ` | `skhd binds the terminal's Meta layer: alt - v (local.skhdrc.example)` |
| yabai by absolute path, in the example | the VPN placeholder's command → `yabai -m window --focus west` | `skhdrc calls yabai relative to PATH: yabai -m window --focus west` |
| every line a comment or a chord | the `w` line loses its ` : ` | `skhd/local.skhdrc.example has a line that is not a chord: ...` |
| the example's chords have English | the VPN placeholder's command → `.../yabai -m space --mirror y-axis` | `keys sheet has no English for: yabai -m space --mirror y-axis (local.skhdrc.example)` |
| the local rules parse | yabai example `manage=off` → `manage=off )` | `parse: yabai/local.yabairc.example` |
| skhdrc loads the local file | skhdrc `.load "local.skhdrc"` line deleted | `skhdrc does not .load "local.skhdrc": ...` |
| yabairc sources it | `&& source "...local.yabairc"` → `&& : "..."` | `yabairc does not source local.yabairc: ...` |
| the sheet follows the `.load` | keys-sheet.sh depth bound `-lt 4` → `-lt 0` | `keys sheet shows 34 of skhd's 36 chords` |
| ... relative to skhdrc's directory | keys-sheet.sh `target="$dir/$target"` → `:` | `keys sheet shows 34 of skhd's 36 chords` |

All nine are rows in `tests/mutation-test.sh` (`skhd-local-meta`,
`skhd-local-relpath`, `skhd-local-junk`, `keys-local-raw`, `yabai-local-parse`,
`skhd-load`, `yabai-source`, `keys-follow`, `keys-relative`). The last two need
`skhd/local.skhdrc` to exist: without it there is nothing for the sheet to drop, and
the rig reports SURVIVED. The rig copies the working tree, so on this Mac it has one.

The real local files were broken once by hand, all four at once in an `rsync -a`
scratch copy, confirmed with `diff`, with preflight run there. Each failure line
below names a different check, and each appeared:

| Check | Mutation in the real local file | Failure seen |
|---|---|---|
| no Meta-layer chord | `ctrl + alt - v : ` → `alt - v : ` | `skhd binds the terminal's Meta layer: alt - v (local.skhdrc)` |
| every chord has English | the `w` command → `.../yabai -m space --mirror y-axis` | `keys sheet has no English for: yabai -m space --mirror y-axis (skhd)` |
| every line a comment or a chord | a line `this is not a chord` appended | `skhd/local.skhdrc has a line that is not a chord: this is not a chord` |
| the local rules parse | yabai `manage=off` → `manage=off )` | `parse: yabai/local.yabairc` |

The last check is new for a reason found in skhd's source: a loaded file that does
not parse frees the whole mode map, so one bad line there costs every chord in
skhdrc, Hyper-R included. A MISSING file only warns, which is why nothing requires
one to exist.

---

## 2026-09-27 — preflight 4d, the bar

| Check | Mutation | Failure seen |
|---|---|---|
| sketchybarrc is executable | `chmod -x sketchybar/sketchybarrc` in a scratch copy, confirmed `! -x` before the run | `sketchybar/sketchybarrc is not executable` |
| no timer faster than 30s | clock `update_freq=30` → `5` | `sketchybar polls faster than every 30s: update_freq=5` |
| sketchybar by absolute path | update.sh's `"$SB"` → bare `sketchybar` | `sketchybar calls a binary relative to PATH` |
| one bar height | yabairc `external_bar all:28:0` → `all:24:0` | `bar height: sketchybar is 28, yabai reserves 24` |

The first row is by hand for the reason 4c's is. The other three are rows in
`tests/mutation-test.sh` (`sb-poll`, `sb-relpath`, `sb-height`). The baseline needs
sketchybar running.

---

## 2026-09-27 — preflight 4e, the focus border

| Check | Mutation | Failure seen |
|---|---|---|
| borders by absolute path | `/opt/homebrew/bin/borders style=round` → `borders style=round` | `borders/bordersrc calls borders relative to PATH` |
| colours from the palette | `active_color="$(argb "$CT_ORANGE")"` → `active_color=0xfff5993f` | `borders/bordersrc has 1 literal colours; take them from claude-theme.sh` (`lib/desk-lib.sh` since 2026-11-29) |

Rows in `tests/mutation-test.sh` (`borders-relpath`, `borders-hex`). The baseline needs
borders running.

---

## 2026-11-08 — 4c, warp falls through to the space beside

`skhd/warp-or-space.sh` is a new command on the Meh h and l chords, so the keys
sheet needs English for it, and preflight 4c's existing check is what holds it. Made
in an `rsync -a` scratch copy, confirmed to differ with `cmp`, preflight run there:

| Check | Mutation | Failure seen |
|---|---|---|
| every chord has English | keys-sheet.sh's `*"warp-or-space.sh "*)` line deleted | `keys sheet has no English for: $HOME/.config/skhd/warp-or-space.sh west` |

Not in `tests/mutation-test.sh`: preflight's baseline is red on `editor-test.sh`'s
stale-socket check, which the rig would score as BASELINE. The script itself moves
real windows, so it has no suite. It was run live on 2026-11-08 with two throwaway
iTerm windows on empty spaces, covering each of its branches: alone in the last space
(nothing), east of the last (a new space), west into an existing one, a plain warp,
and one real Meh-l through skhd.

---

## 2026-11-29 — preflight 4f, the desktop's own library

sketchybar, borders and the keys sheet stopped reaching into the cockpit. They source
`lib/desk-lib.sh` (sketchybar's plugins, `bordersrc`) or parse it (`skhd/keys.sh`)
instead of `~/.claude/hooks/lib/claude-lib.sh` and `claude-theme.sh`. The btop row
moved out of section 4 into 4f with them. Every row below is in
`tests/mutation-test.sh`. Each was first applied to a scratch copy and its diff
read, to confirm it landed, and was then run through the rig and killed.

| Check | Mutation | Failure seen |
|---|---|---|
| the copy matches the installed cockpit palette (`desk-cross`) | `CT_ORANGE='#f5993f'` → `'#f5993e'` in `lib/desk-lib.sh` | `desk-lib.sh and claude-theme.sh disagree (< desk-lib, > cockpit): < CT_ORANGE=#f5993e > CT_ORANGE=#f5993f` |
| the source path really is desk-lib.sh from there (`desk-depth`) | cpu.sh's `../../lib/desk-lib.sh` → `../lib/desk-lib.sh` | `sketchybar/plugins/cpu.sh sources ../lib/desk-lib.sh, which is not lib/desk-lib.sh from there` |
| a script using its names sources it (`desk-unsourced`) | delete wifi.sh's source line | `sketchybar/plugins/wifi.sh uses the desktop palette or lock but does not source lib/desk-lib.sh` |
| every name used is defined (`desk-name`) | sketchybarrc `$CT_BG_DARK` → `$CT_BG_DRK` | `desktop: sketchybar/sketchybarrc uses CT_BG_DRK, which lib/desk-lib.sh does not define` |
| the bar restates no colour (`sb-hex`) | sketchybarrc front_app `label.color="$(argb "$CT_BLUE")"` → `label.color=0xff6f9ef2` | `sketchybar has 1 literal colours; take them from lib/desk-lib.sh` |
| btop's hexes are desk-lib.sh's (`btop-hex`) | `theme[main_bg]="#211f30"` → `"#211f31"` | `theme: btop/themes/outback-dusk.theme has #211f31, which is not in lib/desk-lib.sh` |
| the keys sheet parses desk-lib.sh (`keys-theme`) | keys.sh's THEME default back to `$DIR/../claude/hooks/lib/claude-theme.sh` | `skhd/keys.sh reads its palette from '../claude/hooks/lib/claude-theme.sh', not lib/desk-lib.sh` |
| no desktop code line reaches into the cockpit (`desk-reach`) | update.sh's lock → `$HOME/.claude/status/locks/sketchybar` | `desktop code reaches into the cockpit (.claude/ or claude/hooks/):` |

**The cross-check reads the LIVE `~/.claude/hooks/lib/claude-theme.sh`**, on purpose:
the desktop repo will have no `claude/` of its own. So `desk-cross` needs the cockpit
installed for its baseline, and it compares a scratch copy's `desk-lib.sh` with the
real install, which is the main checkout's file, not the copy's.
`PREFLIGHT_CLAUDE_THEME=/nonexistent` shows the skip. With that one exception, the
4f checks read only `$REPO`.

**`desk-cross` also fails the btop row**, because btop carries `#f5993f`. That is
correct: the mutated copy no longer has btop's colour. The expected text is the
cross-check's own.

**Every check that loops over files fails when it finds nothing.** The source check,
the name check and the reach check each count what they looked at, and fail on zero
rather than passing, so a `find` that stopped matching cannot pass them.

**Two rows had gone INERT and were re-anchored** (the "mutation did not apply" mode):

- `sb-poll` anchored on the bare `update_freq=30`. When the CPU item got a timer of
  its own the anchor started matching twice, and the rig refused to apply it. It now
  anchors on `--set clock update_freq=30`.
- `borders-hex` anchored on `active_color="$(argb "$CT_BLUE")"`. The focused colour has
  been `CT_ORANGE` since the Outback Dusk palette, so the anchor matched nothing. The
  table above already said `CT_ORANGE`, so the prose had moved on and the rig had not.
