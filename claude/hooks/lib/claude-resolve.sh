#!/opt/homebrew/bin/bash
# "Which pane am I asking about, and what repo is it?"
#
# SOURCED, then call claude_resolve. Sets CR_PANE, CR_CWD, CR_REPO, CR_WINDOW.
#
# ---------------------------------------------------------------------------------
# THIS IS 380 LINES ON THE WINDOWS MACHINE AND ABOUT THIRTY HERE, and the difference
# is not cleverness -- it is that a tmux popup IS NOT A PANE.
#
# There, every chooser was a real pane in the tab, so the resolver had to notice it
# was being asked from inside a helper, step past it to the pane beside it, and keep
# a marker file per helper so it could tell one from the other. That marker had its
# own stale-marker failure mode, which had its own lock, which had its own shared
# exit trap. All of it existed to answer this question from inside a pane that
# should not have counted.
#
# A tmux popup is not in the layout, does not appear in list-panes, and cannot be
# mistaken for the pane it covers. So the question is only "which pane was the key
# pressed in", and there are two ways to know:
#
#   1. THE BINDING TELLS US. Every keybind in tmux.conf passes #{pane_id} to its
#      script, so the answer would be an argument and nothing would be inferred.
#   2. ASK THE CLIENT. `tmux display -p '#{pane_id}'` answers with the active pane
#      of the active window.
#
# (2) WAS WRITTEN AS THE FALLBACK AND IS ACTUALLY THE ONLY PATH, which verification
# step 2 finally settled (2026-09-10, driven through a real client attached with
# expect -- see tests/attach-client.exp). display-popup does NOT format-expand its
# shell-command, so what (1) delivers is the literal string "#{pane_id}". The
# validation below throws that away and asks the client, and the client answers with
# the pane the popup covers -- %0 over %0, measured. $TMUX_PANE inside a popup is
# EMPTY, so there was never a right answer to read there either.
#
# The bindings keep passing the id: it costs nothing, it documents which pane the key
# means, and a run-shell binding -- Alt e, the divider -- DOES expand it.
#
# CWD: the newest hook state file naming that pane wins, because a session's cwd is
# the payload's own answer and a shell's cwd is not always Claude's.
# #{pane_current_path} is the fallback -- and unlike zellij's .pane_cwd, which froze
# at spawn, tmux's does follow the shell live.
# ---------------------------------------------------------------------------------

[ -n "${CLAUDE_RESOLVE_LOADED:-}" ] && return 0
CLAUDE_RESOLVE_LOADED=1
. "${BASH_SOURCE[0]%/*}/claude-lib.sh"

# claude_resolve [pane]  -> 0, or 1 when nothing is attached and no pane was given.
claude_resolve() {
    CR_PANE="${1:-}"; CR_CWD=""; CR_REPO=""; CR_WINDOW=""

    # THE ARGUMENT IS VALIDATED, NOT TRUSTED -- AND THIS IS WHAT SAVES THE PICKERS.
    # A popup binding delivers the literal "#{pane_id}" (measured; see the header),
    # so without this line every picker would have been resolving a pane called
    # "#{pane_id}" from the day it was written. Both shapes arrive here -- run-shell
    # expands, display-popup does not -- and only one of them is a pane.
    case "$CR_PANE" in %[0-9]*) ;; *) CR_PANE="" ;; esac

    if [ -z "$CR_PANE" ]; then
        # No client attached means nobody is looking, and several callers refuse to
        # create panes nobody is looking at. Not knowing is not the same as knowing
        # there is nothing.
        [ -n "$(ctmux list-clients -F '#{client_tty}')" ] || return 1
        CR_PANE=$(ctmux display -p '#{pane_id}')
    fi
    [ -n "$CR_PANE" ] || return 1

    CR_WINDOW=$(ctmux display -p -t "$CR_PANE" '#{window_id}')

    # Newest state file naming this pane. A pane outlives the sessions run in it.
    local f base st ts pn cw best=0
    for f in "$CLAUDE_DIR"/*; do
        [ -f "$f" ] || continue
        base="${f##*/}"
        case "$base" in *.tmp-*|.*|git-refresh-*|edit-*|divider) continue ;; esac
        IFS='|' read -r st ts pn cw < "$f" || :
        [ "$pn" = "$CR_PANE" ] || continue
        case "${ts:-}" in ''|*[!0-9]*) ts=0 ;; esac
        if [ "$ts" -ge "$best" ]; then best="$ts"; CR_CWD="$cw"; fi
    done
    [ -n "$CR_CWD" ] || CR_CWD=$(ctmux display -p -t "$CR_PANE" '#{pane_current_path}')

    # The repo is the enclosing work tree. `git -C` is one process and this runs on a
    # keypress, not on a clock.
    [ -n "$CR_CWD" ] && CR_REPO=$("$CLAUDE_TIMEOUT" 3 git -C "$CR_CWD" rev-parse --show-toplevel 2>/dev/null)
    [ -n "$CR_REPO" ] || CR_REPO="$CR_CWD"
    return 0
}
