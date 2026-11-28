#!/opt/homebrew/bin/bash
# The desktop's mutation rig: every mutation in tests/DESKTOP-BROKEN-ON-PURPOSE.md
# that can be kept, kept as one that RUNS, against tests/desktop-preflight.sh.
#
#   bash tests/desktop-mutation-test.sh            every mutation below
#   bash tests/desktop-mutation-test.sh NAME...    just those
#   bash tests/desktop-mutation-test.sh --list     names, suites, what each expects
#
# A COPY of tests/mutation-test.sh, made on 2026-11-29 when the desktop's checks moved
# into a preflight of their own ahead of moving to a repo of their own. The rows are
# the ones that rig held for yabai/ skhd/ sketchybar/ borders/ btop/ lib/, names and
# anchors unchanged; only their suite changed. The machinery below the rows is the
# cockpit rig's, and its reasoning is written up there and in
# tests/BROKEN-ON-PURPOSE.md (2026-09-27, the rig that keeps these runnable).
#
# Nothing here touches the live system. Each mutation is made in a SCRATCH COPY of the
# working tree and the suite is run from inside that copy; the suite finds its subject
# through its own `cd "$(dirname "$0")/.."`, so a copy tests itself.
#
# A mutation scores only when all four hold, one per way a check turns out inert
# (CLAUDE.md, "A check that cannot fail is worse than none"):
#
#   the anchor is found exactly once   otherwise INERT: the mutation did not apply
#   the file differs afterwards        otherwise INERT: it applied and changed nothing
#   the suite passes UNMUTATED first   otherwise BASELINE: a red suite kills everything
#   the expected text is on a FAIL line  otherwise WRONG: it failed, but not for this.
#
# Adding one: `mut <name> <suite> <file> <old> <new> <expected>`. <old> must occur once
# in <file>; to delete a line, include its newline in <old> with $'...\n'. Add the row
# to DESKTOP-BROKEN-ON-PURPOSE.md too, and run it once against the fix to see it killed.
#
# The baselines need the desktop RUNNING: skhd, yabai, sketchybar and borders, and the
# cockpit installed for desk-cross (4f reads ~/.claude/hooks/lib/claude-theme.sh).
# keys-follow and keys-relative need skhd/local.skhdrc to exist.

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

# The window manager (preflight 4c). The yabai-layout one needs yabai RUNNING: with
# it stopped the check skips, and the rig rightly reports that as WRONG.
mut skhd-meta desktop-preflight.sh skhd/skhdrc \
    'ctrl + alt - h : /opt/homebrew/bin/yabai -m window --focus west' \
    'alt - h : /opt/homebrew/bin/yabai -m window --focus west' \
    "binds the terminal's Meta layer"
# alt+shift is the Meta layer too, and Option-Shift typing: no longer skhd's.
mut skhd-shifted desktop-preflight.sh skhd/skhdrc \
    'ctrl + alt - b : ' 'alt + shift - b : ' \
    "binds the terminal's Meta layer: alt + shift - b"
mut skhd-relpath desktop-preflight.sh skhd/skhdrc \
    ': /opt/homebrew/bin/yabai --restart-service' ': yabai --restart-service' \
    'calls yabai relative to PATH'
mut yabai-mouse desktop-preflight.sh yabai/yabairc \
    'config mouse_modifier         ctrl' 'config mouse_modifier         cmd' \
    'takes a click the terminal or browser uses'
mut yabai-layout desktop-preflight.sh yabai/yabairc \
    'config layout                 bsp' 'config layout                 float' \
    "yabai's live layout is"
# The keys sheet: a chord whose command has no English, and one chord dropped (its
# key glyph lost, so one row is a key short).
mut keys-raw desktop-preflight.sh skhd/skhdrc \
    '-m space --rotate 90' '-m space --mirror y-axis' \
    'keys sheet has no English for'
mut keys-drop desktop-preflight.sh skhd/keys-sheet.sh \
    "0x2C) printf '/' ;;" '0x2C) ;;' \
    'keys sheet shows'
# The app keys (decision 28): every `open -a` chord is named by the app it opens.
mut keys-app desktop-preflight.sh skhd/keys-sheet.sh \
    '*"/usr/bin/open -a "*)' '*"/usr/bin/open -a XX"*)' \
    'keys sheet has no English for'

# This Mac's own app keys and rules, in local files git ignores (decision 28, amended
# 2026-11-29). The rows break the committed .example, which 4c checks by the same
# rules as the real file, because a row cannot name a file that a clone lacks.
mut skhd-local-meta desktop-preflight.sh skhd/local.skhdrc.example \
    'ctrl + alt - v : ' 'alt - v : ' \
    "binds the terminal's Meta layer: alt - v (local.skhdrc.example)"
mut skhd-local-relpath desktop-preflight.sh skhd/local.skhdrc.example \
    '/usr/bin/open -a "Example VPN"' 'yabai -m window --focus west' \
    'calls yabai relative to PATH'
mut skhd-local-junk desktop-preflight.sh skhd/local.skhdrc.example \
    'ctrl + alt - w : /usr/bin/open' 'ctrl + alt - w /usr/bin/open' \
    'local.skhdrc.example has a line that is not a chord'
mut keys-local-raw desktop-preflight.sh skhd/local.skhdrc.example \
    '/usr/bin/open -a "Example VPN"' '/opt/homebrew/bin/yabai -m space --mirror y-axis' \
    '(local.skhdrc.example)'
mut yabai-local-parse desktop-preflight.sh yabai/local.yabairc.example \
    "app='^Example VPN\$'          manage=off" "app='^Example VPN\$'          manage=off )" \
    'parse: yabai/local.yabairc.example'
mut skhd-load desktop-preflight.sh skhd/skhdrc \
    $'.load "local.skhdrc"\n' '' \
    'skhdrc does not .load'
mut yabai-source desktop-preflight.sh yabai/yabairc \
    '&& source "${BASH_SOURCE[0]%/*}/local.yabairc"' '&& : "${BASH_SOURCE[0]%/*}/local.yabairc"' \
    'yabairc does not source local.yabairc'
# The sheet following the .load. These two need skhd/local.skhdrc to EXIST, as
# yabai-layout needs yabai running: without one there is nothing to drop, and the rig
# rightly reports SURVIVED. The rig's copy is of the working tree, so it has one here.
mut keys-follow desktop-preflight.sh skhd/keys-sheet.sh \
    '[ "$depth" -lt 4 ] && [ -r "$target" ]' '[ "$depth" -lt 0 ] && [ -r "$target" ]' \
    'keys sheet shows'
mut keys-relative desktop-preflight.sh skhd/keys-sheet.sh \
    '[[ "$target" == /* ]] || target="$dir/$target"' ':' \
    'keys sheet shows'

# The bar (preflight 4d). The baseline needs sketchybar running.
# The clock's timer, by its item: the CPU figure has an update_freq=30 of its own, so
# the bare 'update_freq=30' this row first anchored on came to match twice.
mut sb-poll desktop-preflight.sh sketchybar/sketchybarrc \
    '--set clock update_freq=30' '--set clock update_freq=5' \
    'sketchybar polls faster than every 30s'
mut sb-relpath desktop-preflight.sh sketchybar/plugins/update.sh \
    '"$DESK_TIMEOUT" 2 "$SB" "${args[@]}"' '"$DESK_TIMEOUT" 2 sketchybar "${args[@]}"' \
    'sketchybar calls a binary relative to PATH'
mut sb-height desktop-preflight.sh yabai/yabairc \
    'external_bar           all:28:0' 'external_bar           all:24:0' \
    'bar height: sketchybar is 28, yabai reserves 24'

# The focus border (preflight 4e). The baseline needs borders running.
mut borders-relpath desktop-preflight.sh borders/bordersrc \
    '/opt/homebrew/bin/borders style=round' 'borders style=round' \
    'calls borders relative to PATH'
# The focused colour, which has been CT_ORANGE since the Outback Dusk palette; the row
# was written against CT_BLUE and found nothing.
mut borders-hex desktop-preflight.sh borders/bordersrc \
    'active_color="$(argb "$CT_ORANGE")"' 'active_color=0xfff5993f' \
    'literal colours; take them from lib/desk-lib.sh'

# The desktop's own library (preflight 4f). desk-cross reads the LIVE
# ~/.claude/hooks/lib/claude-theme.sh, so its baseline needs the cockpit installed.
mut desk-cross desktop-preflight.sh lib/desk-lib.sh \
    "CT_ORANGE='#f5993f'" "CT_ORANGE='#f5993e'" \
    'desk-lib.sh and claude-theme.sh disagree'
mut desk-depth desktop-preflight.sh sketchybar/plugins/cpu.sh \
    '. "${BASH_SOURCE[0]%/*}/../../lib/desk-lib.sh"' '. "${BASH_SOURCE[0]%/*}/../lib/desk-lib.sh"' \
    'which is not lib/desk-lib.sh from there'
mut desk-unsourced desktop-preflight.sh sketchybar/plugins/wifi.sh \
    $'. "${BASH_SOURCE[0]%/*}/../../lib/desk-lib.sh"\n' '' \
    'does not source lib/desk-lib.sh'
mut desk-name desktop-preflight.sh sketchybar/sketchybarrc \
    'color="$(argb "$CT_BG_DARK")"' 'color="$(argb "$CT_BG_DRK")"' \
    'uses CT_BG_DRK, which lib/desk-lib.sh does not define'
mut sb-hex desktop-preflight.sh sketchybar/sketchybarrc \
    'label.color="$(argb "$CT_BLUE")"' 'label.color=0xff6f9ef2' \
    'sketchybar has 1 literal colours'
mut btop-hex desktop-preflight.sh btop/themes/outback-dusk.theme \
    'theme[main_bg]="#211f30"' 'theme[main_bg]="#211f31"' \
    'has #211f31, which is not in lib/desk-lib.sh'
mut keys-theme desktop-preflight.sh skhd/keys.sh \
    '$DIR/../lib/desk-lib.sh}' '$DIR/../claude/hooks/lib/claude-theme.sh}' \
    "skhd/keys.sh reads its palette from '../claude/hooks/lib/claude-theme.sh'"
mut desk-reach desktop-preflight.sh sketchybar/plugins/update.sh \
    'lock="$DESK_LOCKS_DIR/sketchybar"' 'lock="$HOME/.claude/status/locks/sketchybar"' \
    'desktop code reaches into the cockpit'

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
