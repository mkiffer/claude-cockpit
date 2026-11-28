#!/usr/bin/env bash
# Create the symlinks that put the desktop half of this repo live: yabai, skhd,
# sketchybar, borders and btop's themes. Idempotent, and it REFUSES to clobber
# anything that is not already one of our links -- a real file at a target is your
# config, and losing it silently is not a thing an installer gets to do.
#
# The same semantics as install.sh, which links the cockpit half. The repo is the
# source of truth and the live paths are links into it; there is no sync script.
#
# It does NOT create skhd/local.skhdrc or yabai/local.yabairc. Measured from skhd
# 0.3.9's parse.c: a missing `.load` file costs one warning in skhd's log and nothing
# else, and yabairc sources its file only if it is readable (DESKTOP-README decision
# 28). It says when one is absent, because those are the keys for this Mac's own apps.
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

printf '\n\033[1mdesktop install\033[0m\n'
printf '  repo         %s\n' "$REPO"
printf '  brew prefix  %s\n' "$BREW_PREFIX"

# --- prerequisites --------------------------------------------------------------
# yabairc, sketchybarrc, bordersrc and every helper script name bash 5 by ABSOLUTE
# PATH in their shebangs, because launchd starts them with a bare environment. So
# the prefix baked into the shebangs has to be the real one -- Apple Silicon is
# /opt/homebrew, Intel is /usr/local.
if [ ! -x "$BREW_BASH" ]; then
    stop "MISSING" "no bash at $BREW_BASH -- run: brew install bash"
    printf '\n  Nothing installed.\n\n'
    exit 1
fi
shebang=$(head -1 "$REPO/lib/desk-lib.sh")
if [ "$shebang" != "#!$BREW_BASH" ]; then
    stop "MISMATCH" "shebangs say '${shebang#\#!}' but brew bash is at $BREW_BASH"
    note "Retarget them before installing:"
    note "  grep -rl '^#!.*/bin/bash' $REPO --include='*.sh' | xargs perl -pi -e 's{^#!.*/bin/bash}{#!$BREW_BASH}'"
    printf '\n  Nothing installed.\n\n'
    exit 1
fi

mkdir -p ~/.config

# --- links ----------------------------------------------------------------------
# src-in-repo  ->  live path. A target whose source does not exist is skipped.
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
        note "           mv '$dst' '$dst.pre-desktop'"
        return
    fi

    ln -s "$src" "$dst"; did "linked  " "$dst"
}

printf '\n'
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

# --- this Mac's own app keys ----------------------------------------------------
# Gitignored, so a fresh clone has neither. Nothing breaks without them; the keys
# they hold are simply absent.
printf '\n'
for f in skhd/local.skhdrc yabai/local.yabairc; do
    if [ ! -e "$REPO/$f" ]; then
        warn "no local" "$f -- this Mac's own app keys and rules are not set"
        note "         To add some: cp '$REPO/$f.example' '$REPO/$f' and edit it."
    fi
done

printf '\n  Then: bash tests/desktop-preflight.sh\n\n'
