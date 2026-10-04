#!/opt/homebrew/bin/bash
# THE ITERM2 PROFILE COMMAND: what every new iTerm2 window runs (decision 9).
#
#   cockpit-window.sh      the cockpit if no window is showing it, else a plain shell
#
# Set once, by hand, in iTerm's own preferences (MANUAL-TEST Round 0): Profiles ->
# Claude Copilot -> General -> Command, this file by absolute path. It is the one link
# into this repo that install.sh cannot make, because iTerm keeps it in its plist.
#
# Three cases, decided by whether a client is attached to `claude`:
#   no server, or no `claude`   create it               (tmux new -A)
#   `claude`, nobody attached   attach it               (tmux new -A)
#   `claude`, a client on it    a login shell, no tmux  -- the second window used to
#                               attach the same session and mirror the first keystroke
#                               for keystroke.
#
# iTerm runs this with a login PATH that has no /opt/homebrew/bin, so tmux and
# gtimeout by absolute path. The timeout is on the one external call: a wedged server
# must cost a window two seconds, not hang it.

TMUX_BIN=/opt/homebrew/bin/tmux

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
exec "$TMUX_BIN" new -A -s claude
