#!/opt/homebrew/bin/bash
# One row per changed file in the current directory's repo: "XY<TAB>path", tracked
# modifications first, then untracked. Nothing else -- the caller decides how to
# render it.
#
#   . claude-changed-files.sh [repo]
#
# IT IS ITS OWN SCRIPT SO THAT THE LIST IS A COMMAND, not a pipeline. fzf's
# reload(...) takes a command string and SCANS ITS ARGUMENTS FOR {} PLACEHOLDERS, so
# an inline `{ ...; ...; }` group would be read as a field expression, and a `( ... )`
# subshell collides with reload's own parentheses. One word has neither problem.
#
# ---------------------------------------------------------------------------------
# ONE git CALL. `git status --porcelain` answers both halves -- tracked and untracked
# -- where `git diff --name-only HEAD` plus `git ls-files --others` piped through
# `awk NF | sort -u` was four processes. It runs on Alt d, on ctrl-r, and again after
# every Enter, so it is worth the care.
#
# -uall lists untracked files INDIVIDUALLY rather than collapsing them to a
# directory, and that is the half that matters: `git diff HEAD` cannot see an
# untracked file at all, which is how a whole added file went missing from the review
# panel on the Windows machine.
#
# --no-renames so a rename comes back as the delete and the add, which is what the
# preview can actually render.
#
# -z IS NOT OPTIONAL, AND IT IS THE TRAP. `git status --porcelain` QUOTES any path
# containing a space, because its own format is space-delimited -- so a file called
# `#36304 - Verifier _ Detect flatline doppler values.pdf` comes back wrapped in
# literal double quotes, and those quotes reach `git diff -- <path>` and
# claude-open.sh as real characters. That made every preview render blank on the
# Windows machine. -z emits NUL-separated, UNQUOTED paths.
#
# ORDER: git reports tracked changes first, then untracked, each sorted. No `sort -u`
# -- a path cannot appear twice, because a file with both index and worktree changes
# is ONE row with a two-letter status.
#
# THE STATUS TRAVELS WITH THE PATH. The preview used to learn whether a file was
# untracked by running `git diff HEAD` first and testing whether anything came back
# -- a command substitution on every cursor move -- when git had already said so
# here. claude-diff.sh hands {1} and {2} to the preview and it picks the right git
# command directly.

# SOURCED by claude-diff.sh and by its fzf reloads (one bash rather than two), so the
# argument is "${1:-}": sourced into a shell running under `set -u`, a bare $1 with
# no argument is fatal.
[ -n "${1:-}" ] && { cd "$1" 2>/dev/null || exit 0; }

# Each record is "XY <path>" terminated by a NUL, so `read -d ''` consumes exactly
# one. `!!` rows only appear with --ignored, which is not passed, but the guard is
# free.
#
# KNOWN LIMIT: A NEWLINE INSIDE A FILENAME. -z hands it over intact, and this prints
# one row per file terminated by a newline, so such a path becomes two rows and
# neither is openable. Closing it means NUL-separated rows and `fzf --read0`
# everywhere, for a filename nobody creates on purpose; the failure is two junk rows
# in the picker, not a wrong file opened. Written down rather than fixed.
git status --porcelain=v1 -uall --no-renames -z 2>/dev/null | while IFS= read -r -d '' line; do
    case "$line" in
        ''|'!!'*) continue ;;
    esac
    printf '%s\t%s\n' "${line:0:2}" "${line:3}"
done
