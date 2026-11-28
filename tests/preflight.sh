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
#
# THE DESKTOP HAS ITS OWN since 2026-11-29: tests/desktop-preflight.sh holds the
# window manager, the bar, the border and the desktop palette (4c-4f), with their
# section numbers kept, and a copy of sections 1 and 2 scoped to the desktop's paths.
# This file's section 2 lints everything else.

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

# --- 1b. the iTerm2 profile command ------------------------------------------------
# The one link into this repo that lives in another app's plist (MANUAL-TEST Round
# 0), and the one that went unset: decision 9 was written for weeks while the profile
# still ran `tmux new -A -s claude`, so every second window mirrored the first. The
# DEFAULT profile is the one Cmd-N, the Dock and plain-window.sh all use.
# PlistBuddy reads the file iTerm last saved; a change made in its UI lands there
# within a second or two.
sect "1b. iTerm2"
# The path is matched by its tail, not against $REPO: tests/mutation-test.sh runs
# this from a scratch copy, and the profile names the real checkout.
IPL="${PREFLIGHT_ITERM_PLIST:-$HOME/Library/Preferences/com.googlecode.iterm2.plist}"
PB=/usr/libexec/PlistBuddy
want="$REPO/iterm/cockpit-window.sh"
if [ ! -r "$IPL" ] || [ ! -x "$PB" ]; then
    skip "no iTerm2 preferences to read"
else
    dg=$("$PB" -c 'Print :"Default Bookmark Guid"' "$IPL" 2>/dev/null)
    i=0; icmd=""; iname=""
    while g=$("$PB" -c "Print ':New Bookmarks:$i:Guid'" "$IPL" 2>/dev/null); do
        if [ "$g" = "$dg" ]; then
            iname=$("$PB" -c "Print ':New Bookmarks:$i:Name'" "$IPL" 2>/dev/null)
            icust=$("$PB" -c "Print ':New Bookmarks:$i:Custom Command'" "$IPL" 2>/dev/null)
            icmd=$("$PB" -c "Print ':New Bookmarks:$i:Command'" "$IPL" 2>/dev/null)
            break
        fi
        i=$((i+1))
    done
    if [ -z "$iname" ]; then
        bad "iTerm2: no profile matches the default GUID $dg"
    elif [ "$icust" != Yes ] || [ "${icmd%/iterm/cockpit-window.sh}" = "$icmd" ]; then
        bad "iTerm2 profile '$iname' runs '${icmd:-its login shell}', not the cockpit's window script" \
            "iTerm2 Settings -> Profiles -> $iname -> General -> Command: pick Command, enter $want"
    elif [ ! -x "$icmd" ]; then
        bad "iTerm2 profile '$iname' runs $icmd, which is not an executable file"
    else
        ok "iTerm2 profile '$iname' runs iterm/cockpit-window.sh"
    fi
fi

# --- 2. every script parses -----------------------------------------------------
sect "2. every script parses"

# Prefer brew bash: a script using bash 5 syntax may not even PARSE under 3.2, and
# a parse error there would be this check's fault rather than the script's.
if [ -x "$BREW_BASH" ]; then PARSER="$BREW_BASH"; else PARSER=/bin/bash; fi

# THE DESKTOP'S PATHS ARE NOT LINTED HERE. Since 2026-11-29 tests/desktop-preflight.sh
# runs a copy of this section over yabai/ skhd/ sketchybar/ borders/ btop/ lib/ and
# its own tests/desktop-* files, and every check below walks everything else. Each
# find goes through this one function, so the two scopes cannot overlap or part.
cockpit_find() {   # <find predicates and action> -> every matching file outside the desktop's paths
    find "$REPO" \( -path "$REPO/.git" -o -path "$REPO/yabai" -o -path "$REPO/skhd" \
                    -o -path "$REPO/sketchybar" -o -path "$REPO/borders" -o -path "$REPO/btop" \
                    -o -path "$REPO/lib" -o -path "$REPO/tests/desktop-*" -o -path "$REPO/tests/DESKTOP-*" \) -prune \
         -o \( "$@" \)
}
n=0; bad_n=0
for f in $(cockpit_find -name '*.sh' -not -path '*/.git/*' -print | sort); do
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
# Since the split grep gets a file list from cockpit_find rather than -r --include.
tabbed=$(cockpit_find \( -name '*.sh' -o -name '*.conf' -o -name '*.lua' \) -type f -print0 \
         | xargs -0 grep -l -- "$TAB_CHAR" 2>/dev/null | sed "s|^$REPO/||" | tr '\n' ' ')
[ -z "$tabbed" ] && ok "no file carries a literal tab" \
                 || bad "literal tabs in: $tabbed" "write \$'\\t' instead -- a real tab does not survive the tooling"

# NO UNBRACED EXPANSION AGAINST A GLYPH. `CLIP="$CLIP<ellipsis>"` cost a live Stop
# hook on 2026-09-12, in the middle of Round 2: bash reads an identifier byte by
# byte, absorbs the ellipsis's leading \342 into the NAME, looks up a variable that
# was never set, and `set -u` aborts the hook. It is NOT the locale trap -- measured
# failing identically under en_US.UTF-8 and C.UTF-8 -- so nothing this repo does to
# LC_ALL can prevent it, and `${...}` is the whole fix. The instance was one line;
# the class is repo-wide, because the bar, the pickers and the status line are all
# built out of glyphs.
#
# PERL, NOT grep, AND THAT IS THE SECOND BUG IN THIS CHECK. The first version asked
# `grep -E` for `[^\x00-\x7F]`. Under the ugrep an interactive PATH resolves that is
# a byte class and it found exactly the one line; under the BSD grep this script
# actually gets it is the literal set {\, x, 0-7, F}, which matched `$USER ` and
# fifty other innocent lines. Same pattern, same repo, two answers -- which is the
# grep-dialect warning in CLAUDE.md arriving in person. perl reads bytes, everywhere.
#
# COMMENT LINES ARE SKIPPED, and that is not laziness: this repo is mostly comments,
# the line above WRITES the broken form on purpose to explain it, and a check that
# fires on the prose explaining it is the fourth inert-check mode in CLAUDE.md
# wearing a different hat. Code is what is linted.
GLYPH_LINT='print "$ARGV:$.: $_" if /^\s*#/ ? 0 : /\$[A-Za-z_]\w*[\x80-\xff]/; close ARGV if eof'
glyphed=$(cockpit_find \( -name '*.sh' -o -name '*.conf' -o -name '*.lua' \) -type f -print0 \
          | xargs -0 perl -ne "$GLYPH_LINT" | sed "s|^$REPO/||")
[ -z "$glyphed" ] && ok "no unbraced expansion runs into a multi-byte glyph" \
                  || bad "unbraced expansion before a glyph:" "$glyphed"$'\n'"       write \${NAME} -- bash absorbs the glyph's first byte into the variable name"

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

    # NO HOOK ON A WINDOW SWITCH. Until README decision 30 one shared editor followed
    # the conversation through session-window-changed; every window has its own now,
    # and a hook left behind would run a deleted script on every switch. Read back
    # from the server, not grepped from the file, whose comments may name it.
    h=$("$TMUX_BIN" -L "$SOCK" show-hooks -g session-window-changed 2>/dev/null)
    case "$h" in
        *run-shell*) bad "a window switch runs something" "$h" ;;
        *) ok "a window switch runs nothing (each window has its own editor)" ;;
    esac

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
    # editor reachable only through the Alt / menu.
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
# Several files carry these hexes and none can source another. claude-theme.sh is the
# source of truth; every other carrier is checked against it. The desktop's carriers
# (btop, sketchybar, borders, the keys sheet) answer to lib/desk-lib.sh, in
# tests/desktop-preflight.sh's 4f.
sect "4. theme"

THEME="$REPO/claude/hooks/lib/claude-theme.sh"
if [ ! -r "$THEME" ]; then
    bad "claude/hooks/lib/claude-theme.sh missing"
else
    # nvim/lua/plugins/colorscheme.lua IS NOT IN THIS LIST ANY MORE, and its absence
    # is a decision rather than an omission: ~/.config/nvim is the user's own NvChad
    # and Phase 5 leaves it alone (README decision 6), so that file will never exist
    # and the skip it produced was permanent. A skip that can never resolve reads
    # like work outstanding for as long as the repo lives.
    #
    # claude/statusline-command.sh is not here either, for the opposite reason: it is
    # bash, so it SOURCES claude-theme.sh instead of restating the hexes. It is
    # checked below on that basis -- scanning a file with no hexes in it for stray
    # hexes is a check that cannot fail.
    for carrier in tmux/tmux.conf \
                   claude/hooks/fleet/claude-fleet-update.sh \
                   claude/hooks/review/claude-diff-preview.sh; do
        f="$REPO/$carrier"
        [ -r "$f" ] || { skip "theme: $carrier not built yet"; continue; }
        stray=0
        for hex in $(grep -o -E '#[0-9a-fA-F]{6}' "$f" | tr 'A-F' 'a-f' | sort -u); do
            grep -q -i -- "$hex" "$THEME" || { stray=$((stray+1)); bad "theme: $carrier has $hex, which is not in claude-theme.sh"; }
        done
        [ "$stray" -eq 0 ] && ok "theme: $carrier agrees with claude-theme.sh"
    done

    # The status line carries the palette by SOURCING it, so the claim is that it
    # still does -- and that it has not quietly grown a hex of its own alongside.
    SL="$REPO/claude/statusline-command.sh"
    if [ ! -r "$SL" ]; then
        skip "theme: claude/statusline-command.sh not built yet"
    else
        # ANCHORED ON THE ASSIGNMENT, NOT ON THE STRING ANYWHERE IN THE FILE. The
        # first version was `grep -q claude-lib.sh`, and it could not fail: the
        # script's own header explains at length why it sources the library, so
        # pointing LIB at /dev/null left the name in four comments and the check
        # green. It was the phase5 suite's CT_BLUE assertion that caught the
        # mutation, not this line. A check that matches prose is a check that
        # matches prose.
        if grep -q -E '^LIB=.*claude-lib\.sh' "$SL"; then
            ok "theme: the status line sources the palette rather than restating it"
        else
            bad "theme: claude/statusline-command.sh no longer sources claude-lib.sh"
        fi
        n=$(grep -c -E '#[0-9a-fA-F]{6}' "$SL")
        [ "${n:-0}" -eq 0 ] && ok "theme: and carries no hex of its own" \
                            || bad "theme: claude/statusline-command.sh has $n literal hexes; it should source them"
    fi

    # THE CLAUDE CODE TUI THEME IS CHECKED DIFFERENTLY, and deliberately so. It is
    # the one carrier that DERIVES colours rather than only naming them: every
    # *Shimmer key is a lightened twin of the colour beside it, the diff keys are
    # blended backgrounds, and three keys use wallpaper colours that the
    # eighteen-colour subset in claude-theme.sh does not carry at all. Checking
    # "every hex is in the palette" here would fail on 20 of 36 correct values, so
    # the check names the derived CATEGORIES and asserts everything else is core.
    # A new stray colour outside those categories still fails.
    T="$REPO/claude/themes/outback-dusk.json"
    if [ ! -r "$T" ]; then
        skip "theme: claude/themes/outback-dusk.json not built yet"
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

# --- 4b. the keys the multiplexer owns, in two files --------------------------------
#
# nvim/lua/claude/cockpit.lua tells the editor which Alt chords tmux eats before the
# terminal sees them. That list is a COPY of tmux.conf's root-table Alt bindings plus
# the prefix, and a copy is a thing that drifts -- silently, because the symptom is a
# keypress doing the wrong thing rather than an error. Checked in BOTH directions:
# a binding added to tmux.conf and not to the module leaves nvim free to map a dead
# key, and one removed from tmux.conf and left here reserves a key for nothing.
#
# bash 3.2 SAFE like the rest of this file: no associative arrays, no mapfile. Two
# sorted lists and a `comm`.
sect "4b. reserved keys"
LUAK="$REPO/nvim/lua/claude/cockpit.lua"
if [ ! -r "$LUAK" ]; then
    skip "nvim/lua/claude/cockpit.lua not built yet"
elif [ ! -r "$REPO/tmux/tmux.conf" ]; then
    skip "tmux/tmux.conf missing"
else
    # From tmux.conf: every root-table Alt binding, plus whatever `set -g prefix` is.
    # `tr -d` strips the quotes tmux.conf puts round 'M-/' and 'M-.'.
    tmux_keys=$( { grep -E "^bind -n +'?M-" "$REPO/tmux/tmux.conf" | awk '{print $3}' | tr -d "\"'"
                   grep -E '^set -g prefix ' "$REPO/tmux/tmux.conf" | awk '{print $4}'
                 } | sort -u )
    # From the module: the quoted entries of the M.reserved table.
    lua_keys=$(sed -n '/^M.reserved = {/,/^}/p' "$LUAK" \
               | grep -o -E "'M-[^']+'" | tr -d "'" | sort -u )

    only_tmux=$(comm -23 <(printf '%s\n' "$tmux_keys") <(printf '%s\n' "$lua_keys") | tr '\n' ' ')
    only_lua=$( comm -13 <(printf '%s\n' "$tmux_keys") <(printf '%s\n' "$lua_keys") | tr '\n' ' ')
    only_tmux=$(printf '%s' "$only_tmux" | sed 's/ *$//')
    only_lua=$(printf  '%s' "$only_lua"  | sed 's/ *$//')

    if [ -z "$tmux_keys" ]; then
        bad "reserved keys: parsed no Alt bindings out of tmux.conf at all"
    elif [ -n "$only_tmux" ]; then
        bad "reserved keys: tmux binds $only_tmux, which cockpit.lua does not reserve"
    elif [ -n "$only_lua" ]; then
        bad "reserved keys: cockpit.lua reserves $only_lua, which tmux does not bind"
    else
        ok "reserved keys: cockpit.lua and tmux.conf name the same $(printf '%s\n' "$tmux_keys" | grep -c .) chords"
    fi
fi

# --- 4c-4f moved to tests/desktop-preflight.sh on 2026-11-29 (the window manager, ---
# the bar, the focus border, the desktop's palette), with their numbers kept.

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

# Every script under claude/hooks/ sits in a folder, has a section in that folder's
# SPEC.md, and every section names a script that is there (README decision 29).
# MATCHED ON THE `## claude-x.sh` HEADING, never on the name anywhere in the file:
# every spec names its neighbours in prose, so a bare search would find the prose.
# Builtins only -- `grep` is ugrep here, and this file must stay 3.2-safe.
HK="$REPO/claude/hooks"
loose=""; unspecced=""; orphaned=""
for f in "$HK"/*.sh; do [ -e "$f" ] && loose="$loose ${f##*/}"; done
for d in "$HK"/*/; do
    d="${d%/}"; folder="${d##*/}"; heads=" "
    if [ -r "$d/SPEC.md" ]; then
        while IFS= read -r line; do
            case "$line" in '## claude-'*) w="${line#\#\# }"; heads="$heads${w%% *} " ;; esac
        done < "$d/SPEC.md"
    fi
    for f in "$d"/*.sh; do
        [ -e "$f" ] || continue
        case "$heads" in *" ${f##*/} "*) ;; *) unspecced="$unspecced $folder/${f##*/}" ;; esac
    done
    for w in $heads; do [ -e "$d/$w" ] || orphaned="$orphaned $folder/$w"; done
done
[ -z "$loose" ] && ok "every hook script is in a folder" \
                || bad "scripts loose at claude/hooks/:$loose" "move each into the folder whose SPEC.md describes it"
[ -z "$unspecced" ] && ok "every hook script has a section in its folder's SPEC.md" \
                    || bad "no SPEC.md section for:$unspecced" "add a \`## <script>\` section saying what it is supposed to do"
[ -z "$orphaned" ] && ok "every SPEC.md section names a script that exists" \
                   || bad "SPEC.md sections for scripts that are not there:$orphaned"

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

# --- 6e. the status line, the notifier and the tab label ----------------------------
sect "6e. status line, notifier, tab label"
if [ -x "$REPO/tests/phase5-test.sh" ] && [ -x "$BREW_BASH" ]; then
    if out=$("$BREW_BASH" "$REPO/tests/phase5-test.sh" 2>&1); then
        ok "phase5-test.sh: $(printf '%s' "$out" | tail -1)"
    else
        bad "phase5-test.sh failed" "$(printf '%s' "$out" | grep FAIL | head -3)"
    fi
else
    skip "phase5-test.sh needs brew bash"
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

    # THE STATUS LINE IS NOT UNDER .hooks, AND THAT IS HOW IT ESCAPED. It ran as
    # `bash ~/.claude/statusline-command.sh` for the whole of Phases 0-4 while this
    # check reported every command clean, because the check only ever walked .hooks.
    # `bash` from a PATH that does not have brew first is /bin/bash 3.2 on macOS, and
    # invoking a script by name that way IGNORES ITS SHEBANG -- so a bash-5 status
    # line would have been run by 3.2, where ${x:0:n} on a multibyte string and
    # printf -v into a named variable both behave differently or not at all.
    sl_cmd=$(jq -r '.statusLine.command // ""' "$S")
    case "$sl_cmd" in
        "") skip "settings.json has no statusLine" ;;
        "$BREW_BASH "*) ok "the statusLine command names brew bash absolutely" ;;
        *) bad "statusLine runs '$sl_cmd', which does not start with $BREW_BASH" ;;
    esac

    # THE TRACKED FILE HAS NO autoMode KEY, and it is the TRACKED file that is read,
    # not the working one. This file is ~/.claude/settings.json through the install's
    # symlink, so Claude Code rewrites it in place, and on 2026-11-28 it wrote an
    # autoMode block naming a private repo. The working file may carry that, and is
    # left uncommitted on purpose; what must never happen is that it is committed into
    # a public tree. So the check reads HEAD. The mutation rig's scratch copy has no
    # .git and so no HEAD: there the file stands in for it, and tests/mutation-test.sh
    # puts HEAD's version of the file into every copy for exactly that reason.
    if [ -e "$REPO/.git" ]; then
        am_from="HEAD:claude/settings.json"
        am_json=$(git -C "$REPO" show "$am_from" 2>&1) || am_json=""
    else
        am_from="claude/settings.json (no .git, so the file stands in for HEAD)"
        am_json=$(cat "$S")
    fi
    if [ -z "$am_json" ]; then
        bad "cannot read $am_from, so cannot tell whether it has an autoMode key"
    elif ! am=$(printf '%s' "$am_json" | jq 'has("autoMode")' 2>&1); then
        bad "$am_from does not parse as JSON" "$am"
    elif [ "$am" = true ]; then
        bad "$am_from has an autoMode key" "Claude Code writes it into the live file; it must not be committed. Drop the key from the commit."
    else
        ok "$am_from carries no autoMode key"
    fi
fi

# --- report ---------------------------------------------------------------------
printf '\n%s\n' "----------------------------------------"
printf '%d passed, %d failed, %d skipped\n' "$PASS" "$FAIL" "$SKIP"
[ "$FAIL" -eq 0 ]
