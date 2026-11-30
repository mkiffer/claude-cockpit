#!/opt/homebrew/bin/bash
# Is a terminal app the frontmost application?
#
#   claude-terminal-frontmost.sh  ->  0 a known terminal is in front
#                                     1 something else is in front
#                                     2 could not tell
#
# Prints the frontmost bundle id when it is known.
#
# Three answers because the two callers fail safe in opposite directions: the fleet
# bar marks a pane "viewed" only on 0, and the notifier stays silent only on 0. A
# boolean would force one of them to guess.
#
# lsappinfo rather than osascript and System Events: it needs no Automation
# permission, whose refusal would fail silently and look like "not frontmost", and
# it is several times faster. CLAUDE_NOTIFY_TERMINALS (space-separated bundle ids)
# overrides the list; `lsappinfo info -only bundleID "$(lsappinfo front)"` prints
# the id to add.

set -u
. "${BASH_SOURCE[0]%/*/*}/lib/claude-lib.sh"

CLAUDE_NOTIFY_TERMINALS="${CLAUDE_NOTIFY_TERMINALS:-com.googlecode.iterm2 com.apple.Terminal com.mitchellh.ghostty com.github.wez.wezterm io.alacritty}"

asn=$("$CLAUDE_TIMEOUT" 2 /usr/bin/lsappinfo front 2>/dev/null)
[ -n "$asn" ] || exit 2

# The answer looks like  "CFBundleIdentifier"="com.googlecode.iterm2"
front=$("$CLAUDE_TIMEOUT" 2 /usr/bin/lsappinfo info -only bundleID "$asn" 2>/dev/null)
front="${front##*=\"}"
front="${front%\"*}"
[ -n "$front" ] || exit 2
# A bundle id has dots; anything else is an answer this does not understand.
case "$front" in *.*) ;; *) exit 2 ;; esac

printf '%s\n' "$front"

for t in $CLAUDE_NOTIFY_TERMINALS; do
    [ "$front" = "$t" ] && exit 0
done
exit 1
