#!/opt/homebrew/bin/bash
# The Claude Code status line.  Left: user@host  cwd  branch*   Right: model  ctx  5h  7d
#
# THIS IS THE HOTTEST PATH IN THE REPO. It is not a hook -- Claude Code runs it on
# its own TUI render schedule, many times per turn, and nothing here rate-limits it
# the way the fleet bar's lock rate-limits that. So the process budget is the whole
# design, and rule 5 (bound the spawn rate) is enforced here by CACHING GIT rather
# than by refusing to draw it.
#
# Ported from the ~/.claude/statusline-command.sh that predates this repo. SAME
# LAYOUT, SAME FIELDS, SAME BARS -- that version's design is the user's and is kept
# as-is on purpose. What changed is only what it cost to draw:
#
#   | per render        | before          | now                                     |
#   |-------------------|-----------------|-----------------------------------------|
#   | jq                | 6               | 1  (one @tsv row, not six invocations)  |
#   | git               | 3               | 0 warm, 1 cold  (a 3s TTL cache)        |
#   | whoami, hostname  | 2               | 0  ($USER and $HOSTNAME are builtins)   |
#   | bc                | up to 3         | 0  (integer arithmetic and slicing)     |
#   | subshells for bars| up to 3         | 0                                       |
#
# Eleven processes a render down to one warm, and the one is jq, which is the only
# thing here that can read the payload at all.
#
# COLOURS COME FROM claude-theme.sh, WHICH THIS SOURCES. Every other carrier in the
# repo restates the hexes because it cannot source a bash file -- tmux.conf, the TUI
# theme's JSON, delta's flags. This one is bash, so it does not have to, and
# preflight asserts that it still sources rather than that its hexes happen to
# match. A carrier with no hexes in it would otherwise pass the palette check
# vacuously, which is the "check that cannot fail" trap in CLAUDE.md.
#
# The 256-colour approximations the old version used (`\033[38;5;242m` and friends)
# are gone with them: the palette is truecolor, the terminal is, and an approximated
# grey next to an exact one is the kind of thing that reads as a bug in the theme.

set -u

# ${BASH_SOURCE[0]%/*} RESOLVES CORRECTLY FROM BOTH PLACES, and it is worth saying
# why. Installed, this file is ~/.claude/statusline-command.sh, a symlink into the
# repo -- but bash does not resolve the symlink for BASH_SOURCE, so the prefix is
# ~/.claude, and ~/.claude/hooks is itself a symlink to the repo's hooks. In the
# repo the prefix is <repo>/claude and hooks/ is a real subdirectory. Both land on
# the same file. Nothing here needs `readlink -f`, which is a process and, on the
# BSD one, not even the same flag.
LIB="${BASH_SOURCE[0]%/*}/hooks/claude-lib.sh"
if [ -r "$LIB" ]; then
    . "$LIB"
else
    # A STATUS LINE THAT DIES SHOWS NOTHING, WITH NO ERROR ANYWHERE -- Claude Code
    # simply draws an empty row, and there is no log to find it in. Uncoloured
    # output is a visible degradation; a dead script is an invisible one. So every
    # name the rest of this file uses gets a value here, and `set -u` never fires.
    CT_RESET=''; CT_SGR_DIM=''; CT_SGR_BLUE=''; CT_SGR_GREEN=''
    CT_SGR_CYAN=''; CT_SGR_YELLOW=''; CT_SGR_ORANGE=''; CT_SGR_MAGENTA=''
    CLAUDE_DIR="$HOME/.claude/status"
    CLAUDE_TIMEOUT=/opt/homebrew/bin/gtimeout
    export LC_ALL=C.UTF-8
fi

# ITS OWN SUBDIRECTORY, NOT $CLAUDE_DIR ITSELF. Four separate readers glob
# "$CLAUDE_DIR"/* looking for state files -- claude-live-panes.sh, claude-resolve.sh,
# claude-instance-rows.sh and doctor.sh -- and each carries its own skip list of
# names that are in there but are not state. Adding a fifth pattern to four lists is
# four places to forget it once; a directory is invisible to all four for free,
# because every one of them tests `[ -f ]` first. diff-cache/ is already here for
# the same reason.
#
# The mkdir is guarded by a builtin test rather than run unconditionally: `mkdir -p`
# on a directory that already exists is still a process, and this is the render path.
CACHE_DIR="$CLAUDE_DIR/statusline-cache"
[ -d "$CACHE_DIR" ] || mkdir -p "$CACHE_DIR" 2>/dev/null

# --- the payload, in ONE jq -------------------------------------------------------
#
# @tsv, because that is the one jq output that is unambiguous to `read`: it escapes
# any tab inside a value, so a field can never split. The FIELD ORDER TRAP that bit
# claude-live-panes.sh does not apply -- `read` with an explicit IFS collapses runs
# of tabs, but here every empty field is at a known index and is read positionally
# into a variable that is then tested, rather than shifting later fields. The
# defence is that NO field is allowed to be empty: `// ""` gives each one a value,
# and the percentages use a sentinel of "" that the render step tests for.
#
# FALLBACK CHAINS ON EVERY PATH. These key names are Claude Code's, not ours, and a
# rename in a future build should cost one missing bar rather than a broken line.
# `.workspace.current_dir` is the current name and `.cwd` the older one; both are
# tried, in that order, and the same for the model.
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

# --- git, from a cache with a TTL -------------------------------------------------
#
# THE TTL IS THE RATE LIMIT. A render is not an event we control, so the only bound
# available is "at most one git per repo per TTL seconds". Three seconds is chosen
# against what the number is protecting: a stale branch name for up to three
# seconds is invisible (branches change on a keystroke you just typed), while a
# stale DIRTY MARKER for up to three seconds is the visible half, and three seconds
# is shorter than the time it takes to look down at the status line after a save.
#
# NOT the Stop-hook breadcrumb, which would be the obvious cache to reuse: that
# fires when a TURN ends, and the working tree changes between turns too -- every
# file the editor writes by hand. A breadcrumb-driven cache would show a clean repo
# through an afternoon of manual edits.
#
# ONE git PROCESS ON A MISS, not three. `status --porcelain=v2 --branch` answers
# the branch and the dirtiness together; the old version ran rev-parse, then
# symbolic-ref, then status.
GIT_TTL=3

git_info=''
if [ -n "$cwd" ]; then
    # The cache key is the path with every / turned into a dash -- the same shape
    # Claude Code uses for its own project directories, and for the same reason: a
    # path is not a filename. ${var///-} is a builtin substitution, not sed.
    key="${cwd//\//-}"
    cache="$CACHE_DIR/git${key}"

    printf -v now '%(%s)T' -1
    fresh=0 branch='' dirty=''
    if [ -r "$cache" ]; then
        IFS='|' read -r stamp branch dirty < "$cache" || :
        case "${stamp:-}" in
            ''|*[!0-9]*) ;;
            *) [ "$(( now - stamp ))" -lt "$GIT_TTL" ] && fresh=1 ;;
        esac
    fi

    if [ "$fresh" -eq 0 ]; then
        # oid IS INITIALISED HERE AND THAT IS NOT DEFENSIVE PADDING. It is assigned
        # only inside the `# branch.oid` arm below, so a `git status` that reports a
        # detached HEAD without an oid line -- or any future output shape that drops
        # it -- reaches ${oid:0:7} with the name unset, and `set -u` aborts. The
        # status line then draws NOTHING, with the error going wherever Claude Code
        # sends a status-line command's stderr, which is nowhere you will look.
        # Reproduced with a stub git before it was fixed.
        branch=''; dirty=''; oid=''
        # -uall is deliberately NOT passed here, unlike claude-changed-files.sh: that
        # one has to LIST every untracked file, this one only has to know whether any
        # exists, and the default -unormal stops at the first untracked directory
        # instead of walking it. On a repo with a fat node_modules that is the
        # difference between a cheap call and a slow one.
        while IFS= read -r line; do
            case "$line" in
                '# branch.head '*) branch="${line#\# branch.head }" ;;
                '# branch.oid '*)  oid="${line#\# branch.oid }" ;;
                '#'*) ;;
                # 1, 2, u and ? are changed, renamed, unmerged and untracked. Any one
                # of them means dirty, and the answer cannot change after the first,
                # so stop reading -- on a repo with a thousand changed files this is
                # the difference between reading one line and reading a thousand.
                [12u?]' '*) dirty='*'; break ;;
            esac
        done < <("$CLAUDE_TIMEOUT" 2 git -C "$cwd" status --porcelain=v2 --branch 2>/dev/null)

        # A detached HEAD reports the literal "(detached)" as branch.head, which is
        # not a name anybody wants on a status line. The oid is already in hand from
        # the same output, so the short sha costs no second call.
        # An empty oid leaves branch empty rather than showing the literal
        # "(detached)", which is a string no branch is named and which tells the
        # reader nothing they can act on.
        [ "$branch" = '(detached)' ] && branch="${oid:0:7}"

        # THE MISS IS CACHED EVEN WHEN IT FOUND NOTHING. A directory that is not a
        # repo would otherwise spawn a git on every single render forever -- the
        # exact shape of the pile-up rule 5 exists to prevent, and the easiest one
        # to write by accident, because the cache looks like it is working.
        printf '%s|%s|%s\n' "$now" "$branch" "$dirty" > "$cache.tmp-$$" 2>/dev/null &&
            mv -f "$cache.tmp-$$" "$cache" 2>/dev/null
    fi

    [ -n "$branch" ] && git_info=" ${branch}${dirty}"
fi

# --- the bars ---------------------------------------------------------------------
#
# Eight blocks, by SLICING TWO CONSTANT STRINGS rather than looping a character at a
# time. Bash slices by character under a UTF-8 locale, which claude-lib.sh forces --
# under LC_ALL=C these slices would cut a three-byte block glyph into thirds and
# print mojibake rather than a bar.
BAR_FULL='████████'
BAR_EMPTY='░░░░░░░░'

# bar <varname> <label> <percentage> <colour>   ASSIGNS; it does not print.
#
# DO NOT CHANGE THIS TO `x=$(bar ...)`. A command substitution is a subshell and a
# subshell here is a real process -- three of them per render, on the one path in
# this repo that redraws many times a turn. That is the same trap claude-theme.sh's
# ct_setfg header warns about, and this is the file it was warning about. `printf
# -v` is a builtin and forks nothing.
#
# The percentage arrives as a float ("42.7") or as the empty sentinel. Bash has no
# float arithmetic, and `bc` was three of the old version's eleven processes -- so
# the fraction is dropped BEFORE the arithmetic and the rounding is done on
# integers: (pct * 8 + 50) / 100 rounds to the nearest eighth without a decimal
# point ever existing. Dropping the fraction first costs at most one percent in a
# display whose entire resolution is one eighth.
#
# AN UNPARSEABLE PERCENTAGE DRAWS NOTHING rather than drawing a zero bar. An empty
# bar and a missing bar look different on purpose: empty means the payload said
# zero, missing means the payload did not say.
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

# --- the line ---------------------------------------------------------------------
#
# $USER and $HOSTNAME, not whoami and hostname: bash sets both itself, so this is
# two fewer processes for two strings that cannot change while the process runs.
# HOSTNAME is the fully qualified name here and the old version showed `hostname
# -s`, so it is trimmed at the first dot -- a builtin substitution, not a third
# process.
host="${HOSTNAME%%.*}"
[ -n "$host" ] || host='localhost'

# ~ for $HOME, ANCHORED AT THE START with ${var/#...}. An unanchored replacement
# would rewrite the home path anywhere it appeared -- and it does appear deeper in a
# path here, because every repo lives under ~/projects.
dir="${cwd/#$HOME/\~}"

# ONE printf, and the format string carries no colour of its own: every escape
# arrives as an argument. A `%s` that receives an empty git_info or an empty bar
# contributes nothing and no separator, which is why the spacing lives inside the
# pieces rather than between them.
printf '%s%s@%s%s  %s%s%s%s%s%s  %s%s%s%s%s%s\n' \
    "$CT_SGR_DIM"   "$USER" "$host" "$CT_RESET" \
    "$CT_SGR_BLUE"  "$dir"          "$CT_RESET" \
    "$CT_SGR_GREEN" "$git_info"     "$CT_RESET" \
    "$CT_SGR_CYAN"  "$model"        "$CT_RESET" \
    "$ctx_part" "$five_part" "$seven_part"
exit 0
