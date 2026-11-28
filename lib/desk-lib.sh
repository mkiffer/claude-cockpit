#!/opt/homebrew/bin/bash
# The desktop's own library: the palette, a timeout, a lock and its cleanup, for
# sketchybar, borders and the keys sheet. Defines things; starts nothing.
#
# SOURCE THIS, DO NOT EXECUTE IT, and find it relative to the script doing the
# sourcing, never through $HOME:
#     . "${BASH_SOURCE[0]%/*}/../lib/desk-lib.sh"            sketchybarrc, bordersrc
#     . "${BASH_SOURCE[0]%/*}/../../lib/desk-lib.sh"         sketchybar/plugins/*.sh
# sketchybar and borders run their files through the ~/.config/<x> symlink, and the
# kernel resolves the `..` after a symlink physically, so the path lands in this repo
# however it was reached.
#
# IT IS A COPY, ON PURPOSE. Until 2026-11 these callers sourced the cockpit's
# ~/.claude/hooks/lib/claude-lib.sh, which tied the desktop to the cockpit being
# installed. Since the repo split the desktop owns what it uses:
#   * the CT_NAME='#hex' lines, copied exactly from claude/hooks/lib/claude-theme.sh,
#     one per line in exactly that shape, because skhd/keys.sh parses them with sed;
#   * claude_lock, claude_rm_on_exit, claude_rm_prefix_on_exit and claude_cleanup
#     from claude/hooks/lib/claude-lib.sh, renamed desk_*, with the comments there
#     still the reasoning.
# WHAT HOLDS IT IN STEP: tests/preflight.sh section 4f compares these CT_ lines with
# ~/.claude/hooks/lib/claude-theme.sh when that file exists, and skips when it does
# not. A colour change is made there and here in the same commit.

[ -n "${DESK_LIB_LOADED:-}" ] && return 0
DESK_LIB_LOADED=1

# The same locale claude-lib.sh forces, so the plugins behave as they did when they
# sourced it: under launchd nothing sets one, and update.sh's [[ =~ ]] runs over
# yabai's JSON, app names included.
export LC_ALL=C.UTF-8

# Outback Dusk. Names and hexes exactly as claude-theme.sh has them; its comments
# say what each one is for.
CT_BG='#211f30'        # terminal background
CT_BG_DARK='#1a1926'   # sidebars, popups
CT_BG_HL='#2c2940'     # current line
CT_SELECTION='#4a3f6e' # visual selection, active tab
CT_FG='#ecdfc8'        # body text
CT_FG_DARK='#c8bba4'   # secondary text
CT_DIM='#948cae'       # READABLE dim
CT_COMMENT='#645e82'   # genuinely inert text
CT_GUTTER='#3a3653'
CT_BORDER='#4a4566'    # unfocused pane frame

CT_BLUE='#6f9ef2'      # focus / primary
CT_CYAN='#76c3db'      # info / prompt
CT_MAGENTA='#bc9ae8'   # pointer / accent
CT_GREEN='#a6c06a'     # success
CT_YELLOW='#f2c94c'
CT_ORANGE='#f5993f'    # attention
CT_RED='#e5634d'       # error
CT_PINK='#ec7f9c'      # cloud edges
CT_TEAL='#5fa89a'      # river shadow

# macOS has no timeout(1). By absolute path: launchd's PATH has no /opt/homebrew/bin.
DESK_TIMEOUT=/opt/homebrew/bin/gtimeout

# Runtime state. Under ~/.cache, not ~/.claude/status, which belongs to the cockpit.
DESK_CACHE="$HOME/.cache/desk"
DESK_LOCKS_DIR="$DESK_CACHE/locks"

# ---------------------------------------------------------------------------------
# THE LOCK, copied from claude-lib.sh. mkdir is atomic. It EXITS rather than queues.
# One shared EXIT trap, because bash has exactly one. The lock's age is stored inside
# it and read with the `read` builtin, so reaping a stale one spawns no stat.
DESK_LOCKS=()
DESK_RMFILES=()
DESK_RMPREFIXES=()

desk_lock() {                        # <dir> [stale_seconds] -> 0 taken, 1 give up
    local d="$1" stale="${2:-30}" now born
    printf -v now '%(%s)T' -1
    if [ -d "$d" ]; then
        born=0
        [ -r "$d/born" ] && { IFS= read -r born < "$d/born" || :; }
        case "$born" in ''|*[!0-9]*) born=0 ;; esac
        [ "$(( now - born ))" -gt "$stale" ] && { rm -f "$d/born" 2>/dev/null; rmdir "$d" 2>/dev/null; }
    fi
    mkdir "$d" 2>/dev/null || return 1
    printf '%s\n' "$now" > "$d/born" 2>/dev/null
    DESK_LOCKS+=("$d")
    trap desk_cleanup EXIT INT TERM
    return 0
}

desk_rm_on_exit() { DESK_RMFILES+=("$1"); trap desk_cleanup EXIT INT TERM; }

desk_rm_prefix_on_exit() { DESK_RMPREFIXES+=("$1"); trap desk_cleanup EXIT INT TERM; }

desk_cleanup() {
    local d f
    for d in "${DESK_LOCKS[@]}";   do [ -n "$d" ] && { rm -f "$d/born" 2>/dev/null; rmdir "$d" 2>/dev/null; }; done
    for d in "${DESK_RMFILES[@]}"; do [ -n "$d" ] && rm -f "$d" 2>/dev/null; done
    # The glob is unquoted on purpose and the prefix is quoted: a prefix with a space
    # in it must still be one pattern.
    for d in "${DESK_RMPREFIXES[@]}"; do
        [ -n "$d" ] || continue
        for f in "$d"*; do [ -f "$f" ] && rm -f "$f" 2>/dev/null; done
    done
    DESK_LOCKS=(); DESK_RMFILES=(); DESK_RMPREFIXES=()
}
