#!/opt/homebrew/bin/bash
# THE KEYS SHEET: Ctrl-Opt-/ (skhdrc) shows every window-management chord in a panel
# in the middle of the screen, from any app. The same chord again closes it, as does
# any key or click (keys-panel.js).
#
#   keys.sh          open the sheet, or close the one that is open
#
# Three files, one job each:
#   keys-sheet.sh    WHAT is on it, read from skhdrc, yabairc and macOS at the press
#   keys-panel.js    the window, drawn by osascript's Cocoa bridge
#   keys.sh          this: the toggle, the lock, the bounds
#
# skhd runs this under launchd: no tty, and a PATH without /opt/homebrew/bin, so every
# tool is named by absolute path. A press returns at once; the panel outlives it.

DIR="${BASH_SOURCE[0]%/*}"
STATE="$HOME/.cache/cockpit-keys"
THEME="${KEYS_THEME:-$DIR/../lib/desk-lib.sh}"
TIMEOUT=/opt/homebrew/bin/gtimeout

/bin/mkdir -p "$STATE" || exit 1

# EXITS rather than queues: a held chord auto-repeats, and two presses must not both
# open a panel.
/bin/mkdir "$STATE/lock" 2>/dev/null || exit 0
trap '/bin/rmdir "$STATE/lock" 2>/dev/null' EXIT

# THE TOGGLE. The pid is gtimeout's, which hands its TERM on to osascript. Checked by
# name before it is killed: a stale pid file can name a pid reused by anything.
if [ -r "$STATE/pid" ] && pid=$(<"$STATE/pid") && [[ "$pid" =~ ^[0-9]+$ ]] \
   && [[ "$(/bin/ps -p "$pid" -o comm= 2>/dev/null)" == *timeout ]]; then
    /bin/kill "$pid" 2>/dev/null
    /bin/rm -f "$STATE/pid"
    exit 0
fi

"$TIMEOUT" 5 "$DIR/keys-sheet.sh" > "$STATE/sheet" 2>/dev/null || exit 1

# The palette, parsed rather than restated: the CT_NAME='#hex' lines of
# lib/desk-lib.sh, which keeps them one per line in that shape for this sed. Parsed
# rather than sourced, because this is all the panel needs from it.
/usr/bin/sed -nE "s/^(CT_[A-Z_]+)='(#[0-9a-fA-F]{6})'.*/\1=\2/p" "$THEME" > "$STATE/palette" 2>/dev/null

# 130s: past the panel's own 120, so this is the backstop, not the usual way out.
"$TIMEOUT" 130 /usr/bin/osascript -l JavaScript "$DIR/keys-panel.js" \
    "$STATE/sheet" "$STATE/palette" >/dev/null 2>&1 < /dev/null &
printf '%s' "$!" > "$STATE/pid"
disown
exit 0
