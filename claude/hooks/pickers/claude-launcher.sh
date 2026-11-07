#!/opt/homebrew/bin/bash
# Alt s, and the `main` window's pane at session start. Jump to a live instance,
# resume a past conversation, or start a new one in any repo -- one WINDOW per repo.
#
#   claude-launcher.sh [origin-pane]     normal, from Alt s
#   --rows                               print the rows and nothing else (fzf reload)
#   CLAUDE_LAUNCHER_STARTUP=1            this pane IS the main window; Esc drops to a shell
#                                        (iterm/cockpit-window.sh --dashboard runs it, and
#                                        starts that shell when this exits)
#
# ALT s LISTS NEW ROWS ONLY. Jumping to a live instance is Alt a's job, and resuming
# is the startup dashboard's -- so from Alt s, LIVE and RESUME were a list to scroll
# past on the way to the one thing it is pressed for. The dashboard keeps all three.
#
# ---------------------------------------------------------------------------------
# WHY ONE SESSION AND NOT ONE PER REPO
#
# `tmux list-panes -a` is SESSION-scoped and returns every pane across every window.
# One session with a window per repo keeps the Alt a fleet switcher working with no
# changes at all; per-repo tmux SESSIONS would make every instance outside the
# current one invisible to it.
#
# PROCESS BUDGET
#
# Conversation history lives in ~/.claude/projects/<encoded-cwd>/<session>.jsonl and
# there are dozens of files for a busy repo. Reading a title out of each separately
# would be ~50 process spawns on every press. Instead: ONE `ls -t` picks the newest
# across all repos, ONE `grep -m1` pulls the first user message from only the files
# whose title is not already cached, and ONE `jq` decodes them all. Warm, that is a
# single spawn regardless of how many repos exist.
# ---------------------------------------------------------------------------------

set -u
. "${BASH_SOURCE[0]%/*/*}/lib/claude-lib.sh"
HOOKS="${BASH_SOURCE[0]%/*/*}"

opt_rows=0
case "${1:-}" in --rows) opt_rows=1 ;; esac

startup="${CLAUDE_LAUNCHER_STARTUP:-0}"
# Keyed on startup rather than a flag of its own: there are exactly two callers, and
# the --rows child fzf reloads from inherits the variable, so both draws agree.
new_only=1; [ "$startup" = "1" ] && new_only=0
projects="${CLAUDE_PROJECTS_DIR:-$HOME/.claude/projects}"
MAX_RESUME="${CLAUDE_MAX_RESUME:-10}"
DRILL_MAX="${CLAUDE_DRILL_MAX:-15}"
TITLE_PROBE="${CLAUDE_TITLE_PROBE:-3}"
TAB=$'\t'

# Seed the bar once, on session start only. At tmux startup no Claude session
# exists, so no hook has fired, and without this the bar would show whatever the
# previous session left behind -- "2 running" after a reboot that killed them.
if [ "$opt_rows" -eq 0 ] && [ "$startup" = "1" ]; then
    "$CLAUDE_TIMEOUT" 10 "$HOOKS/fleet/claude-fleet-update.sh" --refresh >/dev/null 2>&1 &
fi

build_rows() {
    local name path owner fam enc pane emoji proj win when i f d base sid repo total rp t title
    local -A repo_of=() family_of=() fam_name=()
    local dirs=() names=() paths=() globs=()
    local drill="${CLAUDE_LAUNCHER_DRILL:-}"

    if [ "$new_only" -eq 1 ]; then
        while IFS="$TAB" read -r name path owner; do
            [ -n "$name" ] && [ -z "$owner" ] || continue
            printf 'new%s%s%sNEW     + %s\n' "$TAB" "$path" "$TAB" "$name"
        done < <(. "$HOOKS/pickers/claude-repos.sh" 2>/dev/null)
        return 0
    fi

    while IFS="$TAB" read -r name path owner; do
        [ -n "$name" ] || continue
        # A worktree gets NO new row: you start new work in a repo, not in a scratch
        # checkout. It is still registered below, which is the point of column three.
        [ -n "$owner" ] || { names+=("$name"); paths+=("$path"); }
        # Claude Code encodes a cwd into a project-dir name by replacing every
        # non-alphanumeric character with a dash. Encoding forward is unambiguous;
        # decoding backward is not, so always go this direction. A parameter
        # expansion, not printf|sed -- that ran once PER REPO.
        enc="${path//[^A-Za-z0-9]/-}"
        repo_of["$enc"]="$path"
        # The FAMILY is the repo a conversation belongs to: itself for a repo, the
        # owner for a worktree. RESUME groups by it, so one row covers a repo and
        # every worktree under it instead of several competing for the same cap.
        fam="${owner:-$path}"
        family_of["$enc"]="$fam"
        fam_name["$fam"]="${fam##*/}"
        [ -d "$projects/$enc" ] && dirs+=("$enc")
    done < <(. "$HOOKS/pickers/claude-repos.sh" 2>/dev/null)

    # --- LIVE ---------------------------------------------------------------------
    # SKIPPED IN A DRILL: that level answers one question -- which conversation of
    # this repo -- and jumping to a running instance is what the top level and Alt a
    # are for. It also means the drill costs no screen capture at all.
    if [ -z "$drill" ]; then
        while IFS="$TAB" read -r pane emoji proj win when; do
            [ -n "$pane" ] || continue
            printf 'focus%s%s%sLIVE    %s %-22s %-16s %s\n' \
                "$TAB" "$pane" "$TAB" "$emoji" "$proj" "$win" "$when"
        done < <("$HOOKS/fleet/claude-instance-rows.sh" $rows_scrape 2>/dev/null)
    fi

    # --- RESUME -------------------------------------------------------------------
    # A conversation's title is its FIRST user message, and that never changes once
    # written -- so a title, once known, is known for good. ~/.claude/status/
    # .resume-titles keeps one "<relative path><TAB><title>" line per file. Only
    # files not in the cache are read.
    #
    # A file with NO user message is cached too, as "<none>" -- a string no real
    # title can be, because the jq strips every <...>. Without it, one summary-only
    # file in the window kept the grep, the jq and the mv on every press.
    #
    # Relative paths on purpose: grep -H's "file:match" separator ends at the first
    # colon, and a relative path here has none.
    if [ "${#dirs[@]}" -gt 0 ] && cd "$projects" 2>/dev/null; then
        for f in "${dirs[@]}"; do globs+=("$f"/*.jsonl); done
        local -a all=() cand=() missing=()
        local -A title_of=() seen=() count_of=() fam_done=()
        local cache="$CLAUDE_DIR/.resume-titles" NEG="<none>"

        # Newest first, across every dir. NOT sliced: the full list is what counts a
        # family's conversations and what keeps the cache rewrite honest.
        #
        # THE `--` IS NOT OPTIONAL HERE, AND IT IS A macOS-ONLY TRAP. Claude Code
        # encodes a cwd by replacing every non-alphanumeric character with a dash,
        # so on this machine EVERY project directory name starts with one:
        # /Users/mk/projects/DevDash -> -Users-mk-projects-DevDash. `ls` reads that
        # first argument as an option bundle and dies with "unrecognized option",
        # straight into the 2>/dev/null -- so `all` came back empty and the whole
        # RESUME group silently did not exist. On the Windows machine the paths
        # began with a drive letter (C--Source-Code-...), so this could never fire
        # there. Caught 2026-09-10 by a launcher that listed NEW rows and nothing
        # else.
        mapfile -t all < <(ls -t -- "${globs[@]}" 2>/dev/null)

        for rp in "${all[@]}"; do
            d="${rp%%/*}"; fam="${family_of[$d]:-}"
            [ -n "$fam" ] || continue
            count_of[$fam]=$(( ${count_of[$fam]:-0} + 1 ))
            if [ -n "$drill" ]; then
                [ "$fam" = "$drill" ] || continue
                [ "${#cand[@]}" -lt "$DRILL_MAX" ] && cand+=("$rp")
            else
                [ "${seen[$fam]:-0}" -lt "$TITLE_PROBE" ] || continue
                seen[$fam]=$(( ${seen[$fam]:-0} + 1 )); cand+=("$rp")
            fi
        done

        if [ -r "$cache" ]; then
            while IFS="$TAB" read -r rp t; do
                [ -n "$rp" ] || continue
                # A negative entry lapses once the file has been written again.
                # -nt is whole-second, which is fine as a cache validator: a
                # same-second change reads as "not newer" and forces a re-read.
                [ "$t" = "$NEG" ] && [ "$rp" -nt "$cache" ] && continue
                title_of["$rp"]="$t"
            done < "$cache"
        fi
        for rp in "${cand[@]}"; do
            [ -n "${title_of[$rp]+set}" ] || missing+=("$rp")
        done

        if [ "${#missing[@]}" -gt 0 ]; then
            # ONE grep pulls the first user message of each missing file; ONE jq
            # turns each "file:json" line into TWO output lines -- the file, then
            # the title -- so there is nothing to paste apart.
            #
            # `--` AGAIN, AND FOR THE SAME REASON AS THE `ls` ABOVE: every one of
            # these relative paths starts with a dash, because Claude Code encodes a
            # cwd by replacing non-alphanumerics and this machine's cwds start with
            # `/`. Without it grep read the first path as an option bundle, matched
            # nothing, and every file was cached as "<none>" -- so the RESUME group
            # was empty and STAYED empty, because a negative cache entry is
            # remembered. Any command handed these paths needs the guard; there are
            # exactly two, and tests/pickers-test.sh drives both against a fixture
            # whose directory name begins with a dash.
            while IFS= read -r rp && IFS= read -r t; do
                [ -n "$rp" ] && title_of["$rp"]="$t"
            done < <(grep -m1 -H '"type":"user"' -- "${missing[@]}" 2>/dev/null | jq -R -r '
                (index(":")) as $i
                | if $i == null then empty else
                    .[:$i],
                    ( .[$i+1:] | (fromjson? // {})
                      | (if (.message.content | type) == "string"
                         then .message.content
                         else ([.message.content[]? | select(.type == "text") | .text] | join(" "))
                         end) // ""
                      | gsub("<[^>]*>"; "")
                      | gsub("[[:space:]]+"; " ")
                      | if test("Caveat: The messages below") then "(local command session)" else . end
                      | ltrimstr(" ") | .[0:58] )
                  end' 2>/dev/null)
            for rp in "${missing[@]}"; do
                [ -n "${title_of[$rp]+set}" ] || title_of["$rp"]="$NEG"
            done
            # Rewritten from EVERYTHING STILL ON DISK, not from the window: the two
            # levels want different windows, and writing the window back would make
            # them evict each other's titles on every Enter and Esc -- a fresh grep
            # and jq per keypress, the exact cost this cache exists to avoid.
            #
            # THE TRAILING `:` IS LOAD-BEARING. A group's exit status is its last
            # command's, and `all` ends on the OLDEST file, which is never a
            # candidate and so has no title -- without the `:` the group reported 1
            # and the `&& mv` never ran, so the cache silently stopped being written.
            {
                for rp in "${all[@]}"; do
                    [ -n "${title_of[$rp]+set}" ] && printf '%s\t%s\n' "$rp" "${title_of[$rp]}"
                done
                :
            } > "$cache.tmp-$$" 2>/dev/null && mv -f "$cache.tmp-$$" "$cache" 2>/dev/null
        fi

        if [ -n "$drill" ]; then
            # ONE FAMILY'S CONVERSATIONS, newest first, whichever checkout they
            # belong to. The name column carries the PROJECT DIR's basename rather
            # than the family's, so the repo and each worktree are told apart.
            printf 'back%s%s%s<<      .. all repos\n' "$TAB" "$drill" "$TAB"
            for rp in "${cand[@]}"; do
                [ -n "${title_of[$rp]+set}" ] || continue
                [ "${title_of[$rp]}" = "$NEG" ] && continue
                d="${rp%%/*}"; base="${rp##*/}"; sid="${base%.jsonl}"
                repo="${repo_of[$d]:-}"; [ -n "$repo" ] || continue
                title="${title_of[$rp]}"; [ -n "$title" ] || title="(no prompt)"
                printf 'resume%s%s|%s%sRESUME  ~ %-22s %s\n' \
                    "$TAB" "$repo" "$sid" "$TAB" "${repo##*/}" "$title"
            done
        else
            total=0
            for rp in "${cand[@]}"; do
                [ -n "${title_of[$rp]+set}" ] || continue
                [ "${title_of[$rp]}" = "$NEG" ] && continue
                d="${rp%%/*}"; fam="${family_of[$d]:-}"
                [ -n "$fam" ] || continue
                [ -n "${fam_done[$fam]+set}" ] && continue
                [ "$total" -lt "$MAX_RESUME" ] || break
                fam_done[$fam]=1; total=$(( total + 1 ))
                printf 'family%s%s%sRESUME  ~ %-22s %3d  %s\n' \
                    "$TAB" "$fam" "$TAB" "${fam_name[$fam]}" "${count_of[$fam]}" "${title_of[$rp]}"
            done
        fi
    fi

    # --- NEW ----------------------------------------------------------------------
    # Repos only -- `names` never held a worktree. Skipped in a drill, which is a
    # list of one repo's conversations and not a place to start anything.
    if [ -z "$drill" ]; then
        for i in "${!names[@]}"; do
            printf 'new%s%s%sNEW     + %s\n' "$TAB" "${paths[$i]}" "$TAB" "${names[$i]}"
        done
    fi
}

# fzf start:reload lands here and stops. It is a CHILD of a picker, so it must not
# seed the bar and must not draw a picker.
rows_scrape="--no-scrape"
if [ "$opt_rows" -eq 1 ]; then
    rows_scrape=""
    build_rows
    exit 0
fi

WITH_SHELL="$CLAUDE_HOOKS_BASH -c"

# Every window name in the session, as "|a|b|c|", so the search below is a case
# pattern and no forks.
window_names_joined() {
    local n out="|"
    while IFS= read -r n; do [ -n "$n" ] && out="$out$n|"; done \
        < <(ctmux list-windows -a -F '#{window_name}')
    printf '%s' "$out"
}

# Open a WINDOW for a repo and run a command in it.
#
# IT ALWAYS CREATES, AND NEVER NAVIGATES TO AN EXISTING ONE. It used to begin by
# asking whether a window of this name existed and focusing it -- so NEW on a repo
# that already had one silently did nothing, and RESUME never ran
# `claude --resume <sid>` either. There are exactly two callers and both mean "open
# one"; jumping to something already running is what LIVE and Alt a are for.
#
# A "~2" suffix is safe because A WINDOW NAME IS A DISPLAY LABEL, not identity.
# Identity everywhere here is the pane cwd and the hook state files.
open_window() {
    local name="$1" path="$2" cmd="$3" taken free n
    taken=$(window_names_joined)
    free="$name"; n=2
    while :; do
        case "$taken" in *"|$free|"*) ;; *) break ;; esac
        free="$name~$n"; n=$((n + 1))
        [ "$n" -gt 99 ] && return 1
    done
    # BY ID FROM HERE ON. A window NAME is a display label -- claude-live-panes.sh
    # rewrites it to "<alias>: <topic>" as soon as the first hook fires -- so a name
    # captured now can name a different window by the time `claude` is typed into it.
    local wid
    wid=$(ctmux new-window -n "$free" -c "$path" -P -F '#{window_id}') || return 1
    [ -n "$wid" ] || return 1
    # NO `set -w automatic-rename off` HERE, AND THAT IS DELIBERATE -- it was three
    # times redundant and is gone. Measured on tmux 3.5a with `-f /dev/null`, so the
    # repo's own config could not colour the answer: the global default really is
    # `on`, `new-window -n <name>` sets the WINDOW option to `off` by itself, and
    # `rename-window` does the same. The window above is always created with -n, and
    # `tmux.conf` sets it off globally on top of that. The name is ours from here
    # regardless.
    # The shell in a brand-new pane is not ready to accept input instantly.
    sleep 1
    ctmux send-keys -t "$wid" "$cmd" Enter
}

while :; do
    rows=$(build_rows)

    if [ -z "$rows" ]; then
        # On startup this has to land in a shell rather than sit on a dead end.
        if [ "$startup" = "1" ]; then
            printf '%s\n  %sNo repos found.%s\n' "${CT_ESC}[H${CT_ESC}[2J" "$CT_SGR_DIM" "$CT_RESET"
            exit 0
        fi
        ct_empty_state "No repos found." || exit 0
        continue
    fi

    # The drill says so in the prompt and the header: it is the one place where Esc
    # does something other than close, and nothing else on screen tells them apart.
    if [ -n "${CLAUDE_LAUNCHER_DRILL:-}" ]; then
        fzf_prompt="${CLAUDE_LAUNCHER_DRILL##*/} > "
        fzf_header="Enter resumes - Esc goes back - $CLAUDE_FZF_KEYHINT"
    else
        fzf_prompt='claude > '
        if [ "$startup" = "1" ]; then fzf_header="Enter opens - Esc drops to a shell - $CLAUDE_FZF_KEYHINT"
        else                          fzf_header="Enter opens - Esc closes - $CLAUDE_FZF_KEYHINT"; fi
    fi

    sel=$(printf '%s\n' "$rows" | fzf \
        --with-shell "$WITH_SHELL" \
        "${CLAUDE_FZF_OPTS[@]}" \
        --ansi --delimiter="$TAB" --with-nth=3.. \
        --prompt="$fzf_prompt" --header="$fzf_header" \
        --bind "start:reload($HOOKS/pickers/claude-launcher.sh --rows)" \
        --bind "ctrl-r:reload($HOOKS/pickers/claude-launcher.sh --rows)+refresh-preview" \
        --bind "$(ct_fzf_close_bind alt-s)" \
        --preview "$HOOKS/pickers/claude-launcher-preview.sh {1} {2}" \
        --preview-window="$CLAUDE_FZF_PREVIEW") || sel=""

    if [ -z "$sel" ]; then
        # Esc INSIDE A DRILL goes back up rather than closing: the drill is a level
        # of this list, not a picker of its own, and closing outright would make
        # Enter feel like a trapdoor. Checked before the startup branch so it holds
        # on the dashboard too.
        if [ -n "${CLAUDE_LAUNCHER_DRILL:-}" ]; then
            CLAUDE_LAUNCHER_DRILL=""; export CLAUDE_LAUNCHER_DRILL
            continue
        fi
        # Both callers just end here. On the dashboard, cockpit-window.sh starts the
        # shell: exec'ing one from here left its wrapper waiting underneath, so `exit`
        # at that shell opened a second one instead of closing the window.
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
        # The two level changes. EXPORTED because fzf's start:reload runs this script
        # again as a child, and that child builds the rows -- an unexported variable
        # would draw the top level a beat after the parent drew the drill.
        family)
            CLAUDE_LAUNCHER_DRILL="$payload"; export CLAUDE_LAUNCHER_DRILL; continue ;;
        back)
            CLAUDE_LAUNCHER_DRILL=""; export CLAUDE_LAUNCHER_DRILL; continue ;;
    esac

    # EXIT unless we ARE the main window's dashboard. From Alt s this is a popup and
    # every action above has already moved focus elsewhere. On the startup path the
    # loop must stay: that pane IS the main window's only pane, and exiting would
    # close it and take the dashboard with it.
    [ "$startup" = "1" ] || exit 0
done
