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
glyphed=$(find "$REPO" \( -name '*.sh' -o -name '*.conf' -o -name '*.lua' \) -type f -print0 \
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
# (btop, sketchybar, borders, the keys sheet) answer to lib/desk-lib.sh, in 4f.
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
DESK_DIRS="yabai skhd sketchybar borders btop lib"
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
fi

# --- report ---------------------------------------------------------------------
printf '\n%s\n' "----------------------------------------"
printf '%d passed, %d failed, %d skipped\n' "$PASS" "$FAIL" "$SKIP"
[ "$FAIL" -eq 0 ]
