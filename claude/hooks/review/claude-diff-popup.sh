#!/opt/homebrew/bin/bash
# Alt d's outer half: open the review panel exactly over the conversation pane.
#
#   claude-diff-popup.sh [pane_id]      run by `bind -n M-d run-shell -b`
#
# A script rather than a display-popup binding because display-popup does not
# format-expand its size arguments (tmux fact 1): the geometry is read here and
# passed as integers. The popup's border costs two rows and two columns, and asking
# for more than the client is refused, so it covers the pane exactly and the picker
# gets the pane less two of each.

set -u
. "${BASH_SOURCE[0]%/*/*}/lib/claude-lib.sh"
HOOKS="${BASH_SOURCE[0]%/*/*}"

# run-shell does expand #{pane_id}, but it is validated anyway, as everywhere.
pane="${1:-}"
case "$pane" in %[0-9]*) ;; *) pane="" ;; esac
if [ -z "$pane" ]; then
    [ -n "$(ctmux list-clients -F '#{client_tty}')" ] || exit 0
    pane=$(ctmux display -p '#{pane_id}')
fi
[ -n "$pane" ] || exit 0

win=$(ctmux display -p -t "$pane" '#{window_id}')
[ -n "$win" ] || exit 0

# Pressed in the editor or a tool pane: review the window's conversation instead,
# its first pane with no role. Role last in the format (CLAUDE.md).
role=$(ctmux display -p -t "$pane" '#{@claude-role}')
if [ -n "$role" ]; then
    while IFS=$'\t' read -r p r; do
        [ -n "$p" ] || continue
        [ -z "$r" ] && { pane="$p"; break; }
    done < <(ctmux list-panes -t "$win" -F "#{pane_id}"$'\t'"#{@claude-role}")
fi

# One call for the whole geometry. Every field is a number, so none can be empty.
read -r x y w h client_w client_h < <(ctmux display -p -t "$pane" \
    '#{pane_left} #{pane_top} #{pane_width} #{pane_height} #{client_width} #{client_height}')
for v in "$x" "$y" "$w" "$h" "$client_w" "$client_h"; do
    case "$v" in ''|*[!0-9]*) exit 0 ;; esac
done

# A popup larger than the client is refused, not clipped. That can happen when a
# second, smaller client is attached to the same session.
[ "$(( x + w ))" -gt "$client_w" ] && w=$(( client_w - x ))
[ "$(( y + h ))" -gt "$client_h" ] && h=$(( client_h - y ))
[ "$w" -gt 4 ] && [ "$h" -gt 4 ] || exit 0

# %q, because tmux hands this string to /bin/sh.
printf -v cmd '%q %q' "$HOOKS/review/claude-diff-picker.sh" "$pane"

# The one tmux call with no timeout, on purpose: `display-popup -E` returns only when
# the popup closes, however long you read. A timeout would kill the waiting client
# but not the server-side popup, so it would only make this script finish early.
"$CLAUDE_TMUX" display-popup -E -x "$x" -y "$y" -w "$w" -h "$h" "$cmd" 2>/dev/null
exit 0
