#!/opt/homebrew/bin/bash
# The Stop hook's breadcrumb: records that a turn ended in this window, as
# turn-ended-<window-number>. It opens nothing; only Alt d opens the review panel.
#
# tests/doctor.sh reads it as "last turn end" per window, which tells you whether a
# hook fired at all when something looks stuck. The content is a token
# (epoch pid random), so a reader can compare strings instead of stat'ing mtimes.
# Builtins only.

set -u
. "${BASH_SOURCE[0]%/*/*}/lib/claude-lib.sh"
claude_dirs

# This instance's window, not the client's: the user may be looking elsewhere.
[ -n "${TMUX_PANE:-}" ] || exit 0
win=$(ctmux display -p -t "$TMUX_PANE" '#{window_id}')
[ -n "$win" ] || exit 0

printf -v token '%(%s)T' -1
printf '%s %s %s\n' "$token" "$$" "$RANDOM" > "$CLAUDE_STATUS_DIR/turn-ended-${win#@}" 2>/dev/null
exit 0
