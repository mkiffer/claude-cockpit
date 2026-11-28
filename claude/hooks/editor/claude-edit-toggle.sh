#!/opt/homebrew/bin/bash
# Alt e in tmux. Move the keyboard between a window's conversation and its editor.
#
#   claude-edit-toggle.sh [pane_id]
#
#   in an editor pane   -> back to the pane that last brought it forward, or failing
#                          that, the first pane in the window that is not an editor
#   anywhere else       -> this window's editor, built beside this pane if the window
#                          has none (claude-open.sh)
#
# EVERY WINDOW OWNS ITS EDITOR (README decision 30) -- conversations, `main`, plain
# shells alike -- so there is no window this key refuses. Both panes stay on screen;
# only the focus moves. Alt e is a root-table key, so tmux takes it before nvim does
# and this script runs from the editor pane as well.
#
# ---------------------------------------------------------------------------------
# RUN BY `run-shell -b`, NOT IN A POPUP. It draws nothing, so it needs no tty and
# takes no layer, and `run-shell` expands #{pane_id}, so the pane arrives real.

set -u
. "${BASH_SOURCE[0]%/*/*}/lib/claude-resolve.sh"
. "${BASH_SOURCE[0]%/*}/claude-open.sh"

claude_resolve "${1:-}" || exit 0
pane="$CR_PANE"

role=$(ctmux display -p -t "$pane" '#{@claude-role}')

# --- in an editor: go back --------------------------------------------------------
if [ "$role" = editor ]; then
    o=$(ctmux display -p -t "$pane" '#{@claude-edit-origin}')
    # The recorded pane, if it is still in THIS window. tmux never reissues a pane id
    # within a server, so one that does not resolve is gone; one that resolves to
    # another window was moved away (break-pane), and following it would leave the
    # window you are looking at.
    if [ -n "$o" ] && [ "$(ctmux display -p -t "$o" '#{window_id}')" = "$CR_WINDOW" ]; then
        ctmux select-pane -t "$o" && exit 0
    fi
    # Settle for the first pane in the window that is not an editor. Role last.
    while IFS=$'\t' read -r p r; do
        [ -n "$p" ] && [ -z "$r" ] && { ctmux select-pane -t "$p"; exit 0; }
    done < <(ctmux list-panes -t "$CR_WINDOW" -F "#{pane_id}"$'\t'"#{@claude-role}")
    exit 0
fi

# --- anywhere else: this window's editor ------------------------------------------
# claude_resolve gives the enclosing work tree, or the cwd itself when there is none,
# and either is where the editor opens.
claude_open --origin "$pane" "$CR_REPO"
exit 0
