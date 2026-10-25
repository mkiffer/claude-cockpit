#!/opt/homebrew/bin/bash
# THE EDITOR FOLLOWS THE CONVERSATION (README decision 25).
#
#   claude-edit-follow.sh <session_id>
#
# Run by tmux's session-window-changed hook (tmux/tmux.conf) on every change of a
# session's current window: select-window, next-window, a click on the status bar.
# It switches the one Neovim to the tabpage of the repo that window is in, the way
# the side view beside each conversation used to show it. It does not move the
# keyboard, open a file, or build an editor: with no editor running, it does nothing.
#
# The session id travels as the argument, measured 2026-09-29 on a -f /dev/null
# server: the hook's run-shell expands '#{session_id}' to `$0`, and the single quotes
# around it in tmux.conf are what stop the shell reading that as its own $0. With the
# session, a grouped second session (decision 9) follows its own current window.
#
# ---------------------------------------------------------------------------------
# A WINDOW SWITCH IS A SPAWN RATE, so this is bounded three ways.
#   * THE GATE: only the user's own tmux server. The suites start scratch servers
#     with the real tmux.conf, which carries this hook, and they must never reach the
#     real editor (see claude-edit-window.sh).
#   * THE LOCK EXITS rather than queues, so holding next-window starts one follower,
#     not one per window.
#   * THE TRAILING EDGE: a press dropped by the lock must not leave the editor on the
#     wrong repo, so the follower that holds the lock looks again after each switch
#     and follows once more if the window moved. At most three rounds.
#
# The repo is found by walking up for .git with builtins, not `git rev-parse`: a
# process per switch is the thing this file is trying not to spend. `-e`, because a
# worktree's .git is a file.

set -u
. "${BASH_SOURCE[0]%/*}/claude-edit-window.sh"

NVIM=/opt/homebrew/bin/nvim
SQ="'"

sid="${1:-}"
case "$sid" in \$[0-9]*) ;; *) exit 0 ;; esac

ew_desktop || exit 0

sock=""
# No `||` on the read: the body has no trailing newline. Check the VALUE.
[ -r "$CLAUDE_DIR/edit-sock" ] && IFS= read -r sock < "$CLAUDE_DIR/edit-sock"
[ -n "$sock" ] || sock="$CLAUDE_DIR/edit.sock"
[ -S "$sock" ] || exit 0

claude_dirs
claude_lock "$CLAUDE_LOCKS_DIR/edit-follow" || exit 0

# repo_of <dir> -> REPO, the nearest directory at or above it holding a .git; empty
# when there is none.
repo_of() {
    local d="$1"
    REPO=""
    while [ -n "$d" ] && [ "$d" != / ]; do
        [ -e "$d/.git" ] && { REPO="$d"; return 0; }
        d="${d%/*}"
    done
    return 0
}

prev=""
for round in 1 2 3; do
    wname=""; cwd=""
    # The session's current window, asked NOW rather than taken from the hook: the
    # trailing rounds are for a window that has moved on since.
    # The path is LAST: the field that can be empty goes last (see claude-open.sh).
    IFS=$'\t' read -r wname cwd < <(ctmux display -p -t "$sid" "#{window_name}"$'\t'"#{pane_current_path}")
    case "$wname" in main|edit|'') break ;; esac
    repo_of "$cwd"
    [ -n "$REPO" ] || break
    [ "$REPO" = "$prev" ] && break
    q="${REPO//$SQ/$SQ$SQ}"
    "$CLAUDE_TIMEOUT" 5 "$NVIM" --headless --server "$sock" \
        --remote-expr "v:lua.require('claude').open('$q', [], '')" >/dev/null 2>&1
    prev="$REPO"
done
exit 0
