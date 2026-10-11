#!/opt/homebrew/bin/bash
# OPT-SHIFT-M (skhdrc): btop in an iTerm2 window of its own, from any app.
#
#   btop-window.sh         focus the btop window, or open one
#
# FOUND BY TITLE: iTerm2 titles the window after its job, and yabai reports it as
# exactly "btop" (measured 2026-10-04). A prefix match, because iTerm appends the
# size ("btop — 168✕75") while a window is being resized. So a second press goes
# back to the one btop rather than starting another; quitting btop (q) closes it.
#
# Same default profile as every other window, so the same font and colours; the
# theme is btop's own (btop/themes, picked in ~/.config/btop/btop.conf).
#
# skhd runs this under launchd: no tty, no /opt/homebrew/bin on PATH. Creating an
# iTerm window took 3.5s when measured (README, decision 24), and a held chord
# auto-repeats, so the lock EXITS rather than queues: one window per press.

STATE="$HOME/.cache/cockpit-btop-window"
/bin/mkdir -p "${STATE%/*}" || exit 1
/bin/mkdir "$STATE" 2>/dev/null || exit 0
trap '/bin/rmdir "$STATE" 2>/dev/null' EXIT

# A closed iTerm is launched first and waited for, as in plain-window.sh.
if ! /usr/bin/pgrep -qx iTerm2; then
    /usr/bin/open -a iTerm || exit 1
    for i in {1..20}; do
        /opt/homebrew/bin/gtimeout 2 /usr/bin/osascript -e 'tell application "iTerm2" to count windows' \
            >/dev/null 2>&1 && break
        /bin/sleep 0.5
    done
fi

YABAI=/opt/homebrew/bin/yabai
TIMEOUT=/opt/homebrew/bin/gtimeout

id=$("$TIMEOUT" 3 "$YABAI" -m query --windows 2>/dev/null \
    | "$TIMEOUT" 3 /usr/bin/jq -r '[.[] | select(.app == "iTerm2" and (.title | startswith("btop")))][0].id // empty' 2>/dev/null)

case "$id" in
    ''|*[!0-9]*) ;;
    *) "$TIMEOUT" 3 "$YABAI" -m window --focus "$id" 2>/dev/null && exit 0 ;;
esac

"$TIMEOUT" 10 /usr/bin/osascript \
    -e 'tell application "iTerm2"' \
    -e 'create window with default profile command "/opt/homebrew/bin/btop"' \
    -e 'activate' \
    -e 'end tell' >/dev/null
