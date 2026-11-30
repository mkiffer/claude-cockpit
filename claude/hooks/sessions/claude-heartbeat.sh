#!/opt/homebrew/bin/bash
# The MessageDisplay hook: writes the time now to hb/<pane-number>, and nothing else.
#
# A fresh heartbeat is what lets the fleet bar trust a `running` state while the
# screen shows no spinner (plain text streaming). Esc fires no Stop hook, so without
# it an interrupted pane would read `running` forever. See claude-fleet-bar.sh.
#
# This is the one hook that fires several times a turn (about 1.5/s while streaming),
# so it sources nothing, parses no JSON and forks nothing after bash starts: a builtin
# clock and a redirection. The path therefore mirrors CLAUDE_HEARTBEATS.

[ -n "${TMUX_PANE:-}" ] || exit 0
printf -v now '%(%s)T' -1
printf '%s\n' "$now" > "$HOME/.claude/status/hb/${TMUX_PANE#%}" 2>/dev/null
exit 0
