#!/opt/homebrew/bin/bash
# The launcher's fzf preview for one row.
#
#   claude-launcher-preview.sh <kind> <payload>
#
# fzf already starts a bash per cursor move, so this sources nothing and makes at
# most a couple of git calls, each with a timeout.

kind="${1:-}"; payload="${2:-}"
TMUX_BIN=/opt/homebrew/bin/tmux
TIMEOUT=/opt/homebrew/bin/gtimeout

git_in() { "$TIMEOUT" 3 git -C "$@" 2>/dev/null; }    # REPO ARGS...

case "$kind" in
    focus)
        "$TIMEOUT" 3 "$TMUX_BIN" capture-pane -e -p -t "$payload" 2>/dev/null
        ;;
    resume)
        repo="${payload%%|*}"; sid="${payload#*|}"
        printf '\033[1;36m%s\033[0m  \033[2msession %s\033[0m\n\n' "${repo##*/}" "$sid"
        git_in "$repo" -c color.ui=always status -sb | head -20
        ;;
    new)
        printf '\033[1;36m%s\033[0m  \033[2m%s\033[0m\n\n' "${payload##*/}" "$payload"
        git_in "$payload" -c color.ui=always status -sb | head -15
        printf '\n\033[2m-- recent --\033[0m\n'
        git_in "$payload" -c color.ui=always log --oneline -8
        ;;
    family)
        printf '\033[1;36m%s\033[0m  \033[2m%s\033[0m\n' "${payload##*/}" "$payload"
        printf '\033[2mEnter lists the conversations for this repo and every worktree under it.\033[0m\n\n'
        git_in "$payload" -c color.ui=always status -sb | head -12
        # The same glob claude-repos.sh uses: `git worktree list` would be a process
        # per cursor move.
        header_shown=""
        for d in "$payload/${CLAUDE_WORKTREE_SUBDIR:-.claude/worktrees}"/*/; do
            d="${d%/}"
            [ -e "$d/.git" ] || continue          # -e: a worktree's .git is a file
            [ -n "$header_shown" ] || { printf '\n\033[2m-- worktrees --\033[0m\n'; header_shown=1; }
            printf '  %s\n' "${d##*/}"
        done
        ;;
    back)
        printf '\033[2mBack to the repo list.\033[0m\n'
        ;;
esac
