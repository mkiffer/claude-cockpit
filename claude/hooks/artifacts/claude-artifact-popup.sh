#!/opt/homebrew/bin/bash
# Alt V's outer half (and Alt v's chooser when 0 or >1 artifacts exist): open the
# artifact picker popup laid exactly over the conversation pane.
#
#   claude-artifact-popup.sh [pane_id]

set -u
. "${BASH_SOURCE[0]%/*/*}/lib/claude-lib.sh"
HOOKS="${BASH_SOURCE[0]%/*/*}"

pane="${1:-}"
case "$pane" in %[0-9]*) ;; *) pane="" ;; esac
if [ -z "$pane" ]; then
    [ -n "$(ctmux list-clients -F '#{client_tty}')" ] || exit 0
    pane=$(ctmux display -p '#{pane_id}')
fi
[ -n "$pane" ] || exit 0

win=$(ctmux display -p -t "$pane" '#{window_id}')
[ -n "$win" ] || exit 0

# Pressed in an editor or helper pane: anchor over the window's conversation pane
# instead, its first pane with no role. Role last in the format (CLAUDE.md).
role=$(ctmux display -p -t "$pane" '#{@claude-role}')
if [ -n "$role" ]; then
    while IFS=$'\t' read -r p r; do
        [ -n "$p" ] || continue
        [ -z "$r" ] && { pane="$p"; break; }
    done < <(ctmux list-panes -t "$win" -F "#{pane_id}"$'\t'"#{@claude-role}")
fi

read -r x y w h client_w client_h < <(ctmux display -p -t "$pane" \
    '#{pane_left} #{pane_top} #{pane_width} #{pane_height} #{client_width} #{client_height}')
for v in "$x" "$y" "$w" "$h" "$client_w" "$client_h"; do
    case "$v" in ''|*[!0-9]*) exit 0 ;; esac
done

[ "$(( x + w ))" -gt "$client_w" ] && w=$(( client_w - x ))
[ "$(( y + h ))" -gt "$client_h" ] && h=$(( client_h - y ))
[ "$w" -gt 4 ] && [ "$h" -gt 4 ] || exit 0

printf -v cmd '%q %q' "$HOOKS/artifacts/claude-artifact-picker.sh" "$pane"

"$CLAUDE_TMUX" display-popup -E -x "$x" -y "$y" -w "$w" -h "$h" "$cmd" 2>/dev/null
exit 0
