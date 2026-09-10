#!/opt/homebrew/bin/bash
# Alt e. A TOGGLE between your work and the editor.
#
#   claude-edit-toggle.sh [pane_id]
#
#   in a repo window, on the conversation  -> make sure the editor view is there, in
#                                             this repo, and put the keyboard in it
#   in the editor view                     -> put it away (zoom the conversation)
#   in the `edit` window                   -> go back to where you came from
#
# "Where you came from" is whatever claude-open.sh recorded in
# ~/.claude/status/edit-origin when it brought the editor forward.
#
# ---------------------------------------------------------------------------------
# RUN BY `run-shell -b`, NOT IN A POPUP. Alt a, Alt s and Alt ? are popups because
# they draw something; this draws nothing at all, so it needs no tty and takes no
# layer. That also means it can never be the thing the resolver has to step past --
# on the Windows machine this script ran in a floating PANE, which the pane list
# reported as the focused pane, and a whole marker-file mechanism existed so the
# resolver would answer with the working pane beside it instead.
#
# PUTTING IT AWAY IS A ZOOM, NOT A CLOSE, and that is forced by the same measurement
# the divider rests on: every view is a UI of the one Neovim, which draws one grid at
# min() across them. A closed view would drop out of that min() and let the grid go
# wide, then dragging it back down on the way in -- a resize of every editor on the
# machine, twice per press. A zoomed pane keeps its size and its UI. And the way back
# is free: select-pane on the view LIFTS the zoom by itself (measured here,
# window_zoomed_flag 1 -> 0 in one call), so "show the editor" stays exactly the call
# it already was.

set -u
. "${BASH_SOURCE[0]%/*}/claude-resolve.sh"
. "${BASH_SOURCE[0]%/*}/claude-split.sh"
. "${BASH_SOURCE[0]%/*}/claude-open.sh"

claude_resolve "${1:-}" || exit 0
pane="$CR_PANE"; win="$CR_WINDOW"

# ONE CALL FOR BOTH QUESTIONS -- which window is this, and what is this pane for.
# The role is LAST because it is the field that can be empty; see the note in
# claude-open.sh about tabs and IFS.
wname=""; role=""
IFS=$'\t' read -r wname role < <(ctmux display -p -t "$pane" "#{window_name}"$'\t'"#{@claude-role}")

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

# --- in the editor view: put it away ----------------------------------------------
if [ "$role" = editor-view ]; then
    conv=""
    while IFS=$'\t' read -r p r; do
        [ -n "$p" ] || continue
        [ -z "$r" ] && { conv="$p"; break; }
    done < <(ctmux list-panes -t "$win" -F "#{pane_id}"$'\t'"#{@claude-role}")

    # THE FOCUS MOVES FIRST AND THE ZOOM SECOND. A zoom shows the ACTIVE pane, so
    # zooming before focusing would leave the keyboard in a pane the window is hiding.
    if [ -n "$conv" ] && ctmux select-pane -t "$conv"; then
        ctmux resize-pane -Z -t "$conv"
        exit 0
    fi
    # A window with no conversation pane is not a window this key can do anything
    # with -- fall through rather than guess.
    exit 0
fi

# --- anywhere else: bring the editor here -----------------------------------------
# claude_split refuses in exactly the cases where a split makes no sense: `main` and
# `edit`, a window it cannot identify, and NO EDITOR TO ATTACH TO. The first two fall
# through to bringing the `edit` window forward, which is what Alt e did before the
# split existed. The last one comes back for a second go, because bringing the editor
# forward REBUILDS it -- which is precisely what the split was missing.
# THE EDITOR FOLLOWS THE REPO OF THE PANE YOU PRESSED FROM -- when that pane is in
# one. claude_resolve reports the cwd itself when it is not a work tree, and pushing
# ~/projects in as a "repo" would tcd the editor to the root of everything; so the
# repo is passed only when there is a .git beside it. `-e`, not `-d`: a worktree's
# .git is a FILE, and at least one worktree is live on this machine.
repo="$CR_REPO"
[ -n "$repo" ] && [ -e "$repo/.git" ] || repo=""

if claude_split "$win"; then
    claude_open --origin "$pane" --pane "$SPLIT_PANE" "$repo"
    exit 0
fi

claude_open --origin "$pane" "$repo"

# THE EDITOR WAS GONE AND claude_open HAS JUST REBUILT IT, so finish the press: the
# window you pressed Alt e in should end up looking the way it did before you quit --
# conversation on the left, editor on the right, keyboard in the editor.
#
# BY WINDOW ID, because the rebuilt `edit` window is the active one now and a bare
# claude_split would resolve to it and refuse. NOT A LOOP: the second call re-checks
# the same precondition, so if claude_open could not rebuild -- nobody attached -- it
# refuses again and the press ends in the edit window.
#
# THE VIEW ATTACHES WHILE NVIM IS STILL BOOTING. That is the race the retry loop in
# claude-edit-attach.sh exists for.
if [ "${SPLIT_NO_EDITOR:-0}" = "1" ] && [ -n "$win" ]; then
    # claude_open is NOT called again: the lock has no re-entry, so the call would
    # return having done nothing. Nothing is missing -- the repo went in on
    # claude-edit.sh's own argument list and edit-origin was written before the jump.
    # What is left is the focus, and that is one call.
    if claude_split "$win"; then
        ctmux select-window -t "$win"
        ctmux select-pane -t "$SPLIT_PANE"
    fi
fi
exit 0
