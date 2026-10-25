#!/opt/homebrew/bin/bash
# Stop-hook BREADCRUMB: record that a turn ended, and in which window. That is the
# whole job. IT OPENS NOTHING -- Alt d is the only way into the review panel.
#
# doctor.sh reads git-refresh-<window> as "last turn end" per window, which is what
# tells you whether a hook fired at all when something looks stuck. Writing it forks
# nothing: printf -v, $$ and $RANDOM are all builtins.
#
# WHY Stop AND NEVER PreToolUse/PostToolUse: those fire once per tool call across
# every agent at once. On the Windows machine they were the trigger for a pile-up
# that killed the box twice. Stop fires once per assistant turn. They stay removed,
# and preflight fails if either appears in settings.json.
#
# A TOKEN, not a bare mtime. The reader compares strings, so it needs neither a
# `stat` fork per tick nor bash's `-nt`, which compares WHOLE SECONDS and silently
# misses anything changing inside the same second.

set -u
. "${BASH_SOURCE[0]%/*/*}/lib/claude-lib.sh"
claude_dirs

# Our own window, not the client's: the instance that just finished is the one this
# breadcrumb is about, and the user may well be looking elsewhere.
[ -n "${TMUX_PANE:-}" ] || exit 0
win=$(ctmux display -p -t "$TMUX_PANE" '#{window_id}')
[ -n "$win" ] || exit 0

printf -v tok '%(%s)T' -1
printf '%s %s %s\n' "$tok" "$$" "$RANDOM" > "$CLAUDE_DIR/git-refresh-${win#@}" 2>/dev/null
exit 0
