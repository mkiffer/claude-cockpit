#!/opt/homebrew/bin/bash
# A desktop notification when an instance you are not looking at finishes or asks
# for permission.
#
#   claude-notify.sh <done|permission> <session-id> <cwd>
#
# Run only by claude-record-state.sh, never from settings.json: a second Stop hook
# would be a second process every turn for a hand-off that one builtin test does.
#
# The design question is when not to notify. Three gates, cheapest first:
#   1. the marker: once per session per state per work cycle (one open);
#   2. is the pane on screen? (one tmux call);
#   3. is the terminal frontmost? (claude-terminal-frontmost.sh, only when 2 says yes).
# Every uncertainty resolves towards notifying: an unneeded banner costs a glance,
# a missing one costs the reason this exists.

set -u
. "${BASH_SOURCE[0]%/*/*}/lib/claude-lib.sh"
claude_dirs

state="${1:-}"
sid="${2:-}"
cwd="${3:-}"

case "$state" in
    done|permission) ;;
    *) exit 0 ;;
esac
[ -n "$sid" ] || exit 0

# --- gate 1: once per work cycle ---------------------------------------------------
# Per state, so a permission prompt does not swallow the finish that follows it.
# claude-record-state.sh clears these on idle and running. noclobber makes test and
# create one atomic step, because the Stop and idle_prompt hooks can race here.
# `2>/dev/null` goes before the redirect it silences: redirections apply left to
# right, and Claude Code shows hook stderr.
notify="$CLAUDE_MARKERS/notify-$sid-$state"
set -C
: 2>/dev/null > "$notify" || { set +C; exit 0; }
set +C

# --- gate 2: is the pane on screen? ------------------------------------------------
# $TMUX_PANE is inherited from Claude itself, so it names the instance that finished.
# On screen means: active in its window, its window active, and the session attached
# (session_attached is a client count).
visible=0
pane="${TMUX_PANE:-}"
if [ -n "$pane" ]; then
    read -r pane_active window_active clients < <(ctmux display -p -t "$pane" \
        '#{pane_active} #{window_active} #{session_attached}')
    case "${clients:-0}" in ''|*[!0-9]*) clients=0 ;; esac
    [ "${pane_active:-0}" = 1 ] && [ "${window_active:-0}" = 1 ] && [ "$clients" -gt 0 ] && visible=1
fi

# --- gate 3: is the terminal frontmost? ----------------------------------------------
# Only exit 0 (a known terminal is in front) suppresses; 1 and 2 both notify.
if [ "$visible" -eq 1 ]; then
    frontmost_check="${BASH_SOURCE[0]%/*}/claude-terminal-frontmost.sh"
    if [ -x "$frontmost_check" ] && "$CLAUDE_TIMEOUT" 5 "$frontmost_check" >/dev/null 2>&1; then
        exit 0
    fi
fi

# --- the notification ---------------------------------------------------------------
repo="${cwd##*/}"
[ -n "$repo" ] || repo="claude"

# The bar's own glyphs lead, so the text never starts with a digit, which iTerm2
# would read as its OSC 9;4 progress form.
case "$state" in
    permission) text="✋ $repo needs permission"; sound=/System/Library/Sounds/Ping.aiff ;;
    done)       text="✅ $repo finished";         sound="" ;;
esac

# Only printable text goes inside the escape: a BEL, ESC or C1 in a directory name
# would end the OSC early and hand the rest to iTerm2 as escapes. Under C.UTF-8,
# [:print:] drops control characters and keeps accents and emoji.
text="${text//[![:print:]]/?}"

# iTerm2 shows an OSC 9 as a macOS notification under its own name, which the user
# has already allowed. (osascript's banners are attributed to Script Editor and were
# never shown.) It goes to the client's tty, not the pane's: tmux would need
# allow-passthrough `all` to forward it from an off-screen pane, which would let any
# pane send iTerm2 any escape. One client, the most recently active, so one banner.
tty=""; best=-1
while read -r act t; do
    case "$act" in ''|*[!0-9]*) continue ;; esac
    [ "$act" -gt "$best" ] && { best=$act; tty=$t; }
done < <(ctmux list-clients -F '#{client_activity} #{client_tty}')

# Backgrounded and bounded: a tty write blocks when the terminal stops reading, and
# this runs between the model finishing and the TUI saying so. /bin/sh gives the
# timeout a process to kill; stdio goes to /dev/null so nothing holds the hook's pipes.
if [ -n "$tty" ] && [ -w "$tty" ]; then
    { "$CLAUDE_TIMEOUT" 3 /bin/sh -c 'printf "\033]9;%s\007" "$2" > "$1"' _ "$tty" "$text" \
        >/dev/null 2>&1 & } 2>/dev/null
    disown 2>/dev/null || :
fi

# OSC 9 carries no sound, so a permission prompt, which blocks the turn, plays one.
if [ -n "$sound" ]; then
    { "$CLAUDE_TIMEOUT" 5 /usr/bin/afplay "$sound" >/dev/null 2>&1 & } 2>/dev/null
    disown 2>/dev/null || :
fi

exit 0
