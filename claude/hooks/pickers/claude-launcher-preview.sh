#!/opt/homebrew/bin/bash
# fzf preview for claude-launcher.sh.   usage: claude-launcher-preview.sh <kind> <payload>
#
# fzf already starts one bash per cursor move (--with-shell), and this is run as a
# command inside it. Kept to one git call per row where it can be.

kind="${1:-}"; payload="${2:-}"
TM=/opt/homebrew/bin/tmux

case "$kind" in
    focus)
        "$TM" capture-pane -e -p -t "$payload" 2>/dev/null
        ;;
    resume)
        repo="${payload%%|*}"; sid="${payload#*|}"
        printf '\033[1;36m%s\033[0m  \033[2msession %s\033[0m\n\n' "${repo##*/}" "$sid"
        git -C "$repo" -c color.ui=always status -sb 2>/dev/null | head -20
        ;;
    new)
        printf '\033[1;36m%s\033[0m  \033[2m%s\033[0m\n\n' "${payload##*/}" "$payload"
        git -C "$payload" -c color.ui=always status -sb 2>/dev/null | head -15
        printf '\n\033[2m-- recent --\033[0m\n'
        git -C "$payload" -c color.ui=always log --oneline -8 2>/dev/null
        ;;
    family)
        printf '\033[1;36m%s\033[0m  \033[2m%s\033[0m\n' "${payload##*/}" "$payload"
        printf '\033[2mEnter lists the conversations for this repo and every worktree under it.\033[0m\n\n'
        git -C "$payload" -c color.ui=always status -sb 2>/dev/null | head -12
        # The same glob claude-repos.sh uses, NOT `git worktree list`: this runs on
        # every cursor move and that would be a process each time.
        hdr=""
        for d in "$payload/${CLAUDE_WORKTREE_SUBDIR:-.claude/worktrees}"/*/; do
            d="${d%/}"
            [ -e "$d/.git" ] || continue          # -e: a worktree's .git is a FILE
            [ -n "$hdr" ] || { printf '\n\033[2m-- worktrees --\033[0m\n'; hdr=1; }
            printf '  %s\n' "${d##*/}"
        done
        ;;
    back)
        printf '\033[2mBack to the repo list.\033[0m\n'
        ;;
esac
