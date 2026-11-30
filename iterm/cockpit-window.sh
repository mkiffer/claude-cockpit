#!/opt/homebrew/bin/bash
# The iTerm2 profile command: what every new iTerm2 window runs (decision 9,
# docs/decisions.md).
#
#   cockpit-window.sh               the cockpit if no window shows it, else a plain shell
#   cockpit-window.sh --dashboard   the pane command of a session this script created
#
# Set by hand in iTerm2 (MANUAL-TEST Round 0: Profiles -> General -> Command, this
# file by absolute path); install.sh cannot, because iTerm2 keeps it in its plist.
#
#   no `claude` session        create it, on the dashboard (tmux new -A)
#   `claude`, nobody attached  attach it                   (tmux new -A)
#   `claude`, already attached a login shell without tmux, so a second window does
#                              not mirror the first
#
# iTerm2's PATH has no /opt/homebrew/bin, so tools are named absolutely, and the one
# external call has a timeout so a wedged server costs two seconds, not a hung window.

TMUX_BIN=/opt/homebrew/bin/tmux

# The dashboard, what a reboot lands on: it lists what can be resumed.
#   - The variable is set on this one process. `new -e` would put it in the session's
#     environment, and every later popup would turn Alt s into the dashboard.
#   - The shell afterwards is the catch: this is the session's only pane, so a launcher
#     that cannot start must cost the list, not the session.
#   - A login shell, because the server's PATH has no brew in it.
if [ "${1:-}" = --dashboard ]; then
    CLAUDE_LAUNCHER_STARTUP=1 "${BASH_SOURCE[0]%/*/*}/claude/hooks/pickers/claude-launcher.sh"
    exec -l "${SHELL:-/bin/zsh}"
fi

# `=` is an exact match (a bare `claude` also matches `claude-2`). The trailing colon
# is load-bearing: display-message takes a pane target, and `-t '=claude'` prints an
# empty line even when attached, which would read as "nobody attached".
attached=$(/opt/homebrew/bin/gtimeout 2 "$TMUX_BIN" display-message -p -t '=claude:' \
           '#{session_attached}' 2>/dev/null)

if [[ "$attached" =~ ^[0-9]+$ ]] && [ "$attached" -gt 0 ]; then
    # -l: argv[0] becomes "-zsh", the login shell iTerm would have started itself.
    exec -l "${SHELL:-/bin/zsh}"
fi
# -A attaches if `claude` exists, and tmux then ignores -n and the command, so only a
# session created here gets the dashboard (pickers-test.sh section 9).
exec "$TMUX_BIN" new -A -s claude -n main "${BASH_SOURCE[0]}" --dashboard
