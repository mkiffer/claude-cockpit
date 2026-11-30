#!/opt/homebrew/bin/bash
# Every git checkout the launcher can offer, one per line:  <name><TAB><path><TAB><owner>
#
# <owner> is empty for a repo and the owning repo's path for a worktree. The launcher
# keeps worktrees out of NEW but still reaches their conversations for RESUME: Claude
# Code keys sessions by cwd, so a worktree's conversations live under their own
# project directory and `claude --resume` in the main repo never lists them.
#
# A repo is a direct child of a root in CLAUDE_REPO_ROOTS (`;`-separated) with a
# `.git`; a worktree is a directory under <repo>/CLAUDE_WORKTREE_SUBDIR. The test is
# `-e`, because a worktree's .git is a file. A glob rather than `git worktree list`,
# which would be a process per repo on every press.
#
# Sourced by the launcher inside a process substitution, and runnable on its own, so
# it never calls `exit`. Its names carry a _repos_ prefix for the same reason.

_repos_roots="${CLAUDE_REPO_ROOTS:-$HOME/projects}"
_repos_worktree_subdir="${CLAUDE_WORKTREE_SUBDIR:-.claude/worktrees}"

# _repos_print_checkout PATH [OWNER] -> prints the row and returns 0 if PATH is a checkout.
_repos_print_checkout() {
    [ -e "$1/.git" ] || return 1
    printf '%s\t%s\t%s\n' "${1##*/}" "$1" "${2-}"
}

_repos_print_repo_and_worktrees() {    # PATH
    local repo="$1" d
    _repos_print_checkout "$repo" || return 0
    # Most repos have no worktree directory; one test spares a glob against nothing.
    [ -d "$repo/$_repos_worktree_subdir" ] || return 0
    for d in "$repo/$_repos_worktree_subdir"/*/; do
        [ -d "$d" ] && _repos_print_checkout "${d%/}" "$repo"
    done
}

IFS=';' read -r -a _repos_root_list <<< "$_repos_roots"
for _repos_root in "${_repos_root_list[@]}"; do
    [ -d "$_repos_root" ] || continue
    for _repos_dir in "$_repos_root"/*/; do
        _repos_print_repo_and_worktrees "${_repos_dir%/}"
    done
done
unset _repos_roots _repos_worktree_subdir _repos_root_list _repos_root _repos_dir
