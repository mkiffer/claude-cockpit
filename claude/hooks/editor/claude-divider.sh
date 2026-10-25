#!/opt/homebrew/bin/bash
# THE CENTRE LINE: yabai's split between the terminal and the editor's window.
#
#   claude-divider.sh right   move the line RIGHT -- Claude gains, the editor gives
#   claude-divider.sh left    move the line LEFT  -- the editor gains, Claude gives
#   claude-divider.sh apply   no change of target; put the split back on it
#
#   . claude-divider.sh       library form: defines div_*, runs nothing
#
# Bound to Alt . and Alt , in tmux (tmux/tmux.conf), and to the same keys inside the
# editor (nvim/lua/claude/init.lua), because there they reach nvim instead. THE KEY
# POINTS THE WAY THE LINE MOVES: `,` and `.` are the unshifted `<` and `>`.
#
# THE ACTIONS NAME A DIRECTION ON SCREEN, not a party's fortunes. They were `wider`
# and `narrower` on the Windows machine -- from CLAUDE's point of view -- and reading
# a call left "wider for whom?" genuinely open. That cost a real bug there.
#
# ---------------------------------------------------------------------------------
# ONE STORED PERCENTAGE, Claude's share, in ~/.claude/status/divider. Until
# 2026-09-29 it was applied to a `--remote-ui` view beside every conversation, all
# at once, because the one Neovim drew one grid at min() across its UIs. Since
# README decision 24 there is one UI, the editor's own window, and yabai's ratio is
# the line (ew_ratio in claude-edit-window.sh, which has the measurements).
#
# WITH NO EDITOR WINDOW BESIDE THE TERMINAL, A PRESS DOES NOTHING: no window, one
# on another space, or a scratch tmux server. The clamp is measured across the two
# windows, so without both there is nothing to measure against, and a stored number
# no screen has honoured is worse than a dropped press.
#
# ---------------------------------------------------------------------------------
# THE CLAMP IS NOT COSMETIC. Claude Code's own diff panel needs 110 content columns,
# so a few presses could silently cost you the panel. Both floors are computed
# against the live width, because every absolute column figure in this tree is a
# snapshot of the day it was taken.

[ -n "${CLAUDE_DIVIDER_LOADED:-}" ] && return 0
CLAUDE_DIVIDER_LOADED=1
. "${BASH_SOURCE[0]%/*/*}/lib/claude-lib.sh"
# The editor's own window, and yabai's ratio (README decision 26).
. "${BASH_SOURCE[0]%/*}/claude-edit-window.sh"

# Claude's share of the window, as a percentage, snapped to the step.
CLAUDE_DIV_DEFAULT_PCT="${CLAUDE_DIV_DEFAULT_PCT:-60}"
CLAUDE_DIV_STEP_PCT="${CLAUDE_DIV_STEP_PCT:-5}"
# Floors, in CONTENT columns.
CLAUDE_DIV_MIN_LEFT="${CLAUDE_DIV_MIN_LEFT:-110}"
CLAUDE_DIV_MIN_ED="${CLAUDE_DIV_MIN_ED:-60}"

DIV_STATE="$CLAUDE_DIR/divider"

# ---------------------------------------------------------------------------------
# div_read -> DIV_PCT. Missing, empty or non-numeric all mean the default rather than
# an error: this runs off a keypress, and a corrupt byte in a state file must not
# cost you the key.
div_read() {
    local raw=""
    DIV_PCT="$CLAUDE_DIV_DEFAULT_PCT"
    [ -r "$DIV_STATE" ] || return 0
    IFS= read -r raw < "$DIV_STATE"
    case "$raw" in
        ''|*[!0-9]*) return 0 ;;
        *) DIV_PCT="$raw" ;;
    esac
    return 0
}

div_write() { printf '%s' "$1" > "$DIV_STATE" 2>/dev/null; }

# div_clamp <pct> <total_columns> -> DIV_PCT_CLAMPED, DIV_LO, DIV_HI
#
# ONE COLUMN GOES TO THE BORDER between the two sides -- measured on the tmux split,
# a 200-column window split 139 + 60 -- so the two content floors are satisfied out
# of total-1, not total. Between two windows the gap is yabai's, not a column, so
# this is now a column's margin to spare.
div_clamp() {
    local pct="$1" total="$2" usable lo hi step="$CLAUDE_DIV_STEP_PCT"
    DIV_PCT_CLAMPED="$pct"; DIV_LO=0; DIV_HI=100
    case "$total" in ''|*[!0-9]*) return 0 ;; esac
    [ "$total" -gt 1 ] || return 0
    usable=$(( total - 1 ))

    # Claude needs MIN_LEFT of the usable columns; ceiling division.
    lo=$(( (CLAUDE_DIV_MIN_LEFT * 100 + total - 1) / total ))
    # The editor needs MIN_ED, so Claude may have at most usable - MIN_ED.
    hi=$(( (usable - CLAUDE_DIV_MIN_ED) * 100 / total ))

    # Snap both bounds INWARD to whole steps, so the ladder stays on the same rungs
    # whichever direction you arrive from.
    lo=$(( ((lo + step - 1) / step) * step ))
    hi=$(( (hi / step) * step ))
    [ "$lo" -lt 0 ] && lo=0
    [ "$hi" -gt 100 ] && hi=100
    # Too narrow to honour both floors: there is no good answer, so give the editor
    # its floor and let Claude have the rest rather than refusing the key.
    [ "$hi" -lt "$lo" ] && lo="$hi"

    [ "$pct" -lt "$lo" ] && DIV_PCT_CLAMPED="$lo"
    [ "$pct" -gt "$hi" ] && DIV_PCT_CLAMPED="$hi"
    DIV_LO="$lo"; DIV_HI="$hi"
    return 0
}

# ---------------------------------------------------------------------------------
# claude_divider <right|left|apply>
claude_divider() {
    local action="${1:-apply}" pct

    # AN UNKNOWN ACTION IS AN ERROR, not a quiet `apply`. An out-of-date caller
    # saying `wider` would otherwise fall through to a key that looks like it works
    # while doing nothing.
    case "$action" in
        right|left|apply) ;;
        *) printf 'claude-divider: unknown action %s (want right, left or apply)\n' "$action" >&2
           return 2 ;;
    esac

    # Only the user's own server has an editor window to move the line against.
    ew_desktop || return 0

    claude_dirs
    # Atomic, and it EXITS rather than queues: holding Alt . down drops presses
    # instead of stacking a resize storm.
    claude_lock "$CLAUDE_LOCKS_DIR/divider" || return 0

    ew_scan
    div_read
    case "$action" in
        right) pct=$(( DIV_PCT + CLAUDE_DIV_STEP_PCT )) ;;
        left)  pct=$(( DIV_PCT - CLAUDE_DIV_STEP_PCT )) ;;
        *)     pct="$DIV_PCT" ;;
    esac
    # ew_ratio clamps, sets, and refuses when there is no pair on one space.
    ew_ratio "$pct" || return 0
    [ "$action" != apply ] && div_write "$EW_PCT"
    return 0
}

# Run when EXECUTED, define only when SOURCED. The keys take the first branch;
# claude-edit-window.sh takes the second, for div_read and div_clamp when it puts a
# new window on the stored line.
if [ "${BASH_SOURCE[0]}" = "$0" ]; then
    claude_divider "$@"
    exit $?
fi
