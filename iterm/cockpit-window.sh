#!/opt/homebrew/bin/bash
# THE ITERM2 PROFILE COMMAND: what every new iTerm2 window runs (decision 9).
#
#   cockpit-window.sh      the cockpit if no window is showing it, else a plain shell
#   cockpit-window.sh --dashboard   the pane command of a session this script created
#
# Set once, by hand, in iTerm's own preferences (MANUAL-TEST Round 0): Profiles ->
# Claude Copilot -> General -> Command, this file by absolute path. It is the one link
# into this repo that install.sh cannot make, because iTerm keeps it in its plist.
#
# Three cases, decided by whether a client is attached to `claude`:
#   no server, or no `claude`   create it, on the startup dashboard (tmux new -A)
#   `claude`, nobody attached   attach it               (tmux new -A)
#   `claude`, a client on it    a login shell, no tmux  -- the second window used to
#                               attach the same session and mirror the first keystroke
#                               for keystroke.
#
# iTerm runs this with a login PATH that has no /opt/homebrew/bin, so tmux and
# gtimeout by absolute path. The timeout is on the one external call: a wedged server
# must cost a window two seconds, not hang it.

TMUX_BIN=/opt/homebrew/bin/tmux

# THE DASHBOARD, which is what a reboot lands on: every Claude died with the server, and
# this lists what can be resumed. Three things are deliberate:
#   - The variable is set HERE, on one process. `new -e` would put it in the SESSION's
#     environment, every later window and popup would inherit it, and Alt s would turn
#     into the dashboard.
#   - The shell after it is the catch. This pane is the session's only one, so a launcher
#     that cannot start would end the session, and every new window would then fail the
#     same way: a broken script must cost the list, not the cockpit.
#   - A login shell, because the server's PATH is iTerm's and has no brew in it.
if [ "${1:-}" = --dashboard ]; then
    CLAUDE_LAUNCHER_STARTUP=1 "${BASH_SOURCE[0]%/*/*}/claude/hooks/pickers/claude-launcher.sh"
    exec -l "${SHELL:-/bin/zsh}"
fi

# `=` is an exact match; a bare `claude` would also match `claude-2`. The TRAILING
# COLON is load-bearing: display-message takes a pane target, and measured on 3.5a,
# `-t '=claude'` prints an empty line and exits 0 with the session attached -- which
# here would read as "nobody attached" and mirror the window. `=claude:` prints 1.
attached=$(/opt/homebrew/bin/gtimeout 2 "$TMUX_BIN" display-message -p -t '=claude:' \
           '#{session_attached}' 2>/dev/null)

if [[ "$attached" =~ ^[0-9]+$ ]] && [ "$attached" -gt 0 ]; then
    # -l: argv[0] becomes "-zsh", the login shell iTerm would have started itself.
    exec -l "${SHELL:-/bin/zsh}"
fi
# -A makes this an attach if `claude` exists, and tmux then ignores -n and the command:
# only a session created here gets the dashboard. Measured by tests/pickers-test.sh.
exec "$TMUX_BIN" new -A -s claude -n main "${BASH_SOURCE[0]}" --dashboard
