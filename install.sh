#!/usr/bin/env bash
# Creates the symlinks that put this repo live. Idempotent, and it refuses to replace
# anything that is not already one of its links: a real file at a target is your
# config.
#
# The repo is the source of truth and the live paths are links into it, so there is
# no sync step: edit the repo.
#
# bash 3.2 safe, like preflight, because it must run before `brew install bash` has.

set -u
REPO=$(cd "$(dirname "$0")" && pwd)
FORCE=0
[ "${1:-}" = "--force" ] && FORCE=1

BREW_PREFIX=$(brew --prefix 2>/dev/null || echo /opt/homebrew)
BREW_BASH="$BREW_PREFIX/bin/bash"

note() { printf '  %s\n' "$1"; }
did()  { printf '  \033[32m%s\033[0m %s\n' "$1" "$2"; }
warn() { printf '  \033[33m%s\033[0m %s\n' "$1" "$2"; }
stop() { printf '  \033[31m%s\033[0m %s\n' "$1" "$2"; }

printf '\n\033[1mclaude-cockpit install\033[0m\n'
printf '  repo         %s\n' "$REPO"
printf '  brew prefix  %s\n' "$BREW_PREFIX"

# --- prerequisites --------------------------------------------------------------
# Every shebang names bash 5 by absolute path, because hooks and tmux `#()` commands
# do not reliably inherit a PATH. So that prefix must be this machine's brew prefix.
if [ ! -x "$BREW_BASH" ]; then
    stop "MISSING" "no bash at $BREW_BASH -- run: brew install bash"
    printf '\n  Nothing installed.\n\n'
    exit 1
fi
shebang=$(head -1 "$REPO/claude/hooks/lib/claude-theme.sh")
if [ "$shebang" != "#!$BREW_BASH" ]; then
    stop "MISMATCH" "shebangs say '${shebang#\#!}' but brew bash is at $BREW_BASH"
    note "Retarget them before installing:"
    note "  grep -rl '^#!.*/bin/bash' $REPO --include='*.sh' | xargs perl -pi -e 's{^#!.*/bin/bash}{#!$BREW_BASH}'"
    printf '\n  Nothing installed.\n\n'
    exit 1
fi

mkdir -p ~/.claude/status ~/.config

# --- links ----------------------------------------------------------------------
# link SRC_IN_REPO LIVE_PATH. A missing source is skipped.
link() {
    src="$REPO/$1"; dst="$2"
    if [ ! -e "$src" ]; then note "skip     $2  (not built yet)"; return; fi

    if [ -L "$dst" ]; then
        cur=$(readlink "$dst")
        if [ "$cur" = "$src" ]; then did "ok      " "$dst"; return; fi
        if [ "$FORCE" -eq 0 ]; then
            stop "LINKED  " "$dst -> $cur"
            note "         not ours. Re-run with --force to repoint it."
            return
        fi
        ln -sfn "$src" "$dst"; did "repointed" "$dst"; return
    fi

    if [ -e "$dst" ]; then
        stop "EXISTS  " "$dst is a real file or directory, not a link"
        note "         Move it aside yourself, then re-run:"
        note "           mv '$dst' '$dst.pre-cockpit'"
        return
    fi

    ln -s "$src" "$dst"; did "linked  " "$dst"
}

printf '\n'
# The XDG path, not ~/.tmux.conf: with both present the XDG one wins.
mkdir -p ~/.config/tmux
link tmux/tmux.conf                ~/.config/tmux/tmux.conf
# nvim/ is deliberately not linked: ~/.config/nvim is the user's own config.
# claude-editor-pane.sh injects nvim/lua/claude/init.lua with --cmd package.preload,
# so the editor works with whatever config is live (CLAUDE.md).
link claude/hooks                  ~/.claude/hooks
link claude/statusline-command.sh  ~/.claude/statusline-command.sh
link claude/themes                 ~/.claude/themes
link claude/settings.json          ~/.claude/settings.json
# The desktop (yabai, skhd, sketchybar, borders, btop) is linked by the
# mac-desktop-dotfiles repo's own install.sh.

printf '\n  Then: bash tests/preflight.sh\n\n'
