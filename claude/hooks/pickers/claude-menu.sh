#!/opt/homebrew/bin/bash
# Alt / -- every binding, grouped NAVIGATION / TOGGLES / MODES, where Enter RUNS
# the action rather than just describing it, so it stays useful as a launcher after
# you have memorised the keys.
#
# The table below is the single source of truth for this menu. Keep it in step with
# tmux/tmux.conf; tests/pickers-test.sh asserts that every `tmux` payload here is a
# command tmux actually has.
#
# THE WINDOWS FOCUS DANCE IS GONE, and it is worth saying why rather than just
# deleting it. There, opening this menu created a PANE, so the menu itself became
# the focused pane -- and the two kinds of row needed opposite handling:
# `zellij` rows had to hand focus back first or "fullscreen this pane" fullscreened
# the menu, while `back` rows had to NOT, or the picker they drew rendered behind a
# keyboard pointing somewhere else. A tmux popup is not a pane and never takes the
# window's focus, so `tmux <payload>` already acts on the pane you were on, and a
# picker drawn here draws in the popup. One rule for both kinds.

set -u
. "${BASH_SOURCE[0]%/*/*}/lib/claude-lib.sh"
HOOKS="${BASH_SOURCE[0]%/*/*}"
ORIGIN="${1:-}"
TAB=$'\t'

# kind | payload | group | keys | label
#   tmux -> ctmux <payload>
#   pick -> run that script here, in this popup (it draws; it needs this tty)
#   hook -> run <script> <args> and close (it draws nothing; the popup is in the way)
#
# `read -d ''` into a variable, not `cat`: cat is a process creation for a fixed
# table. read returns non-zero at end of input having assigned the whole heredoc,
# so the VALUE is checked, not the status.
entries() {
    local t=""
    IFS= read -r -d '' t <<'TABLE'
pick|pickers/claude-switcher.sh|NAVIGATION|Alt a|jump to a Claude instance
pick|pickers/claude-launcher.sh|NAVIGATION|Alt s|start Claude in a repo
tmux|next-window|NAVIGATION|Alt Space Tab|next window (Alt l crosses only past the last pane)
tmux|previous-window|NAVIGATION|Alt Space [|previous window (Alt h crosses only past the first pane)
tmux|last-pane|NAVIGATION|Alt Space ;|back to the previous pane
tmux|last-window|NAVIGATION|Alt Space '|back to the previous window
pick|review/claude-diff.sh|TOGGLES|Alt d|review changed files (press again to close)
pick|editor/claude-edit-toggle.sh|TOGGLES|Alt e|editor: this window's own, beside the conversation / back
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

# --no-preview comes LAST so it wins over the shared preview geometry; the shared
# preview keys are then inert here rather than wrong.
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
        # Drawn HERE, in this popup, which already has a tty. Not built yet in an
        # early phase, so missing is not an error.
        [ -x "$HOOKS/$payload" ] && exec "$HOOKS/$payload" "$ORIGIN" ;;
    hook)
        # Deliberate word splitting: the payload is a script name and its arguments.
        # shellcheck disable=SC2086
        set -- $payload
        script="$1"; shift
        [ -x "$HOOKS/$script" ] && "$HOOKS/$script" "$@" >/dev/null 2>&1 ;;
esac
exit 0
