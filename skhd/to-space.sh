#!/opt/homebrew/bin/bash
# OPT-SHIFT-N (skhdrc): send the focused window to space N, and go with it.
#
#   to-space.sh N
#
# Follows TWICE OVER. `space --focus` first; if yabai refuses it, focusing the moved
# window by id makes macOS switch to its space instead. Reported 2026-10-04: from the
# key the window moved and the view stayed. From a shell, and from `zsh -c` with
# launchd's bare environment, the old one-line binding followed every time, so the
# cause is something only a real press has. Hence the log: one line per press, last
# 50 kept, and "after" is the space that is focused once it is all done.
#
# skhd runs this under launchd: no /opt/homebrew/bin on PATH, so absolute paths.

Y=/opt/homebrew/bin/yabai
LOG="$HOME/.cache/cockpit-to-space.log"
n="$1"
[[ "$n" =~ ^[0-9]+$ ]] || exit 2

focused_space() { "$Y" -m query --spaces --space 2>/dev/null | /usr/bin/jq -r .index; }

before=$(focused_space)
id=$("$Y" -m query --windows --window 2>/dev/null | /usr/bin/jq -r '.id // empty')
[ -n "$id" ] || { echo "to-space: no focused window" >&2; exit 1; }

if ! err=$("$Y" -m window "$id" --space "$n" 2>&1); then
    how="move failed: $err"
elif err=$("$Y" -m space --focus "$n" 2>&1); then
    how="space focus"
elif "$Y" -m window --focus "$id" 2>/dev/null; then
    how="window focus (space focus said: $err)"
else
    how="no follow (space focus said: $err)"
fi

# The bar: nothing in macOS or yabai announces that a window changed space, so its
# "this space has windows" dot would lag until the next event.
/opt/homebrew/bin/sketchybar --trigger windows_changed

/bin/mkdir -p "${LOG%/*}"
printf '%s window %s: space %s -> %s, after %s, %s\n' \
    "$(/bin/date '+%F %T')" "$id" "$before" "$n" "$(focused_space)" "$how" >> "$LOG"
/usr/bin/tail -n 50 "$LOG" > "$LOG.tmp" && /bin/mv "$LOG.tmp" "$LOG"
