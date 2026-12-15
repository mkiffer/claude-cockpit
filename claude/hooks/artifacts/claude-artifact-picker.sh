#!/opt/homebrew/bin/bash
# Artifact picker inside the popup: lists HTML/SVG files in the repo, pages published
# or archived for it, and fenced ```html / ```svg blocks from the active Claude
# transcript, one title per row and no preview (decision 42).
#
#   claude-artifact-picker.sh [pane_id]

set -u
. "${BASH_SOURCE[0]%/*/*}/lib/claude-resolve-pane.sh"
. "${BASH_SOURCE[0]%/*}/claude-artifact-list.sh"
HOOKS="${BASH_SOURCE[0]%/*/*}"

LIST="$HOOKS/artifacts/claude-artifact-list.sh"
OPEN_VIEW="$HOOKS/artifacts/claude-artifact-open.sh"
OPEN_EDIT="$HOOKS/editor/claude-editor-open.sh"

claude_artifact_context "${1:-}" || exit 0
ORIGIN="$ART_PANE"
SID="$ART_SID"
TRANSCRIPT="$ART_TRANSCRIPT"
REPO="$ART_REPO"
[ -n "$REPO" ] && cd "$REPO" 2>/dev/null

rows=$(claude_artifact_list "$REPO" "$TRANSCRIPT" "$SID")

# CLAUDE_ARTIFACT_DRYRUN=1 prints the rows and exits, for tests.
if [ -n "${CLAUDE_ARTIFACT_DRYRUN:-}" ]; then
    [ -n "$rows" ] && printf '%s\n' "$rows"
    exit 0
fi

REPO_LABEL="${REPO##*/}"
[ -n "$REPO_LABEL" ] || REPO_LABEL="this session"

while [ -z "$rows" ]; do
    ct_empty_state "No HTML or SVG artifacts in ${REPO_LABEL}." || exit 0
    rows=$(claude_artifact_list "$REPO" "$TRANSCRIPT" "$SID")
done

CLAUDE_ARTIFACT_REPO="$REPO"
CLAUDE_ARTIFACT_TRANSCRIPT="$TRANSCRIPT"
CLAUDE_ARTIFACT_SID="${SID:-session}"
CLAUDE_ARTIFACT_STAMP="$CLAUDE_STATUS_DIR/artifacts/${CLAUDE_ARTIFACT_SID//[^a-zA-Z0-9_-]/_}/.stamp"
export CLAUDE_ARTIFACT_REPO CLAUDE_ARTIFACT_TRANSCRIPT CLAUDE_ARTIFACT_SID CLAUDE_ARTIFACT_STAMP

printf '%s\n' "$rows" | fzf \
    --with-shell "$CLAUDE_HOOKS_BASH -c" \
    "${CLAUDE_FZF_OPTS[@]}" \
    --ansi \
    --multi \
    --delimiter=$'\t' --with-nth=3 --nth=3 --tabstop=4 \
    --prompt="${REPO_LABEL} > " \
    --header="$CLAUDE_ARTIFACT_HEADER" \
    --bind "$(ct_fzf_close_bind alt-v)" \
    --bind "$(ct_fzf_close_bind alt-V)" \
    --bind 'ctrl-a:toggle-all' \
    --bind "ctrl-r:execute-silent(rm -f \"\$CLAUDE_ARTIFACT_STAMP\")+reload('$LIST' \"\$CLAUDE_ARTIFACT_REPO\" \"\$CLAUDE_ARTIFACT_TRANSCRIPT\" \"\$CLAUDE_ARTIFACT_SID\")" \
    --bind "enter:execute-silent('$OPEN_VIEW' --origin '$ORIGIN' \"\$CLAUDE_ARTIFACT_REPO\" {+2})+abort" \
    --bind "ctrl-e:execute-silent('$OPEN_EDIT' --origin '$ORIGIN' \"\$CLAUDE_ARTIFACT_REPO\" {+2})+abort" \
    --bind "ctrl-o:execute-silent(/usr/bin/open {+2})+abort" >/dev/null

exit 0
