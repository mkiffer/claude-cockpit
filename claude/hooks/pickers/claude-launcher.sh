#!/opt/homebrew/bin/bash
# Alt s, and the `main` window's dashboard: start Claude in a repo, one tmux window
# per repo. The dashboard also jumps to live instances and resumes past conversations.
#
#   claude-launcher.sh [origin-pane]   Alt s: NEW rows only (Alt a jumps, the dashboard resumes)
#   claude-launcher.sh --rows          print the rows and exit (fzf's reload)
#   CLAUDE_LAUNCHER_STARTUP=1          the dashboard: LIVE, RESUME and NEW. Esc exits, and
#                                      iterm/cockpit-window.sh --dashboard then starts a shell
#
# One session with a window per repo, not a session per repo: the switcher lists
# `list-panes -a` of the session, so other sessions' instances would be invisible.
#
# Process budget: conversations live in ~/.claude/projects/<encoded-cwd>/<id>.jsonl,
# dozens per busy repo. Titles are cached, and the uncached ones cost one `ls -t`, one
# `grep -m1` and one `jq` between them, however many repos there are.

set -u
. "${BASH_SOURCE[0]%/*/*}/lib/claude-lib.sh"
HOOKS="${BASH_SOURCE[0]%/*/*}"

print_rows_only=0
case "${1:-}" in --rows) print_rows_only=1 ;; esac

# Inherited by the --rows child that fzf reloads from, so both draws agree.
dashboard="${CLAUDE_LAUNCHER_STARTUP:-0}"
projects_dir="${CLAUDE_PROJECTS_DIR:-$HOME/.claude/projects}"
MAX_RESUME="${CLAUDE_MAX_RESUME:-10}"     # family rows at the top level
DRILL_MAX="${CLAUDE_DRILL_MAX:-15}"       # conversations inside one family
TITLE_PROBE="${CLAUDE_TITLE_PROBE:-3}"    # newest files per family whose title is read
TITLE_WIDTH=58
TAB=$'\t'

# One "<relative path><TAB><title>" line per conversation. A first message never
# changes, so a title once read is good for ever. A file with no user message is
# cached as NO_TITLE, a string no real title can be (tags are stripped), and is
# re-read once the file is newer than the cache.
title_cache="$CLAUDE_STATUS_DIR/.resume-titles"
NO_TITLE="<none>"

# The first draw lists live instances without scraping their screens; fzf's
# start:reload (--rows) redraws with the scrape.
instance_rows_args=(--no-scrape)
[ "$print_rows_only" -eq 1 ] && instance_rows_args=()

# Seed the bar once, when the dashboard starts: no hook has fired yet, and the bar
# would otherwise show whatever the previous server left behind.
if [ "$print_rows_only" -eq 0 ] && [ "$dashboard" = "1" ]; then
    "$CLAUDE_TIMEOUT" 10 "$HOOKS/sessions/claude-fleet-bar.sh" --refresh >/dev/null 2>&1 &
fi

# ---------------------------------------------------------------------------------
# The rows. Each is `kind<TAB>payload<TAB>display`; pickers/SPEC.md has the kinds.
# build_rows runs in its own process every time (a command substitution, or --rows),
# so the globals below start empty on every draw.

# Every repo and worktree, keyed by its encoded project-directory name. Claude Code
# encodes a cwd by replacing every non-alphanumeric character with a dash; that only
# works forwards, so paths are always encoded, never decoded.
declare -A repo_of_dir=() family_of_dir=() family_name=()
new_repo_names=(); new_repo_paths=(); project_dirs=()

load_repos() {
    local name path owner dir family
    while IFS="$TAB" read -r name path owner; do
        [ -n "$name" ] || continue
        dir="${path//[^A-Za-z0-9]/-}"
        repo_of_dir["$dir"]="$path"
        # A family is a repo plus every worktree under it; RESUME groups by it.
        family="${owner:-$path}"
        family_of_dir["$dir"]="$family"
        family_name["$family"]="${family##*/}"
        [ -d "$projects_dir/$dir" ] && project_dirs+=("$dir")
        # New work starts in a repo, never in a worktree.
        [ -z "$owner" ] || continue
        new_repo_names+=("$name"); new_repo_paths+=("$path")
    done < <(. "$HOOKS/pickers/claude-repos.sh" 2>/dev/null)
}

print_new_rows() {
    local i
    for i in "${!new_repo_names[@]}"; do
        printf 'new%s%s%sNEW     + %s\n' "$TAB" "${new_repo_paths[$i]}" "$TAB" "${new_repo_names[$i]}"
    done
}

print_live_rows() {
    local pane emoji project win when
    while IFS="$TAB" read -r pane emoji project win when; do
        [ -n "$pane" ] || continue
        printf 'focus%s%s%sLIVE    %s %-22s %-16s %s\n' \
            "$TAB" "$pane" "$TAB" "$emoji" "$project" "$win" "$when"
    done < <("$HOOKS/sessions/claude-instance-rows.sh" "${instance_rows_args[@]}" 2>/dev/null)
}

# --- RESUME -------------------------------------------------------------------------
# Paths here are relative to projects_dir, so they hold no colon and grep -H's
# "file:match" splits at the right place.
#
# Every one of them starts with a dash, because the encoded cwd starts with `/`.
# `--` is therefore required before them for `ls` and for `grep`, or the first path is
# read as options and RESUME silently comes back empty (pickers-test.sh section 4).

conversations=()             # every conversation, newest first
candidates=()                # those whose titles this draw needs
declare -A family_count=() title_of=()

list_conversations() {       # DRILL_FAMILY
    local drill="$1" dir path family globs=()
    local -A probed=()
    for dir in "${project_dirs[@]}"; do globs+=("$dir"/*.jsonl); done
    mapfile -t conversations < <("$CLAUDE_TIMEOUT" 5 ls -t -- "${globs[@]}" 2>/dev/null)

    for path in "${conversations[@]}"; do
        family="${family_of_dir[${path%%/*}]:-}"
        [ -n "$family" ] || continue
        family_count[$family]=$(( ${family_count[$family]:-0} + 1 ))
        if [ -n "$drill" ]; then
            [ "$family" = "$drill" ] || continue
            [ "${#candidates[@]}" -lt "$DRILL_MAX" ] && candidates+=("$path")
        else
            [ "${probed[$family]:-0}" -lt "$TITLE_PROBE" ] || continue
            probed[$family]=$(( ${probed[$family]:-0} + 1 )); candidates+=("$path")
        fi
    done
}

load_cached_titles() {
    local path title
    [ -r "$title_cache" ] || return 0
    while IFS="$TAB" read -r path title; do
        [ -n "$path" ] || continue
        # -nt is whole-second; a same-second change reads as "not newer" and re-reads.
        [ "$title" = "$NO_TITLE" ] && [ "$path" -nt "$title_cache" ] && continue
        title_of["$path"]="$title"
    done < "$title_cache"
}

# One grep for the first user message of every uncached candidate, one jq that turns
# each "file:json" line into two lines, the file and then its title.
read_missing_titles() {
    local path title missing=()
    for path in "${candidates[@]}"; do
        [ -n "${title_of[$path]+set}" ] || missing+=("$path")
    done
    [ "${#missing[@]}" -gt 0 ] || return 0

    while IFS= read -r path && IFS= read -r title; do
        [ -n "$path" ] && title_of["$path"]="$title"
    done < <("$CLAUDE_TIMEOUT" 5 grep -m1 -H '"type":"user"' -- "${missing[@]}" 2>/dev/null | \
             "$CLAUDE_TIMEOUT" 5 jq -L "$CLAUDE_HOOKS/lib" -R -r --argjson width "$TITLE_WIDTH" '
                 include "claude-prompt-title";
                 (index(":")) as $i
                 | if $i == null then empty
                   else .[:$i], (.[$i+1:] | (fromjson? // {}) | prompt_title | .[0:$width])
                   end' 2>/dev/null)
    for path in "${missing[@]}"; do
        [ -n "${title_of[$path]+set}" ] || title_of["$path"]="$NO_TITLE"
    done
    write_title_cache
}

# Rewritten from every conversation on disk, not just this draw's candidates: the top
# level and a drill want different candidates, and writing only one set back would
# make them evict each other's titles on every Enter and Esc.
write_title_cache() {
    local path
    # The trailing `:` is load-bearing. A group's status is its last command's, and
    # the oldest file usually has no title, so without it the `&& mv` never runs.
    {
        for path in "${conversations[@]}"; do
            [ -n "${title_of[$path]+set}" ] && printf '%s\t%s\n' "$path" "${title_of[$path]}"
        done
        :
    } > "$title_cache.tmp-$$" 2>/dev/null && mv -f "$title_cache.tmp-$$" "$title_cache" 2>/dev/null
}

# Inside a drill: one family's conversations, newest first. The name column is the
# checkout's own, so the repo and each worktree are told apart.
print_drill_rows() {         # FAMILY
    local path dir sid repo title
    printf 'back%s%s%s<<      .. all repos\n' "$TAB" "$1" "$TAB"
    for path in "${candidates[@]}"; do
        title="${title_of[$path]-$NO_TITLE}"
        [ "$title" = "$NO_TITLE" ] && continue
        dir="${path%%/*}"; sid="${path##*/}"; sid="${sid%.jsonl}"
        repo="${repo_of_dir[$dir]:-}"; [ -n "$repo" ] || continue
        printf 'resume%s%s|%s%sRESUME  ~ %-22s %s\n' \
            "$TAB" "$repo" "$sid" "$TAB" "${repo##*/}" "${title:-(no prompt)}"
    done
}

# The top level: one row per family, labelled with its newest titled conversation.
print_family_rows() {
    local path family title shown=0
    local -A listed=()
    for path in "${candidates[@]}"; do
        title="${title_of[$path]-$NO_TITLE}"
        [ "$title" = "$NO_TITLE" ] && continue
        family="${family_of_dir[${path%%/*}]:-}"
        [ -n "$family" ] || continue
        [ -n "${listed[$family]+set}" ] && continue
        [ "$shown" -lt "$MAX_RESUME" ] || break
        listed[$family]=1; shown=$(( shown + 1 ))
        printf 'family%s%s%sRESUME  ~ %-22s %3d  %s\n' \
            "$TAB" "$family" "$TAB" "${family_name[$family]}" "${family_count[$family]}" "$title"
    done
}

print_resume_rows() {        # DRILL_FAMILY
    [ "${#project_dirs[@]}" -gt 0 ] || return 0
    cd "$projects_dir" 2>/dev/null || return 0
    list_conversations "$1"
    load_cached_titles
    read_missing_titles
    if [ -n "$1" ]; then print_drill_rows "$1"; else print_family_rows; fi
}

build_rows() {
    local drill="${CLAUDE_LAUNCHER_DRILL:-}"
    load_repos
    if [ "$dashboard" != "1" ]; then
        print_new_rows
        return 0
    fi
    # A drill answers "which conversation of this repo", so it has no LIVE or NEW rows.
    [ -z "$drill" ] && print_live_rows
    print_resume_rows "$drill"
    [ -z "$drill" ] && print_new_rows
    return 0
}

# fzf's reload lands here: a child of the picker, so it neither seeds the bar nor draws.
if [ "$print_rows_only" -eq 1 ]; then
    build_rows
    exit 0
fi

# ---------------------------------------------------------------------------------
# The picker.

# Every window name in the session as "|a|b|c|", so a name test is a case pattern.
window_names_joined() {
    local n out="|"
    while IFS= read -r n; do [ -n "$n" ] && out="$out$n|"; done \
        < <(ctmux list-windows -a -F '#{window_name}')
    printf '%s' "$out"
}

# open_window NAME PATH COMMAND: a new window, always, named NAME or NAME~2, NAME~3...
# A window name is only a label; identity is the pane's cwd and the state files.
open_window() {
    local name="$1" path="$2" cmd="$3" taken free n wid
    taken=$(window_names_joined)
    free="$name"; n=2
    while :; do
        case "$taken" in *"|$free|"*) ;; *) break ;; esac
        free="$name~$n"; n=$((n + 1))
        [ "$n" -gt 99 ] && return 1
    done
    # Addressed by id from here: the tab labeller renames the window on the first hook.
    wid=$(ctmux new-window -n "$free" -c "$path" -P -F '#{window_id}') || return 1
    [ -n "$wid" ] || return 1
    # A brand-new pane's shell is not ready for input at once.
    sleep 1
    ctmux send-keys -t "$wid" "$cmd" Enter
}

while :; do
    rows=$(build_rows)

    if [ -z "$rows" ]; then
        if [ "$dashboard" = "1" ]; then
            printf '%s\n  %sNo repos found.%s\n' "${CT_ESC}[H${CT_ESC}[2J" "$CT_SGR_DIM" "$CT_RESET"
            exit 0
        fi
        ct_empty_state "No repos found." || exit 0
        continue
    fi

    # Inside a drill Esc goes back rather than closing, so the prompt says where you are.
    if [ -n "${CLAUDE_LAUNCHER_DRILL:-}" ]; then
        fzf_prompt="${CLAUDE_LAUNCHER_DRILL##*/} > "
        fzf_header="Enter resumes - Esc goes back - $CLAUDE_FZF_KEYHINT"
    else
        fzf_prompt='claude > '
        if [ "$dashboard" = "1" ]; then fzf_header="Enter opens - Esc drops to a shell - $CLAUDE_FZF_KEYHINT"
        else                            fzf_header="Enter opens - Esc closes - $CLAUDE_FZF_KEYHINT"; fi
    fi

    sel=$(printf '%s\n' "$rows" | fzf \
        --with-shell "$CLAUDE_HOOKS_BASH -c" \
        "${CLAUDE_FZF_OPTS[@]}" \
        --ansi --delimiter="$TAB" --with-nth=3.. \
        --prompt="$fzf_prompt" --header="$fzf_header" \
        --bind "start:reload($HOOKS/pickers/claude-launcher.sh --rows)" \
        --bind "ctrl-r:reload($HOOKS/pickers/claude-launcher.sh --rows)+refresh-preview" \
        --bind "$(ct_fzf_close_bind alt-s)" \
        --preview "$HOOKS/pickers/claude-launcher-preview.sh {1} {2}" \
        --preview-window="$CLAUDE_FZF_PREVIEW") || sel=""

    if [ -z "$sel" ]; then
        # Esc in a drill goes up a level, on the dashboard too.
        if [ -n "${CLAUDE_LAUNCHER_DRILL:-}" ]; then
            CLAUDE_LAUNCHER_DRILL=""; export CLAUDE_LAUNCHER_DRILL
            continue
        fi
        # Otherwise just end. On the dashboard cockpit-window.sh starts the shell;
        # exec'ing one here would leave a wrapper underneath it.
        exit 0
    fi

    kind="${sel%%"$TAB"*}"
    payload="${sel#*"$TAB"}"; payload="${payload%%"$TAB"*}"

    case "$kind" in
        focus)
            ctmux select-window -t "$payload"; ctmux select-pane -t "$payload" ;;
        new)
            open_window "${payload##*/}" "$payload" "claude" ;;
        resume)
            repo="${payload%%|*}"; sid="${payload#*|}"
            open_window "${repo##*/}" "$repo" "claude --resume $sid" ;;
        # Level changes are exported, because fzf's start:reload builds the rows in a
        # child process.
        family)
            CLAUDE_LAUNCHER_DRILL="$payload"; export CLAUDE_LAUNCHER_DRILL; continue ;;
        back)
            CLAUDE_LAUNCHER_DRILL=""; export CLAUDE_LAUNCHER_DRILL; continue ;;
    esac

    # From Alt s this is a popup and focus has moved on, so exit. The dashboard's pane
    # is the main window's only pane, so it loops instead.
    [ "$dashboard" = "1" ] || exit 0
done
