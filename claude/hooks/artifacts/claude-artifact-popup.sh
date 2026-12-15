#!/opt/homebrew/bin/bash
# Alt V's outer half (and Alt v's chooser when 0 or >1 artifacts exist): open the
# artifact picker popup, sized to its rows and centred over the conversation pane
# (decision 42).
#
#   claude-artifact-popup.sh [pane_id]
#
# The popup is sized before the picker runs, so the list is read here as well as in
# the picker: ~40ms, measured 2026-12-15. Every number below is an integer this
# script computed, because display-popup does not format-expand them (tmux fact 1).

set -u
. "${BASH_SOURCE[0]%/*/*}/lib/claude-resolve-pane.sh"
. "${BASH_SOURCE[0]%/*}/claude-artifact-list.sh"
HOOKS="${BASH_SOURCE[0]%/*/*}"

# Pressed in an editor or helper pane, this anchors on the conversation pane instead.
claude_artifact_context "${1:-}" || exit 0
pane="$ART_PANE"

read -r px py pw ph client_w client_h < <(ctmux display -p -t "$pane" \
    '#{pane_left} #{pane_top} #{pane_width} #{pane_height} #{client_width} #{client_height}')
for v in "$px" "$py" "$pw" "$ph" "$client_w" "$client_h"; do
    case "$v" in ''|*[!0-9]*) exit 0 ;; esac
done
[ "$(( px + pw ))" -gt "$client_w" ] && pw=$(( client_w - px ))
[ "$(( py + ph ))" -gt "$client_h" ] && ph=$(( client_h - py ))
[ "$pw" -gt 4 ] && [ "$ph" -gt 4 ] || exit 0

# The widest title and the row count. ${#} counts characters, so a wide glyph is
# under-counted by one column; the slack below absorbs a few.
widest=0 count=0
while IFS= read -r row; do
    [ -n "$row" ] || continue
    title="${row##*$'\t'}"
    [ "${#title}" -gt "$widest" ] && widest=${#title}
    count=$((count + 1))
done < <(claude_artifact_list "$ART_REPO" "$ART_TRANSCRIPT" "$ART_SID")

# Columns: pointer and marker (2), scrollbar (1), slack (2), the popup's border (2).
# Rows: prompt, fzf's separator and header (3), the border (2), measured on fzf
# 0.66 on 2026-12-15. An empty list shows ct_empty_state's three lines, the widest 38
# columns, and the prompt's repo name has to fit too.
label="${ART_REPO##*/}"
w=$(( widest + 7 ))
min_w=$(( ${#CLAUDE_ARTIFACT_HEADER} + 4 ))
[ "$min_w" -lt $(( ${#label} + 20 )) ] && min_w=$(( ${#label} + 20 ))
if [ "$count" -eq 0 ]; then
    [ "$min_w" -lt $(( ${#label} + 36 )) ] && min_w=$(( ${#label} + 36 ))
    [ "$min_w" -lt 42 ] && min_w=42
fi
[ "$w" -lt "$min_w" ] && w=$min_w
h=$(( count + 5 ))
[ "$h" -lt 7 ] && h=7
[ "$w" -gt "$pw" ] && w=$pw
[ "$h" -gt "$ph" ] && h=$ph

# Centred over the pane. -y is the popup's BOTTOM edge, not its top: measured
# 2026-12-15, -y 12 -h 5 drew rows 7 to 11 (docs/macos-traps.md, Popups).
x=$(( px + (pw - w) / 2 ))
top=$(( py + (ph - h) / 2 ))
y=$(( top + h ))

printf -v cmd '%q %q' "$HOOKS/artifacts/claude-artifact-picker.sh" "$pane"

"$CLAUDE_TMUX" display-popup -E -x "$x" -y "$y" -w "$w" -h "$h" "$cmd" 2>/dev/null
exit 0
