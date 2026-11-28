#!/opt/homebrew/bin/bash
# Every mutation in tests/BROKEN-ON-PURPOSE.md that can be kept, kept as one that RUNS.
# That file is the prose record and stays the reasoning; this is the part that can be
# re-run after a change moves the code a check was written against.
#
#   bash tests/mutation-test.sh            every mutation below
#   bash tests/mutation-test.sh NAME...    just those
#   bash tests/mutation-test.sh --list     names, suites, what each expects
#
# Nothing here touches the live system. The repo is the machine -- ~/.claude/hooks is a
# symlink into it -- so a mutation made in place would be a broken cockpit for as long
# as the suite ran. Each mutation is made in a SCRATCH COPY of the working tree and the
# suite is run from inside that copy; every suite finds its subject through its own
# `cd "$(dirname "$0")/.."`, so a copy tests itself.
#
# A mutation scores only when all four hold, one per way a check turns out inert
# (CLAUDE.md, "A check that cannot fail is worse than none"):
#
#   the anchor is found exactly once   otherwise INERT: the mutation did not apply
#   the file differs afterwards        otherwise INERT: it applied and changed nothing
#   the suite passes UNMUTATED first   otherwise BASELINE: a red suite kills everything
#   the expected text is on a FAIL line  otherwise WRONG: it failed, but not for this.
#                                        The text alone is not enough -- a check's ok
#                                        message can carry the same words (Phase 3).
#
# Adding one: `mut <name> <suite> <file> <old> <new> <expected>`. <old> must occur once
# in <file>; to delete a line, include its newline in <old> with $'...\n'. Add the row
# to BROKEN-ON-PURPOSE.md too, and run it once against the fix to see it killed.

set -u
cd "$(dirname "$0")/.." || exit 1
REPO=$(pwd)
BASH5=/opt/homebrew/bin/bash
PY=/usr/bin/python3
TO=gtimeout
SUITE_TIMEOUT=900

M_NAME=(); M_SUITE=(); M_FILE=(); M_OLD=(); M_NEW=(); M_WANT=()
mut() { M_NAME+=("$1"); M_SUITE+=("$2"); M_FILE+=("$3"); M_OLD+=("$4"); M_NEW+=("$5"); M_WANT+=("$6"); }

# --- the mutations -----------------------------------------------------------------
# Seeded 2026-09-27 with the checks that backlog items 2-6 (README, Catching up with
# Windows) will move code under: the fleet updater and the hook seam, the launcher,
# the diff preview's cache, and instance discovery. claude_lock has no check at all
# yet; item 5 brings one, and its mutation goes here with it.

# The broken form is spelled with the ellipsis as bytes: written out literally it IS
# the defect, and preflight's glyph lint flags this file -- correctly -- for holding it.
mut fleet-clip hooks-test.sh claude/hooks/fleet/claude-fleet-update.sh \
    'CLIP="${CLIP}…"' 'CLIP="$CLIP'$'\xe2\x80\xa6''"' \
    'two long names: renderer exited'
mut hook-stdout hooks-test.sh claude/hooks/fleet/claude-fleet-update.sh \
    $'mv -f "$cache.tmp-$$" "$cache"\n' $'mv -f "$cache.tmp-$$" "$cache"\nprintf \'%s\' "$markup"\n' \
    "a hook's stdout goes into the conversation"
# The check's own guard: a jq path that finds nothing must not read as "silent".
mut hook-stdout-ran hooks-test.sh tests/hooks-test.sh \
    "'.hooks[\$e][]?.hooks[]?.command'" "'.hook[\$e][]?.hooks[]?.command'" \
    'the check below is inert'
mut fleet-retract phase5-test.sh claude/hooks/fleet/claude-fleet-update.sh \
    '"$CLAUDE_MARKERS/notify-$sid"-* 2>/dev/null' '2>/dev/null' \
    'retraction failed'
mut status-sweep phase5-test.sh claude/hooks/fleet/claude-status.sh \
    'idle|running) rm -f "$notify" "$notify"-* "$viewed"' 'idle|running) rm -f "$notify" "$viewed"' \
    'markers survived a running state'
mut panes-role hooks-test.sh claude/hooks/fleet/claude-live-panes.sh \
    $'    [ -n "$role" ] && continue' $'    :' \
    'an editor view was counted as an instance'
mut panes-shell hooks-test.sh claude/hooks/fleet/claude-live-panes.sh \
    'case "$cmd" in claude|node) ;;' 'case "$cmd" in claude|node|zsh) ;;' \
    'a shell was counted as an instance'
# 2026-11-06: the profile command opens a new session on the dashboard.
mut window-dashboard pickers-test.sh iterm/cockpit-window.sh \
    '-n main "${BASH_SOURCE[0]}" --dashboard' '-n main' \
    'did not open on the dashboard'
mut window-leak pickers-test.sh iterm/cockpit-window.sh \
    'exec "$TMUX_BIN" new -A -s claude -n main' 'exec "$TMUX_BIN" new -A -s claude -e CLAUDE_LAUNCHER_STARTUP=1 -n main' \
    "the dashboard's mode leaked"
mut window-login pickers-test.sh iterm/cockpit-window.sh \
    $'claude-launcher.sh"\n    exec -l ' $'claude-launcher.sh"\n    exec ' \
    'did not leave a login shell'
mut window-attach pickers-test.sh iterm/cockpit-window.sh \
    'exec "$TMUX_BIN" new -A -s claude -n main' 'exec "$TMUX_BIN" new -s claude -n main' \
    'reopening did not attach'
mut window-catch pickers-test.sh iterm/cockpit-window.sh \
    $'claude-launcher.sh"\n    exec -l "${SHELL:-/bin/zsh}"' $'claude-launcher.sh"\n    exit 1' \
    'took the session with it'
mut launcher-exit pickers-test.sh claude/hooks/pickers/claude-launcher.sh \
    $'at that shell opened a second one instead of closing the window.\n        exit 0' \
    $'at that shell opened a second one instead of closing the window.\n        [ "$startup" = "1" ] && exec -l "$SHELL"\n        exit 0' \
    'typing exit at the'
mut launcher-owner pickers-test.sh claude/hooks/pickers/claude-launcher.sh \
    '[ -n "$owner" ] || { names+=' '{ names+=' \
    'a worktree offered a NEW row'
mut launcher-close pickers-test.sh claude/hooks/pickers/claude-launcher.sh \
    $'        --bind "$(ct_fzf_close_bind alt-s)" \\\n' '' \
    'has no alt-s close binding'
mut preview-seal review-test.sh claude/hooks/review/claude-diff-preview.sh \
    $'        [ "${_dp_lines[-1]}" = "$_dp_sent" ] || continue\n' '' \
    'an unsealed file was served as a complete render'

# The window manager (preflight 4c). The yabai-layout one needs yabai RUNNING: with
# it stopped the check skips, and the rig rightly reports that as WRONG.
mut skhd-meta preflight.sh skhd/skhdrc \
    'ctrl + alt - h : /opt/homebrew/bin/yabai -m window --focus west' \
    'alt - h : /opt/homebrew/bin/yabai -m window --focus west' \
    "binds the terminal's Meta layer"
# alt+shift is the Meta layer too, and Option-Shift typing: no longer skhd's.
mut skhd-shifted preflight.sh skhd/skhdrc \
    'ctrl + alt - b : ' 'alt + shift - b : ' \
    "binds the terminal's Meta layer: alt + shift - b"
mut skhd-relpath preflight.sh skhd/skhdrc \
    ': /opt/homebrew/bin/yabai --restart-service' ': yabai --restart-service' \
    'calls yabai relative to PATH'
mut yabai-mouse preflight.sh yabai/yabairc \
    'config mouse_modifier         ctrl' 'config mouse_modifier         cmd' \
    'takes a click the terminal or browser uses'
mut yabai-layout preflight.sh yabai/yabairc \
    'config layout                 bsp' 'config layout                 float' \
    "yabai's live layout is"
# The keys sheet: a chord whose command has no English, and one chord dropped (its
# key glyph lost, so one row is a key short).
mut keys-raw preflight.sh skhd/skhdrc \
    '-m space --rotate 90' '-m space --mirror y-axis' \
    'keys sheet has no English for'
mut keys-drop preflight.sh skhd/keys-sheet.sh \
    "0x2C) printf '/' ;;" '0x2C) ;;' \
    'keys sheet shows'
# The app keys (decision 28): every `open -a` chord is named by the app it opens.
mut keys-app preflight.sh skhd/keys-sheet.sh \
    '*"/usr/bin/open -a "*)' '*"/usr/bin/open -a XX"*)' \
    'keys sheet has no English for'

# This Mac's own app keys and rules, in local files git ignores (decision 28, amended
# 2026-11-29). The rows break the committed .example, which 4c checks by the same
# rules as the real file, because a row cannot name a file that a clone lacks.
mut skhd-local-meta preflight.sh skhd/local.skhdrc.example \
    'ctrl + alt - v : ' 'alt - v : ' \
    "binds the terminal's Meta layer: alt - v (local.skhdrc.example)"
mut skhd-local-relpath preflight.sh skhd/local.skhdrc.example \
    '/usr/bin/open -a "Example VPN"' 'yabai -m window --focus west' \
    'calls yabai relative to PATH'
mut skhd-local-junk preflight.sh skhd/local.skhdrc.example \
    'ctrl + alt - w : /usr/bin/open' 'ctrl + alt - w /usr/bin/open' \
    'local.skhdrc.example has a line that is not a chord'
mut keys-local-raw preflight.sh skhd/local.skhdrc.example \
    '/usr/bin/open -a "Example VPN"' '/opt/homebrew/bin/yabai -m space --mirror y-axis' \
    '(local.skhdrc.example)'
mut yabai-local-parse preflight.sh yabai/local.yabairc.example \
    "app='^Example VPN\$'          manage=off" "app='^Example VPN\$'          manage=off )" \
    'parse: yabai/local.yabairc.example'
mut skhd-load preflight.sh skhd/skhdrc \
    $'.load "local.skhdrc"\n' '' \
    'skhdrc does not .load'
mut yabai-source preflight.sh yabai/yabairc \
    '&& source "${BASH_SOURCE[0]%/*}/local.yabairc"' '&& : "${BASH_SOURCE[0]%/*}/local.yabairc"' \
    'yabairc does not source local.yabairc'
# The sheet following the .load. These two need skhd/local.skhdrc to EXIST, as
# yabai-layout needs yabai running: without one there is nothing to drop, and the rig
# rightly reports SURVIVED. The rig's copy is of the working tree, so it has one here.
mut keys-follow preflight.sh skhd/keys-sheet.sh \
    '[ "$depth" -lt 4 ] && [ -r "$target" ]' '[ "$depth" -lt 0 ] && [ -r "$target" ]' \
    'keys sheet shows'
mut keys-relative preflight.sh skhd/keys-sheet.sh \
    '[[ "$target" == /* ]] || target="$dir/$target"' ':' \
    'keys sheet shows'

# The bar (preflight 4d). The baseline needs sketchybar running.
# The clock's timer, by its item: the CPU figure has an update_freq=30 of its own, so
# the bare 'update_freq=30' this row first anchored on came to match twice.
mut sb-poll preflight.sh sketchybar/sketchybarrc \
    '--set clock update_freq=30' '--set clock update_freq=5' \
    'sketchybar polls faster than every 30s'
mut sb-relpath preflight.sh sketchybar/plugins/update.sh \
    '"$DESK_TIMEOUT" 2 "$SB" "${args[@]}"' '"$DESK_TIMEOUT" 2 sketchybar "${args[@]}"' \
    'sketchybar calls a binary relative to PATH'
mut sb-height preflight.sh yabai/yabairc \
    'external_bar           all:28:0' 'external_bar           all:24:0' \
    'bar height: sketchybar is 28, yabai reserves 24'

# The focus border (preflight 4e). The baseline needs borders running.
mut borders-relpath preflight.sh borders/bordersrc \
    '/opt/homebrew/bin/borders style=round' 'borders style=round' \
    'calls borders relative to PATH'
# The focused colour, which has been CT_ORANGE since the Outback Dusk palette; the row
# was written against CT_BLUE and found nothing.
mut borders-hex preflight.sh borders/bordersrc \
    'active_color="$(argb "$CT_ORANGE")"' 'active_color=0xfff5993f' \
    'literal colours; take them from lib/desk-lib.sh'

# The desktop's own library (preflight 4f). desk-cross reads the LIVE
# ~/.claude/hooks/lib/claude-theme.sh, so its baseline needs the cockpit installed.
mut desk-cross preflight.sh lib/desk-lib.sh \
    "CT_ORANGE='#f5993f'" "CT_ORANGE='#f5993e'" \
    'desk-lib.sh and claude-theme.sh disagree'
mut desk-depth preflight.sh sketchybar/plugins/cpu.sh \
    '. "${BASH_SOURCE[0]%/*}/../../lib/desk-lib.sh"' '. "${BASH_SOURCE[0]%/*}/../lib/desk-lib.sh"' \
    'which is not lib/desk-lib.sh from there'
mut desk-unsourced preflight.sh sketchybar/plugins/wifi.sh \
    $'. "${BASH_SOURCE[0]%/*}/../../lib/desk-lib.sh"\n' '' \
    'does not source lib/desk-lib.sh'
mut desk-name preflight.sh sketchybar/sketchybarrc \
    'color="$(argb "$CT_BG_DARK")"' 'color="$(argb "$CT_BG_DRK")"' \
    'uses CT_BG_DRK, which lib/desk-lib.sh does not define'
mut sb-hex preflight.sh sketchybar/sketchybarrc \
    'label.color="$(argb "$CT_BLUE")"' 'label.color=0xff6f9ef2' \
    'sketchybar has 1 literal colours'
mut btop-hex preflight.sh btop/themes/outback-dusk.theme \
    'theme[main_bg]="#211f30"' 'theme[main_bg]="#211f31"' \
    'has #211f31, which is not in lib/desk-lib.sh'
mut keys-theme preflight.sh skhd/keys.sh \
    '$DIR/../lib/desk-lib.sh}' '$DIR/../claude/hooks/lib/claude-theme.sh}' \
    "skhd/keys.sh reads its palette from '../claude/hooks/lib/claude-theme.sh'"
mut desk-reach preflight.sh sketchybar/plugins/update.sh \
    'lock="$DESK_LOCKS_DIR/sketchybar"' 'lock="$HOME/.claude/status/locks/sketchybar"' \
    'desktop code reaches into the cockpit'

# The notifier's banner, since it became iTerm2's OSC 9 (2026-09-27).
mut notify-sanitize phase5-test.sh claude/hooks/fleet/claude-notify.sh \
    $'text="${text//[![:print:]]/?}"\n' '' \
    'a control character in the repo name reached the tty'
mut notify-client phase5-test.sh claude/hooks/fleet/claude-notify.sh \
    '[ "$act" -gt "$best" ] &&' '[ -z "$tty" ] &&' \
    'the banner went to the wrong client'
mut notify-sound phase5-test.sh claude/hooks/fleet/claude-notify.sh \
    'sound=/System/Library/Sounds/Ping.aiff ;;' 'sound="" ;;' \
    'no sound on permission'
mut notify-silent phase5-test.sh claude/hooks/fleet/claude-notify.sh \
    'finished";         sound="" ;;' 'finished";         sound=/System/Library/Sounds/Ping.aiff ;;' \
    'a finished turn should not make a sound'

# The editors, one per window (README decision 30). Every row reads the stub's argv
# log or a live nvim, never a script's text.
mut route-window editor-test.sh claude/hooks/editor/claude-open.sh \
    '[ "${f% *}" = "$origin_win" ] && { ed_pane="${f#* }"; break; }' '{ ed_pane="${f#* }"; break; }' \
    'the open went to another window'
mut route-review review-test.sh claude/hooks/editor/claude-open.sh \
    '[ "${f% *}" = "$origin_win" ] && { ed_pane="${f#* }"; break; }' '{ ed_pane="${f#* }"; break; }' \
    "the nasty repo's Enter did not build its own editor"
mut open-role editor-test.sh claude/hooks/editor/claude-open.sh \
    'ctmux set -p -t "$new" @claude-role editor \; set -p -t "$new" @claude-edit-origin "$origin"' ':' \
    'the new pane was not tagged by claude-open'
mut open-width editor-test.sh claude/hooks/editor/claude-open.sh \
    '-t "$origin" -l "$DIV_ED_COLS"' '-t "$origin"' \
    'no editor was split off the origin at 79 columns'
mut open-fallback editor-test.sh claude/hooks/editor/claude-open.sh \
    $'    [ -n "$new" ] || new=$(ctmux split-window -h -t "$origin" \\\n' $'    [ -n "$new" ] || new=$(: \\\n' \
    'a refused width left the window with no editor'
mut open-bare editor-test.sh claude/hooks/editor/claude-open.sh \
    $'    [ ${#files[@]} -gt 0 ] || [ -n "$note" ] || return 0\n' '' \
    'a bare focus spent a process'
mut open-self editor-test.sh claude/hooks/editor/claude-open.sh \
    '[ "$origin" != "$ed_pane" ] && ctmux set -p' 'ctmux set -p' \
    'the editor was recorded as its own way back'
mut open-client editor-test.sh claude/hooks/editor/claude-open.sh \
    $'    [ -n "$(ctmux list-clients -F \'#{client_tty}\')" ] || return 0\n' '' \
    'an editor was built or focused with no client attached'
mut toggle-window editor-test.sh claude/hooks/editor/claude-edit-toggle.sh \
    'if [ -n "$o" ] && [ "$(ctmux display -p -t "$o" '"'"'#{window_id}'"'"')" = "$CR_WINDOW" ]; then' 'if [ -n "$o" ]; then' \
    'Alt e followed an origin into another window'
mut toggle-fallback editor-test.sh claude/hooks/editor/claude-edit-toggle.sh \
    '[ -n "$p" ] && [ -z "$r" ] && { ctmux select-pane -t "$p"; exit 0; }' ':' \
    'a vanished origin left the keyboard in the editor'
mut div-perwindow editor-test.sh claude/hooks/editor/claude-divider.sh \
    'div_editor_cols "$pct" "${p#* }"' 'div_editor_cols "$pct" "$width"' \
    'the editors were not resized as one call to 69 and 65'
mut div-onecall editor-test.sh claude/hooks/editor/claude-divider.sh \
    $'        [ ${#cmds[@]} -gt 0 ] && cmds+=(\';\')\n' '' \
    'the editors were not resized as one call to 69 and 65'
mut div-noeditor editor-test.sh claude/hooks/editor/claude-divider.sh \
    $'    [ ${#eds[@]} -gt 0 ] || return 0\n' '' \
    'with no editor to show it'
mut edit-headless editor-test.sh claude/hooks/editor/claude-edit.sh \
    '"$NVIM" --listen "$sock"' '"$NVIM" --headless --listen "$sock"' \
    'the editor was not started as --listen'
mut edit-setup editor-test.sh claude/hooks/editor/claude-edit.sh \
    '--cmd "$PRELOAD" --cmd "$SETUP"' '--cmd "$PRELOAD"' \
    'setup() is not called with --cmd'
mut edit-dir editor-test.sh claude/hooks/editor/claude-edit.sh \
    $'[ ${#files[@]} -eq 0 ] && files=(.)\n' '' \
    'with no files the editor was not pointed at'
mut edit-sockopt editor-test.sh claude/hooks/editor/claude-edit.sh \
    $'[ -n "$pane" ] && ctmux set -p -t "$pane" @claude-edit-sock "$sock"\n' '' \
    '@claude-edit-sock was not set'
mut edit-sockname editor-test.sh claude/hooks/editor/claude-edit.sh \
    'sock="$CLAUDE_DIR/edit-$spid-${pane#%}.sock"' 'sock="$CLAUDE_DIR/edit-${pane#%}.sock"' \
    'the editor did not bind edit-777-4.sock'
mut edit-stale editor-test.sh claude/hooks/editor/claude-edit.sh \
    $'        rm -f "$sock" 2>/dev/null\n' '' \
    'with the corpse cleared'
mut edit-live editor-test.sh claude/hooks/editor/claude-edit.sh \
    'sock="${sock%.sock}-$$.sock"' ':' \
    'the live socket was not stepped around'
mut lua-autoread editor-test.sh nvim/lua/claude/init.lua \
    'pcall(vim.cmd.checktime)' 'local _ = 0' \
    'after FocusGained'
mut no-switch-hook preflight.sh tmux/tmux.conf \
    $'bind -n \'M-,\' run-shell -b "~/.claude/hooks/editor/claude-divider.sh left \'#{window_width}\'"\n' \
    $'bind -n \'M-,\' run-shell -b "~/.claude/hooks/editor/claude-divider.sh left \'#{window_width}\'"\nset-hook -g session-window-changed "run-shell -b true"\n' \
    'a window switch runs something'
mut lib-ghcup-path hooks-test.sh claude/hooks/lib/claude-lib.sh \
    'for _d in "$HOME/.ghcup/bin" "$HOME/.cabal/bin"; do' 'for _d in; do' \
    'left a bare PATH without'

# --- which to run ------------------------------------------------------------------
if [ "${1:-}" = "--list" ]; then
    for i in "${!M_NAME[@]}"; do
        printf '%-16s %-16s %s\n' "${M_NAME[$i]}" "${M_SUITE[$i]}" "${M_WANT[$i]}"
    done
    exit 0
fi
PICK=()
if [ $# -eq 0 ]; then
    PICK=("${!M_NAME[@]}")
else
    for want in "$@"; do
        hit=""
        for i in "${!M_NAME[@]}"; do [ "${M_NAME[$i]}" = "$want" ] && { PICK+=("$i"); hit=1; }; done
        [ -n "$hit" ] || { printf 'no mutation named %s (--list)\n' "$want" >&2; exit 2; }
    done
fi

TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT

# A copy of the WORKING TREE, uncommitted edits included -- the thing under test is
# what is live, and what is live is the working tree. .git stays behind: no suite
# reads the repo's history, and it is most of the bytes.
fresh_copy() {   # <dir>
    rm -rf "$1"; mkdir -p "$1"
    rsync -a --exclude .git "$REPO/" "$1/"
}

# Colour is stripped before matching, so the check is on the words a person reads.
run_suite() {   # <copy> <suite> -> $OUT, $RC
    OUT=$("$TO" "$SUITE_TIMEOUT" "$BASH5" "$1/tests/$2" 2>&1 | perl -pe 's/\e\[[0-9;]*m//g')
    # The exit status is lost through the pipe, so ask the output: every suite ends
    # with "N passed, M failed", and one that died or timed out before it failed.
    local tail; tail=$(printf '%s\n' "$OUT" | perl -ne 'print if /^\d+ passed, \d+ failed/' | tail -1)
    if [[ "$tail" =~ ^[0-9]+\ passed,\ 0\ failed ]]; then RC=0; else RC=1; fi
}

fail_lines() { printf '%s\n' "$OUT" | perl -ne 'print if /\bFAIL\b/'; }

# --- baseline: every suite involved passes on the unmutated copy -------------------
declare -A BASE_OK=()
fresh_copy "$TMP/base"
for i in "${PICK[@]}"; do
    s="${M_SUITE[$i]}"
    [ -n "${BASE_OK[$s]+set}" ] && continue
    printf 'baseline %s ... ' "$s"
    run_suite "$TMP/base" "$s"
    if [ "$RC" -eq 0 ]; then BASE_OK[$s]=1; echo ok
    else BASE_OK[$s]=0; echo FAILED; fail_lines | sed -n '1,10p'; fi
done
echo

# --- each mutation -----------------------------------------------------------------
killed=0; other=0
for i in "${PICK[@]}"; do
    name="${M_NAME[$i]}"; s="${M_SUITE[$i]}"; f="${M_FILE[$i]}"; want="${M_WANT[$i]}"
    if [ "${BASE_OK[$s]}" != 1 ]; then
        printf '  BASELINE %-16s %s fails unmutated, so nothing it says counts\n' "$name" "$s"
        other=$((other+1)); continue
    fi
    w="$TMP/m-$name"; fresh_copy "$w"
    if ! msg=$(OLD="${M_OLD[$i]}" NEW="${M_NEW[$i]}" "$PY" - "$w/$f" <<'PY'
import os, sys
p = sys.argv[1]
s = open(p, encoding="utf-8").read()
old, new = os.environ["OLD"], os.environ["NEW"]
n = s.count(old)
if n != 1:
    print(f"anchor found {n} times")
    sys.exit(3)
open(p, "w", encoding="utf-8").write(s.replace(old, new))
PY
    ); then
        printf '  INERT    %-16s %s: %s\n' "$name" "$f" "$msg"; other=$((other+1)); rm -rf "$w"; continue
    fi
    if cmp -s "$REPO/$f" "$w/$f"; then
        printf '  INERT    %-16s %s is byte-identical after the mutation\n' "$name" "$f"
        other=$((other+1)); rm -rf "$w"; continue
    fi
    run_suite "$w" "$s"
    if [ "$RC" -eq 0 ]; then
        printf '  SURVIVED %-16s %s still passes -- the check cannot see this\n' "$name" "$s"
        other=$((other+1))
    elif fail_lines | W="$want" perl -ne 'BEGIN{$w=$ENV{W}} $h=1 if index($_,$w)>=0; END{exit !$h}'; then
        printf '  killed   %-16s %s: %s\n' "$name" "$s" "$want"
        killed=$((killed+1))
    else
        printf '  WRONG    %-16s %s failed, but not with "%s":\n' "$name" "$s" "$want"
        fail_lines | sed 's/^/             /'
        other=$((other+1))
    fi
    rm -rf "$w"
done

printf '\n%d killed, %d not\n' "$killed" "$other"
[ "$other" -eq 0 ]
