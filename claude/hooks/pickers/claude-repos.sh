#!/opt/homebrew/bin/bash
# Every git checkout the launcher offers, one per line:  <name><TAB><path><TAB><owner>
#
# <owner> is EMPTY for a real repo and the OWNING REPO'S PATH for a git worktree.
# The launcher uses that third column to keep worktrees out of NEW -- you start new
# work in a repo, not in a scratch checkout -- while still reaching their
# conversation history for RESUME.
#
# WHY THAT MATTERS: Claude Code keys its session list by CWD, so a session started
# in a worktree lives in its own ~/.claude/projects/<encoded-cwd> directory and
# `claude --resume` run from the main repo never lists it. On the Windows machine
# that read as a lost conversation.
#
# TWO GUARDS HID WORKTREES THERE, either of which was enough on its own, and both
# are avoided here:
#   1. the root glob is <root>/*/ and a worktree sits a level deeper;
#   2. the test was [ -d "$path/.git" ] -- and INSIDE A WORKTREE .git IS A FILE
#      holding "gitdir: ...", so even one the glob reached was dropped.
# The test below is -e.
#
# A GLOB, NOT `git worktree list`: that would be one process per repo on every
# Alt s, a dozen of them before a single row existed.
#
# SOURCED by claude-launcher.sh inside a process substitution, and runnable on its
# own. No `exit`, for the first reason.

roots="${CLAUDE_REPO_ROOTS:-$HOME/projects}"
wt_sub="${CLAUDE_WORKTREE_SUBDIR:-.claude/worktrees}"

EMITTED=""
emit() {
    local path="$1" owner="${2-}"
    EMITTED=""
    [ -e "$path/.git" ] || return 0          # -e, not -d: see the header
    printf '%s\t%s\t%s\n' "${path##*/}" "$path" "$owner"
    EMITTED="$path"
}

emit_family() {
    local repo d
    emit "$1"
    repo="$EMITTED"
    [ -n "$repo" ] || return 0
    # ONE -d before the glob. Most repos have never had a worktree, and expanding a
    # glob against a directory that does not exist is still a filesystem round trip.
    [ -d "$repo/$wt_sub" ] || return 0
    for d in "$repo/$wt_sub"/*/; do
        [ -d "$d" ] && emit "${d%/}" "$repo"
    done
}

IFS=';' read -r -a _cr_roots <<< "$roots"
for _cr_root in "${_cr_roots[@]}"; do
    [ -d "$_cr_root" ] || continue
    for _cr_d in "$_cr_root"/*/; do
        emit_family "${_cr_d%/}"
    done
done
unset _cr_roots _cr_root _cr_d
