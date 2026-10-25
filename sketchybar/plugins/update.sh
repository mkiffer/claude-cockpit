#!/opt/homebrew/bin/bash
# The bar's one updater (sketchybarrc). sketchybar runs it on an event and says which
# in $SENDER:
#   front_app_switched         the app name arrives in $INFO: one sketchybar call.
#   everything else            one yabai query for the spaces, one sketchybar call to
#                              set all nine. No jq: the space objects are flat, so
#                              bash reads them without another process.
#
# THE LOCK EXITS RATHER THAN QUEUES (CLAUDE.md), BUT IT LEAVES A NOTE. yabai fires
# windows_changed for every window, so a burst -- an app opening four -- starts four of
# these at once. The first takes the lock; the rest touch $dirty and leave, and the
# holder goes round once more if one did. So a burst costs at most two queries, and the
# last event is never the one that got dropped.

. "$HOME/.claude/hooks/lib/claude-lib.sh"
SB=/opt/homebrew/bin/sketchybar
Y=/opt/homebrew/bin/yabai

front_app() {
    local app=$1
    if [ -z "$app" ]; then
        local w
        w=$("$CLAUDE_TIMEOUT" 2 "$Y" -m query --windows --window 2>/dev/null)
        [[ $w =~ \"app\":\"([^\"]*)\" ]] && app=${BASH_REMATCH[1]}
    fi
    "$CLAUDE_TIMEOUT" 2 "$SB" --set front_app label="$app"
}

spaces() {
    local json chunk idx focus busy args=() seen=()
    json=$("$CLAUDE_TIMEOUT" 2 "$Y" -m query --spaces 2>/dev/null) || return
    json=${json//$'\n'/}
    # Split on the closing brace: nothing inside a space object is itself an object.
    while [[ $json =~ \{([^}]*)\} ]]; do
        chunk=${BASH_REMATCH[1]}
        json=${json#*"${BASH_REMATCH[0]}"}
        [[ $chunk =~ \"index\":([0-9]+) ]] || continue
        idx=${BASH_REMATCH[1]}
        [ "$idx" -le 9 ] || continue
        [[ $chunk =~ \"has-focus\":true ]] && focus=on || focus=off
        [[ $chunk =~ \"windows\":\[[0-9] ]] && busy=on || busy=off
        seen[idx]=1
        args+=(--set "space.$idx" drawing=on background.drawing=$focus label.drawing=$busy)
    done
    [ "${#seen[@]}" -gt 0 ] || return
    for idx in 1 2 3 4 5 6 7 8 9; do
        [ -n "${seen[idx]:-}" ] || args+=(--set "space.$idx" drawing=off)
    done
    "$CLAUDE_TIMEOUT" 2 "$SB" "${args[@]}"
}

case "${SENDER:-}" in
    front_app_switched) front_app "${INFO:-}"; exit 0 ;;
esac

mkdir -p "$CLAUDE_LOCKS_DIR"
lock="$CLAUDE_LOCKS_DIR/sketchybar"
dirty="$lock.dirty"
if ! claude_lock "$lock" 10; then
    : > "$dirty"
    exit 0
fi
for pass in 1 2; do
    rm -f "$dirty"
    spaces
    [ -e "$dirty" ] || break
done

# At startup (sketchybar's own "forced" update) and after sleep or a display change,
# nothing has said which app is in front yet.
case "${SENDER:-}" in
    forced | system_woke | display_change) front_app "" ;;
esac
