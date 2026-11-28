#!/opt/homebrew/bin/bash
# THE CENTRE LINE: the split between each conversation and its own editor pane.
#
#   claude-divider.sh right [width]   move the line RIGHT -- Claude gains, the editor gives
#   claude-divider.sh left  [width]   move the line LEFT  -- the editor gains, Claude gives
#   claude-divider.sh apply [width]   no change of target; put every split back on it
#
#   . claude-divider.sh               library form: defines div_*, runs nothing
#
# Bound to Alt . and Alt , in tmux (tmux/tmux.conf). They are root-table keys, so
# they work from the editor pane too -- tmux takes them before nvim sees them. THE
# KEY POINTS THE WAY THE LINE MOVES: `,` and `.` are the unshifted `<` and `>`.
#
# THE ACTIONS NAME A DIRECTION ON SCREEN, not a party's fortunes. They were `wider`
# and `narrower` on the Windows machine -- from CLAUDE's point of view -- and reading
# a call left "wider for whom?" genuinely open. That cost a real bug there.
#
# ---------------------------------------------------------------------------------
# ONE STORED PERCENTAGE, Claude's share, in ~/.claude/status/divider, applied to
# EVERY window that has an editor (README decision 30), so flipping between
# conversations does not move the line under you. Each window is clamped against its
# OWN width; the stored number is clamped against [width], the width of the window
# the key was pressed in, which the binding passes as #{window_width}.
#
# The split is set when an editor is built (claude-open.sh, through div_editor_cols)
# and when a key is pressed -- not when a window resizes. tmux scales a split roughly
# in proportion on a resize, and a hook to put it back exactly would be a spawn per
# resize event for a difference of a column or two.
#
# ---------------------------------------------------------------------------------
# THE CLAMP IS NOT COSMETIC. Claude Code's own diff panel needs 110 content columns,
# so a few presses could silently cost you the panel. Both floors are computed
# against the live width, because every absolute column figure in this tree is a
# snapshot of the day it was taken.

[ -n "${CLAUDE_DIVIDER_LOADED:-}" ] && return 0
CLAUDE_DIVIDER_LOADED=1
. "${BASH_SOURCE[0]%/*/*}/lib/claude-lib.sh"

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
# ONE COLUMN GOES TO THE BORDER between the two panes -- measured, a 200-column
# window split 139 + 60 -- so the two content floors are satisfied out of total-1.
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

# div_editor_cols <pct> <window_width> -> DIV_ED_COLS, empty when the width is not a
# number. Claude gets pct% of the window (clamped for THIS window), the border one
# column, and the editor the rest.
div_editor_cols() {
    local total="$2" claude
    DIV_ED_COLS=""
    case "$total" in ''|*[!0-9]*) return 0 ;; esac
    [ "$total" -gt 2 ] || return 0
    div_clamp "$1" "$total"
    claude=$(( total * DIV_PCT_CLAMPED / 100 ))
    DIV_ED_COLS=$(( total - 1 - claude ))
    [ "$DIV_ED_COLS" -ge 1 ] || DIV_ED_COLS=1
    return 0
}

# ---------------------------------------------------------------------------------
# claude_divider <right|left|apply> [width]
claude_divider() {
    local action="${1:-apply}" width="${2:-}" pct w p ww role
    local -a cmds=()

    # AN UNKNOWN ACTION IS AN ERROR, not a quiet `apply`. An out-of-date caller
    # saying `wider` would otherwise fall through to a key that looks like it works
    # while doing nothing.
    case "$action" in
        right|left|apply) ;;
        *) printf 'claude-divider: unknown action %s (want right, left or apply)\n' "$action" >&2
           return 2 ;;
    esac

    claude_dirs
    # Atomic, and it EXITS rather than queues: holding Alt . down drops presses
    # instead of stacking a resize storm.
    claude_lock "$CLAUDE_LOCKS_DIR/divider" || return 0

    # ONE PASS for every editor and its window's width. Role last (see claude-open.sh).
    local -a eds=()
    while IFS=$'\t' read -r w p ww role; do
        [ "$role" = editor ] && eds+=("$p $ww")
    done < <(ctmux list-panes -a -F "#{window_id}"$'\t'"#{pane_id}"$'\t'"#{window_width}"$'\t'"#{@claude-role}")

    # WITH NO EDITOR ANYWHERE, A PRESS DOES NOTHING -- not even move the stored
    # number. A line no screen has shown is worse than a dropped press.
    [ ${#eds[@]} -gt 0 ] || return 0

    div_read
    case "$action" in
        right) pct=$(( DIV_PCT + CLAUDE_DIV_STEP_PCT )) ;;
        left)  pct=$(( DIV_PCT - CLAUDE_DIV_STEP_PCT )) ;;
        *)     pct="$DIV_PCT" ;;
    esac
    # Clamped against the window the key was pressed in; with no width given, the
    # first editor's window, so the number stored is one some screen can show.
    [ -n "$width" ] || width="${eds[0]#* }"
    div_clamp "$pct" "$width"
    pct="$DIV_PCT_CLAMPED"

    # ONE tmux CALL for every window: the resizes chained with `;`. A spawn per
    # editor would make a held key cost a process per conversation.
    for p in "${eds[@]}"; do
        div_editor_cols "$pct" "${p#* }"
        [ -n "$DIV_ED_COLS" ] || continue
        [ ${#cmds[@]} -gt 0 ] && cmds+=(';')
        cmds+=(resize-pane -t "${p% *}" -x "$DIV_ED_COLS")
    done
    [ ${#cmds[@]} -gt 0 ] && ctmux "${cmds[@]}"
    [ "$action" != apply ] && div_write "$pct"
    return 0
}

# Run when EXECUTED, define only when SOURCED. The keys take the first branch;
# claude-open.sh takes the second, for div_read and div_editor_cols when it builds an
# editor on the stored line.
if [ "${BASH_SOURCE[0]}" = "$0" ]; then
    claude_divider "$@"
    exit $?
fi
