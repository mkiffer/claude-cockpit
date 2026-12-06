#!/opt/homebrew/bin/bash
# Artifact picker inside the popup: lists HTML/SVG files in the repo and fenced
# ```html / ```svg blocks from the active Claude transcript, with a delta preview.
#
#   claude-artifact-picker.sh [pane_id]

set -u
. "${BASH_SOURCE[0]%/*/*}/lib/claude-resolve-pane.sh"
. "${BASH_SOURCE[0]%/*}/claude-artifact-list.sh"
HOOKS="${BASH_SOURCE[0]%/*/*}"

LIST="$HOOKS/artifacts/claude-artifact-list.sh"
PREVIEW="$HOOKS/artifacts/claude-artifact-preview.sh"
OPEN_VIEW="$HOOKS/artifacts/claude-artifact-open.sh"
OPEN_EDIT="$HOOKS/editor/claude-editor-open.sh"

claude_resolve_pane "${1:-}" || exit 0
ORIGIN="$RESOLVED_PANE"

# If invoked from an editor/tool pane, resolve the conversation pane's session id too.
role=$(ctmux display -p -t "$ORIGIN" '#{@claude-role}')
if [ -n "$role" ] && [ -n "$RESOLVED_WINDOW" ]; then
    while IFS=$'\t' read -r p r; do
        [ -n "$p" ] || continue
        [ -z "$r" ] && { ORIGIN="$p"; break; }
    done < <(ctmux list-panes -t "$RESOLVED_WINDOW" -F "#{pane_id}"$'\t'"#{@claude-role}")
    claude_resolve_pane "$ORIGIN" || exit 0
fi

SID="${SESSION_ID[$ORIGIN]:-}"
PROJECTS_DIR="${CLAUDE_PROJECTS_DIR:-$HOME/.claude/projects}"
TRANSCRIPT=""
if [ -n "$SID" ] && [ -n "$RESOLVED_CWD" ]; then
    cand="$PROJECTS_DIR/${RESOLVED_CWD//[^a-zA-Z0-9]/-}/$SID.jsonl"
    [ -r "$cand" ] && TRANSCRIPT="$cand"
fi

REPO="$RESOLVED_REPO"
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

ARTIFACT_PREVIEW='right:68%,<100(up:72%),border-left'

printf '%s\n' "$rows" | fzf \
    --with-shell "$CLAUDE_HOOKS_BASH -c" \
    "${CLAUDE_FZF_OPTS[@]}" \
    --ansi \
    --multi \
    --delimiter=$'\t' --with-nth=3 --nth=3 --tabstop=4 \
    --prompt='artifacts > ' \
    --header="${REPO_LABEL} - Enter opens Live-DOM, ctrl-e nvim, ctrl-o browser - Alt v or Esc closes - $CLAUDE_FZF_KEYHINT" \
    --bind "$(ct_fzf_close_bind alt-v)" \
    --bind "$(ct_fzf_close_bind alt-V)" \
    --bind 'ctrl-a:toggle-all' \
    --bind "ctrl-r:execute-silent(rm -f \"\$CLAUDE_ARTIFACT_STAMP\")+reload('$LIST' \"\$CLAUDE_ARTIFACT_REPO\" \"\$CLAUDE_ARTIFACT_TRANSCRIPT\" \"\$CLAUDE_ARTIFACT_SID\")+refresh-preview" \
    --bind "enter:execute-silent('$OPEN_VIEW' --origin '$ORIGIN' \"\$CLAUDE_ARTIFACT_REPO\" {+2})+abort" \
    --bind "ctrl-e:execute-silent('$OPEN_EDIT' --origin '$ORIGIN' \"\$CLAUDE_ARTIFACT_REPO\" {+2})+abort" \
    --bind "ctrl-o:execute-silent(/usr/bin/open {+2})+abort" \
    --preview ". '$PREVIEW' {1} {2}" \
    --preview-window="$ARTIFACT_PREVIEW" >/dev/null

exit 0
