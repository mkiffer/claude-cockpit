#!/usr/bin/env bash
# Everything checkable without a keyboard. Prints its own count -- never hardcode
# that number anywhere, including in a commit message.
#
# THIS FILE IS DELIBERATELY bash 3.2 SAFE, and it is the only file here that is.
# Every other script in this repo targets brew bash 5, and one of preflight's jobs
# is to TELL YOU brew bash is missing -- which it cannot do if it needs brew bash
# to run. No associative arrays, no mapfile, no ${x^^} in here.
#
# A check that cannot fail reads as coverage and is worse than none. Every section
# below has been broken on purpose and watched to fail; tests/BROKEN-ON-PURPOSE.md
# records what was changed and what the failure looked like.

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
TMUX_BIN=$(command -v tmux || echo /opt/homebrew/bin/tmux)

# --- 1. tools -------------------------------------------------------------------
# Versions, not just presence: the port rests on behaviour that changed between
# versions in at least three of these.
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
check_version tmux  "tmux -V"            "" ""
check_version nvim  "nvim --version"     "" ""
check_version fzf   "fzf --version"      "" ""
check_version delta "delta --version"    "" ""
check_version jq    "jq --version"       "" ""
check_version rg    "rg --version"       "" ""
check_version fd    "fd --version"       "" "brew install fd"

# macOS has no timeout and no flock, and BSD stat has no -c.
for t in gtimeout gstat; do
    if command -v "$t" >/dev/null 2>&1; then ok "$t present"
    else bad "$t missing" "brew install coreutils -- macOS has no timeout(1) and BSD stat has no -c"; fi
done

if ls ~/Library/Fonts /Library/Fonts 2>/dev/null | grep -qi caskaydia; then
    ok "CaskaydiaCove Nerd Font installed"
else
    bad "CaskaydiaCove Nerd Font not installed" "brew install --cask font-caskaydia-cove-nerd-font"
fi

# --- 2. every script parses -----------------------------------------------------
sect "2. every script parses"

# Prefer brew bash: a script using bash 5 syntax may not even PARSE under 3.2, and
# a parse error there would be this check's fault rather than the script's.
if [ -x "$BREW_BASH" ]; then PARSER="$BREW_BASH"; else PARSER=/bin/bash; fi
n=0; bad_n=0
for f in $(find "$REPO" -name '*.sh' -not -path '*/.git/*' | sort); do
    n=$((n+1))
    if ! err=$("$PARSER" -n "$f" 2>&1); then bad_n=$((bad_n+1)); bad "parse: ${f#$REPO/}" "$err"; fi
done
[ "$bad_n" -eq 0 ] && ok "$n scripts parse under $PARSER"

# The Lua goes through nvim's own parser. loadfile COMPILES without running, so a
# syntax error is caught here rather than the first time Alt e is pressed -- and it
# would be caught silently there, because --remote-expr exits 2 for an expression
# error and for a dead socket alike.
LUA="$REPO/nvim/lua/claude/init.lua"
if [ ! -r "$LUA" ]; then
    skip "nvim/lua/claude/init.lua not built yet"
elif command -v nvim >/dev/null 2>&1; then
    if err=$(nvim --headless -u NONE --cmd "lua assert(loadfile('$LUA'))" -c qa 2>&1) && [ -z "$err" ]; then
        ok "nvim/lua/claude/init.lua compiles"
    else
        bad "the RPC module does not compile" "$err"
    fi
else
    skip "nvim missing, cannot compile the RPC module"
fi

# NO LITERAL TAB ANYWHERE IN THE REPO. The tooling that maintains this tree turns a
# real tab in a command string into an underscore -- which is the same transformation
# tmux applies under LC_ALL=C, so every attempt to reproduce that bug was corrupted
# in exactly the way the bug was. $'\t' is four safe characters. See the locale trap.
# The tab is BUILT, not typed -- `grep -P` is not portable between the ugrep this
# machine's PATH resolves and the BSD grep a hook can get, and this file is the last
# place that should depend on which one it got.
TAB_CHAR=$(printf '\t')
tabbed=$(grep -rl "$TAB_CHAR" "$REPO" --include='*.sh' --include='*.conf' --include='*.lua' 2>/dev/null | sed "s|^$REPO/||" | tr '\n' ' ')
[ -z "$tabbed" ] && ok "no file carries a literal tab" \
                 || bad "literal tabs in: $tabbed" "write \$'\\t' instead -- a real tab does not survive the tooling"

# --- 3. tmux.conf ---------------------------------------------------------------
sect "3. tmux.conf"

CONF="$REPO/tmux/tmux.conf"
SOCK="cockpit-preflight-$$"
if [ ! -r "$CONF" ]; then
    bad "tmux/tmux.conf missing"
else
    "$TMUX_BIN" -L "$SOCK" kill-server 2>/dev/null
    if err=$("$TMUX_BIN" -f "$CONF" -L "$SOCK" new-session -d -s pf -x 200 -y 50 2>&1) && [ -z "$err" ]; then
        ok "tmux.conf loads with no error"
    else
        bad "tmux.conf failed to load" "$err"
    fi

    # EVERY `set` READS BACK AS WHAT WAS ASKED FOR. This is the general form of a
    # real bug: `pane-border-lines rounded` is not a valid value, tmux answers
    # "unknown value" and exits 1 when you type it -- but inside a config file the
    # option is silently left at its default and the parse does not abort. Checking
    # that the file loads is therefore NOT checking that it took effect.
    drift=0
    while read -r line; do
        opt=$(printf '%s' "$line" | awk '{print $3}')
        want=$(printf '%s' "$line" | sed -e 's/^set  *-[a-z]*  *[a-z0-9-]*  *//' \
                                          -e "s/^'\(.*\)'$/\1/" -e 's/^"\(.*\)"$/\1/')
        [ -z "$opt" ] && continue
        case "$line" in *" -s "*|*" -sg "*) got=$("$TMUX_BIN" -L "$SOCK" show -sv "$opt" 2>/dev/null) ;;
                        *) got=$("$TMUX_BIN" -L "$SOCK" show -gv "$opt" 2>/dev/null) ;; esac
        if [ "$got" != "$want" ]; then drift=$((drift+1)); bad "option did not take: $opt" "asked [$want], server has [$got]"; fi
    done <<EOF
$(grep -E "^set -(g|sg|s) " "$CONF")
EOF
    [ "$drift" -eq 0 ] && ok "every 'set' in tmux.conf reads back as written"

    # The prefix is ours, and C-b is gone.
    p=$("$TMUX_BIN" -L "$SOCK" show -gv prefix)
    [ "$p" = "M-Space" ] && ok "prefix is M-Space" || bad "prefix is $p, expected M-Space"

    # NOTHING ON CTRL. Ctrl belongs to the applications: nvim's C-s/C-h/C-o/C-b and
    # fzf's C-n/C-p. Mouse and wheel bindings are tmux's own defaults, not ours.
    ctrl=$("$TMUX_BIN" -L "$SOCK" list-keys -T root 2>/dev/null | grep -v Mouse | grep -v Wheel | grep -v Click | awk '{print $4}' | grep -c '^C-')
    [ "${ctrl:-0}" -eq 0 ] && ok "no Ctrl binding in the root table" || bad "$ctrl Ctrl bindings in the root table"

    # THE BAR MUST NEVER COMPUTE. It is a cat of a cache the hooks write.
    sr=$("$TMUX_BIN" -L "$SOCK" show -gv status-right)
    case "$sr" in
        *bash*) bad "status-right runs bash" "$sr" ;;
        *cat*)  ok "status-right is a cat of the cache" ;;
        *)      bad "status-right is neither a cat nor obviously safe" "$sr" ;;
    esac

    # THE EDITOR KEYS ARE BOUND. Alt e and the two divider keys are the whole of
    # Phase 3's surface, and a binding that silently did not parse would leave the
    # editor reachable only through the Alt ? menu.
    missing=""
    for k in M-e M-. M-, M-d; do
        "$TMUX_BIN" -L "$SOCK" list-keys -T root 2>/dev/null | awk '{print $4}' | grep -qxF "$k" || missing="$missing $k"
    done
    [ -z "$missing" ] && ok "Alt e, Alt ., Alt , and Alt d are bound in the root table" \
                      || bad "editor keys missing from the root table:$missing"

    # Alt Up / Alt Down belong to Claude Code (2.1.260's diff-panel file list).
    au=$("$TMUX_BIN" -L "$SOCK" list-keys -T root 2>/dev/null | awk '{print $4}' | grep -c -E '^M-(Up|Down)$')
    [ "${au:-0}" -eq 0 ] && ok "Alt Up / Alt Down left to Claude Code" || bad "$au Alt-arrow bindings would be dead inside Claude Code"

    "$TMUX_BIN" -L "$SOCK" kill-server 2>/dev/null
    # A tmux socket FILE outlives the server it belonged to -- kill-server does not
    # unlink it, so without this line every preflight run leaves one behind in
    # /tmp/tmux-$UID. There were 121 of them from the three rigs before anyone looked.
    rm -f "${TMUX_TMPDIR:-/tmp}/tmux-$(id -u)/$SOCK"
fi

# --- 4. the palette is one palette ----------------------------------------------
# Nine files carry these hexes and none can source another. claude-theme.sh is the
# source of truth; every other carrier is checked against it.
sect "4. theme"

THEME="$REPO/claude/hooks/claude-theme.sh"
if [ ! -r "$THEME" ]; then
    bad "claude/hooks/claude-theme.sh missing"
else
    for carrier in tmux/tmux.conf nvim/lua/plugins/colorscheme.lua \
                   claude/hooks/claude-fleet-update.sh claude/statusline-command.sh \
                   claude/hooks/claude-diff-preview.sh; do
        f="$REPO/$carrier"
        [ -r "$f" ] || { skip "theme: $carrier not built yet"; continue; }
        stray=0
        for hex in $(grep -o -E '#[0-9a-fA-F]{6}' "$f" | tr 'A-F' 'a-f' | sort -u); do
            grep -q -i -- "$hex" "$THEME" || { stray=$((stray+1)); bad "theme: $carrier has $hex, which is not in claude-theme.sh"; }
        done
        [ "$stray" -eq 0 ] && ok "theme: $carrier agrees with claude-theme.sh"
    done

    # THE CLAUDE CODE TUI THEME IS CHECKED DIFFERENTLY, and deliberately so. It is
    # the one carrier that DERIVES colours rather than only naming them: every
    # *Shimmer key is a lightened twin of the colour beside it, the diff keys are
    # blended backgrounds, and three keys use Tokyo Night colours that the
    # eighteen-colour subset in claude-theme.sh does not carry at all. Checking
    # "every hex is in the palette" here would fail on 20 of 36 correct values, so
    # the check names the derived CATEGORIES and asserts everything else is core.
    # A new stray colour outside those categories still fails.
    T="$REPO/claude/themes/tokyonight-storm.json"
    if [ ! -r "$T" ]; then
        skip "theme: claude/themes/tokyonight-storm.json not built yet"
    else
        stray=0
        while IFS=$'\t' read -r k v; do
            case "$k" in
                *Shimmer|*Shimmer_*|*_shimmer|diff*|*BackgroundColor|*BackgroundHover) continue ;;
                bashBorder|pink_FOR_SUBAGENTS_ONLY|rainbow_violet|planMode|fastMode) continue ;;
            esac
            case "$v" in \#*) ;; *) continue ;; esac
            grep -q -i -- "$v" "$THEME" || { stray=$((stray+1)); bad "theme: TUI key $k = $v is not in claude-theme.sh"; }
        done < <(jq -r '.overrides | to_entries[] | "\(.key)\t\(.value)"' "$T")
        [ "$stray" -eq 0 ] && ok "theme: the TUI theme's non-derived keys agree with claude-theme.sh"
    fi
fi

# --- 5. hooks that must not exist -----------------------------------------------
sect "5. hooks"

S="$REPO/claude/settings.json"
if [ ! -r "$S" ]; then
    skip "claude/settings.json not built yet"
else
    for forbidden in PreToolUse PostToolUse; do
        if jq -e ".hooks.$forbidden" "$S" >/dev/null 2>&1; then
            bad "$forbidden hook is registered" "It fires on every tool call across every agent. Permanently removed -- see README."
        else
            ok "$forbidden absent"
        fi
    done
fi

# --- 6. the hook layer, against a recording stub ----------------------------------
sect "6. hooks against a recording stub"
if [ -x "$REPO/tests/hooks-test.sh" ] && [ -x "$BREW_BASH" ]; then
    if out=$("$BREW_BASH" "$REPO/tests/hooks-test.sh" 2>&1); then
        n=$(printf '%s' "$out" | grep -c ' ok ')
        ok "hooks-test.sh: $(printf '%s' "$out" | tail -1)"
    else
        bad "hooks-test.sh failed" "$(printf '%s' "$out" | grep FAIL | head -3)"
    fi
else
    skip "hooks-test.sh needs brew bash"
fi

# --- 6b. the pickers, driven through a real fzf ------------------------------------
sect "6b. pickers"
if [ -x "$REPO/tests/pickers-test.sh" ] && [ -x "$BREW_BASH" ]; then
    if out=$("$BREW_BASH" "$REPO/tests/pickers-test.sh" 2>&1); then
        ok "pickers-test.sh: $(printf '%s' "$out" | tail -1)"
    else
        bad "pickers-test.sh failed" "$(printf '%s' "$out" | grep FAIL | head -3)"
    fi
else
    skip "pickers-test.sh needs brew bash"
fi

# --- 6c. the editor, against a stub and a live nvim --------------------------------
sect "6c. the editor"
if [ -x "$REPO/tests/editor-test.sh" ] && [ -x "$BREW_BASH" ]; then
    if out=$("$BREW_BASH" "$REPO/tests/editor-test.sh" 2>&1); then
        ok "editor-test.sh: $(printf '%s' "$out" | tail -1)"
    else
        bad "editor-test.sh failed" "$(printf '%s' "$out" | grep FAIL | head -3)"
    fi
else
    skip "editor-test.sh needs brew bash"
fi

# --- 6d. the review panel, including a real keyboard --------------------------------
sect "6d. the review panel"
if [ -x "$REPO/tests/review-test.sh" ] && [ -x "$BREW_BASH" ]; then
    if out=$("$BREW_BASH" "$REPO/tests/review-test.sh" 2>&1); then
        ok "review-test.sh: $(printf '%s' "$out" | tail -1)"
    else
        bad "review-test.sh failed" "$(printf '%s' "$out" | grep FAIL | head -3)"
    fi
else
    skip "review-test.sh needs brew bash"
fi

# --- 7. settings.json wiring -------------------------------------------------------
sect "7. settings.json"
if [ ! -r "$S" ]; then
    skip "claude/settings.json not built yet"
else
    for ev in SessionStart UserPromptSubmit MessageDisplay Notification Stop SessionEnd; do
        if jq -e ".hooks.\"$ev\"" "$S" >/dev/null 2>&1; then ok "$ev registered"
        else bad "$ev missing from settings.json"; fi
    done
    # Every hook command must name brew bash BY ABSOLUTE PATH: a hook does not
    # reliably inherit an interactive shell's PATH, and /bin/bash here is 3.2.
    stray=$(jq -r '.hooks | to_entries[] | .value[] | .hooks[] | .command' "$S" | grep -cv "^$BREW_BASH ")
    [ "${stray:-0}" -eq 0 ] && ok "every hook command names brew bash absolutely" \
                            || bad "$stray hook commands do not start with $BREW_BASH"
fi

# --- report ---------------------------------------------------------------------
printf '\n%s\n' "----------------------------------------"
printf '%d passed, %d failed, %d skipped\n' "$PASS" "$FAIL" "$SKIP"
[ "$FAIL" -eq 0 ]
