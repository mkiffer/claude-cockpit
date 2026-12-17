#!/opt/homebrew/bin/bash
# Every live Claude Code instance, one per line:  <pane_id><TAB><window_name><TAB><cwd>
#
# A pane is an instance when either:
#   1. a session state file names it (authoritative), or
#   2. its current command is exactly `claude` or `node` (the native binary or an
#      npm install), for a session no hook has reported yet.
# A pane carrying any @claude-role (an editor, a tool pane) never is. A title that
# mentions "claude" is not a signal: a shell can call itself anything, and Claude
# Code sets no terminal title that reaches tmux here.
#
# One `list-panes -a` call (~6ms), so nothing is cached.

set -u
. "${BASH_SOURCE[0]%/*/*}/lib/claude-lib.sh"

claude_read_session_states

# @claude-role goes last, but it is not the only field that can be empty: a window
# can be renamed to nothing. TAB is IFS whitespace, so `read` would drop an empty
# field in the middle and shift every later one left; an empty window name drew the
# pane's path as its name. So each line is split by expansion, one TAB at a time.
# The separator is built, never typed (CLAUDE.md, no literal tab).
TAB=$'\t'
panes=$(ctmux list-panes -a -F "#{pane_id}${TAB}#{pane_current_command}${TAB}#{window_name}${TAB}#{pane_current_path}${TAB}#{@claude-role}")
[ -n "$panes" ] || exit 0

out=""
while IFS= read -r line; do
    line+="$TAB"     # a closing TAB, so a short line leaves later fields empty
    pane="${line%%"$TAB"*}";  line="${line#*"$TAB"}"
    cmd="${line%%"$TAB"*}";   line="${line#*"$TAB"}"
    wname="${line%%"$TAB"*}"; line="${line#*"$TAB"}"
    ppath="${line%%"$TAB"*}"; line="${line#*"$TAB"}"
    role="${line%%"$TAB"*}"
    [ -n "$pane" ] || continue
    [ -n "$role" ] && continue
    if [ -z "${SESSION_TIME[$pane]+set}" ]; then
        case "$cmd" in claude|node) ;; *) continue ;; esac
    fi
    # The session's cwd wins: tmux's pane path follows the shell, not the session.
    cwd="${SESSION_CWD[$pane]:-}"
    [ -n "$cwd" ] || cwd="$ppath"
    out+="$pane"$'\t'"${wname:-claude}"$'\t'"$cwd"$'\n'
done <<< "$panes"

# No instances prints nothing at all, not a blank line: callers count rows.
[ -n "$out" ] && printf '%s' "$out"
exit 0
