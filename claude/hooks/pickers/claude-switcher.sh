#!/opt/homebrew/bin/bash
# Alt a -- fzf list of every live Claude instance, with a live preview of its
# screen. Enter jumps to that pane and the picker closes.
#
#   claude-switcher.sh [origin-pane]
#
# Runs inside a tmux display-popup, which is MODAL: while it is open no tmux
# binding fires, so a second Alt a cannot be caught by tmux. That is why the
# "press it again to close" behaviour lives INSIDE fzf, as the
# binding ct_fzf_close_bind builds (claude-theme.sh), which also ignores key repeat.
#
# IT EXITS AFTER ACTING rather than looping. On the Windows machine a looping
# chooser was fine while it was a tiled split -- it visibly held the space it took
# -- and became wrong when it turned into a float, because floating visibility
# there is per-tab state that survives leaving the tab. A tmux popup is modal and
# exits, so the reasoning changes but the shape does not: surveying the fleet is one
# Alt a per jump.

set -u
. "${BASH_SOURCE[0]%/*/*}/lib/claude-lib.sh"
HOOKS="${BASH_SOURCE[0]%/*/*}"
ORIGIN="${1:-}"

# EVERY PICKER'S PREVIEW RUNS IN $SHELL -c, AND $SHELL HERE IS ZSH. The previews
# source bash scripts that use arrays and [[ =~ ]]. --with-shell points fzf at bash
# 5 by absolute path. fzf SPLITS THIS ON WHITESPACE, so the path must not contain a
# space -- /opt/homebrew/bin/bash does not.
WITH_SHELL="$CLAUDE_HOOKS_BASH -c"

rows_cmd="$HOOKS/fleet/claude-instance-rows.sh"

while :; do
    # Phase one: rows from the state files alone, no capture at all.
    rows=$("$rows_cmd" --switcher --no-scrape 2>/dev/null)

    if [ -z "$rows" ]; then
        # Any key refreshes, Esc or q closes -- the one empty-state contract, shared
        # with the launcher and the review picker. It waits for a KEY with no
        # timeout: a timeout here would make an idle picker re-run discovery every
        # few seconds for as long as it sat there, which is a poll loop in a
        # long-lived pane, which is rule 5.
        ct_empty_state "No Claude instances." || exit 0
        continue
    fi

    # Phase two: start:reload re-runs the rows WITH the screen capture, so ● arrives
    # a beat after the list rather than holding it up.
    #
    # The preview is a BREAKPOINT layout, not a fixed position: below its minimum
    # width fzf HIDES the preview rather than shrinking it, and the list still
    # renders -- so it reads as "the preview is blank" when it was never drawn.
    sel=$(printf '%s\n' "$rows" | fzf \
        --with-shell "$WITH_SHELL" \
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

    # A PANE ID IS A VALID WINDOW TARGET, so the first call switches window and the
    # second focuses the pane inside it. Selecting a pane in a zoomed window unzooms
    # it, which is what Alt e's return trip relies on.
    ctmux select-window -t "$pane"
    ctmux select-pane -t "$pane"
    exit 0
done
