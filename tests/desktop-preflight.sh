#!/usr/bin/env bash
# The desktop's half of preflight: yabai, skhd, sketchybar, borders, btop and the
# library they share (lib/). Everything checkable without a keyboard. Prints its own
# count -- never hardcode that number anywhere, including in a commit message.
#
# Split out of tests/preflight.sh on 2026-11-29, ahead of the desktop moving to a repo
# of its own. The section numbers are the ones these checks had there (1, 2, 4c-4f),
# because README and tests/DESKTOP-BROKEN-ON-PURPOSE.md name them by number. Sections 1
# and 2 are COPIES of the cockpit's, cut down to what the desktop uses and scoped to
# the desktop's paths; tests/preflight.sh scopes its own section 2 to everything else.
#
# THIS FILE IS DELIBERATELY bash 3.2 SAFE, like tests/preflight.sh and for its reason:
# one of its jobs is to TELL YOU brew bash is missing, which it cannot do if it needs
# brew bash to run. No associative arrays, no mapfile, no ${x^^} in here.
#
# A check that cannot fail reads as coverage and is worse than none. Every section
# below has been broken on purpose and watched to fail;
# tests/DESKTOP-BROKEN-ON-PURPOSE.md records what was changed and what the failure
# looked like, and tests/desktop-mutation-test.sh keeps the runnable ones.

set -u
cd "$(dirname "$0")/.." || exit 1
REPO=$(pwd)

PASS=0; FAIL=0; SKIP=0
ok()   { PASS=$((PASS+1)); printf '  \033[32mok\033[0m   %s\n' "$1"; }
bad()  { FAIL=$((FAIL+1)); printf '  \033[31mFAIL\033[0m %s\n' "$1"; [ $# -gt 1 ] && printf '       %s\n' "$2"; }
skip() { SKIP=$((SKIP+1)); printf '  \033[33mskip\033[0m %s\n' "$1"; [ $# -gt 1 ] && printf '       %s\n' "$2"; }
sect() { printf '\n\033[1m%s\033[0m\n' "$1"; }

BREW_PREFIX=$(brew --prefix 2>/dev/null || echo /opt/homebrew)
BREW_BASH="$BREW_PREFIX/bin/bash"

# The desktop's own paths. Section 2 lints these and the desktop's own tests; 4f's
# reach check walks the folders.
DESK_DIRS="yabai skhd sketchybar borders btop lib"
desk_roots() {   # every desktop folder and desktop test file that exists, absolute
    for p in $DESK_DIRS; do [ -e "$REPO/$p" ] && printf '%s\n' "$REPO/$p"; done
    for p in "$REPO"/tests/desktop-* "$REPO"/tests/DESKTOP-*; do [ -e "$p" ] && printf '%s\n' "$p"; done
}

# --- 1. tools -------------------------------------------------------------------
# The cockpit's section 1, cut to what the desktop's scripts call: brew bash for every
# shebang, jq (to-space.sh, warp-or-space.sh, btop-window.sh, the update plugin),
# gtimeout (desk-lib.sh's DESK_TIMEOUT), and the font sketchybarrc names.
sect "1. tools"

if [ -x "$BREW_BASH" ]; then
    v=$("$BREW_BASH" -c 'echo $BASH_VERSINFO')
    if [ "${v:-0}" -ge 5 ]; then ok "bash $($BREW_BASH --version | head -1 | awk '{print $4}') at $BREW_BASH"
    else bad "brew bash is $v, need >= 5"; fi
else
    bad "no bash at $BREW_BASH" "macOS ships 3.2, which has no declare -A, mapfile, printf -v or \${x,,}. Run: brew install bash"
fi

check_version() {   # name  command  min-major  hint
    if ! command -v "$1" >/dev/null 2>&1; then bad "$1 missing" "${4:-}"; return; fi
    got=$($2 2>&1 | head -1)
    ok "$1 -- $got"
}
check_version jq    "jq --version"       "" ""

# macOS has no timeout(1).
if command -v gtimeout >/dev/null 2>&1; then ok "gtimeout present"
else bad "gtimeout missing" "brew install coreutils -- macOS has no timeout(1)"; fi

if ls ~/Library/Fonts /Library/Fonts 2>/dev/null | grep -qi caskaydia; then
    ok "CaskaydiaCove Nerd Font installed"
else
    bad "CaskaydiaCove Nerd Font not installed" "brew install --cask font-caskaydia-cove-nerd-font"
fi

# --- 2. every script parses -----------------------------------------------------
# A copy of the cockpit's section 2, scoped to the desktop's paths and its own tests.
# The reasoning behind each check is written out in full there (tests/preflight.sh);
# what follows is the part that matters to reading the code.
sect "2. every script parses"

# Prefer brew bash: a script using bash 5 syntax may not even PARSE under 3.2.
if [ -x "$BREW_BASH" ]; then PARSER="$BREW_BASH"; else PARSER=/bin/bash; fi
n=0; bad_n=0
for f in $(find $(desk_roots) -name '*.sh' -not -path '*/.git/*' | sort); do
    n=$((n+1))
    if ! err=$("$PARSER" -n "$f" 2>&1); then bad_n=$((bad_n+1)); bad "parse: ${f#$REPO/}" "$err"; fi
done
[ "$bad_n" -eq 0 ] && ok "$n scripts parse under $PARSER"

# NO LITERAL TAB. The tooling that maintains this tree turns a real tab in a command
# string into an underscore, the transformation tmux applies under LC_ALL=C. The tab
# is BUILT, not typed, and grep gets a file list rather than -r --include, which is
# not the same between ugrep and BSD grep.
TAB_CHAR=$(printf '\t')
tabbed=$(find $(desk_roots) \( -name '*.sh' -o -name '*.conf' -o -name '*.lua' \) -type f -print0 \
         | xargs -0 grep -l -- "$TAB_CHAR" 2>/dev/null | sed "s|^$REPO/||" | tr '\n' ' ')
[ -z "$tabbed" ] && ok "no file carries a literal tab" \
                 || bad "literal tabs in: $tabbed" "write \$'\\t' instead -- a real tab does not survive the tooling"

# NO UNBRACED EXPANSION AGAINST A GLYPH: bash absorbs a multi-byte glyph's first byte
# into the variable name, and `set -u` aborts. perl, not grep, because the two greps
# read a byte class differently. Comment lines are skipped: code is what is linted.
GLYPH_LINT='print "$ARGV:$.: $_" if /^\s*#/ ? 0 : /\$[A-Za-z_]\w*[\x80-\xff]/; close ARGV if eof'
glyphed=$(find $(desk_roots) \( -name '*.sh' -o -name '*.conf' -o -name '*.lua' \) -type f -print0 \
          | xargs -0 perl -ne "$GLYPH_LINT" | sed "s|^$REPO/||")
[ -z "$glyphed" ] && ok "no unbraced expansion runs into a multi-byte glyph" \
                  || bad "unbraced expansion before a glyph:" "$glyphed"$'\n'"       write \${NAME} -- bash absorbs the glyph's first byte into the variable name"

# --- 4c. the window manager keeps off the terminal's keys ---------------------------
#
# skhd grabs a chord for the whole system, before iTerm sees it. iTerm sends Option
# as Esc+, so Alt and Alt-Shift are the terminal's Meta layer, and 4b is the list of
# what tmux does with it. The yabai wiki's example binds alt-hjkl; pasted in, it takes
# pane navigation away from tmux with no error anywhere. So no skhd binding may be
# made of only alt and shift. That also keeps Option-Shift typing its characters in
# every app, which the Opt-Shift layer (2026-10-11 to 10-27) cost.
#
# Comment lines are dropped BEFORE anything is matched: skhdrc explains alt at length,
# and a check that matches prose is inert.
#
# THIS MAC'S OWN APP KEYS AND RULES are in local files git ignores (README decision
# 28): skhdrc `.load`s skhd/local.skhdrc and yabairc sources yabai/local.yabairc.
# Every rule here covers the local file when it exists, and its committed .example
# always, so tests/mutation-test.sh can break that path without a private file.
sect "4c. window manager"
SKHD="$REPO/skhd/skhdrc"
YRC="$REPO/yabai/yabairc"
SKHD_LOCAL="$REPO/skhd/local.skhdrc"
SKHD_EXAMPLE="$REPO/skhd/local.skhdrc.example"
YRC_LOCAL="$REPO/yabai/local.yabairc"
YRC_EXAMPLE="$REPO/yabai/local.yabairc.example"
skhd_binds() { grep -vE '^[[:space:]]*#' "$1" | grep -E ' : '; }
if [ ! -r "$SKHD" ] || [ ! -r "$YRC" ]; then
    skip "skhd/skhdrc or yabai/yabairc not built yet"
else
    # What skhd binds: skhdrc and, when there is one, the local file it loads.
    binds=$(skhd_binds "$SKHD"; [ -r "$SKHD_LOCAL" ] && skhd_binds "$SKHD_LOCAL")
    nb=$(printf '%s\n' "$binds" | grep -c .)
    # The left side is "mods - key", or a bare key with no " - ". An empty modifier
    # list splits into nothing and so counts as terminal-owned too. skhd's own `meh`
    # and `hyper` both include ctrl, so any name but alt or shift takes a chord off.
    # Each offender is named with its file.
    meta=$(for f in "$SKHD" "$SKHD_LOCAL" "$SKHD_EXAMPLE"; do
        [ -r "$f" ] || continue
        skhd_binds "$f" | awk -v f="${f##*/}" '{
        lhs = $0; sub(/ : .*/, "", lhs); mods = ""
        if (index(lhs, " - ")) { mods = lhs; sub(/ - .*/, "", mods) }
        gsub(/[[:space:]]/, "", mods)
        n = split(mods, m, "+"); term = 1
        for (i = 1; i <= n; i++) if (m[i] !~ /^[lr]?(alt|shift)$/) term = 0
        if (term) print lhs " (" f ")" }'
    done)
    if [ "$nb" -eq 0 ]; then
        bad "skhdrc: parsed no bindings at all"
    elif [ -n "$meta" ]; then
        bad "skhd binds the terminal's Meta layer: $(printf '%s' "$meta" | tr '\n' ',' | sed 's/,$//')" \
            "alt and alt+shift are tmux's (4b). Add ctrl or cmd."
    else
        ok "skhd: none of $nb bindings, nor the example's, is only alt and shift"
    fi

    # skhd runs under launchd, whose PATH has no /opt/homebrew/bin: a bare `yabai`
    # works when tried from a shell and does nothing from a key.
    rel=$({ printf '%s\n' "$binds"; [ -r "$SKHD_EXAMPLE" ] && skhd_binds "$SKHD_EXAMPLE"; } \
          | sed 's/^[^:]* : //' | grep -E '(^|[;&|[:space:]])yabai[[:space:]]')
    [ -z "$rel" ] && ok "skhdrc: every yabai call names its absolute path" \
                  || bad "skhdrc calls yabai relative to PATH: $(printf '%s' "$rel" | head -1)"

    # yabai RUNS yabairc; without the bit it logs one line and leaves every space
    # floating, which looks exactly like yabai being off.
    if [ ! -x "$YRC" ]; then bad "yabai/yabairc is not executable" "chmod +x yabai/yabairc"
    elif ! err=$("$PARSER" -n "$YRC" 2>&1); then bad "parse: yabai/yabairc" "$err"
    else ok "yabai/yabairc is executable and parses"; fi
    # The local rules are SOURCED, so they need no bit, but a syntax error in one
    # stops its source line cold, and every rule in it with it.
    for f in "$YRC_LOCAL" "$YRC_EXAMPLE"; do
        [ -r "$f" ] || continue
        if err=$("$PARSER" -n "$f" 2>&1); then ok "${f#$REPO/} parses"
        else bad "parse: ${f#$REPO/}" "$err"; fi
    done

    # THE LOCAL FILES ARE WIRED IN, read off code lines only. Without the .load the
    # local chords are dead and the sheet (below) stops listing them, so nothing
    # anywhere says they went; without the source line the local rules are dead too.
    # skhd's line must be the relative form: skhd reads it from ~/.config/skhd.
    if ! grep -vE '^[[:space:]]*#' "$SKHD" | grep -qE '^[[:space:]]*\.load[[:space:]]+"local\.skhdrc"'; then
        bad "skhdrc does not .load \"local.skhdrc\": this Mac's own app keys are dead" "skhd/local.skhdrc.example"
    elif ! grep -vE '^[[:space:]]*#' "$YRC" | grep -qE '(^|[;&|[:space:]])(source|\.)[[:space:]]+"[^"]*/local\.yabairc"'; then
        bad "yabairc does not source local.yabairc: this Mac's own window rules are dead" "yabai/local.yabairc.example"
    else
        ok "skhdrc loads local.skhdrc and yabairc sources local.yabairc"
    fi

    # skhd PARSES the loaded file, and one line it cannot parse frees every chord,
    # skhdrc's too (skhdrc, at the .load). So a local file holds comments, blank
    # lines and plain chords, nothing else.
    for f in "$SKHD_LOCAL" "$SKHD_EXAMPLE"; do
        [ -r "$f" ] || continue
        junk=$(grep -vE '^[[:space:]]*(#|$)' "$f" | grep -vE ' : ' | head -1)
        [ -z "$junk" ] && ok "${f#$REPO/}: every line is a comment or a chord" \
            || bad "${f#$REPO/} has a line that is not a chord: $junk" \
                   "skhd would reject the file and drop every chord with it"
    done

    # alt-click and alt-drag are iTerm's (cursor move, block select); cmd-click is the
    # browser's and iTerm's URL opener. yabai takes modifier+click for itself.
    mm=$(grep -vE '^[[:space:]]*#' "$YRC" | grep -E 'config[[:space:]]+mouse_modifier' | awk '{print $NF}')
    case "$mm" in
        alt|cmd) bad "yabairc: mouse_modifier $mm takes a click the terminal or browser uses" ;;
        "")      bad "yabairc: no mouse_modifier found" ;;
        *)       ok "yabairc: mouse_modifier is $mm" ;;
    esac

    # "The config loads" is not "the config took" (see 3). When yabai is running,
    # what it reports must be what yabairc says.
    want=$(grep -vE '^[[:space:]]*#' "$YRC" | grep -E 'config[[:space:]]+layout' | awk '{print $NF}')
    if ! pgrep -xq yabai; then
        skip "yabai not running, cannot read its live layout"
    elif got=$(gtimeout 3 yabai -m config layout 2>&1) && [ "$got" = "$want" ]; then
        ok "yabai's live layout is $got, as yabairc sets it"
    else
        bad "yabai's live layout is '$got', yabairc sets '$want'" "yabai --restart-service"
    fi
    # A focus key that lands on a display with no window yabai can use (the Sidecar
    # iPad, 2026-10-08) focuses the display itself, and the wallpaper takes that as a
    # click. With "Click wallpaper to reveal desktop" at its default, Always, every
    # window then swept aside. Unset means the default, so only an explicit 0 passes.
    wmc=$(defaults read "${PREFLIGHT_WM_PLIST:-com.apple.WindowManager}" EnableStandardClickToShowDesktop 2>/dev/null)
    [ "$wmc" = 0 ] && ok "a click on the wallpaper does not reveal the desktop" \
        || bad "macOS reveals the desktop on a wallpaper click (${wmc:-unset, so Always}), and a yabai focus can be one" \
               "System Settings > Desktop & Dock > Click wallpaper to reveal desktop: Only in Stage Manager"
    pgrep -xq skhd && ok "skhd is running" \
                   || bad "skhd is not running" "skhd --start-service, then allow it under Privacy & Security > Accessibility"

    # The keys sheet (Ctrl-Opt-/, skhd/keys.sh) is read FROM skhdrc, so it cannot list
    # a chord that is gone. What it can do is drop one, or show one as a raw command
    # because keys-sheet.sh's table has no English for it ("? " rows). Only skhdrc's
    # rows are counted: the macOS and mouse sections are pointed at nothing. The
    # count includes the local file's chords, so a sheet that stops following the
    # .load comes up short here. The example goes through the sheet as if it were
    # skhdrc, so a placeholder the table cannot describe fails too.
    sheet_check() {   # <file the sheet reads as skhdrc> <chords it binds> <its name>
        sheet=$(KEYS_SKHDRC="$1" KEYS_HOTKEYS=/nonexistent KEYS_YABAIRC=/nonexistent \
                gtimeout 5 "$REPO/skhd/keys-sheet.sh" 2>&1)
        shown=$(printf '%s\n' "$sheet" | awk -F'|' '$1 == "K" { n += split($3, k, " ") } END { print n + 0 }')
        raw=$(printf '%s\n' "$sheet" | awk -F'|' '$1 == "K" && $4 ~ /^\? / { print $4 }' | head -1)
        if [ "$shown" -ne "$2" ]; then
            bad "keys sheet shows $shown of $3's $2 chords" "skhd/keys-sheet.sh"
        elif [ -n "$raw" ]; then
            bad "keys sheet has no English for: ${raw#\? } ($3)" "add it to describe() in skhd/keys-sheet.sh"
        else
            ok "keys sheet: all $2 of $3's chords, each described"
        fi
    }
    sheet_check "$SKHD" "$nb" "skhd"
    [ -r "$SKHD_EXAMPLE" ] && sheet_check "$SKHD_EXAMPLE" \
        "$(skhd_binds "$SKHD_EXAMPLE" | grep -c .)" "local.skhdrc.example"
fi

# --- 4d. the bar is event-driven ----------------------------------------------------
#
# sketchybar runs a script per item per update_freq seconds, forever: a timer in a
# long-lived process is a spawn rate (CLAUDE.md). Only the clock has one, and nothing
# may be faster than it. Comments are dropped first: sketchybarrc explains update_freq.
sect "4d. sketchybar"
SBD="$REPO/sketchybar"
SBRC="$SBD/sketchybarrc"
if [ ! -r "$SBRC" ] || [ ! -r "$YRC" ]; then
    skip "sketchybar/sketchybarrc or yabai/yabairc not built yet"
else
    if [ ! -x "$SBRC" ]; then bad "sketchybar/sketchybarrc is not executable" "chmod +x sketchybar/sketchybarrc"
    elif ! err=$("$PARSER" -n "$SBRC" 2>&1); then bad "parse: sketchybar/sketchybarrc" "$err"
    else ok "sketchybar/sketchybarrc is executable and parses"; fi

    code=$(cat "$SBRC" "$SBD"/plugins/*.sh | grep -vE '^[[:space:]]*#')
    fast=$(printf '%s\n' "$code" | grep -oE 'update_freq=[0-9]+' | awk -F= '$2 < 30')
    nf=$(printf '%s\n' "$code" | grep -oE 'update_freq=[0-9]+' | grep -c .)
    if [ "$nf" -eq 0 ]; then bad "sketchybar: found no update_freq at all, not even the clock's"
    elif [ -n "$fast" ]; then bad "sketchybar polls faster than every 30s: $(printf '%s' "$fast" | tr '\n' ' ')" \
                                  "subscribe to an event instead (sketchybarrc header)"
    else ok "sketchybar: $nf timer(s), none faster than 30s"; fi

    # launchd's PATH again: a bare `sketchybar` or `yabai` in a plugin works from a
    # shell and does nothing from the bar. Absolute paths are assigned to SB= and Y=,
    # so what must not appear is either name as a command word of its own.
    rel=$(printf '%s\n' "$code" | grep -E '(^|[;&|(]|[[:space:]])(sketchybar|yabai)[[:space:]]')
    [ -z "$rel" ] && ok "sketchybar: every sketchybar and yabai call names its absolute path" \
                  || bad "sketchybar calls a binary relative to PATH: $(printf '%s' "$rel" | head -1)"

    # Stated twice, and if they part, tiled windows slide under the bar or leave a gap.
    h_sb=$(grep -E '^HEIGHT=[0-9]+' "$SBRC" | head -1 | cut -d= -f2)
    h_y=$(grep -vE '^[[:space:]]*#' "$YRC" | grep -oE 'external_bar[[:space:]]+all:[0-9]+' | grep -oE '[0-9]+$')
    if [ -z "$h_sb" ] || [ -z "$h_y" ]; then bad "bar height: sketchybarrc HEIGHT='$h_sb', yabairc external_bar top='$h_y'"
    elif [ "$h_sb" != "$h_y" ]; then bad "bar height: sketchybar is $h_sb, yabai reserves $h_y"
    else ok "bar height: sketchybar is $h_sb and yabai reserves the same"; fi

    if [ ! -x /opt/homebrew/bin/sketchybar ]; then
        skip "sketchybar not installed, cannot see it running"
    else
        pgrep -xq sketchybar && ok "sketchybar is running" \
                             || bad "sketchybar is not running" "brew services start sketchybar"
    fi
fi

# --- 4e. the focus border -------------------------------------------------------------
# borders runs bordersrc under launchd too, so the same PATH trap; and its colours are
# sourced from the palette, so a hex of its own is a second palette starting.
sect "4e. borders"
BRC="$REPO/borders/bordersrc"
if [ ! -r "$BRC" ]; then
    skip "borders/bordersrc not built yet"
else
    if [ ! -x "$BRC" ]; then bad "borders/bordersrc is not executable" "chmod +x borders/bordersrc"
    elif ! err=$("$PARSER" -n "$BRC" 2>&1); then bad "parse: borders/bordersrc" "$err"
    else ok "borders/bordersrc is executable and parses"; fi

    bcode=$(grep -vE '^[[:space:]]*#' "$BRC")
    rel=$(printf '%s\n' "$bcode" | grep -E '(^|[;&|(]|[[:space:]])borders[[:space:]]')
    [ -z "$rel" ] && ok "borders/bordersrc calls borders by its absolute path" \
                  || bad "borders/bordersrc calls borders relative to PATH: $(printf '%s' "$rel" | head -1)"
    n=$(printf '%s\n' "$bcode" | grep -cE '(#|0x)[0-9a-fA-F]{6}')
    [ "${n:-0}" -eq 0 ] && ok "borders/bordersrc sources its colours rather than restating them" \
                        || bad "borders/bordersrc has $n literal colours; take them from lib/desk-lib.sh"

    if [ ! -x /opt/homebrew/bin/borders ]; then
        skip "borders not installed, cannot see it running"
    else
        pgrep -xq borders && ok "borders is running" \
                          || bad "borders is not running" "brew services start borders"
    fi
fi

# --- 4f. the desktop's palette and library -------------------------------------------
# The desktop (sketchybar, borders, btop, the keys sheet) takes its palette, timeout
# and lock from lib/desk-lib.sh, not from the cockpit: it has to keep working with no
# ~/.claude at all. desk-lib.sh's CT_ lines are a COPY of claude-theme.sh's, so the
# copy is compared with the installed cockpit's when there is one, and skipped when
# there is not. Comment lines are dropped before every scan: desk-lib.sh's own header
# names ~/.claude/hooks/lib/claude-theme.sh, and so does this paragraph.
sect "4f. desktop palette"
DLIB="$REPO/lib/desk-lib.sh"
# NAME=#hex, hex lowercased, sorted: the shape skhd/keys.sh's sed and nvim both read.
ct_pairs() { sed -nE "s/^(CT_[A-Z_]+)='(#[0-9a-fA-F]{6})'.*/\1=\2/p" "$1" | awk -F= '{print $1 "=" tolower($2)}' | sort; }
# Code lines only: drop shell and JS comment lines.
code_only() { grep -vE '^[[:space:]]*(#|//)' "$@"; }
if [ ! -r "$DLIB" ]; then
    bad "lib/desk-lib.sh missing"
else
    DPAIRS=$(ct_pairs "$DLIB")
    nd=$(printf '%s\n' "$DPAIRS" | grep -c '=')

    # The copy against the original. The LIVE file, through the install's symlink,
    # because that is the cockpit actually on this machine -- and the desktop repo
    # will have no claude/ of its own to look in.
    LIVE_THEME="${PREFLIGHT_CLAUDE_THEME:-$HOME/.claude/hooks/lib/claude-theme.sh}"
    if [ "$nd" -eq 0 ]; then
        bad "lib/desk-lib.sh has no CT_NAME='#hex' line" "keys.sh parses that exact shape"
    elif [ ! -r "$LIVE_THEME" ]; then
        skip "desk-lib.sh: no cockpit palette at $LIVE_THEME to compare with"
    else
        d=$(diff <(printf '%s\n' "$DPAIRS") <(ct_pairs "$LIVE_THEME") | grep -E '^[<>]' | tr '\n' ' ')
        [ -z "$d" ] && ok "desk-lib.sh's $nd colours match $LIVE_THEME" \
                    || bad "desk-lib.sh and claude-theme.sh disagree (< desk-lib, > cockpit): $d" \
                           "a colour change goes into both in the same commit"
    fi

    # Every desktop script that uses a CT_, DESK_ or desk_ name sources desk-lib.sh by
    # a path relative to itself, and that path really is desk-lib.sh from there. -ef
    # compares the files, so a `..` too few or too many fails here rather than as a
    # bar drawn in no colour.
    users=0; unsourced=0
    for f in $(cd "$REPO" && find yabai skhd sketchybar borders -type f 2>/dev/null | sort); do
        head -1 "$REPO/$f" | grep -q '^#!.*bash' || continue
        code_only "$REPO/$f" | perl -ne '$h=1 if /\b(?:CT|DESK)_[A-Z]|\bdesk_[a-z]/; END{exit !$h}' || continue
        users=$((users+1))
        rel=$(code_only "$REPO/$f" | sed -nE 's/^\. "\$\{BASH_SOURCE\[0\]%\/\*\}\/(.*lib\/desk-lib\.sh)"$/\1/p' | head -1)
        if [ -z "$rel" ]; then
            unsourced=$((unsourced+1)); bad "$f uses the desktop palette or lock but does not source lib/desk-lib.sh" \
                                            '. "${BASH_SOURCE[0]%/*}/<..>/lib/desk-lib.sh"'
        elif [ ! "$(dirname "$REPO/$f")/$rel" -ef "$DLIB" ]; then
            unsourced=$((unsourced+1)); bad "$f sources $rel, which is not lib/desk-lib.sh from there"
        fi
    done
    if [ "$users" -eq 0 ]; then bad "desktop: found no script using desk-lib.sh at all, so this check saw nothing"
    elif [ "$unsourced" -eq 0 ]; then ok "desktop: all $users scripts that use desk-lib.sh source it from their own path"; fi

    # Every name the desktop uses from it is defined in it -- a misspelt CT_ name is
    # an empty string, and sketchybar draws an empty colour as nothing, silently. The
    # keys panel's pal.CT_* in keys-panel.js count: that palette is desk-lib.sh's too.
    defined=$(perl -ne 'print "$1\n" if /^((?:CT|DESK)_\w+)=/ || /^(desk_\w+)\s*\(\)/' "$DLIB")
    used=0; undef=0
    for f in $(cd "$REPO" && find yabai skhd sketchybar borders -type f 2>/dev/null | sort); do
        for name in $(code_only "$REPO/$f" | perl -ne 'print "$1\n" while /\b((?:CT|DESK)_[A-Z][A-Z0-9_]*|desk_[a-z][a-z0-9_]*)\b/g' | sort -u); do
            used=$((used+1))
            printf '%s\n' "$defined" | grep -qx -- "$name" \
                || { undef=$((undef+1)); bad "desktop: $f uses $name, which lib/desk-lib.sh does not define"; }
        done
    done
    if [ "$used" -eq 0 ]; then bad "desktop: found no CT_, DESK_ or desk_ name in use, so this check saw nothing"
    elif [ "$undef" -eq 0 ]; then ok "desktop: every CT_, DESK_ and desk_ name in use ($used, per file) is defined in desk-lib.sh"; fi

    # The bar SOURCES its colours, so a literal one is a second palette starting. (The
    # border's own version of this is in 4e.)
    n=$(code_only "$REPO"/sketchybar/sketchybarrc "$REPO"/sketchybar/plugins/*.sh | grep -cE '(#|0x)[0-9a-fA-F]{6}')
    [ "${n:-0}" -eq 0 ] && ok "sketchybar sources its colours rather than restating them" \
                        || bad "sketchybar has $n literal colours; take them from lib/desk-lib.sh"

    # btop cannot source bash, so it restates hexes; each must be one of desk-lib.sh's.
    # Moved here from section 4 with the split: btop is the desktop's.
    BT=btop/themes/outback-dusk.theme
    if [ ! -r "$REPO/$BT" ]; then
        skip "theme: $BT not built yet"
    else
        stray=0
        for hex in $(grep -o -E '#[0-9a-fA-F]{6}' "$REPO/$BT" | tr 'A-F' 'a-f' | sort -u); do
            printf '%s\n' "$DPAIRS" | grep -q -- "=$hex\$" \
                || { stray=$((stray+1)); bad "theme: $BT has $hex, which is not in lib/desk-lib.sh"; }
        done
        [ "$stray" -eq 0 ] && ok "theme: $BT agrees with lib/desk-lib.sh"
    fi

    # The keys sheet PARSES the palette rather than sourcing it, from the file named by
    # keys.sh's THEME default. That file must be desk-lib.sh, by -ef again.
    krel=$(sed -nE 's/^THEME="\$\{KEYS_THEME:-\$DIR\/(.*)\}"$/\1/p' "$REPO/skhd/keys.sh" | head -1)
    if [ -n "$krel" ] && [ "$REPO/skhd/$krel" -ef "$DLIB" ]; then
        ok "skhd/keys.sh reads its palette from lib/desk-lib.sh"
    else
        bad "skhd/keys.sh reads its palette from '${krel:-nothing}', not lib/desk-lib.sh"
    fi
fi

# No desktop CODE line reaches into the cockpit: not the install (.claude/), not the
# repo path (claude/hooks/). After the split there is no claude/ beside these folders,
# and a machine with the desktop alone has no ~/.claude.
nfiles=0; reach=""
for f in $(cd "$REPO" && find $DESK_DIRS -type f 2>/dev/null | sort); do
    nfiles=$((nfiles+1))
    hit=$(code_only "$REPO/$f" | grep -E '\.claude/|claude/hooks/' | head -1)
    [ -n "$hit" ] && reach="$reach$f: $hit"$'\n'
done
if [ "$nfiles" -eq 0 ]; then bad "desktop: found no files in $DESK_DIRS"
elif [ -z "$reach" ]; then ok "desktop: no code line in $nfiles files reaches into the cockpit"
else bad "desktop code reaches into the cockpit (.claude/ or claude/hooks/):" "$reach"; fi

# --- report ---------------------------------------------------------------------
printf '\n%s\n' "----------------------------------------"
printf '%d passed, %d failed, %d skipped\n' "$PASS" "$FAIL" "$SKIP"
[ "$FAIL" -eq 0 ]
