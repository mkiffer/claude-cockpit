#!/opt/homebrew/bin/bash
# THE CENTRE LINE, and it is GLOBAL rather than per window.
#
#   claude-divider.sh right   move the line RIGHT -- Claude gains, the editor gives
#   claude-divider.sh left    move the line LEFT  -- the editor gains, Claude gives
#   claude-divider.sh apply   no change of target; put every view back on it
#
#   . claude-divider.sh       library form: defines div_*, runs nothing
#
# THE ACTIONS NAME A DIRECTION ON SCREEN, not a party's fortunes. They were `wider`
# and `narrower` on the Windows machine -- from CLAUDE's point of view -- and reading
# a call left "wider for whom?" genuinely open. That cost a real bug there. Bound to
# Alt . and Alt ,, and THE KEY POINTS THE WAY THE LINE MOVES: `,` and `.` are the
# unshifted `<` and `>`.
#
# ---------------------------------------------------------------------------------
# WHY GLOBAL. Every repo window's editor split is a `--remote-ui` view onto the ONE
# Neovim, and that server draws ONE grid at min() across every attached UI. Measured
# here 2026-09-10: a 60-column view pulled a 200-column host down to 60 columns of
# drawn content. Widen one window's view past the others and the grid stays where the
# others are; narrow one and every other window's editor follows it down. So there is
# one stored target and a press moves every view.
#
# ---------------------------------------------------------------------------------
# IT SETS, IT DOES NOT STEP -- WHICH IS WHERE ~200 LINES OF THE WINDOWS VERSION GO.
#
# `zellij action resize` only had increase/decrease, so that file read each split's
# real width back and stepped it toward the target, capped the number of steps, and
# re-reconciled anything that drifted. tmux has `resize-pane -x <cols>`, absolute,
# and it works on a pane in a window the client is not looking at -- and, measured
# here, in a session with NO CLIENT ATTACHED AT ALL. One call per view per press,
# landing exactly on the number.
#
# The edit-window re-raise goes too. It existed because a clamped UI never lifted
# itself; here, killing a narrow view restored the grid on its own (see the note in
# claude-edit-attach.sh). Nothing to nudge.
#
# ---------------------------------------------------------------------------------
# THE CLAMP IS NOT COSMETIC. Claude Code's own diff panel needs 110 content columns,
# so a few presses could silently cost you the panel. Both floors are computed
# against the live window width, because every absolute column figure in this tree is
# a snapshot of the day it was taken.

[ -n "${CLAUDE_DIVIDER_LOADED:-}" ] && return 0
CLAUDE_DIVIDER_LOADED=1
. "${BASH_SOURCE[0]%/*}/claude-lib.sh"

# Claude's share of the window, as a percentage, snapped to the step.
CLAUDE_DIV_DEFAULT_PCT="${CLAUDE_DIV_DEFAULT_PCT:-60}"
CLAUDE_DIV_STEP_PCT="${CLAUDE_DIV_STEP_PCT:-5}"
# Floors, in CONTENT columns.
CLAUDE_DIV_MIN_LEFT="${CLAUDE_DIV_MIN_LEFT:-110}"
CLAUDE_DIV_MIN_ED="${CLAUDE_DIV_MIN_ED:-60}"

DIV_STATE="$CLAUDE_DIR/divider"
DIV_ROLE=editor-view
DIV_T=$'\t'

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

# div_clamp <pct> <window_width> -> DIV_PCT_CLAMPED, DIV_LO, DIV_HI
#
# ONE COLUMN GOES TO THE BORDER between the two panes -- measured, a 200-column
# window splits 139 + 60 -- so the two content floors have to be satisfied out of
# total-1, not total.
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
    # A window too narrow to honour both floors: there is no good answer, so give the
    # editor its floor and let Claude have the rest rather than refusing the key.
    [ "$hi" -lt "$lo" ] && lo="$hi"

    [ "$pct" -lt "$lo" ] && DIV_PCT_CLAMPED="$lo"
    [ "$pct" -gt "$hi" ] && DIV_PCT_CLAMPED="$hi"
    DIV_LO="$lo"; DIV_HI="$hi"
    return 0
}

# div_want <window_width> <pct> -> DIV_WANT, the EDITOR pane's width in columns.
#
# THE EDITOR'S WIDTH IS THE TARGET, not Claude's, and that is deliberate: min() is a
# function of the views' widths, and a window holding a third pane -- Alt d's review
# panel, one day -- would make "Claude's share" mean something different from window
# to window while the editor's own number stays the one that matters.
div_want() {
    local total="$1" pct="$2"
    DIV_WANT=0
    case "$total" in ''|*[!0-9]*) return 0 ;; esac
    [ "$total" -gt 1 ] || return 0
    DIV_WANT=$(( total - 1 - (total * pct / 100) ))
    [ "$DIV_WANT" -lt 1 ] && DIV_WANT=1
    return 0
}

# ---------------------------------------------------------------------------------
# div_scan -> DIV_ROWS, one line per editor view:
#
#   <window_id> <pane_id> <pane_width> <window_width>
#
# ONE list-panes FOR THE WHOLE SESSION, filtered by tmux itself on the pane option.
# The pane list costs ~6ms here against ~500ms on the Windows machine, which is why
# nothing in this file caches anything.
div_scan() {
    local w p pw ww role
    DIV_ROWS=""
    while IFS="$DIV_T" read -r w p pw ww role; do
        [ -n "$p" ] || continue
        [ "$role" = "$DIV_ROLE" ] || continue
        DIV_ROWS="$DIV_ROWS$w $p $pw $ww"$'\n'
    done < <(ctmux list-panes -a -F "#{window_id}${DIV_T}#{pane_id}${DIV_T}#{pane_width}${DIV_T}#{window_width}${DIV_T}#{@claude-role}")
    return 0
}

# ---------------------------------------------------------------------------------
# div_apply -- put every view on the stored target.
#
# A PANE ALREADY ON TARGET IS NOT TOUCHED. Not tidiness: a resize is a resize EVENT
# to every attached UI, and issuing one per press per window for panes that are
# already right is redraw churn in every editor on the machine.
div_apply() {
    local row w p pw ww
    DIV_MOVED=0; DIV_SEEN=0
    div_read
    [ -n "${DIV_ROWS:-}" ] || return 0

    while read -r w p pw ww; do
        [ -n "$p" ] || continue
        DIV_SEEN=$(( DIV_SEEN + 1 ))
        div_clamp "$DIV_PCT" "$ww"
        div_want "$ww" "$DIV_PCT_CLAMPED"
        [ "$DIV_WANT" -gt 0 ] || continue
        [ "$pw" = "$DIV_WANT" ] && continue
        ctmux resize-pane -t "$p" -x "$DIV_WANT" && DIV_MOVED=$(( DIV_MOVED + 1 ))
    done <<< "${DIV_ROWS%$'\n'}"
    return 0
}

# ---------------------------------------------------------------------------------
# claude_divider <right|left|apply>
claude_divider() {
    local action="${1:-apply}" total="" w p pw ww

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

    div_scan

    if [ "$action" != apply ]; then
        # The width to clamp against: any window that has a view, else the window the
        # client is on. With neither, the target is left alone rather than guessed at
        # -- a stored percentage no screen has ever honoured is worse than no press.
        while read -r w p pw ww; do
            [ -n "$ww" ] && { total="$ww"; break; }
        done <<< "${DIV_ROWS%$'\n'}"
        [ -n "$total" ] || total=$(ctmux display -p '#{window_width}')
        case "$total" in ''|*[!0-9]*) total="" ;; esac

        if [ -n "$total" ]; then
            div_read
            # The line moving RIGHT means the left-hand pane -- Claude -- grows, so
            # its stored percentage goes up. That is the whole of the mapping.
            if [ "$action" = right ]; then
                div_clamp "$(( DIV_PCT + CLAUDE_DIV_STEP_PCT ))" "$total"
            else
                div_clamp "$(( DIV_PCT - CLAUDE_DIV_STEP_PCT ))" "$total"
            fi
            div_write "$DIV_PCT_CLAMPED"
        fi
    fi

    div_apply
    return 0
}

# Run when EXECUTED, define only when SOURCED. The keys take the first branch;
# claude-split.sh takes the second, so a freshly created view lands on the stored
# target without a second bash start-up.
if [ "${BASH_SOURCE[0]}" = "$0" ]; then
    claude_divider "$@"
    exit $?
fi
