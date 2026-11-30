#!/opt/homebrew/bin/bash
# Alt e: move the keyboard between a window's conversation and its editor.
#
#   claude-editor-toggle.sh [pane_id]       run by `bind -n M-e run-shell -b`
#
#   in an editor pane   -> back to the pane that last brought it forward, or else the
#                          window's first pane that is not an editor
#   anywhere else       -> this window's editor, built beside this pane if needed
#
# Every window may own an editor, so no window is refused. Alt e is a root-table key,
# so tmux takes it before nvim and this runs from the editor pane too.

set -u
. "${BASH_SOURCE[0]%/*/*}/lib/claude-resolve-pane.sh"
. "${BASH_SOURCE[0]%/*}/claude-editor-open.sh"

claude_resolve_pane "${1:-}" || exit 0
pane="$RESOLVED_PANE"

role=$(ctmux display -p -t "$pane" '#{@claude-role}')

if [ "$role" = editor ]; then
    origin=$(ctmux display -p -t "$pane" '#{@claude-edit-origin}')
    # Only if the origin is still in this window: a pane id that no longer resolves
    # is gone, and one in another window was moved away.
    if [ -n "$origin" ] && [ "$(ctmux display -p -t "$origin" '#{window_id}')" = "$RESOLVED_WINDOW" ]; then
        ctmux select-pane -t "$origin" && exit 0
    fi
    # Otherwise the first pane in the window with no role. Role last.
    while IFS=$'\t' read -r p r; do
        [ -n "$p" ] && [ -z "$r" ] && { ctmux select-pane -t "$p"; exit 0; }
    done < <(ctmux list-panes -t "$RESOLVED_WINDOW" -F "#{pane_id}"$'\t'"#{@claude-role}")
    exit 0
fi

# The enclosing work tree, or the cwd itself, is where the editor opens.
claude_open --origin "$pane" "$RESOLVED_REPO"
exit 0
