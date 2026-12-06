#!/opt/homebrew/bin/bash
# Alt v: toggle or open the Live-DOM artifact viewer for this window's conversation.
#
#   claude-artifact-toggle.sh [pane_id]       run by `bind -n M-v run-shell -b`
#
#   viewer already open on this repo  -> focus the Live-DOM viewer (Alt v inside the
#                                        viewer returns focus to iTerm2)
#   1 artifact found                  -> open it straight into the Live-DOM viewer
#   0 or >1 artifacts found           -> open the artifact picker popup (Alt V always
#                                        opens the picker directly)

set -u
. "${BASH_SOURCE[0]%/*/*}/lib/claude-resolve-pane.sh"
. "${BASH_SOURCE[0]%/*}/claude-artifact-list.sh"
. "${BASH_SOURCE[0]%/*}/claude-artifact-open.sh"
HOOKS="${BASH_SOURCE[0]%/*/*}"

claude_resolve_pane "${1:-}" || exit 0
pane="$RESOLVED_PANE"

role=$(ctmux display -p -t "$pane" '#{@claude-role}')
if [ -n "$role" ] && [ -n "$RESOLVED_WINDOW" ]; then
    while IFS=$'\t' read -r p r; do
        [ -n "$p" ] || continue
        [ -z "$r" ] && { pane="$p"; break; }
    done < <(ctmux list-panes -t "$RESOLVED_WINDOW" -F "#{pane_id}"$'\t'"#{@claude-role}")
    claude_resolve_pane "$pane" || exit 0
fi

claude_webview_sock
sock="$WEBVIEW_SOCK"
bin="${CLAUDE_WEBVIEW_BIN:-$CLAUDE_STATUS_DIR/bin/claude-webview}"

if [ -S "$sock" ] && [ -x "$bin" ]; then
    state_json=$("$CLAUDE_TIMEOUT" 2 "$bin" --send "$sock" STATE 2>/dev/null)
    if [ -n "$state_json" ] && "$CLAUDE_TIMEOUT" 2 "$CLAUDE_JQ" -e \
        --arg r "$RESOLVED_REPO" '.count > 0 and .repo == $r' >/dev/null 2>&1 <<< "$state_json"; then
        "$CLAUDE_TIMEOUT" 2 "$bin" --send "$sock" FOCUS >/dev/null 2>&1
        exit 0
    fi
fi

sid="${SESSION_ID[$pane]:-}"
projects_dir="${CLAUDE_PROJECTS_DIR:-$HOME/.claude/projects}"
transcript=""
if [ -n "$sid" ] && [ -n "$RESOLVED_CWD" ]; then
    cand="$projects_dir/${RESOLVED_CWD//[^a-zA-Z0-9]/-}/$sid.jsonl"
    [ -r "$cand" ] && transcript="$cand"
fi

mapfile -t rows < <(claude_artifact_list "$RESOLVED_REPO" "$transcript" "$sid")

if [ "${#rows[@]}" -eq 1 ]; then
    rest="${rows[0]#*$'\t'}"
    only_path="${rest%%$'\t'*}"
    if [ -n "$only_path" ]; then
        claude_artifact_open --origin "$pane" "$RESOLVED_REPO" "$only_path"
        exit 0
    fi
fi

if [ -t 1 ]; then
    exec "$HOOKS/artifacts/claude-artifact-picker.sh" "$pane"
fi
exec "$HOOKS/artifacts/claude-artifact-popup.sh" "$pane"
