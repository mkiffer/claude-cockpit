#!/usr/bin/env bash
# Create the symlinks that put this repo live. Idempotent, and it REFUSES to
# clobber anything that is not already one of our links -- a real file at a target
# is your config, and losing it silently is not a thing an installer gets to do.
#
# On the Mac the REPO IS THE SOURCE OF TRUTH and the live paths are links into it.
# That reverses the Windows model, where symlinks need admin so the repo was a
# mirror a sync script copied into. There is no sync script here. Edit the repo.
#
# bash 3.2 safe, for the same reason preflight is: it has to be able to run before
# `brew install bash` has.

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
# Every script here targets bash 5 and names it by ABSOLUTE PATH in its shebang,
# because hooks and tmux `#()` commands do not reliably inherit an interactive
# shell's PATH. So the prefix baked into the shebangs has to be the real one --
# Apple Silicon is /opt/homebrew, Intel is /usr/local.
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
# src-in-repo  ->  live path. A target whose source does not exist yet is skipped,
# so this is runnable at every phase rather than only at the end.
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
# tmux.conf goes to the XDG PATH, NOT ~/.tmux.conf. Measured on tmux 3.5a: with
# both present the XDG one wins, so linking ~/.tmux.conf on a machine that already
# has ~/.config/tmux/tmux.conf is a silent no-op.
mkdir -p ~/.config/tmux
link tmux/tmux.conf                ~/.config/tmux/tmux.conf
# nvim/ IS DELIBERATELY NOT LINKED, and after Phase 3 that is a decision rather than
# a gap. The repo's nvim/ holds one file -- lua/claude/init.lua, the RPC entry point --
# and claude-edit.sh INJECTS it with `--cmd "lua package.preload['claude'] = ..."`
# rather than finding it on the runtimepath, so the editor works with whatever config
# is live. ~/.config/nvim here is the user's own NvChad; linking a two-file tree over
# it, or into place on a machine that has no config at all, would replace a working
# editor with a bare one. The LazyVim tree of Phase 5 is a separate decision.
link claude/hooks                  ~/.claude/hooks
link claude/statusline-command.sh  ~/.claude/statusline-command.sh
link claude/themes                 ~/.claude/themes
link claude/settings.json          ~/.claude/settings.json
# The window manager. Directories, not files: yabai and skhd each look for their
# config inside ~/.config/<name>/, and neither existed before this repo.
link yabai                         ~/.config/yabai
link skhd                          ~/.config/skhd
link sketchybar                    ~/.config/sketchybar
link borders                       ~/.config/borders
# btop: the THEMES directory only. btop.conf is btop's own file -- it rewrites it
# on every exit, so a link would have btop writing into the repo.
mkdir -p ~/.config/btop
link btop/themes                    ~/.config/btop/themes

printf '\n  Then: bash tests/preflight.sh\n\n'
