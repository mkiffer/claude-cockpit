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

# The bar (preflight 4d). The baseline needs sketchybar running.
mut sb-poll preflight.sh sketchybar/sketchybarrc \
    'update_freq=30' 'update_freq=5' \
    'sketchybar polls faster than every 30s'
mut sb-relpath preflight.sh sketchybar/plugins/update.sh \
    '"$CLAUDE_TIMEOUT" 2 "$SB" "${args[@]}"' '"$CLAUDE_TIMEOUT" 2 sketchybar "${args[@]}"' \
    'sketchybar calls a binary relative to PATH'
mut sb-height preflight.sh yabai/yabairc \
    'external_bar           all:28:0' 'external_bar           all:24:0' \
    'bar height: sketchybar is 28, yabai reserves 24'

# The focus border (preflight 4e). The baseline needs borders running.
mut borders-relpath preflight.sh borders/bordersrc \
    '/opt/homebrew/bin/borders style=round' 'borders style=round' \
    'calls borders relative to PATH'
mut borders-hex preflight.sh borders/bordersrc \
    'active_color="$(argb "$CT_BLUE")"' 'active_color=0xff6f9ef2' \
    'literal colours; take them from claude-theme.sh'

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

# The editor's server, since it went headless for its own window (README decision 24).
mut edit-headless editor-test.sh claude/hooks/editor/claude-edit.sh \
    '"$NVIM" --headless --listen "$sock"' '"$NVIM" --listen "$sock"' \
    'the editor server draws a UI of its own'
mut edit-title editor-test.sh claude/hooks/editor/claude-edit.sh \
    $'    -c "set title titlestring=$CLAUDE_EDIT_TITLE" \\\n' '' \
    'the server sets no window title'
# The editor's window (claude-edit-window.sh, README decisions 24 and 25).
mut ewin-gate editor-test.sh claude/hooks/editor/claude-edit-window.sh \
    'case "$p" in */tmux-"$UID"/default) return 0 ;; esac' 'return 0' \
    'the desktop was reached from a server that is not the user'
mut ewin-insert editor-test.sh claude/hooks/editor/claude-edit-window.sh \
    $'    [ -n "$EW_TERM" ] && ew_yabai -m window "$EW_TERM" --insert east\n' '' \
    'insert/open order is wrong'
mut ewin-move editor-test.sh claude/hooks/editor/claude-edit-window.sh \
    $'        ew_yabai -m window "$id" --space "$EW_TERM_SPACE"\n' '' \
    'the window was left on the space macOS picked'
mut ewin-hidden editor-test.sh claude/hooks/editor/claude-open.sh \
    'ew_desktop && desk=-d' 'ew_desktop && desk=' \
    'the edit window was not built with -d'
# The way back from the editor (claude-edit-back.sh, desktop() in init.lua; decision 26).
mut back-desktop editor-test.sh claude/hooks/editor/claude-edit.sh \
    $'    -c "lua require(\'claude\').desktop()" "${files[@]}"' $'    "${files[@]}"' \
    'the server never calls desktop()'
mut back-map editor-test.sh nvim/lua/claude/init.lua \
    $'  map("<M-h>", M.left, "claude: window left, or back to the terminal")\n' '' \
    'the way back is not mapped in every mode'
mut back-edge editor-test.sh nvim/lua/claude/init.lua \
    'if vim.fn.winnr("h") == vim.fn.winnr() then' 'if false then' \
    'Alt h at the edge did not cross'
mut back-record editor-test.sh claude/hooks/editor/claude-edit-window.sh \
    $'    [ -n "$EW_TERM" ] && printf \'%s\' "$EW_TERM" > "$CLAUDE_DIR/edit-term" 2>/dev/null\n' '' \
    'edit-term is'
mut back-fallback editor-test.sh claude/hooks/editor/claude-edit-back.sh \
    $'ew_scan\n[ -n "$EW_TERM" ] && ew_yabai -m window --focus "$EW_TERM"\n' '' \
    'the way back gave up when its record was stale'
# The centre line as yabai's ratio (ew_ratio in claude-edit-window.sh; decision 26).
mut ratio-call editor-test.sh claude/hooks/editor/claude-edit-window.sh \
    $'    ew_yabai -m window "$EW_TERM" --ratio "abs:$r"\n' $'    :\n' \
    'the split was not set to 0.65'
mut ratio-side editor-test.sh claude/hooks/editor/claude-edit-window.sh \
    $'    [ "$EW_TERM_SIDE" = second ] && r=$(( 100 - r ))\n' '' \
    'the ratio ignored which side the terminal is on'
mut ratio-cols editor-test.sh claude/hooks/editor/claude-edit-window.sh \
    'EW_TOTAL=$(( cols * (EW_TERM_W + EW_ED_W) / EW_TERM_W ))' 'EW_TOTAL="$cols"' \
    'the clamp measured the terminal alone'
mut ratio-space editor-test.sh claude/hooks/editor/claude-edit-window.sh \
    $'    [ -n "$EW_ED_SPACE" ] && [ "$EW_ED_SPACE" = "$EW_TERM_SPACE" ] || return 1\n' '' \
    'a ratio was set between windows on different spaces'
mut ratio-create editor-test.sh claude/hooks/editor/claude-edit-window.sh \
    $'    ew_ratio "$DIV_PCT" "$total"\n' '' \
    "the new window was left at yabai's split"
mut ratio-map editor-test.sh nvim/lua/claude/init.lua \
    $'  map("<M-.>", function() M.divider("right") end, "claude: centre line right")\n' '' \
    'the way back is not mapped in every mode'
# The editor follows the conversation (claude-edit-follow.sh; decision 25).
mut follow-gate editor-test.sh claude/hooks/editor/claude-edit-follow.sh \
    $'ew_desktop || exit 0\n' '' \
    'the follower acted for a server that is not the user'
mut follow-walk editor-test.sh claude/hooks/editor/claude-edit-follow.sh \
    'd="${d%/*}"' 'd=""' \
    'the editor is on'
mut follow-main editor-test.sh claude/hooks/editor/claude-edit-follow.sh \
    'case "$wname" in main|edit|'"''"') break ;; esac' 'case "$wname" in edit|'"''"') break ;; esac' \
    'switching to main moved the editor'
mut follow-rounds editor-test.sh claude/hooks/editor/claude-edit-follow.sh \
    'for round in 1 2 3; do' 'for round in 1; do' \
    'the editor stopped at'
mut follow-lock editor-test.sh claude/hooks/editor/claude-edit-follow.sh \
    'claude_lock "$CLAUDE_LOCKS_DIR/edit-follow" || exit 0' 'claude_lock "$CLAUDE_LOCKS_DIR/edit-follow"' \
    'a follower queued behind the lock'
mut follow-hook preflight.sh tmux/tmux.conf \
    $'set-hook -g session-window-changed "run-shell -b \\"~/.claude/hooks/editor/claude-edit-follow.sh \'#{session_id}\'\\""\n' '' \
    'no follower on session-window-changed'
mut follow-quote preflight.sh tmux/tmux.conf \
    "claude-edit-follow.sh '#{session_id}'" 'claude-edit-follow.sh #{session_id}' \
    'its session id is unquoted'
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
    # A COPY CANNOT TOUCH THE DESKTOP. A mutation that opens claude-edit-window.sh's
    # gate lets section D of editor-test.sh, which runs the copy's own hooks, reach
    # the real yabai and osascript. On 2026-09-29 that opened a real iTerm2 window,
    # and iTerm gave it the real $HOME, so it attached to the user's live editor. In
    # a copy both are /usr/bin/false. The suites that stub them rewrite these same
    # lines, so they still see their stubs.
    perl -pi -e 's{^CLAUDE_YABAI=.*}{CLAUDE_YABAI=/usr/bin/false}; s{^CLAUDE_OSASCRIPT=.*}{CLAUDE_OSASCRIPT=/usr/bin/false}' \
        "$1/claude/hooks/lib/claude-lib.sh"
    grep -q '^CLAUDE_OSASCRIPT=/usr/bin/false$' "$1/claude/hooks/lib/claude-lib.sh" || {
        printf 'mutation-test: could not disarm the desktop in the copy; refusing to run\n' >&2
        exit 1
    }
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
