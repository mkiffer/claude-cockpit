#!/opt/homebrew/bin/bash
# The Claude Code status line.  Left: user@host  cwd  branch*   Right: model  ctx  5h  7d
#
# The hottest path in the repo: Claude Code runs it on its own render schedule, many
# times a turn, and nothing rate-limits it. So the process budget is the design.
# Warm, a render costs one process, jq, the only thing that can read the payload:
#   - one jq producing one @tsv row, not one per field;
#   - the branch read from .git/HEAD with builtins, so it is never stale;
#   - dirtiness from git, cached for GIT_TTL seconds per repo, and never asked
#     outside a repo, which the .git walk answers with builtins;
#   - $USER and $HOSTNAME rather than whoami and hostname; integer arithmetic
#     rather than bc; bars built by slicing rather than in subshells.
#
# The layout and fields are the user's, from the status line that predates this repo.
# Colours come from claude-theme.sh, which this sources (preflight section 4 checks
# that it sources the palette and carries no hex of its own).

set -u

# ${BASH_SOURCE[0]%/*} works from both places without resolving symlinks: installed,
# it is ~/.claude, whose hooks/ is a symlink to the repo's; in the repo it is claude/.
LIB="${BASH_SOURCE[0]%/*}/hooks/lib/claude-lib.sh"
if [ -r "$LIB" ]; then
    . "$LIB"
else
    # A status line that dies shows an empty row and logs nothing, so without the
    # library it still draws, uncoloured, and `set -u` never fires.
    CT_RESET=''; CT_SGR_DIM=''; CT_SGR_BLUE=''; CT_SGR_GREEN=''
    CT_SGR_CYAN=''; CT_SGR_YELLOW=''; CT_SGR_ORANGE=''; CT_SGR_MAGENTA=''
    CLAUDE_STATUS_DIR="$HOME/.claude/status"
    CLAUDE_TIMEOUT=/opt/homebrew/bin/gtimeout
    export LC_ALL=C.UTF-8
fi

# A subdirectory, so the session-state reader's `[ -f ]` never sees the cache files.
# The mkdir is guarded by a builtin test because `mkdir -p` is a process even when
# the directory exists.
CACHE_DIR="$CLAUDE_STATUS_DIR/statusline-cache"
[ -d "$CACHE_DIR" ] || mkdir -p "$CACHE_DIR" 2>/dev/null

# --- the payload, in one jq -----------------------------------------------------------
# @tsv escapes tabs inside values, so a field never splits, and every field gets a
# value (`// ""`), so none is empty. The key names are Claude Code's and may change,
# so each has a fallback: a rename costs one missing bar, not a broken line.
# jq is the one external call here without a timeout: it reads an in-memory payload
# that has already arrived, and gtimeout would double this path's process count.
payload=$(cat)
[ -n "$payload" ] || exit 0

IFS=$'\t' read -r cwd model ctx five seven < <(
    printf '%s' "$payload" | jq -r '
        [ (.workspace.current_dir // .cwd // "")
        , (.model.display_name // .model.id // "")
        , (.context_window.used_percentage // .context_window.usedPercentage // "" | tostring)
        , (.rate_limits.five_hour.used_percentage // "" | tostring)
        , (.rate_limits.seven_day.used_percentage // "" | tostring)
        ] | @tsv' 2>/dev/null
)

# --- the branch by builtins, the dirty marker by cached git ---------------------------
# A branch name sits in a file, so it is read fresh every render. Dirtiness needs git,
# so only that half is cached. Outside a repo the walk below finds no .git and git is
# never reached.
GIT_TTL=3

git_info=''
if [ -n "$cwd" ]; then
    # Walk up for .git. ${d%/*} drops a component per pass and ends at "", where
    # "$d/.git" is "/.git", so the root is tested before the loop stops.
    gitdir='' d="$cwd" _line=''
    while :; do
        if [ -d "$d/.git" ]; then gitdir="$d/.git"; break; fi
        if [ -f "$d/.git" ]; then
            # A .git file is a worktree or a submodule: one line, `gitdir: <path>`.
            # `2>/dev/null` comes before the input redirect: redirections apply left
            # to right, and a failed open would otherwise print to Claude Code's stderr.
            read -r _line 2>/dev/null < "$d/.git" || :
            case "$_line" in
                'gitdir: '*)
                    gitdir="${_line#gitdir: }"
                    # A submodule's gitdir is relative to the directory holding the
                    # .git file, which is $d, not $cwd.
                    case "$gitdir" in /*) ;; *) gitdir="$d/$gitdir" ;; esac
                    ;;
            esac
            break
        fi
        [ -z "$d" ] && break
        d="${d%/*}"
    done

    branch='' _head=''
    if [ -n "$gitdir" ]; then
        # 2>/dev/null first, as above: a .git with no readable HEAD must still draw.
        read -r _head 2>/dev/null < "$gitdir/HEAD" || :
        case "$_head" in
            'ref: refs/heads/'*) branch="${_head#ref: refs/heads/}" ;;
            'ref: '*)            branch="${_head##*/}" ;;
            '')                  ;;
            # A raw sha is a detached HEAD: show git's seven-character abbreviation.
            *)                   branch="${_head:0:7}" ;;
        esac
    fi

    # The TTL is the rate limit: at most one git per repo per GIT_TTL seconds. Not the
    # Stop-hook breadcrumb, because the tree also changes between turns (manual edits).
    if [ -n "$branch" ]; then
        # The cache key is the path with / turned into -, like Claude Code's project
        # directories. The `dirty` prefix is part of the file format's version: an
        # older three-field format lived under `git`.
        key="${cwd//\//-}"
        cache="$CACHE_DIR/dirty${key}"

        printf -v now '%(%s)T' -1
        fresh=0 dirty=''
        if [ -r "$cache" ]; then
            IFS='|' read -r stamp dirty < "$cache" || :
            case "${stamp:-}" in
                ''|*[!0-9]*) ;;
                *) [ "$(( now - stamp ))" -lt "$GIT_TTL" ] && fresh=1 ;;
            esac
        fi

        if [ "$fresh" -eq 0 ]; then
            dirty=''
            # No -uall: this only needs to know that something is untracked, and the
            # default stops at the first untracked directory instead of walking it.
            # The first changed, renamed, unmerged or untracked line settles it.
            while IFS= read -r line; do
                case "$line" in
                    [12u?]' '*) dirty='*'; break ;;
                esac
            done < <("$CLAUDE_TIMEOUT" 2 git -C "$cwd" status --porcelain=v2 2>/dev/null)

            # A clean tree is cached too: "no output" is an answer.
            printf '%s|%s\n' "$now" "$dirty" > "$cache.tmp-$$" 2>/dev/null &&
                mv -f "$cache.tmp-$$" "$cache" 2>/dev/null
        fi

        git_info=" ${branch}${dirty}"
    fi
fi

# --- the bars -------------------------------------------------------------------------
# Eight cells, sliced from two constant strings. Bash slices by character only under
# a UTF-8 locale, which claude-lib.sh forces; under C a slice would cut a block glyph.
BAR_FULL='████████'
BAR_EMPTY='░░░░░░░░'

# bar VARNAME LABEL PERCENTAGE COLOUR assigns rather than prints: `x=$(bar ...)` would
# be a subshell, a process, three times a render.
#
# The percentage may be a float: the fraction is dropped first and the rounding done
# on integers, (pct * 8 + 50) / 100, since bash has no floats. An unparseable value
# draws no bar at all, which looks different from an empty one on purpose.
bar() {
    local pct="$3" n
    printf -v "$1" '%s' ''
    case "$pct" in ''|null|*[!0-9.]*) return 0 ;; esac
    pct="${pct%%.*}"
    [ -n "$pct" ] || return 0
    n=$(( (pct * 8 + 50) / 100 ))
    [ "$n" -lt 0 ] && n=0
    [ "$n" -gt 8 ] && n=8
    printf -v "$1" '%s %s:%s%s %s%%%s' \
        "$4" "$2" "${BAR_FULL:0:n}" "${BAR_EMPTY:0:8-n}" "$pct" "$CT_RESET"
}

bar ctx_part ctx "$ctx"   "$CT_SGR_YELLOW"
bar five_part 5h  "$five" "$CT_SGR_ORANGE"
bar seven_part 7d "$seven" "$CT_SGR_MAGENTA"

# --- the line -------------------------------------------------------------------------
host="${HOSTNAME%%.*}"
[ -n "$host" ] || host='localhost'

# ~ for $HOME, anchored at the start: every repo lives under ~/projects, so an
# unanchored replacement would also hit deeper matches.
dir="${cwd/#$HOME/\~}"

# One printf; every colour arrives as an argument. An empty piece adds nothing, which
# is why the spacing lives inside the pieces.
printf '%s%s@%s%s  %s%s%s%s%s%s  %s%s%s%s%s%s\n' \
    "$CT_SGR_DIM"   "$USER" "$host" "$CT_RESET" \
    "$CT_SGR_BLUE"  "$dir"          "$CT_RESET" \
    "$CT_SGR_GREEN" "$git_info"     "$CT_RESET" \
    "$CT_SGR_CYAN"  "$model"        "$CT_RESET" \
    "$ctx_part" "$five_part" "$seven_part"
exit 0
