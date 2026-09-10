#!/opt/homebrew/bin/bash
# Records this Claude session's state for the fleet bar. Replaces the Windows
# tree's claude-status.ps1, which existed only because Windows had no bash on the
# hook path.
#
#   claude-status.sh <idle|running|permission|done|clear>
#
# The hook payload arrives on stdin as JSON; .session_id and .cwd are what we want.
#
# STATE IS KEYED BY SESSION ID, not by pane. The other Claude indicator on this
# machine (~/projects/terminalSetup) keys by "$TMUX_PANE" with the % stripped, and
# that COLLIDES ACROSS TMUX SERVERS: a probe session on a second tmux socket wrote
# pane-0 over the live server's pane-0 on 2026-09-10 and put a false ● on the bar.
# A session id is unique for the life of the session and cannot do that.
#
# One line, written to a temp file and renamed, so a reader never sees half of it:
#
#     state|epoch|pane|cwd
#
# `pane` keeps its % -- tmux commands take "%12" directly, and stripping it only to
# add it back is a step that can be forgotten in one place out of five.

set -u
. "${BASH_SOURCE[0]%/*}/claude-lib.sh"
claude_dirs

# TMUX PANES ONLY, AND THIS LINE IS THE WHOLE OF THAT RULE.
#
# Every consumer of a state file needs the pane: discovery matches on it, the
# renderer joins on it, the switcher jumps to it. A session outside tmux -- the
# desktop app, a bare terminal -- has no $TMUX_PANE, so its row could never be used
# by anything, and writing one would leave a file per session forever with nothing
# able to read it. Exiting here is cheaper than filtering it out in four places.
[ -n "${TMUX_PANE:-}" ] || exit 0

state="${1:-}"
case "$state" in
    idle|running|permission|done|clear) ;;
    *) exit 0 ;;
esac

# One jq, on stdin. Nothing else on this path parses JSON: the heartbeat hook, which
# is the only one that fires more than once a turn, reads no payload at all.
sid=""; cwd=""
if payload=$(cat); [ -n "$payload" ]; then
    IFS=$'\t' read -r sid cwd < <(printf '%s' "$payload" | \
        "$CLAUDE_TIMEOUT" 3 jq -r '[(.session_id // ""), (.cwd // "")] | @tsv' 2>/dev/null)
fi
[ -n "$sid" ] || sid="unknown"

statefile="$CLAUDE_DIR/$sid"
notify="$CLAUDE_MARKERS/notify-$sid"
viewed="$CLAUDE_MARKERS/viewed-$sid"
pane="${TMUX_PANE:-}"

if [ "$state" = "clear" ]; then
    rm -f "$statefile" "$notify" "$viewed" 2>/dev/null
    [ -n "$pane" ] && rm -f "$CLAUDE_HB/${pane#%}" 2>/dev/null
else
    printf -v epoch '%(%s)T' -1
    printf '%s|%s|%s|%s\n' "$state" "$epoch" "$pane" "$cwd" > "$statefile.tmp-$$" &&
        mv -f "$statefile.tmp-$$" "$statefile"
fi

# New work resuming resets the notify marker, so the NEXT idle notifies again, and
# drops the viewed marker, so a fresh cycle re-shows rather than staying collapsed.
case "$state" in
    idle|running) rm -f "$notify" "$viewed" 2>/dev/null ;;
esac

# The notifier does its own slow work (osascript, and a frontmost check that costs an
# Automation round trip) in its own process. Not built until Phase 5.
case "$state" in
    done|permission)
        n="${BASH_SOURCE[0]%/*}/claude-notify.sh"
        [ -x "$n" ] && "$n" "$state" "$sid" "$cwd" >/dev/null 2>&1 ;;
esac

exit 0
