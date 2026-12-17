#!/opt/homebrew/bin/bash
# Records this Claude session's state for the fleet bar and the pickers, and hands
# off to the notifier and the tab labeller at the right moments.
#
#   claude-record-state.sh <idle|running|permission|done|clear>    payload JSON on stdin
#
# State is keyed by session id, not by pane: pane numbers repeat across tmux servers,
# a session id does not. One line, written to a temp file and renamed so a reader
# never sees half of it:
#
#     state|epoch|pane|cwd
#
# The pane keeps its `%`, because every tmux command takes "%12" as it is.

set -u
. "${BASH_SOURCE[0]%/*/*}/lib/claude-lib.sh"
claude_dirs

# Every reader needs the pane, so a session outside tmux writes nothing.
[ -n "${TMUX_PANE:-}" ] || exit 0

state="${1:-}"
case "$state" in
    idle|running|permission|done|clear) ;;
    *) exit 0 ;;
esac

sid=""; cwd=""
if payload=$(cat); [ -n "$payload" ]; then
    # Split on the one TAB by expansion, not `read`: TAB is IFS whitespace, so `read`
    # dropped an empty session id and shifted the cwd into it (CLAUDE.md, the -F trap).
    row=$(printf '%s' "$payload" | \
        "$CLAUDE_TIMEOUT" 3 jq -r '[(.session_id // ""), (.cwd // "")] | @tsv' 2>/dev/null)
    case "$row" in
        *$'\t'*) sid="${row%%$'\t'*}"; cwd="${row#*$'\t'}" ;;
    esac
fi
# The session id becomes a file name, so anything that is not a plain name (a `/`,
# `.` or `..`, anything outside [A-Za-z0-9._-]) is treated as no id at all.
case "$sid" in
    ''|.|..|*[!A-Za-z0-9._-]*) sid="unknown" ;;
esac

statefile="$CLAUDE_STATUS_DIR/$sid"
# A prefix: claude-notify.sh writes notify-<sid>-<state>, and the sweeps below take
# "$notify"-*. The bare name is removed too, because an older build wrote it.
notify="$CLAUDE_MARKERS/notify-$sid"
viewed="$CLAUDE_MARKERS/viewed-$sid"
pane="$TMUX_PANE"

if [ "$state" = "clear" ]; then
    rm -f "$statefile" "$notify" "$notify"-* "$viewed" 2>/dev/null
    rm -f "$CLAUDE_HEARTBEATS/${pane#%}" 2>/dev/null
else
    printf -v epoch '%(%s)T' -1
    printf '%s|%s|%s|%s\n' "$state" "$epoch" "$pane" "$cwd" > "$statefile.tmp-$$" &&
        mv -f "$statefile.tmp-$$" "$statefile"
fi

# New work starts a fresh cycle: the next finish notifies again and shows as unseen.
case "$state" in
    idle|running) rm -f "$notify" "$notify"-* "$viewed" 2>/dev/null ;;
esac

case "$state" in
    done|permission)
        notifier="${BASH_SOURCE[0]%/*}/claude-notify.sh"
        [ -x "$notifier" ] && "$notifier" "$state" "$sid" "$cwd" >/dev/null 2>&1 ;;
esac

# The tab label, once per session. The labeller writes its marker only after a
# successful rename, so a turn that ran before the transcript was flushed is retried
# next turn; after that this costs one builtin test. On `running` rather than
# `idle`, because there is no prompt to read at SessionStart.
if [ "$state" = "running" ] && [ ! -e "$CLAUDE_MARKERS/label-$sid" ]; then
    labeller="${BASH_SOURCE[0]%/*}/claude-tab-label.sh"
    [ -x "$labeller" ] && "$labeller" "$sid" "$cwd" >/dev/null 2>&1
fi

exit 0
