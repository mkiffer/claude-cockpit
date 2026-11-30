#!/opt/homebrew/bin/bash
# Alt d's inner half: a read-only review of the pane's repo. An fzf list of changed
# files with a delta preview; Tab marks files, ctrl-a toggles every mark, and Enter
# opens the marked files (or the one under the cursor) in this window's editor.
#
#   claude-diff-picker.sh [pane_id]     run inside the popup by claude-diff-popup.sh
#
# Enter opens and then closes the popup: a popup is modal and cannot be hidden, so
# staying open would leave it over the editor you just sent the file to. A second
# Alt d closes it too, through an fzf binding (ct_fzf_close_bind), because no tmux
# binding fires while a popup is up.

set -u
. "${BASH_SOURCE[0]%/*/*}/lib/claude-resolve-pane.sh"
HOOKS="${BASH_SOURCE[0]%/*/*}"

CHANGED="$HOOKS/review/claude-changed-files.sh"
PREVIEW="$HOOKS/review/claude-diff-preview.sh"
OPEN="$HOOKS/editor/claude-editor-open.sh"

claude_resolve_pane "${1:-}" || exit 0
ORIGIN="$RESOLVED_PANE"
[ -n "$RESOLVED_REPO" ] && cd "$RESOLVED_REPO" 2>/dev/null

# Cleared because claude-changed-files.sh is sourced and would take our $1, a pane
# id, as the repo to cd into, fail, and list nothing.
set --

# .git is a directory, or a file in a worktree. rev-parse covers a subdirectory.
if [ ! -e .git ] && ! "$CLAUDE_TIMEOUT" 3 git rev-parse --git-dir >/dev/null 2>&1; then
    printf '%s\n  %sNot a git repository:%s %s\n\n  %sany key closes.%s\n' \
        "${CT_ESC}[H${CT_ESC}[2J" "$CT_SGR_RED" "$CT_RESET" "$PWD" \
        "$CT_SGR_COMMENT" "$CT_RESET"
    read -r -n 1
    exit 0
fi

# Sourced inside the substitution: the fork is paid anyway, and `bash file` would add
# a second process. fzf's reloads source it the same way.
files="$( . "$CHANGED" )"

# CLAUDE_DIFF_DRYRUN=1 prints the rows and exits, for tests: this only ever runs in a
# popup, where nothing can be captured. It must stay above the empty-state loop,
# which waits for a key.
if [ -n "${CLAUDE_DIFF_DRYRUN:-}" ]; then
    printf '%s\n' "$files"
    exit 0
fi

# Any key re-checks, Esc or q closes: reviewing is when new changes turn up.
while [ -z "$files" ]; do
    ct_empty_state "No changes in ${PWD##*/}." || exit 0
    files="$( . "$CHANGED" )"
done

# The render cache, exported so every preview bash sees it. The prefix carries this
# picker's pid and is swept on exit through the shared trap.
CACHE_DIR="$CLAUDE_STATUS_DIR/diff-cache"
[ -d "$CACHE_DIR" ] || mkdir -p "$CACHE_DIR" 2>/dev/null
CLAUDE_DIFF_CACHE="$CACHE_DIR/$$-"
export CLAUDE_DIFF_CACHE
claude_rm_prefix_on_exit "$CLAUDE_DIFF_CACHE"

# The repo travels to the Enter binding as an environment variable, never as text
# pasted into it: an action string is parsed by fzf and then by a shell, so a quote
# or parenthesis in a path would break one or the other.
CLAUDE_DIFF_REPO="$PWD"
export CLAUDE_DIFF_REPO

# The diff gets more of the popup than the shared 65%. Below the breakpoint fzf hides
# the preview rather than shrinking it, which reads as a blank diff.
DIFF_PREVIEW='right:70%,<100(up:75%),border-left'

# {1} and {2} are bare: fzf already single-quotes them, and double quotes as well
# would hand git a path with the quotes in it, so the preview renders blank.
# {+2} expands to the path of every marked row, or the cursor's row when none is
# marked. claude-editor-open.sh opens them all in one RPC, up to 50.
# --multi belongs to this picker only: the others act on exactly one row.
# ctrl-r also empties the render cache, since what changed (HEAD, say) may not show
# in any file's mtime.
printf '%s\n' "$files" | fzf \
    --with-shell "$CLAUDE_HOOKS_BASH -c" \
    "${CLAUDE_FZF_OPTS[@]}" \
    --ansi \
    --multi \
    --delimiter=$'\t' --with-nth=1.. --nth=2 --tabstop=4 \
    --prompt='changes > ' \
    --header="${PWD##*/} - Tab marks, ctrl-a all, Enter opens - Alt d or Esc closes - $CLAUDE_FZF_KEYHINT" \
    --bind "$(ct_fzf_close_bind alt-d)" \
    --bind 'ctrl-a:toggle-all' \
    --bind "ctrl-r:reload(. '$CHANGED')+execute-silent(rm -f '$CLAUDE_DIFF_CACHE'*)+refresh-preview" \
    --bind "enter:execute-silent('$OPEN' --origin '$ORIGIN' \"\$CLAUDE_DIFF_REPO\" {+2})+abort" \
    --preview ". '$PREVIEW' {1} {2}" \
    --preview-window="$DIFF_PREVIEW" >/dev/null

exit 0
