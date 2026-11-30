#!/opt/homebrew/bin/bash
# Alt a: every live Claude instance, with a live preview of its screen. Enter jumps
# to that pane and the picker exits.
#
#   claude-switcher.sh [origin-pane]
#
# A popup is modal, so "press Alt a again to close" is an fzf binding built by
# ct_fzf_close_bind (claude-theme.sh), not a tmux one.

set -u
. "${BASH_SOURCE[0]%/*/*}/lib/claude-lib.sh"
HOOKS="${BASH_SOURCE[0]%/*/*}"

rows_cmd="$HOOKS/sessions/claude-instance-rows.sh"

while :; do
    # First draw from the state files alone; the reload binding adds the screen scrape.
    rows=$("$rows_cmd" --switcher --no-scrape 2>/dev/null)

    if [ -z "$rows" ]; then
        # Waits for a key with no timeout: a timed retry would be a poll loop for as
        # long as the popup sat open.
        ct_empty_state "No Claude instances." || exit 0
        continue
    fi

    # --with-shell: previews run in $SHELL, which is zsh; fzf splits this on spaces,
    # so the bash path must have none.
    sel=$(printf '%s\n' "$rows" | fzf \
        --with-shell "$CLAUDE_HOOKS_BASH -c" \
        "${CLAUDE_FZF_OPTS[@]}" \
        --ansi --delimiter=$'\t' --with-nth=2.. --prompt='claude > ' \
        --header="Enter jumps - Esc closes - $CLAUDE_FZF_KEYHINT" \
        --bind "start:reload($rows_cmd --switcher)" \
        --bind "ctrl-r:reload($rows_cmd --switcher)+refresh-preview" \
        --bind "$(ct_fzf_close_bind alt-a)" \
        --preview "$CLAUDE_TMUX capture-pane -e -p -t {1}" \
        --preview-window="$CLAUDE_FZF_PREVIEW") || exit 0

    [ -n "$sel" ] || exit 0
    pane="${sel%%$'\t'*}"
    [ -n "$pane" ] || exit 0

    # A pane id is a valid window target: switch window, then focus the pane.
    ctmux select-window -t "$pane"
    ctmux select-pane -t "$pane"
    exit 0
done
