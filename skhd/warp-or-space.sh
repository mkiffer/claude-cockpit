#!/opt/homebrew/bin/bash
# MEH-H / MEH-L (skhdrc): warp the focused window west or east, and at the edge of its
# space carry it to the space beside -- making a new one past the last.
#
#   warp-or-space.sh west|east
#
# The same fall-through Ctrl-Opt-h/l does for focus, one layer over, so "move it that
# way" keeps working past the edge of the screen. Asked 2026-11-08.
#
#   a window that way             warp, as before
#   a space that way              move the window there and follow (to-space.sh)
#   east of the last space        create one, then the same
#   west of the first             nothing: a new space is always made at the end
#
# A macOS fullscreen space is stepped over: yabai cannot move a window into one, and
# to-space.sh's log has the error to prove it (2026-10-25).
#
# NO NEW SPACE FOR A WINDOW ALREADY ALONE IN THE LAST ONE. It would leave an empty space
# behind and gain nothing, and holding the key would make a space per repeat.
#
# Spaces are this window's DISPLAY's, not yabai's global list: with the Sidecar iPad
# attached its space sits between the monitor's in index order, and "next" must not
# carry a window onto the other screen.
#
# skhd runs this under launchd: no /opt/homebrew/bin on PATH, so absolute paths.

Y=/opt/homebrew/bin/yabai
JQ=/usr/bin/jq
dir="$1"
case "$dir" in west|east) ;; *) exit 2 ;; esac

"$Y" -m window --warp "$dir" 2>/dev/null && exit 0

win=$("$Y" -m query --windows --window 2>/dev/null) || exit 1
cur=$("$JQ" -r '.space // empty' <<<"$win")
display=$("$JQ" -r '.display // empty' <<<"$win")
[ -n "$cur" ] && [ -n "$display" ] || exit 1

spaces=$("$Y" -m query --spaces --display "$display" 2>/dev/null) || exit 1

# The nearest space that way which can take a window, or nothing.
if [ "$dir" = east ]; then
    target=$("$JQ" -r --argjson c "$cur" \
        '[.[] | select(.index > $c and (."is-native-fullscreen" | not)) | .index] | min // empty' <<<"$spaces")
else
    target=$("$JQ" -r --argjson c "$cur" \
        '[.[] | select(.index < $c and (."is-native-fullscreen" | not)) | .index] | max // empty' <<<"$spaces")
fi

if [ -z "$target" ]; then
    [ "$dir" = east ] || exit 0
    alone=$("$JQ" -r --argjson c "$cur" '.[] | select(.index == $c) | (.windows | length)' <<<"$spaces")
    [ "$alone" = 1 ] && exit 0
    # The new space is found by id, by diffing the list either side of the create. An
    # index would not do: with the iPad attached, the new space takes the index the
    # iPad's space had, and that one moves up.
    before=$("$JQ" -c '[.[].id]' <<<"$spaces")
    "$Y" -m space --create "$display" 2>/dev/null || exit 1
    target=$("$Y" -m query --spaces --display "$display" 2>/dev/null \
        | "$JQ" -r --argjson b "$before" '[.[] | select(.id as $i | $b | index($i) | not) | .index] | first // empty')
    [ -n "$target" ] || exit 1
fi

exec "${BASH_SOURCE[0]%/*}/to-space.sh" "$target"
