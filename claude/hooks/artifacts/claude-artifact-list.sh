#!/opt/homebrew/bin/bash
# Lists discoverable HTML and SVG artifacts for a conversation, one per line:
#
#   <kind><TAB><abs_path><TAB><display>
#
# Five groups, in priority order:
#   1. changed     modified or untracked *.html / *.htm / *.svg in <repo>
#                  (tracked edits first, then untracked; git -z keeps spaces unquoted)
#   2. published   pages this session published (Artifact tool or MCP), as archived
#                  by claude-artifact-archive.sh (decision 33), newest first
#   3. archive     every other page archived for <repo>'s project, by any session,
#                  newest first, from each folder's meta.json (decision 42)
#   4. transcript  fenced ```html / ```svg blocks in <transcript>, newest block first,
#                  materialised under ~/.claude/status/artifacts/<sid>/ and cached by
#                  transcript mtime+size
#   5. repo        other *.html / *.htm / *.svg files in <repo>, newest mtime first
#
# <display> is what the picker shows: a short kind marker, then a title. Published and
# archived pages show their title; files show their path (a <title> would cost a read
# per row on every press).
#
#   claude-artifact-list.sh [repo] [transcript] [sid]
#   . claude-artifact-list.sh; claude_artifact_list "$repo" "$transcript" "$sid"

[ -n "${CLAUDE_ARTIFACT_LIST_LOADED:-}" ] && return 0
CLAUDE_ARTIFACT_LIST_LOADED=1
. "${BASH_SOURCE[0]%/*/*}/lib/claude-lib.sh"

CLAUDE_FD=/opt/homebrew/bin/fd
CLAUDE_GSTAT=/opt/homebrew/bin/gstat
if [ -z "${CLAUDE_JQ:-}" ]; then
    CLAUDE_JQ=/usr/bin/jq
    [ -x /opt/homebrew/bin/jq ] && CLAUDE_JQ=/opt/homebrew/bin/jq
fi

CLAUDE_ARTIFACT_REPO_MAX="${CLAUDE_ARTIFACT_REPO_MAX:-40}"
CLAUDE_ARTIFACT_ARCHIVE_MAX="${CLAUDE_ARTIFACT_ARCHIVE_MAX:-40}"

# The picker's header. Here, not in the picker, because the popup sizes itself before
# the picker runs and the header is one of the widths it has to fit. Keep it short.
CLAUDE_ARTIFACT_HEADER='Enter view, ^e nvim, ^o browser, Esc'

_al_is_markup() {
    local p="${1#./}" low
    case "/$p/" in
        */.git/*|*/node_modules/*|*/dist/*|*/build/*|*/.next/*|*/target/*|*/vendor/*|*/.claude/*) return 1 ;;
    esac
    low="${p##*/}"
    low="${low,,}"
    case "$low" in
        *.html|*.htm|*.svg) return 0 ;;
        *) return 1 ;;
    esac
}

# The archive's rows for one project, newest first, at most CLAUDE_ARTIFACT_ARCHIVE_MAX.
# Builtins only: Alt v runs this on every press, and a jq over every meta.json would be
# a spawn per press. meta.json is written by jq, one field per line, so a line match
# is enough; a title's \" and \\ are undone, anything rarer shows as written.
# Paths already in seen[] (the caller's) are skipped. Prints <published><TAB><row>.
_al_archive_rows() {
    local dir="$1" tab=$'\t' meta line key val title when page ver cver path
    local -a found=()
    for meta in "$dir"/*/meta.json; do
        [ -r "$meta" ] || continue
        title="" when="" page="" ver="" cver=""
        while IFS= read -r line; do
            [[ $line =~ ^[[:space:]]*\"([a-z_]+)\":[[:space:]]*\"(.*)\",?[[:space:]]*$ ]] || continue
            key="${BASH_REMATCH[1]}" val="${BASH_REMATCH[2]}"
            case "$key" in
                title) title="$val" ;;
                published) when="$val" ;;
                page) page="$val" ;;
                version) ver="$val" ;;
                content_version) cver="$val" ;;
            esac
        done < "$meta"
        page="${page:-index.html}"
        case "/$page/" in */../*|//*) continue ;; esac
        path="${meta%/meta.json}/$page"
        [ -f "$path" ] || continue
        [ -n "${seen[$path]+set}" ] && continue
        title="${title//\\\\/$'\x01'}"
        title="${title//\\\"/\"}"
        title="${title//$'\x01'/\\}"
        title="${title//[[:cntrl:]]/ }"
        [ -n "$title" ] || { title="${path%/*}"; title="${title##*/}"; }
        [ -n "$ver" ] && [ "${cver:-$ver}" != "$ver" ] && title="$title (older copy)"
        found+=("${when}${tab}archive${tab}${path}${tab}arch    ${title}")
    done
    [ "${#found[@]}" -gt 0 ] || return 0
    # Newest first: ISO 8601 times sort as strings. An insertion sort, not a spawn.
    local -a sorted=()
    local item i n
    for item in "${found[@]}"; do
        n=${#sorted[@]}
        for (( i = n; i > 0; i-- )); do
            [[ ${item%%$tab*} > ${sorted[i-1]%%$tab*} ]] || break
            sorted[i]="${sorted[i-1]}"
        done
        sorted[i]="$item"
    done
    n=0
    for item in "${sorted[@]}"; do
        [ "$n" -lt "$CLAUDE_ARTIFACT_ARCHIVE_MAX" ] || break
        printf '%s\n' "${item#*$tab}"
        n=$((n + 1))
    done
}

claude_artifact_list() {
    local repo="${1:-}" transcript="${2:-}" sid="${3:-session}"
    local tab=$'\t' entry xy path abs stamp want_stamp cache_dir
    local idx ext title body out_file rel mtime
    local -a tracked=() untracked=() tx_lines=() repo_candidates=()
    local -A seen=()

    # --- 1. modified and untracked HTML/SVG in the repo ----------------------------
    if [ -n "$repo" ] && [ -d "$repo" ]; then
        while IFS= read -r -d '' entry; do
            xy="${entry:0:2}"
            path="${entry:3}"
            case "$xy" in '!!'|' D'|'D '|'DD') continue ;; esac
            _al_is_markup "$path" || continue
            abs="$repo/$path"
            [ -f "$abs" ] || continue
            seen["$abs"]=1
            if [ "$xy" = "??" ]; then
                untracked+=("changed${tab}${abs}${tab}${xy}      ${path}")
            else
                tracked+=("changed${tab}${abs}${tab}${xy}      ${path}")
            fi
        done < <("$CLAUDE_TIMEOUT" 3 git -C "$repo" status --porcelain=v1 -uall --no-renames -z 2>/dev/null)

        [ "${#tracked[@]}" -gt 0 ]   && printf '%s\n' "${tracked[@]}"
        [ "${#untracked[@]}" -gt 0 ] && printf '%s\n' "${untracked[@]}"
    fi

    # --- 2. pages this session published, from the archive's list ------------------
    # Written by the Stop hook claude-artifact-archive.sh; read here with builtins.
    local psid="${sid//[^a-zA-Z0-9_-]/_}"
    if [ -n "$psid" ] && [ -r "$CLAUDE_STATUS_DIR/artifacts/$psid/.published" ]; then
        while IFS= read -r entry; do
            [ -n "$entry" ] || continue
            path="${entry#*$tab}"
            path="${path%%$tab*}"
            [ -f "$path" ] || continue
            [ -n "${seen[$path]+set}" ] && continue
            seen["$path"]=1
            title="${entry##*$tab}"
            printf 'published%s%s%sweb     %s\n' "$tab" "$path" "$tab" "${title#claude.ai  }"
        done < "$CLAUDE_STATUS_DIR/artifacts/$psid/.published"
    fi

    # --- 3. every other page archived for this repo's project ------------------------
    # <project> is the repo's basename, by the rule claude-artifact-archive.sh uses.
    if [ -n "$repo" ]; then
        local project="${repo##*/}"
        project="${project//[^a-zA-Z0-9._-]/_}"
        local archive_dir="${CLAUDE_ARTIFACT_ARCHIVE:-$HOME/projects/claude-artifacts}/$project"
        [ -n "$project" ] && [ -d "$archive_dir" ] && _al_archive_rows "$archive_dir"
    fi

    # --- 4. fenced ```html / ```svg blocks in the session transcript ----------------
    if [ -n "$transcript" ] && [ -r "$transcript" ]; then
        # Sanitise sid so nothing outside artifacts/ can be addressed.
        sid="${sid//[^a-zA-Z0-9_-]/_}"
        [ -n "$sid" ] || sid="session"
        cache_dir="$CLAUDE_STATUS_DIR/artifacts/$sid"
        [ -d "$cache_dir" ] || mkdir -p "$cache_dir" 2>/dev/null

        want_stamp=$("$CLAUDE_TIMEOUT" 3 "$CLAUDE_GSTAT" -c '%Y|%s' -- "$transcript" 2>/dev/null)
        stamp=""
        [ -r "$cache_dir/.stamp" ] && { IFS= read -r stamp < "$cache_dir/.stamp" || :; }

        if [ -z "$want_stamp" ] || [ "$stamp" != "$want_stamp" ] || [ ! -r "$cache_dir/.rows" ]; then
            rm -f "$cache_dir"/block-* "$cache_dir/.rows" "$cache_dir/.stamp" 2>/dev/null
            idx=0
            tx_lines=()
            while IFS="$tab" read -r -d '' ext title body; do
                [ -n "$ext" ] || continue
                body="${body#|}"
                idx=$((idx + 1))
                printf -v out_file '%s/block-%03d.%s' "$cache_dir" "$idx" "$ext"
                printf '%s\n' "$body" > "$out_file" 2>/dev/null || continue
                tx_lines+=("transcript${tab}${out_file}${tab}chat #${idx}  ${title} (.${ext})")
            done < <("$CLAUDE_TIMEOUT" 5 "$CLAUDE_JQ" -j -L "$CLAUDE_HOOKS/lib" \
                'include "claude-artifacts"; artifact_records' -- "$transcript" 2>/dev/null)

            # Newest block first: the latest iteration in the conversation sits on top.
            : > "$cache_dir/.rows.tmp-$$" 2>/dev/null
            for (( i=${#tx_lines[@]}-1; i>=0; i-- )); do
                printf '%s\n' "${tx_lines[$i]}" >> "$cache_dir/.rows.tmp-$$"
            done
            mv -f "$cache_dir/.rows.tmp-$$" "$cache_dir/.rows" 2>/dev/null
            [ -n "$want_stamp" ] && printf '%s\n' "$want_stamp" > "$cache_dir/.stamp" 2>/dev/null
        fi

        if [ -s "$cache_dir/.rows" ]; then
            while IFS= read -r entry; do
                [ -n "$entry" ] && printf '%s\n' "$entry"
            done < "$cache_dir/.rows"
        fi
    fi

    # --- 5. clean HTML/SVG files in the repo, newest first --------------------------
    if [ -n "$repo" ] && [ -d "$repo" ] && [ -x "$CLAUDE_FD" ]; then
        while IFS= read -r -d '' rel; do
            case "$rel" in
                /*) abs="$rel"; rel="${abs#"$repo"/}" ;;
                *)  rel="${rel#./}"; abs="$repo/$rel" ;;
            esac
            _al_is_markup "$rel" || continue
            [ -n "${seen[$abs]+set}" ] && continue
            [ -f "$abs" ] || continue
            repo_candidates+=("$abs")
        done < <("$CLAUDE_TIMEOUT" 3 "$CLAUDE_FD" --type f --print0 \
            -e html -e htm -e svg \
            --max-results "$CLAUDE_ARTIFACT_REPO_MAX" \
            --exclude .git --exclude node_modules --exclude dist --exclude build \
            --exclude .next --exclude target --exclude vendor --exclude .claude \
            -- . "$repo" 2>/dev/null)

        if [ "${#repo_candidates[@]}" -gt 0 ]; then
            while IFS="$tab" read -r mtime abs; do
                [ -n "$abs" ] || continue
                rel="${abs#"$repo"/}"
                printf 'repo%s%s%srepo    %s\n' "$tab" "$abs" "$tab" "$rel"
            done < <("$CLAUDE_TIMEOUT" 3 "$CLAUDE_GSTAT" -c "%Y${tab}%n" -- "${repo_candidates[@]}" 2>/dev/null \
                | sort -rn)
        fi
    fi
    return 0
}

# The conversation a key was pressed for, for the toggle, the popup and the picker.
# Needs claude-resolve-pane.sh sourced first. Pressed in a pane with @claude-role (an
# editor or helper), it steps onto the window's first pane without one. Sets
# ART_PANE, ART_REPO, ART_SID and ART_TRANSCRIPT (either may be empty); 1 when no
# pane can be resolved.
claude_artifact_context() {
    ART_PANE="" ART_REPO="" ART_SID="" ART_TRANSCRIPT=""
    claude_resolve_pane "${1:-}" || return 1
    local pane="$RESOLVED_PANE" role p r cand
    role=$(ctmux display -p -t "$pane" '#{@claude-role}')
    if [ -n "$role" ] && [ -n "$RESOLVED_WINDOW" ]; then
        # Role last in the format (CLAUDE.md): an empty field mid-line shifts the rest.
        while IFS=$'\t' read -r p r; do
            [ -n "$p" ] || continue
            [ -z "$r" ] && { pane="$p"; break; }
        done < <(ctmux list-panes -t "$RESOLVED_WINDOW" -F "#{pane_id}"$'\t'"#{@claude-role}")
        claude_resolve_pane "$pane" || return 1
    fi
    ART_PANE="$RESOLVED_PANE"
    ART_REPO="$RESOLVED_REPO"
    ART_SID="${SESSION_ID[$ART_PANE]:-}"
    if [ -n "$ART_SID" ] && [ -n "$RESOLVED_CWD" ]; then
        cand="${CLAUDE_PROJECTS_DIR:-$HOME/.claude/projects}/${RESOLVED_CWD//[^a-zA-Z0-9]/-}/$ART_SID.jsonl"
        [ -r "$cand" ] && ART_TRANSCRIPT="$cand"
    fi
    return 0
}

if [ "${BASH_SOURCE[0]}" = "$0" ]; then
    claude_artifact_list "${1:-}" "${2:-}" "${3:-}"
    exit $?
fi
