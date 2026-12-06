#!/opt/homebrew/bin/bash
# Alt /: every binding, grouped NAVIGATION, TOGGLES and MODES. Enter runs the action,
# so the menu stays useful after the keys are learnt.
#
#   claude-menu.sh [origin-pane]
#
# The table below is the menu's one source of truth. Keep it in step with
# tmux/tmux.conf: pickers-test.sh checks every `tmux` payload is a real tmux command
# and every script payload exists. A popup is not a pane and never takes focus, so a
# `tmux` payload acts on the pane you were on.

set -u
. "${BASH_SOURCE[0]%/*/*}/lib/claude-lib.sh"
HOOKS="${BASH_SOURCE[0]%/*/*}"
ORIGIN="${1:-}"
TAB=$'\t'

# kind | payload | group | keys | label
#   tmux -> ctmux <payload>
#   pick -> run that script here, in this popup (it draws, so it needs this tty)
#   hook -> run <script> <args> and close (it draws nothing)
#
# Read with `read -d ''` rather than `cat`, which would be a process. read returns
# non-zero at end of input after assigning everything, so its status is ignored.
entries() {
    local t=""
    IFS= read -r -d '' t <<'TABLE'
pick|pickers/claude-switcher.sh|NAVIGATION|Alt a|jump to a Claude instance
pick|pickers/claude-launcher.sh|NAVIGATION|Alt s|start Claude in a repo
tmux|next-window|NAVIGATION|Alt Space Tab|next window (Alt l crosses only past the last pane)
tmux|previous-window|NAVIGATION|Alt Space [|previous window (Alt h crosses only past the first pane)
tmux|last-pane|NAVIGATION|Alt Space ;|back to the previous pane
tmux|last-window|NAVIGATION|Alt Space '|back to the previous window
pick|review/claude-diff-picker.sh|TOGGLES|Alt d|review changed files (press again to close)
pick|artifacts/claude-artifact-toggle.sh|TOGGLES|Alt v|view HTML/SVG artifact in Live-DOM (or focus viewer)
pick|artifacts/claude-artifact-picker.sh|TOGGLES|Alt V|pick an HTML/SVG artifact (repo files & chat blocks)
pick|editor/claude-editor-toggle.sh|TOGGLES|Alt e|editor: this window's own, beside the conversation / back
hook|editor/claude-divider.sh right|TOGGLES|Alt .|centre line right -- Claude gains, the editor gives
hook|editor/claude-divider.sh left|TOGGLES|Alt ,|centre line left -- the editor gains, Claude gives
tmux|resize-pane -Z|TOGGLES|Alt Space z|zoom this pane
tmux|set -g mouse|TOGGLES|-|mouse mode
tmux|copy-mode|MODES|Alt Space s|scroll / copy mode
tmux|switch-client -T resize|MODES|Alt Space n|resize mode
tmux|command-prompt|MODES|Alt Space :|tmux command prompt
tmux|detach-client|MODES|Alt Space d|detach from the session
TABLE
    printf '%s' "$t"
}

rows=$(
    entries | while IFS='|' read -r kind payload group keys label; do
        [ -n "$kind" ] || continue
        printf '%s%s%s%s%-11s %-14s %s\n' "$kind" "$TAB" "$payload" "$TAB" "$group" "$keys" "$label"
    done
)

# --no-preview comes last so it overrides the shared preview options.
sel=$(printf '%s\n' "$rows" | fzf \
    --with-shell "$CLAUDE_HOOKS_BASH -c" \
    "${CLAUDE_FZF_OPTS[@]}" \
    --delimiter="$TAB" --with-nth=3.. \
    --prompt='actions > ' \
    --header='Enter runs it - Esc closes - j/k moves, i filters' \
    --no-preview) || exit 0

[ -n "$sel" ] || exit 0
kind="${sel%%"$TAB"*}"
payload="${sel#*"$TAB"}"; payload="${payload%%"$TAB"*}"

case "$kind" in
    tmux)
        # Unquoted on purpose: the payload is a command plus its flags.
        # shellcheck disable=SC2086
        ctmux $payload >/dev/null 2>&1 ;;
    pick)
        # Drawn here, in this popup's tty. exec, so it takes the popup over.
        [ -x "$HOOKS/$payload" ] && exec "$HOOKS/$payload" "$ORIGIN" ;;
    hook)
        # Deliberate word splitting: the payload is a script name and its arguments.
        # shellcheck disable=SC2086
        set -- $payload
        script="$1"; shift
        [ -x "$HOOKS/$script" ] && "$HOOKS/$script" "$@" >/dev/null 2>&1 ;;
esac
exit 0
