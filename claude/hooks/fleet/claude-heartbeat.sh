#!/opt/homebrew/bin/bash
# The MessageDisplay hook. It writes ONE number and does nothing else.
#
# WHY THIS EXISTS AT ALL, since it is the one thing here that fires more than once
# per turn and rule 5 says to bound the spawn RATE.
#
# Esc fires no Stop hook, so an interrupted pane's state file says `running`
# forever. The only other witness is the screen -- and measured against this
# machine's Claude Code 2.1.236, the screen shows NO working marker at all while
# plain text streams (see CLAUDE_WORKING_RE in claude-lib.sh: 8 of 57 working
# frames had nothing on them). So neither witness is sufficient alone:
#
#   streaming   heartbeat FRESH, screen SILENT
#   thinking    heartbeat STALE, screen LOUD
#   interrupted heartbeat STALE, screen SILENT   <- the only case that demotes
#
# Each condition covers the other's blind spot, and demotion requires both. That is
# the whole reason a heartbeat is worth a hook.
#
# THE COST, measured rather than assumed: MessageDisplay fires roughly 1.5x/sec
# while a turn streams, and one bash-5 process on this machine costs ~11ms -- about
# 1.6% of one core per WORKING instance, and exactly nothing when nothing is
# working. On the Windows machine the same hook would have cost ~70ms a fire, which
# is the pile-up that took it down twice. The rule is kept; the number is what
# changed. Chosen deliberately on 2026-09-10 with that number in hand.
#
# NO JSON, NO SUBPROCESS, NO EXTERNAL COMMAND. $TMUX_PANE is inherited, printf -v is
# a builtin clock, and the write is a redirection. This process forks nothing after
# bash itself starts, which is why it is allowed to fire this often.
#
# Outside tmux there is no pane, so there is nothing to key on and nothing to say --
# which is also the whole of the "tmux panes only" rule, implemented by exiting.

[ -n "${TMUX_PANE:-}" ] || exit 0
printf -v now '%(%s)T' -1
printf '%s\n' "$now" > "$HOME/.claude/status/hb/${TMUX_PANE#%}" 2>/dev/null
exit 0
