#!/opt/homebrew/bin/bash
# Alt e in tmux. Bring the editor forward, in this pane's repo.
#
#   claude-edit-toggle.sh [pane_id]
#
#   anywhere but `edit`   -> the editor, switched to this pane's repo, with the
#                            keyboard in it (claude-open.sh)
#   in the `edit` window  -> go back to where you came from
#
# On the user's own server the editor is an iTerm2 window of its own (README decision
# 24), and Alt e INSIDE it is nvim's, not tmux's: it goes back through
# claude-edit-back.sh. On a scratch server claude-open.sh focuses the `edit` pane
# instead, and the second branch here is the way back.
#
# "Where you came from" is whatever claude-open.sh recorded in
# ~/.claude/status/edit-origin when it brought the editor forward.
#
# ---------------------------------------------------------------------------------
# RUN BY `run-shell -b`, NOT IN A POPUP. Alt a, Alt s and Alt / are popups because
# they draw something; this draws nothing at all, so it needs no tty and takes no
# layer. That also means it can never be the thing the resolver has to step past --
# on the Windows machine this script ran in a floating PANE, which the pane list
# reported as the focused pane, and a whole marker-file mechanism existed so the
# resolver would answer with the working pane beside it instead.

set -u
. "${BASH_SOURCE[0]%/*/*}/lib/claude-resolve.sh"
. "${BASH_SOURCE[0]%/*}/claude-open.sh"

claude_resolve "${1:-}" || exit 0
pane="$CR_PANE"

wname=$(ctmux display -p -t "$pane" "#{window_name}")

# --- in the `edit` window: go back ------------------------------------------------
if [ "$wname" = edit ]; then
    o_pane=""; o_win=""
    # No `||` on the read: the body is written with printf '%s' and has no trailing
    # newline, so read returns 1 having assigned perfectly good values.
    [ -r "$CLAUDE_DIR/edit-origin" ] && IFS='|' read -r o_pane o_win < "$CLAUDE_DIR/edit-origin"

    # ONE ROUND TRIP, NOT A LOOKUP AND THEN A ROUND TRIP: select-pane fails for a pane
    # that is not there, so it is both the liveness test and the action. tmux never
    # reissues a pane id, so "does not resolve" means "gone" and nothing else.
    if [ -n "$o_pane" ] && ctmux select-window -t "$o_pane" && ctmux select-pane -t "$o_pane"; then
        exit 0
    fi
    # The exact pane is gone -- the conversation was closed, say. Settle for its
    # window, then for the launcher window, which is always there.
    [ -n "$o_win" ] && ctmux select-window -t "$o_win" && exit 0
    ctmux select-window -t main
    exit 0
fi

# --- anywhere else: bring the editor here -----------------------------------------
# THE EDITOR FOLLOWS THE REPO OF THE PANE YOU PRESSED FROM -- when that pane is in
# one. claude_resolve reports the cwd itself when it is not a work tree, and pushing
# ~/projects in as a "repo" would tcd the editor to the root of everything; so the
# repo is passed only when there is a .git beside it. `-e`, not `-d`: a worktree's
# .git is a FILE, and at least one worktree is live on this machine.
repo="$CR_REPO"
[ -n "$repo" ] && [ -e "$repo/.git" ] || repo=""

# claude_open focuses the editor that is there, or builds it when there is none.
claude_open --origin "$pane" "$repo"
exit 0
