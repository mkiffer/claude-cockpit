#!/opt/homebrew/bin/bash
# The centre line between each conversation and its editor pane.
#
#   claude-divider.sh right [width]   move the line right: Claude gains, the editor gives
#   claude-divider.sh left  [width]   move the line left: the editor gains, Claude gives
#   claude-divider.sh apply [width]   put every split back on the stored line
#   . claude-divider.sh               library form: defines div_*, runs nothing
#
# Bound to Alt . and Alt , (the unshifted > and <), root-table keys that work from the
# editor pane too. The actions name a direction on screen because "wider" left
# "wider for whom?" open.
#
# One stored percentage, Claude's share, in ~/.claude/status/divider, applied to every
# window with an editor so switching windows never moves the line. Each window is
# clamped against its own width. The split is set on a key press or a new editor,
# never on a resize: tmux keeps it roughly in proportion, and a resize hook would be
# a spawn per resize event.
#
# The clamp matters: Claude Code's own diff panel needs 110 columns.

[ -n "${CLAUDE_DIVIDER_LOADED:-}" ] && return 0
CLAUDE_DIVIDER_LOADED=1
. "${BASH_SOURCE[0]%/*/*}/lib/claude-lib.sh"

# Claude's share of the window, as a percentage, snapped to the step.
CLAUDE_DIV_DEFAULT_PCT="${CLAUDE_DIV_DEFAULT_PCT:-60}"
CLAUDE_DIV_STEP_PCT="${CLAUDE_DIV_STEP_PCT:-5}"
# Floors, in CONTENT columns.
CLAUDE_DIV_MIN_LEFT="${CLAUDE_DIV_MIN_LEFT:-110}"
CLAUDE_DIV_MIN_ED="${CLAUDE_DIV_MIN_ED:-60}"
# A window too narrow for both floors (under 171 columns at the defaults) cannot give
# Claude its 110, so Claude falls back to this one and the line still moves.
CLAUDE_DIV_MIN_LEFT_NARROW="${CLAUDE_DIV_MIN_LEFT_NARROW:-40}"

DIV_STATE="$CLAUDE_STATUS_DIR/divider"

# div_read -> DIV_PCT. Missing, empty or non-numeric means the default: a corrupt
# state file must not cost you the key.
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
# One column goes to the border between the panes, so both floors come out of total-1.
div_clamp() {
    local pct="$1" total="$2" usable lo hi min_left step="$CLAUDE_DIV_STEP_PCT"
    DIV_PCT_CLAMPED="$pct"; DIV_LO=0; DIV_HI=100
    case "$total" in ''|*[!0-9]*) return 0 ;; esac
    [ "$total" -gt 1 ] || return 0
    usable=$(( total - 1 ))

    # The editor needs MIN_ED, so Claude may have at most usable - MIN_ED.
    hi=$(( (usable - CLAUDE_DIV_MIN_ED) * 100 / total ))
    # Claude needs MIN_LEFT of the usable columns, ceiling division. When that and
    # the editor's floor cannot both fit, Claude's floor drops to MIN_LEFT_NARROW:
    # pinning the line there made both keys silent no-ops on a 149-column window.
    min_left="$CLAUDE_DIV_MIN_LEFT"
    [ $(( CLAUDE_DIV_MIN_LEFT + CLAUDE_DIV_MIN_ED )) -gt "$usable" ] && min_left="$CLAUDE_DIV_MIN_LEFT_NARROW"
    lo=$(( (min_left * 100 + total - 1) / total ))

    # Snap both bounds inward to whole steps, so presses land on the same rungs from
    # either direction.
    lo=$(( ((lo + step - 1) / step) * step ))
    hi=$(( (hi / step) * step ))
    [ "$lo" -lt 0 ] && lo=0
    [ "$hi" -gt 100 ] && hi=100
    # Too narrow even for the narrow floor: the editor keeps its floor.
    [ "$hi" -lt "$lo" ] && lo="$hi"

    [ "$pct" -lt "$lo" ] && DIV_PCT_CLAMPED="$lo"
    [ "$pct" -gt "$hi" ] && DIV_PCT_CLAMPED="$hi"
    DIV_LO="$lo"; DIV_HI="$hi"
    return 0
}

# div_editor_cols <pct> <window_width> -> DIV_ED_COLS, empty when the width is not a
# number. Claude gets pct% (clamped for this window), the border one column, the
# editor the rest.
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

# claude_divider <right|left|apply> [width]
claude_divider() {
    local action="${1:-apply}" width="${2:-}" pct w p ww role entry
    local -a cmds=()

    # An unknown action is an error, not a quiet `apply` that looks like it worked.
    case "$action" in
        right|left|apply) ;;
        *) printf 'claude-divider: unknown action %s (want right, left or apply)\n' "$action" >&2
           return 2 ;;
    esac

    claude_dirs
    # Holding Alt . drops presses rather than stacking a resize storm.
    claude_lock "$CLAUDE_LOCKS_DIR/divider" || return 0

    # One pass for every editor and its window's width. Role last.
    local -a editors=()
    while IFS=$'\t' read -r w p ww role; do
        [ "$role" = editor ] && editors+=("$p $ww")
    done < <(ctmux list-panes -a -F "#{window_id}"$'\t'"#{pane_id}"$'\t'"#{window_width}"$'\t'"#{@claude-role}")

    # With no editor anywhere a press does nothing, not even move the stored number.
    [ ${#editors[@]} -gt 0 ] || return 0

    div_read
    case "$action" in
        right) pct=$(( DIV_PCT + CLAUDE_DIV_STEP_PCT )) ;;
        left)  pct=$(( DIV_PCT - CLAUDE_DIV_STEP_PCT )) ;;
        *)     pct="$DIV_PCT" ;;
    esac
    # Clamped against the window the key was pressed in, or else the first editor's.
    [ -n "$width" ] || width="${editors[0]#* }"
    div_clamp "$pct" "$width"
    pct="$DIV_PCT_CLAMPED"
    # A press that cannot move the line says so, rather than looking like a dead key.
    # It costs a tmux call only at the limit, and the lock above bounds the rate.
    if [ "$action" != apply ] && [ "$pct" = "$DIV_PCT" ]; then
        ctmux display-message "centre line at its limit for this window (${pct}% Claude)"
    fi

    # One tmux call for every window, the resizes chained with `;`.
    for entry in "${editors[@]}"; do
        div_editor_cols "$pct" "${entry#* }"
        [ -n "$DIV_ED_COLS" ] || continue
        [ ${#cmds[@]} -gt 0 ] && cmds+=(';')
        cmds+=(resize-pane -t "${entry% *}" -x "$DIV_ED_COLS")
    done
    [ ${#cmds[@]} -gt 0 ] && ctmux "${cmds[@]}"
    [ "$action" != apply ] && div_write "$pct"
    return 0
}

# Runs when executed (the keys); only defines when sourced (claude-editor-open.sh).
if [ "${BASH_SOURCE[0]}" = "$0" ]; then
    claude_divider "$@"
    exit $?
fi
