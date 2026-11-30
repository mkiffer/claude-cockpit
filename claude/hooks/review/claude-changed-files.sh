#!/opt/homebrew/bin/bash
# One row per changed file in the current directory's repo, `XY<TAB>path`: tracked
# changes first, then untracked, as git orders them.
#
#   . claude-changed-files.sh [repo]
#
# Its own file so that fzf's reload(...) gets one word: fzf scans reload's argument
# for {} placeholders, and an inline group or subshell would collide with them.
#
# One git call answers both halves:
#   -uall          list each untracked file, not just its directory (git diff HEAD
#                  cannot see untracked files at all);
#   --no-renames   a rename arrives as the delete plus the add, which the preview renders;
#   -z             paths unquoted. Without it a path with a space comes back wrapped in
#                  literal quotes, and every later `git diff -- <path>` misses.
# The status travels with the path, so the preview picks the right git command
# without asking git again.
#
# Known limit: a newline inside a filename becomes two unopenable rows. Fixing it
# needs NUL-separated rows and `fzf --read0` throughout.

# Sourced into scripts running under `set -u`, so the argument is "${1:-}".
[ -n "${1:-}" ] && { cd "$1" 2>/dev/null || exit 0; }

git status --porcelain=v1 -uall --no-renames -z 2>/dev/null | while IFS= read -r -d '' line; do
    case "$line" in
        ''|'!!'*) continue ;;
    esac
    printf '%s\t%s\n' "${line:0:2}" "${line:3}"
done
