#!/opt/homebrew/bin/bash
# Is the terminal the frontmost application?
#
#   claude-is-foreground.sh   ->  0 a known terminal is in front
#                                 1 something else is in front
#                                 2 could not tell
#
# Prints the frontmost bundle id on stdout, for a caller that wants to say which.
#
# ---------------------------------------------------------------------------------
# THREE EXIT CODES, BECAUSE THE TWO CALLERS DEGRADE IN OPPOSITE DIRECTIONS.
#
#   claude-fleet-update.sh  marks an instance "viewed" only when you are really
#                           looking, so it must NOT mark on a 2. Guessing wrong
#                           hides a ✅ you never saw.
#   claude-notify.sh        suppresses a notification only when you are really
#                           looking, so it must notify on a 2. Guessing wrong loses
#                           the notification entirely.
#
# A boolean would force one of them to be wrong. So this reports honestly and each
# caller picks its own default, which is why "could not tell" is a distinct answer
# rather than folded into either side.
#
# lsappinfo, NOT `osascript -e 'tell application "System Events"...'`. The handoff
# specifies the System Events form, and it works -- but it needs an AUTOMATION
# permission grant: a TCC dialog the first time, and a silent failure ever after if
# it is refused or the grant is later reset. That silent failure is the worst case
# here, because it is indistinguishable from "not frontmost" and it is permanent.
# lsappinfo is a plain lookup against the launch services database, needs no grant
# at all, and measured ~17ms for both calls against ~140ms for one osascript.
#
# WHICH APP IS "THE TERMINAL" IS NOT SOMETHING THIS REPO CAN KNOW. iTerm2 here, but
# Terminal.app, Ghostty, WezTerm and Alacritty are all the right answer for
# somebody, and tmux can be attached from any of them.
# CLAUDE_NOTIFY_TERMINALS is a space-separated override; the default list covers the
# five common ones. `lsappinfo info -only bundleID "$(lsappinfo front)"` prints the
# id to add.
# ---------------------------------------------------------------------------------

set -u
. "${BASH_SOURCE[0]%/*/*}/lib/claude-lib.sh"

CLAUDE_NOTIFY_TERMINALS="${CLAUDE_NOTIFY_TERMINALS:-com.googlecode.iterm2 com.apple.Terminal com.mitchellh.ghostty com.github.wez.wezterm io.alacritty}"

asn=$("$CLAUDE_TIMEOUT" 2 /usr/bin/lsappinfo front 2>/dev/null)
[ -n "$asn" ] || exit 2

front=$("$CLAUDE_TIMEOUT" 2 /usr/bin/lsappinfo info -only bundleID "$asn" 2>/dev/null)
# The output is  "CFBundleIdentifier"="com.googlecode.iterm2"  -- quotes and all.
# Both strips are builtin substitutions: everything up to the last `="` goes, then
# the trailing quote.
front="${front##*=\"}"
front="${front%\"*}"
[ -n "$front" ] || exit 2
# A bundle id has dots in it. Anything without one is lsappinfo answering in a shape
# this does not understand, which is a 2 rather than a 1 -- "not our terminal" and
# "I did not understand the answer" are different, and the callers treat them
# differently.
case "$front" in *.*) ;; *) exit 2 ;; esac

printf '%s\n' "$front"

for t in $CLAUDE_NOTIFY_TERMINALS; do
    [ "$front" = "$t" ] && exit 0
done
exit 1
