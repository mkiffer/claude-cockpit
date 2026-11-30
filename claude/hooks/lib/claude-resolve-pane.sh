#!/opt/homebrew/bin/bash
# Which pane was the key pressed in, and what repo is it? Source this, then call
# claude_resolve_pane [PANE], which sets RESOLVED_PANE, RESOLVED_WINDOW, RESOLVED_CWD
# and RESOLVED_REPO.
#
# A popup is not a pane, so the question is only which pane the key was pressed in.
# The bindings pass #{pane_id}, but display-popup does not format-expand it (tmux
# fact 1), so the argument is validated and, failing that, the attached client is
# asked for its active pane, which is the pane the popup covers. run-shell bindings
# do expand it, so for them the argument is real.

[ -n "${CLAUDE_RESOLVE_LOADED:-}" ] && return 0
CLAUDE_RESOLVE_LOADED=1
. "${BASH_SOURCE[0]%/*}/claude-lib.sh"

# claude_resolve_pane [PANE] -> 0, or 1 when no pane was given and no client is
# attached (nobody is looking, so callers do nothing).
claude_resolve_pane() {
    RESOLVED_PANE="${1:-}"; RESOLVED_CWD=""; RESOLVED_REPO=""; RESOLVED_WINDOW=""

    # Validated, not trusted: a popup binding delivers the literal "#{pane_id}".
    case "$RESOLVED_PANE" in %[0-9]*) ;; *) RESOLVED_PANE="" ;; esac

    if [ -z "$RESOLVED_PANE" ]; then
        [ -n "$(ctmux list-clients -F '#{client_tty}')" ] || return 1
        RESOLVED_PANE=$(ctmux display -p '#{pane_id}')
    fi
    [ -n "$RESOLVED_PANE" ] || return 1

    RESOLVED_WINDOW=$(ctmux display -p -t "$RESOLVED_PANE" '#{window_id}')

    # The session's own cwd wins over the shell's, which may have moved.
    claude_read_session_states
    RESOLVED_CWD="${SESSION_CWD[$RESOLVED_PANE]:-}"
    [ -n "$RESOLVED_CWD" ] || RESOLVED_CWD=$(ctmux display -p -t "$RESOLVED_PANE" '#{pane_current_path}')

    # The enclosing work tree, or the cwd itself outside a repo.
    [ -n "$RESOLVED_CWD" ] && RESOLVED_REPO=$("$CLAUDE_TIMEOUT" 3 git -C "$RESOLVED_CWD" rev-parse --show-toplevel 2>/dev/null)
    [ -n "$RESOLVED_REPO" ] || RESOLVED_REPO="$RESOLVED_CWD"
    return 0
}
