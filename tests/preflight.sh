#!/usr/bin/env bash
# Everything checkable without a keyboard. Prints its own count: never hardcode
# that number anywhere, including in a commit message.
#
#   bash tests/preflight.sh           everything: before a commit, and at a gate
#   bash tests/preflight.sh --quick   skips 6b (pickers) and 6d (review), the two
#                                     rigs that drive a real fzf or keyboard and take
#                                     over half the run. They show as skips, so a quick
#                                     run never reads as a full one.
#
# Deliberately bash 3.2 safe, the only file here that is: one of its jobs is to tell
# you brew bash is missing. No associative arrays, no mapfile, no ${x^^}.
#
# Every check below has been broken on purpose and watched to fail;
# tests/BROKEN-ON-PURPOSE.md records how. The gaps in the numbering (4c-4f) are the
# desktop's checks, now in the mac-desktop-dotfiles repo's own preflight.

set -u
cd "$(dirname "$0")/.." || exit 1
REPO=$(pwd)
QUICK=""
[ "${1:-}" = "--quick" ] && QUICK=1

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

# Every file in the repo is linted. Each find in this section goes through this one
# function, which skips only .git and cockpit/target (cargo's build output, none of it
# ours), so the checks agree on what "every file" means.
cockpit_find() {   # <find predicates and action> -> every file outside .git and cargo's output
    find "$REPO" \( -path "$REPO/.git" -o -path "$REPO/cockpit/target" \) -prune -o \( "$@" \)
}
n=0; bad_n=0
for f in $(cockpit_find -name '*.sh' -not -path '*/.git/*' -print | sort); do
    n=$((n+1))
    if ! err=$("$PARSER" -n "$f" 2>&1); then bad_n=$((bad_n+1)); bad "parse: ${f#$REPO/}" "$err"; fi
done
[ "$bad_n" -eq 0 ] && ok "$n scripts parse under $PARSER"

# The Lua goes through nvim's own parser. loadfile compiles without running, so a
# syntax error is caught here rather than silently at the first Alt e (--remote-expr
# exits 2 for an expression error and a dead socket alike).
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

# The jq modules compile: a broken one would empty the launcher's RESUME rows and
# stop tab labels, both silently, because their callers discard jq's stderr.
for f in $(cockpit_find -name '*.jq' -type f -print | sort); do
    mod="${f##*/}"; mod="${mod%.jq}"
    if err=$(jq -n -L "${f%/*}" "include \"$mod\"; empty" 2>&1) && [ -z "$err" ]; then
        ok "${f#$REPO/} compiles"
    else
        bad "the jq module ${f#$REPO/} does not compile" "$err"
    fi
done

# The Live-DOM WKWebView host typechecks under Apple Swift.
SWIFTF="$REPO/webview/claude-webview.swift"
if [ ! -r "$SWIFTF" ]; then
    skip "webview/claude-webview.swift not built yet"
elif [ -x /usr/bin/swiftc ]; then
    scache="${CLAUDE_SWIFT_CACHE:-/tmp/claude-swift-cache-$(id -u)}"
    mkdir -p "$scache" 2>/dev/null
    if err=$(/usr/bin/swiftc -typecheck -module-cache-path "$scache" "$SWIFTF" 2>&1); then
        ok "webview/claude-webview.swift typechecks"
    else
        bad "webview/claude-webview.swift failed to typecheck" "$err"
    fi
else
    skip "swiftc missing, cannot typecheck webview/claude-webview.swift"
fi

# No literal tab anywhere: the tooling that maintains this repo turns a real tab in a
# command string into an underscore (CLAUDE.md). Write $'\t'. The tab here is built,
# not typed, and found with plain grep, because `grep -P` differs between the ugrep
# and BSD grep this script may get.
TAB_CHAR=$(printf '\t')
tabbed=$(cockpit_find \( -name '*.sh' -o -name '*.conf' -o -name '*.lua' -o -name '*.jq' -o -name '*.swift' -o -name '*.rs' -o -name '*.toml' \) -type f -print0 \
         | xargs -0 grep -l -- "$TAB_CHAR" 2>/dev/null | sed "s|^$REPO/||" | tr '\n' ' ')
[ -z "$tabbed" ] && ok "no file carries a literal tab" \
                 || bad "literal tabs in: $tabbed" "write \$'\\t' instead -- a real tab does not survive the tooling"

# No unbraced expansion against a glyph. Bash reads an identifier byte by byte, so in
# `$NAME<ellipsis>` the glyph's first byte joins the name, and `set -u` aborts on the
# unset variable. No locale prevents it; `${NAME}` does. perl, not grep, because the
# byte class means different things to ugrep and BSD grep. Comment lines are
# skipped, since prose here writes the broken form to explain it.
GLYPH_LINT='print "$ARGV:$.: $_" if /^\s*#/ ? 0 : /\$[A-Za-z_]\w*[\x80-\xff]/; close ARGV if eof'
glyphed=$(cockpit_find \( -name '*.sh' -o -name '*.conf' -o -name '*.lua' -o -name '*.jq' \) -type f -print0 \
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

    # Every `set` reads back as written. Inside a config file an invalid value is
    # silently ignored, so "the file loads" does not mean "it took effect".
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

    # No hook on a window switch: each window has its own editor (decision 30).
    # Read back from the server, not grepped from the file, whose comments may name it.
    h=$("$TMUX_BIN" -L "$SOCK" show-hooks -g session-window-changed 2>/dev/null)
    case "$h" in
        *run-shell*) bad "a window switch runs something" "$h" ;;
        *) ok "a window switch runs nothing (each window has its own editor)" ;;
    esac

    # Nothing on Ctrl: it belongs to nvim and fzf. Mouse bindings are tmux's defaults.
    ctrl=$("$TMUX_BIN" -L "$SOCK" list-keys -T root 2>/dev/null | grep -v Mouse | grep -v Wheel | grep -v Click | awk '{print $4}' | grep -c '^C-')
    [ "${ctrl:-0}" -eq 0 ] && ok "no Ctrl binding in the root table" || bad "$ctrl Ctrl bindings in the root table"

    # The bar never computes: it is a cat of the file the hooks write.
    sr=$("$TMUX_BIN" -L "$SOCK" show -gv status-right)
    case "$sr" in
        *bash*) bad "status-right runs bash" "$sr" ;;
        *cat*)  ok "status-right is a cat of the cache" ;;
        *)      bad "status-right is neither a cat nor obviously safe" "$sr" ;;
    esac

    # The editor and review keys are bound: a binding that silently failed to parse
    # would leave them reachable only through the Alt / menu.
    missing=""
    for k in M-e M-. M-, M-d M-v M-V; do
        "$TMUX_BIN" -L "$SOCK" list-keys -T root 2>/dev/null | awk '{print $4}' | grep -qxF "$k" || missing="$missing $k"
    done
    [ -z "$missing" ] && ok "Alt e, Alt ., Alt ,, Alt d, Alt v and Alt V are bound in the root table" \
                      || bad "editor/viewer keys missing from the root table:$missing"

    # Alt Up / Alt Down belong to Claude Code (2.1.260's diff-panel file list).
    au=$("$TMUX_BIN" -L "$SOCK" list-keys -T root 2>/dev/null | awk '{print $4}' | grep -c -E '^M-(Up|Down)$')
    [ "${au:-0}" -eq 0 ] && ok "Alt Up / Alt Down left to Claude Code" || bad "$au Alt-arrow bindings would be dead inside Claude Code"

    "$TMUX_BIN" -L "$SOCK" kill-server 2>/dev/null
    # kill-server does not unlink the socket file, so remove it.
    rm -f "${TMUX_TMPDIR:-/tmp}/tmux-$(id -u)/$SOCK"
fi

# --- 4. the palette is one palette ----------------------------------------------
# claude-theme.sh is the source of truth. Files that cannot source it restate hexes
# and are checked against it; bash files source it and must carry no hex of their own.
sect "4. theme"

THEME="$REPO/claude/hooks/lib/claude-theme.sh"
if [ ! -r "$THEME" ]; then
    bad "claude/hooks/lib/claude-theme.sh missing"
else
    # Only files that do restate hexes are listed: scanning a file with none for
    # stray ones is a check that cannot fail.
    for carrier in tmux/tmux.conf \
                   claude/hooks/review/claude-diff-preview.sh; do
        f="$REPO/$carrier"
        [ -r "$f" ] || { skip "theme: $carrier not built yet"; continue; }
        stray=0
        for hex in $(grep -o -E '#[0-9a-fA-F]{6}' "$f" | tr 'A-F' 'a-f' | sort -u); do
            grep -q -i -- "$hex" "$THEME" || { stray=$((stray+1)); bad "theme: $carrier has $hex, which is not in claude-theme.sh"; }
        done
        [ "$stray" -eq 0 ] && ok "theme: $carrier agrees with claude-theme.sh"
    done

    # The status line sources the palette, so the claims are that it still does and
    # that it has grown no hex of its own.
    SL="$REPO/claude/statusline-command.sh"
    if [ ! -r "$SL" ]; then
        skip "theme: claude/statusline-command.sh not built yet"
    else
        # Anchored on the assignment: the name also appears in comments.
        if grep -q -E '^LIB=.*claude-lib\.sh' "$SL"; then
            ok "theme: the status line sources the palette rather than restating it"
        else
            bad "theme: claude/statusline-command.sh no longer sources claude-lib.sh"
        fi
        n=$(grep -c -E '#[0-9a-fA-F]{6}' "$SL")
        [ "${n:-0}" -eq 0 ] && ok "theme: and carries no hex of its own" \
                            || bad "theme: claude/statusline-command.sh has $n literal hexes; it should source them"
    fi

    # The fleet bar is bash too, and took its colours from a copy of the palette
    # until it was found to source claude-lib.sh anyway. No hex may come back.
    FB="$REPO/claude/hooks/sessions/claude-fleet-bar.sh"
    n=$(grep -c -E '#[0-9a-fA-F]{6}' "$FB")
    [ "${n:-0}" -eq 0 ] && ok "theme: the fleet bar takes every colour from the palette (no literal hex)" \
                        || bad "theme: claude/hooks/sessions/claude-fleet-bar.sh has $n literal hexes; use the CT_ names"

    # The Claude Code TUI theme derives colours (shimmer twins, blended diff
    # backgrounds, one colour outside the palette: fastMode is Catppuccin maroon), so the derived key
    # categories are skipped and every other key must be a palette hex.
    T="$REPO/claude/themes/catppuccin-mocha.json"
    if [ ! -r "$T" ]; then
        skip "theme: claude/themes/catppuccin-mocha.json not built yet"
    else
        stray=0
        while IFS=$'\t' read -r k v; do
            case "$k" in
                *Shimmer|*Shimmer_*|*_shimmer|diff*|*BackgroundColor|*BackgroundHover) continue ;;
                fastMode) continue ;;
            esac
            case "$v" in \#*) ;; *) continue ;; esac
            grep -q -i -- "$v" "$THEME" || { stray=$((stray+1)); bad "theme: TUI key $k = $v is not in claude-theme.sh"; }
        done < <(jq -r '.overrides | to_entries[] | "\(.key)\t\(.value)"' "$T")
        [ "$stray" -eq 0 ] && ok "theme: the TUI theme's non-derived keys agree with claude-theme.sh"
    fi
fi

# --- 4b. the keys the multiplexer owns, in two files --------------------------------
# nvim/lua/claude/cockpit.lua's reserved list copies tmux.conf's root-table Alt
# bindings plus the prefix. Checked in both directions, with two sorted lists and comm.
sect "4b. reserved keys"
LUAK="$REPO/nvim/lua/claude/cockpit.lua"
if [ ! -r "$LUAK" ]; then
    skip "nvim/lua/claude/cockpit.lua not built yet"
elif [ ! -r "$REPO/tmux/tmux.conf" ]; then
    skip "tmux/tmux.conf missing"
else
    # From tmux.conf: every root-table Alt binding, plus whatever `set -g prefix` is.
    # `tr -d` strips the quotes tmux.conf puts round 'M-/' and 'M-.'. The sed drops
    # each binding's -N "note" (Alt /'s label), so the key is field 3 again.
    tmux_keys=$( { sed -E 's/ -N "[^"]*"//' "$REPO/tmux/tmux.conf" | grep -E "^bind -n +'?M-" | awk '{print $3}' | tr -d "\"'"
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

# --- 4c-4f are the desktop's, in the mac-desktop-dotfiles repo -----------------------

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
# SPEC.md, and every section names a file that is there (decision 29).
# Matched on the `## claude-x.sh` heading, never on the name in prose. Builtins only.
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
if [ -n "$QUICK" ]; then
    skip "pickers-test.sh (--quick)"
elif [ -x "$REPO/tests/pickers-test.sh" ] && [ -x "$BREW_BASH" ]; then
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
if [ -n "$QUICK" ]; then
    skip "review-test.sh (--quick)"
elif [ -x "$REPO/tests/review-test.sh" ] && [ -x "$BREW_BASH" ]; then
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
if [ -x "$REPO/tests/statusline-notify-label-test.sh" ] && [ -x "$BREW_BASH" ]; then
    if out=$("$BREW_BASH" "$REPO/tests/statusline-notify-label-test.sh" 2>&1); then
        ok "statusline-notify-label-test.sh: $(printf '%s' "$out" | tail -1)"
    else
        bad "statusline-notify-label-test.sh failed" "$(printf '%s' "$out" | grep FAIL | head -3)"
    fi
else
    skip "statusline-notify-label-test.sh needs brew bash"
fi

# --- 6f. Live-DOM HTML & SVG artifacts (Alt v / Alt V) ------------------------------
sect "6f. Live-DOM HTML & SVG artifacts"
if [ -x "$REPO/tests/artifacts-test.sh" ] && [ -x "$BREW_BASH" ]; then
    if out=$("$BREW_BASH" "$REPO/tests/artifacts-test.sh" 2>&1); then
        ok "artifacts-test.sh: $(printf '%s' "$out" | tail -1)"
    else
        bad "artifacts-test.sh failed" "$(printf '%s' "$out" | grep FAIL | head -3)"
    fi
else
    skip "artifacts-test.sh needs brew bash"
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
    # Every hook command names brew bash by absolute path, because /bin/bash is 3.2,
    # or else the PROMOTED cockpit binary (decision 39). Never cockpit/target: that is
    # whatever was built last, half-finished or not. The tilde is literal, as the
    # file spells the hook paths, so the pattern is quoted to keep it literal too.
    hook_cmd_ok() {
        case "$1" in
            "$BREW_BASH "*) return 0 ;;
            "~/.claude/bin/cockpit "*) return 0 ;;
        esac
        return 1
    }
    # The rule's own cases, so it is seen to accept the binary before settings.json
    # carries an entry for it, and seen to refuse a dev build or a bare bash after.
    rule_bad=""
    hook_cmd_ok "~/.claude/bin/cockpit hook state running --shadow" \
        || rule_bad="does not accept the promoted cockpit binary"
    for c in "~/projects/claude-cockpit/cockpit/target/release/cockpit hook state running" \
             "~/.claude/bin/cockpit.prev hook state running" \
             "bash ~/.claude/hooks/sessions/claude-heartbeat.sh"; do
        hook_cmd_ok "$c" && rule_bad="${rule_bad:+$rule_bad; }accepts '$c'"
    done
    [ -z "$rule_bad" ] && ok "the hook-command rule takes brew bash and the promoted cockpit only" \
                       || bad "the hook-command rule $rule_bad"

    stray=0; stray_cmds=""
    while IFS= read -r c; do
        [ -n "$c" ] || continue
        hook_cmd_ok "$c" || { stray=$((stray+1)); stray_cmds="$stray_cmds $c;"; }
    done <<EOF
$(jq -r '.hooks | to_entries[] | .value[] | .hooks[] | .command' "$S")
EOF
    [ "$stray" -eq 0 ] && ok "every hook command names brew bash or the promoted cockpit absolutely" \
                       || bad "$stray hook commands start with neither $BREW_BASH nor ~/.claude/bin/cockpit" "$stray_cmds"

    # The status line is not under .hooks, so it is checked on its own: `bash file`
    # ignores the shebang, and a bare `bash` may be 3.2.
    sl_cmd=$(jq -r '.statusLine.command // ""' "$S")
    case "$sl_cmd" in
        "") skip "settings.json has no statusLine" ;;
        "$BREW_BASH "*) ok "the statusLine command names brew bash absolutely" ;;
        *) bad "statusLine runs '$sl_cmd', which does not start with $BREW_BASH" ;;
    esac

    # HEAD's settings.json has no autoMode key. Claude Code rewrites the live file
    # (it is ~/.claude/settings.json through the symlink) and may add one naming a
    # private repo; the working file may carry it, a commit must not. A copy with no
    # .git (the mutation rig) reads the file instead, and that rig puts HEAD's in.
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

# --- 8. the cockpit crate (decision 39) -------------------------------------------
# The Rust port's tests run with everything else, through tests/cockpit-test.sh so a
# mutation of the Rust code can run that suite alone. The crate is written by hand, a
# phase at a time, so until cockpit/Cargo.toml has a real [package] table (it starts
# as a commented guide) this section skips rather than fails.
sect "8. the cockpit crate"
if ! grep -q '^\[package\]' "$REPO/cockpit/Cargo.toml" 2>/dev/null; then
    skip "cockpit/Cargo.toml has no [package] yet" "Phase 1 of the Rust migration: see cockpit/LEARNING.md"
elif [ ! -x "$BREW_BASH" ]; then
    skip "cockpit-test.sh needs brew bash"
elif out=$("$BREW_BASH" "$REPO/tests/cockpit-test.sh" 2>&1); then
    ok "cockpit-test.sh: $(printf '%s\n' "$out" | grep 'cargo test:' | sed 's/.*cargo test: //')"
else
    bad "cockpit-test.sh failed" "$(printf '%s\n' "$out" | grep -A5 FAIL | head -6)"
fi

# --- report ---------------------------------------------------------------------
printf '\n%s\n' "----------------------------------------"
printf '%d passed, %d failed, %d skipped\n' "$PASS" "$FAIL" "$SKIP"
[ "$FAIL" -eq 0 ]
