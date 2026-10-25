#!/opt/homebrew/bin/bash
# Alt d's outer half: work out where the review panel goes, then open it there.
#
#   claude-diff-popup.sh [pane_id]      run by `bind -n M-d run-shell -b`
#
# ---------------------------------------------------------------------------------
# WHY THIS IS A SCRIPT AND NOT A BINDING. The handoff's recipe is
#
#   display-popup -E -x P -y 0 -w '#{pane_width}' -h '#{pane_height}'
#
# and it does not work: display-popup DOES NOT FORMAT-EXPAND ITS SIZE ARGUMENTS.
# Measured 2026-09-10 against tmux 3.5a through a real key press -- it answers
# `height invalid` and exits 1. Numbers only. So the geometry is read with one
# `display -p` and passed as integers.
#
# THE GEOMETRY IS THE PANE'S. On the Windows machine the float had no idea a pane
# existed, so the panel's width was computed from the stored divider percentage and
# the keybind's own literal percentages had to be kept in step with it -- a pair
# preflight had to pin. Here the popup asks the conversation pane, so whatever sets
# that pane's size -- a tmux split once, the iTerm2 window yabai tiles since README
# decision 24 -- the panel follows it with nothing stored.
#
# THE BORDER COSTS TWO ROWS AND TWO COLUMNS: `-w 120 -h 49` over a 120x49 pane gives
# the command inside a 118x47 terminal (measured). Asking for pane+2 to compensate is
# not available -- a height larger than the client is refused outright (`height too
# large`), and a full-height pane is already client-height-minus-the-status-bar. So
# the popup covers the pane exactly and the picker gets two fewer of each. A
# 120-column pane gives 118, comfortably past fzf's 80-column preview breakpoint.
#
# ANCHORED ON THE CONVERSATION, NOT ON WHERE THE KEY WAS PRESSED. Alt d in a pane
# that carries a role -- the `edit` window's host, or any tool pane -- acts on the
# first plain pane of that window instead. (It was written for the editor views that
# sat beside each conversation until README decision 24.)

set -u
. "${BASH_SOURCE[0]%/*/*}/lib/claude-lib.sh"
HOOKS="${BASH_SOURCE[0]%/*/*}"

# run-shell DOES expand #{pane_id} (unlike display-popup -- see above), so this
# normally arrives real. Validated anyway, for the same reason claude-resolve.sh
# validates: a literal that got through must not be taken for a pane.
pane="${1:-}"
case "$pane" in %[0-9]*) ;; *) pane="" ;; esac
if [ -z "$pane" ]; then
    [ -n "$(ctmux list-clients -F '#{client_tty}')" ] || exit 0
    pane=$(ctmux display -p '#{pane_id}')
fi
[ -n "$pane" ] || exit 0

win=$(ctmux display -p -t "$pane" '#{window_id}')
[ -n "$win" ] || exit 0

# If the key was pressed in a pane with a role, act on the first pane of this
# window carrying none.
role=$(ctmux display -p -t "$pane" '#{@claude-role}')
if [ -n "$role" ]; then
    while IFS=$'\t' read -r p r; do
        [ -n "$p" ] || continue
        [ -z "$r" ] && { pane="$p"; break; }
    done < <(ctmux list-panes -t "$win" -F "#{pane_id}"$'\t'"#{@claude-role}")
fi

# ONE CALL FOR THE WHOLE GEOMETRY. Every field here is a number, so none of them can
# be empty and the field order does not matter.
read -r x y w h cw ch < <(ctmux display -p -t "$pane" \
    '#{pane_left} #{pane_top} #{pane_width} #{pane_height} #{client_width} #{client_height}')
for v in "$x" "$y" "$w" "$h" "$cw" "$ch"; do
    case "$v" in ''|*[!0-9]*) exit 0 ;; esac
done

# A popup larger than the client is refused rather than clipped, so clamp. This can
# only bite on a window smaller than its client -- a second, smaller client attached
# to the same session -- but the failure would be a key that does nothing at all.
[ "$(( x + w ))" -gt "$cw" ] && w=$(( cw - x ))
[ "$(( y + h ))" -gt "$ch" ] && h=$(( ch - y ))
[ "$w" -gt 4 ] && [ "$h" -gt 4 ] || exit 0

# printf %q, because tmux hands this string to /bin/sh.
printf -v cmd '%q %q' "$HOOKS/review/claude-diff.sh" "$pane"

# THE ONE tmux CALL IN THIS TREE THAT IS NOT WRAPPED IN A TIMEOUT, and it is the one
# call that is SUPPOSED to block: `display-popup -E` does not return until the popup
# closes, which is however long you spend reading the diff. `ctmux` would put gtimeout
# 3 in front of it.
#
# That would not have looked broken, which is the reason to be explicit rather than
# lucky. The popup is a SERVER-side object, so killing the waiting client after three
# seconds leaves it on screen and working -- the picker in the live test answered a
# keypress eight seconds in. It would simply mean this script reported "done" while
# the popup was still up, and anything added below this line would run at the wrong
# time. The bound that matters here is on the RETRY, and there is no retry: one call,
# and the user closes it.
"$CLAUDE_TMUX" display-popup -E -x "$x" -y "$y" -w "$w" -h "$h" "$cmd" 2>/dev/null
exit 0
