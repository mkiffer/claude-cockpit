#!/opt/homebrew/bin/bash
# The Stop hook that keeps every published artifact (decision 33), run again at
# SessionEnd to catch what the last Stop missed (decision 35). Reads the part of
# the transcript it has not read yet, finds each page published with the Artifact
# tool or the claude-artifacts MCP server (decision 41), and copies it into the
# artifacts repo, then commits and pushes. Its subagents' transcripts are read in the
# same run, and the pages they published belong to this session (decision 45).
#
#   ~/projects/claude-artifacts/<project>/<page name>-<artifact id>/
#       <page>.html            the published file, as it is on disk at the turn's end
#                              (index.html for an MCP publish)
#       <published paths>      the publish's `files`, at the paths the page asks for
#       meta.json              title, claude.ai link, session, source path, time;
#                              for an MCP page also slug, version, content_version
#   ~/projects/claude-artifacts/INDEX.md   every page, newest first
#
# An archived HTML page is made to work offline and to stay offline wherever it is
# opened (decision 36): each library it loads from a CDN on the list below is fetched
# once into a cache, copied into the page's folder as vendor/<host>/<path>, and the
# page pointed at the copy; and a Content-Security-Policy tag that allows no network
# source goes at the top of its <head>. The published file itself is not touched.
#
# It also lists each archived page for Alt v, in
# ~/.claude/status/artifacts/<session>/.published, so the viewer opens the archived
# copy, which outlives the scratchpad it was written in.
#
# An MCP edit_version carries only the edits, so the page as published is kept outside
# the archive, in ~/.claude/status/artifacts/pristine/<artifact id>/ with the version it
# is, and the edits are replayed on it when the edit's base_version matches. When they
# cannot be, the archive keeps the older copy and says so (decision 41).
#
# A Stop hook, not PostToolUse: tool-use hooks are banned here (CLAUDE.md). Costs one
# perl per turn when no publish call is new; jq and git run only when one is.
#
# The archive repo must already exist ($CLAUDE_ARTIFACT_ARCHIVE to move it); without
# it this exits at once. The push is detached with a timeout, so a slow network never
# holds up a reply; one runs at a time, and at most one starts every
# $CLAUDE_ARTIFACT_PUSH_EVERY seconds (300). A push held back or failed goes up with
# a later one (decision 34).

set -u
. "${BASH_SOURCE[0]%/*/*}/lib/claude-lib.sh"
claude_dirs

ARCHIVE="${CLAUDE_ARTIFACT_ARCHIVE:-$HOME/projects/claude-artifacts}"
[ -d "$ARCHIVE/.git" ] || exit 0
if [ -z "${CLAUDE_JQ:-}" ]; then
    CLAUDE_JQ=/usr/bin/jq
    [ -x /opt/homebrew/bin/jq ] && CLAUDE_JQ=/opt/homebrew/bin/jq
fi
CLAUDE_PERL=/usr/bin/perl
CLAUDE_CURL="${CLAUDE_CURL:-/usr/bin/curl}"
PUSH_EVERY="${CLAUDE_ARTIFACT_PUSH_EVERY:-300}"
case "$PUSH_EVERY" in ''|*[!0-9]*) PUSH_EVERY=300 ;; esac

# The push (decision 34). Detached under a timeout, so a slow network never holds up a
# reply; behind its own lock, which exits rather than waits, so two replies in quick
# succession never push at once; and at most one attempt every $PUSH_EVERY seconds,
# so a run of replies that each publish makes one push, not one each. The stamp holds
# the time of the last attempt and the commit last pushed, read with the builtin; a
# HEAD already pushed starts nothing. `archive_push now` skips the debounce but not
# the lock: SessionEnd's push, the last chance this session gets (decision 35).
archive_push() {
    local stamp="$CLAUDE_STATUS_DIR/artifacts/.push-stamp" now tried=0 pushed="" head
    "$CLAUDE_TIMEOUT" 3 git -C "$ARCHIVE" remote get-url origin >/dev/null 2>&1 || return 0
    head=$("$CLAUDE_TIMEOUT" 3 git -C "$ARCHIVE" rev-parse -q --verify HEAD 2>/dev/null) || return 0
    [ -r "$stamp" ] && { read -r tried pushed < "$stamp" || :; }
    case "$tried" in ''|*[!0-9]*) tried=0 ;; esac
    [ "$head" = "$pushed" ] && return 0
    printf -v now '%(%s)T' -1
    [ "${1:-}" = now ] || [ "$(( now - tried ))" -ge "$PUSH_EVERY" ] || return 0
    (
        # Not the hook: on its way out it must not free the hook's archive lock.
        CLAUDE_LOCKS=() CLAUDE_RMFILES=()
        claude_lock "$CLAUDE_LOCKS_DIR/artifact-push" 90 || exit 0
        printf '%s %s\n' "$now" "$pushed" > "$stamp"
        "$CLAUDE_TIMEOUT" 60 git -C "$ARCHIVE" push -q origin HEAD >/dev/null 2>&1 \
            && printf '%s %s\n' "$now" "$head" > "$stamp"
    ) </dev/null >/dev/null 2>&1 &
}

payload=$(cat)
# Read with bash, not jq: this runs after every reply, and usually finds nothing.
[[ $payload =~ \"transcript_path\"[[:space:]]*:[[:space:]]*\"([^\"]*)\" ]] || exit 0
transcript="${BASH_REMATCH[1]}"
[[ $payload =~ \"session_id\"[[:space:]]*:[[:space:]]*\"([^\"]*)\" ]] || exit 0
sid="${BASH_REMATCH[1]//[^a-zA-Z0-9_-]/_}"
# SessionEnd (a /clear included) runs this too: the same catch-up, then a push that
# does not wait out the debounce, since this session will not reply again.
event=""
[[ $payload =~ \"hook_event_name\"[[:space:]]*:[[:space:]]*\"([^\"]*)\" ]] && event="${BASH_REMATCH[1]}"
session_push() { [ "$event" = SessionEnd ] && archive_push now; exit 0; }
# --- offline pages (decision 36) -----------------------------------------------------
# The CDNs a page may name a library on. Anything else is left as it is, and the
# policy blocks it.
export CLAUDE_CDN_HOSTS='cdn\.jsdelivr\.net|cdnjs\.cloudflare\.com|unpkg\.com'
VENDOR="$CLAUDE_STATUS_DIR/artifacts/vendor"
VENDOR_MAX=10   # new downloads per run, all in one curl
# No network source at all: scripts, styles, fonts and images from the page's own
# folder, data: and blob:, inline code (artifacts are mostly inline), and no form
# posts or <base> rewrites. It does not stop a page navigating itself away, which no
# policy can; the viewer's content rules do (decision 31). Never 'self': Safari
# matches it to every origin on a page opened from file:, so the page would reach the
# network after all (docs/macos-traps.md). file: alone covers the page's folder.
export CLAUDE_ARCHIVE_CSP="default-src file: data: blob: 'unsafe-inline' 'unsafe-eval'; form-action 'none'; base-uri 'none'"

# <page file>. Fetches what the cache lacks (never at SessionEnd: its 1.5s budget),
# copies what the cache has into the page's folder, and rewrites the page.
archive_offline() {
    local page="$1" dir="${1%/*}" url rel code file cfg="" map="" n=0
    local -A rel_of=() tmp_rel=()
    # "<url> US <path under the cache>" for each quoted CDN URL in the page. A URL
    # whose path climbs (/../) or ends in a folder is not one this can store.
    while IFS=$'\x1f' read -r url rel; do
        [ -n "$url" ] && rel_of[$url]="$rel"
    done < <("$CLAUDE_TIMEOUT" 5 "$CLAUDE_PERL" -ne '
        while (m{(?<=["\x27])https://(?:$ENV{CLAUDE_CDN_HOSTS})/[^"\x27\s<>]+}g) {
            my $u = $&; (my $r = $u) =~ s{^https://}{}; $r =~ s{#.*}{};
            $r =~ s{\?}{_q_}g; $r =~ s{[^A-Za-z0-9._\@/+~-]}{_}g;
            next if $r =~ m{(^|/)\.\.?(/|$)} || $r =~ m{/$};
            print "$u\x1f$r\n" unless $seen{$u}++;
        }' "$page")

    if [ "$event" != SessionEnd ]; then
        cfg="$dir/.curl-$$"
        claude_rm_on_exit "$cfg"
        : > "$cfg"
        for url in "${!rel_of[@]}"; do
            rel="${rel_of[$url]}"
            [ -s "$VENDOR/$rel" ] && continue
            [ "$n" -lt "$VENDOR_MAX" ] || break
            n=$((n + 1))
            tmp_rel["$VENDOR/.fetch-$$-$n"]="$rel"
            claude_rm_on_exit "$VENDOR/.fetch-$$-$n"
            printf 'url = "%s"\noutput = "%s"\n' "$url" "$VENDOR/.fetch-$$-$n" >> "$cfg"
        done
        if [ "$n" -gt 0 ] && mkdir -p "$VENDOR" 2>/dev/null; then
            while read -r code file; do
                [ "$code" = 0 ] && [ -s "$file" ] && [ -n "${tmp_rel[$file]:-}" ] || continue
                rel="${tmp_rel[$file]}"
                mkdir -p "$VENDOR/${rel%/*}" 2>/dev/null && mv -f "$file" "$VENDOR/$rel"
            done < <("$CLAUDE_TIMEOUT" 20 "$CLAUDE_CURL" -K "$cfg" --parallel --parallel-max 4 \
                -fsSL --proto =https --proto-redir =https --max-time 15 --max-filesize 5000000 \
                -w '%{exitcode} %{filename_effective}\n' 2>/dev/null)
        fi
    fi

    map="$dir/.vendor-map-$$"
    claude_rm_on_exit "$map"
    : > "$map"
    for url in "${!rel_of[@]}"; do
        rel="${rel_of[$url]}"
        [ -s "$VENDOR/$rel" ] || continue
        mkdir -p "$dir/vendor/${rel%/*}" 2>/dev/null && cp -f "$VENDOR/$rel" "$dir/vendor/$rel" 2>/dev/null \
            && printf '%s\x1f%s\n' "$url" "$rel" >> "$map"
    done
    "$CLAUDE_TIMEOUT" 5 "$CLAUDE_PERL" -e '
        my ($page, $map) = @ARGV; my %to;
        open(my $m, "<", $map) or exit 1;
        while (<$m>) { chomp; my ($u, $r) = split /\x1f/; $to{$u} = $r }
        local $/; open(my $f, "<", $page) or exit 1; my $d = <$f>; close $f;
        for my $u (sort { length($b) <=> length($a) } keys %to) {
            my $q = quotemeta $u; $d =~ s{(?<=["\x27])$q(?=["\x27])}{./vendor/$to{$u}}g;
        }
        my $tag = qq{<meta http-equiv="Content-Security-Policy" content="$ENV{CLAUDE_ARCHIVE_CSP}">};
        $d =~ s{(<head\b[^>]*>)}{$1$tag}i or $d =~ s{(<html\b[^>]*>)}{$1<head>$tag</head>}i
            or $d = "$tag\n$d";
        open($f, ">", $page) or exit 1; print $f $d; close $f;
    ' "$page" "$map" 2>/dev/null
    rm -f ${cfg:+"$cfg"} "$map" 2>/dev/null
}

cwd=""
[[ $payload =~ \"cwd\"[[:space:]]*:[[:space:]]*\"([^\"]*)\" ]] && cwd="${BASH_REMATCH[1]}"
[ -n "$sid" ] && [ -r "$transcript" ] || exit 0

# One archiver at a time across sessions, or two commits race for git's index lock.
# A busy lock exits without moving the offset, so the next turn picks the work up.
claude_lock "$CLAUDE_LOCKS_DIR/artifact-archive" 120 || exit 0

state_dir="$CLAUDE_STATUS_DIR/artifacts/$sid"
[ -d "$state_dir" ] || mkdir -p "$state_dir" 2>/dev/null
offset=0
[ -r "$state_dir/.archived-offset" ] && { IFS= read -r offset < "$state_dir/.archived-offset" || :; }
case "$offset" in ''|*[!0-9]*) offset=0 ;; esac

# Pages a subagent published (decision 45). An in-process subagent's calls are in its
# own transcript, <transcript without .jsonl>/subagents/agent-<id>.jsonl (Claude Code's
# layout, not ours), never in the session's. Each is read here, in this same run, from
# its own offset in $state_dir/subagents/<agent-id>; its pages belong to this session.
# At most SUBAGENT_MAX of them with new lines are read a run; the rest keep their
# offsets and wait for the next one.
SUBAGENT_MAX=8
sub_state="$state_dir/subagents"
sub_files=() sub_names=() sub_offsets=()
for sub in "${transcript%.jsonl}"/subagents/agent-*.jsonl; do
    [ -f "$sub" ] || continue
    name="${sub##*/}"; name="${name%.jsonl}"; name="${name//[^a-zA-Z0-9_-]/_}"
    o=0
    [ -r "$sub_state/$name" ] && { IFS= read -r o < "$sub_state/$name" || :; }
    case "$o" in ''|*[!0-9]*) o=0 ;; esac
    sub_files+=("$sub" "$o") sub_names+=("$name") sub_offsets+=("$o")
done

chunk="$state_dir/.archive-chunk-$$"
claude_rm_on_exit "$chunk"
# One perl for the session's transcript and every subagent's: the complete lines after
# each one's offset, and each new offset, one a line, the session's first. The chunk is
# written only if those lines name the Artifact tool or one of the MCP server's three
# publishing tools, so most turns end here. Plain substring tests: the MCP names are
# matched without their "mcp__<server>" prefix, which a plugin can change. A turn whose
# lines carry a tool list (a ToolSearch result) passes too, and costs one jq that finds
# nothing. A transcript shorter than its offset was replaced, and is read again from
# the start. One chunk for all: tool_use ids are unique across transcripts, so a call
# still pairs with its own result.
offsets_read=$("$CLAUDE_TIMEOUT" 10 "$CLAUDE_PERL" -e '
    my ($out, $max) = splice(@ARGV, 0, 2);
    my ($all, $first, $subs_read) = ("", 1, 0);
    while (@ARGV) {
        my ($path, $off) = splice(@ARGV, 0, 2);
        my $f;
        unless (open($f, "<", $path)) { exit 1 if $first; print "$off\n"; next }
        $off = 0 if -s $f < $off;
        if (!$first && (-s $f == $off || $subs_read >= $max)) { print "$off\n"; next }
        $subs_read++ unless $first;
        $first = 0;
        seek($f, $off, 0);
        local $/; my $d = <$f>; $d = "" unless defined $d;
        my $n = rindex($d, "\n") + 1;
        $d = substr($d, 0, $n);
        $all .= $d if grep { index($d, $_) >= 0 } q("name":"Artifact"),
            q(claude-artifacts__publish_files"), q(claude-artifacts__publish_version"),
            q(claude-artifacts__edit_version");
        print $off + $n, "\n";
    }
    if ($all ne "") { open(my $o, ">", $out) or exit 1; print $o $all; close $o }
' "$chunk" "$SUBAGENT_MAX" "$transcript" "$offset" "${sub_files[@]}")
mapfile -t new_offsets <<< "$offsets_read"
new_offset="${new_offsets[0]:-}"
case "$new_offset" in ''|*[!0-9]*) exit 0 ;; esac

# The session's offset, and each subagent's that moved. Written only once the work
# they cover is done, as the session's always was.
save_offsets() {
    local k o
    printf '%s\n' "$new_offset" > "$state_dir/.archived-offset"
    for k in "${!sub_names[@]}"; do
        o="${new_offsets[k + 1]:-}"
        case "$o" in ''|*[!0-9]*) continue ;; esac
        [ "$o" = "${sub_offsets[k]}" ] && continue
        [ -d "$sub_state" ] || mkdir -p "$sub_state" 2>/dev/null
        printf '%s\n' "$o" > "$sub_state/${sub_names[k]}"
    done
}

if [ ! -s "$chunk" ]; then
    save_offsets
    session_push
fi

# Each successful publish, paired with its result by tool_use id, in fields split by
# the unit separator (0x1f). Not TAB: TAB is IFS whitespace, so `read` folds an empty
# field (no `root`, a removal) into its neighbour and shifts the rest.
#   P <id> <url> <file_path> <root> <time>                       the Artifact tool
#   M <id> <url> <tool> <tool_use id> <slug> <version> <title> <time> <base_version> <arg>
#                                                                 the MCP server: <arg> is
#     the page's source for publish_files (empty if it names no index.html), nothing for
#     publish_version, and the file edited for edit_version
#   F <id> <published path> <source path, empty to remove>
# An Artifact publish whose result does not say "Published ... at <url>" failed, and is
# skipped. An MCP result is a JSON object first and prose after it; one marked
# is_error, or whose leading object has no claude.ai url, failed, and is skipped.
records=$("$CLAUDE_TIMEOUT" 10 "$CLAUDE_JQ" -n -R -r '
    # The shortest prefix ending in "}" that parses: the server has written the object
    # and the prose after it as two blocks, as one with a newline, and as one without.
    def leading_object: . as $text | try fromjson catch
        (($text | split("}")) as $parts
         | first(range(1; $parts | length) | ($parts[0:.] | join("}")) + "}" | try fromjson catch empty)
           // null);
    def field: tostring | gsub("[\u001f\r\n]"; " ");
    [inputs | fromjson? // empty] as $rows
    | ([$rows[] | select(.type == "user") | .message.content[]?
        | select(type == "object" and .type == "tool_result")
        | {key: .tool_use_id,
           value: {failed: (.is_error == true),
                   text: (.content | if type == "array" then (map(.text? // "") | join("\n"))
                                     else (. // "" | tostring) end)}}]
       | from_entries) as $results
    | $rows[] | select(.type == "assistant") | (.timestamp // "") as $ts
    | .message.content[]?
    | select(type == "object" and .type == "tool_use")
    | .input as $in | .id as $tid
    | if .name == "Artifact" then
    select((($in.action // "publish") == "publish") and ($in.asset | not)
             and ($in.type_url | not) and (($in.file_path // "") | test("\\.(html?|md)$")))
    | (($results[.id].text // "")
       | capture("Published .* at (?<url>https://claude\\.ai/[^ ]*artifact/(?<aid>[A-Za-z0-9_-]+))")
       // null) as $m
    | select($m != null)
    | (["P", $m.aid, $m.url, $in.file_path, ($in.root // ""), $ts] | join("\u001f")),
      ( $in.files // {} | if type == "object" then to_entries[] else empty end
        | (.value | if type == "string" then .
                    elif type == "object" and has("from") then .from
                    elif . == null then ""
                    else empty end) as $src
        | ["F", $m.aid, .key, $src] | join("\u001f") )
    else
      (.name | capture("^mcp__.*claude-artifacts__(?<t>publish_files|publish_version|edit_version)$")) as $k
      | ($results[$tid] // {failed: true}) as $r
      | select($r.failed | not)
      | ($r.text | leading_object) as $o
      | select($o | type == "object")
      | (($o.url // "") | tostring
         | capture("^(?<url>https://claude\\.ai/[^ ]*artifact/(?<aid>[A-Za-z0-9_-]+))$")) as $m
      | ($in.files | if type == "array" then [.[] | select(type == "object")] else [] end) as $files
      | ( if $k.t == "publish_files" then (first($files[] | select(.as == "index.html") | .path) // "")
          elif $k.t == "edit_version" then ($in.path // "index.html")
          else "" end ) as $arg
      | (["M", $m.aid, $m.url, $k.t, $tid, ($o.slug // $in.slug // ""), ($o.version // ""),
          ($o.title // $in.title // ""), $ts, ($in.base_version // ""), $arg] | map(field) | join("\u001f")),
        ( select($k.t == "publish_files")
          | ($files[] | select(.as != "index.html" and (.as | type) == "string" and (.path | type) == "string")
             | ["F", $m.aid, .as, .path] | map(field) | join("\u001f")),
            ($in.remove | if type == "array" then .[] else empty end | select(type == "string")
             | ["F", $m.aid, ., ""] | map(field) | join("\u001f")) )
    end
' < "$chunk")

project=""
if [ -n "$cwd" ] && [ -d "$cwd" ]; then
    project=$("$CLAUDE_TIMEOUT" 3 git -C "$cwd" rev-parse --show-toplevel 2>/dev/null)
    [ -n "$project" ] || project="$cwd"
    project="${project##*/}"
fi
project="${project//[^a-zA-Z0-9._-]/_}"
[ -n "$project" ] || project="unknown"

# Paths inside an artifact's folder: relative, and never climbing out of it.
_safe_rel() { case "/$1/" in */../*|//*) return 1 ;; esac; [ -n "$1" ] && [ "${1:0:1}" != "/" ]; }

declare -A dest_of=() root_of=() touched=()
titles=()
rows_file="$state_dir/.published"
PRISTINE="$CLAUDE_STATUS_DIR/artifacts/pristine"

# <folder> <source> <page file> <title, or empty for the page's own> <fallback title>.
# Copies the page in, makes it work offline, lists it for Alt v; sets $kept_title.
keep_page() {
    local dest="$1" src="$2" base="$3" head=""
    kept_title="$4"
    mkdir -p "$dest" 2>/dev/null || return 1
    # Made beside the page and renamed over it, never written in place: the
    # viewer watches the page's folder, sees the rename, and reloads where it was
    # scrolled to (decision 37). A write in place it would miss.
    claude_rm_on_exit "$dest/.$base.tmp-$$"
    cp -f "$src" "$dest/.$base.tmp-$$" 2>/dev/null || return 1
    [[ $base == *.htm* ]] && archive_offline "$dest/.$base.tmp-$$"
    mv -f "$dest/.$base.tmp-$$" "$dest/$base" 2>/dev/null || return 1
    touched[${dest#"$ARCHIVE"/}]=1

    if [ -z "$kept_title" ] && [[ $base == *.htm* ]]; then
        IFS= read -r -d '' -n 8192 head < "$dest/$base" || :
        [[ $head =~ \<title[^\>]*\>([^\<]*)\</title\> ]] && kept_title="${BASH_REMATCH[1]}"
    fi
    [ -n "$kept_title" ] || kept_title="$5"
    titles+=("$kept_title")

    # Alt v's list for this session: newest first, one row per page.
    if [[ $base == *.htm* ]]; then
        local row="published"$'\t'"$dest/$base"$'\t'"claude.ai  $kept_title" old
        {
            printf '%s\n' "$row"
            if [ -r "$rows_file" ]; then
                while IFS= read -r old; do
                    [[ $old == "published"$'\t'"$dest/$base"$'\t'* ]] || printf '%s\n' "$old"
                done < "$rows_file"
            fi
        } > "$rows_file.tmp-$$"
        mv -f "$rows_file.tmp-$$" "$rows_file"
    fi
}

# <folder> then jq --arg pairs: sets those fields of meta.json and keeps the rest. An
# empty value removes its field.
write_meta() {
    local dest="$1" old='{}'
    shift
    [ -r "$dest/meta.json" ] && old=$(<"$dest/meta.json")
    "$CLAUDE_TIMEOUT" 3 "$CLAUDE_JQ" -n --arg old_meta "$old" "$@" '
        ($old_meta | try fromjson catch {} | if type == "object" then . else {} end)
        + ($ARGS.named | del(.old_meta)) | with_entries(select(.value != ""))
    ' > "$dest/.meta.json-$$" 2>/dev/null && mv -f "$dest/.meta.json-$$" "$dest/meta.json"
    rm -f "$dest/.meta.json-$$" 2>/dev/null
    touched[${dest#"$ARCHIVE"/}]=1
}

# <tool_use id> <out>: the page a publish_version sent, written out whole.
call_content() {
    "$CLAUDE_TIMEOUT" 10 "$CLAUDE_JQ" -n -R -j --arg id "$1" '
        (first(inputs | fromjson? // empty | select(.type == "assistant") | .message.content[]?
               | select(type == "object" and .type == "tool_use" and .id == $id)) // error("no call"))
        | .input.content | if type == "string" then . else error("no content") end
    ' < "$chunk" > "$2" 2>/dev/null
}

# <tool_use id> <before> <after>: an edit_version's edits replayed in order. Fails, as
# the server would have, if an old_text is not in the page exactly once.
replay_edits() {
    "$CLAUDE_TIMEOUT" 10 "$CLAUDE_JQ" -n -R -j --arg id "$1" --rawfile page "$2" '
        (first(inputs | fromjson? // empty | select(.type == "assistant") | .message.content[]?
               | select(type == "object" and .type == "tool_use" and .id == $id)) // error("no call"))
        | .input.edits | if type == "array" and length > 0 then . else error("no edits") end
        | reduce .[] as $e ($page;
            if ($e.old_text | type) == "string" and ($e.old_text | length) > 0
               and (indices($e.old_text) | length) == 1
            then split($e.old_text) | join($e.new_text | if type == "string" then . else error("bad new_text") end)
            else error("edit does not apply") end)
    ' < "$chunk" > "$3" 2>/dev/null
}

while IFS=$'\x1f' read -r kind aid a b c d e f g h i; do
    case "$kind" in
    P)
        url="$a" src="$b" root="$c" when="$d"
        [ -f "$src" ] || continue           # the scratchpad was cleared: nothing to keep
        base="${src##*/}"
        name="${base%.*}"
        name="${name//[^a-zA-Z0-9._-]/_}"
        dest="$ARCHIVE/$project/$name-$aid"
        keep_page "$dest" "$src" "$base" "" "$name" || continue
        dest_of[$aid]="$dest"
        root_of[$aid]="${root:-${cwd:-${src%/*}}}"
        [ "${root_of[$aid]:0:1}" = "/" ] || root_of[$aid]="${cwd}/${root_of[$aid]}"
        write_meta "$dest" --arg title "$kept_title" --arg url "$url" \
            --arg page "$base" --arg session "$sid" --arg project "$project" \
            --arg source "$src" --arg published "$when"
        ;;
    M)
        # The MCP server (decision 41). Every page is index.html; the folder is the
        # one this artifact already has, wherever it is, or a new one named for its title.
        url="$a" tool="$b" tid="$c" slug="$d" version="$e" title="$f" when="$g" based_on="$h" arg="$i"
        keep="$PRISTINE/$aid"
        dest=""
        for found in "$ARCHIVE"/*/*-"$aid"; do [ -d "$found" ] && dest="$found"; done
        known=""
        [ -r "$keep/version" ] && { IFS= read -r known < "$keep/version" || :; }
        in_step=""                  # the archive matches $version after this call
        new_page=""                 # a new index.html, as published, to keep
        mkdir -p "$keep" 2>/dev/null || continue
        claude_rm_on_exit "$keep/.page-$$"
        case "$tool" in
        publish_files)
            if [ -n "$arg" ]; then
                [ "${arg:0:1}" = "/" ] || arg="$cwd/$arg"
                [ -f "$arg" ] || continue   # the scratchpad was cleared: nothing to keep
                cp -f "$arg" "$keep/.page-$$" 2>/dev/null && new_page="$keep/.page-$$"
            elif [ -n "$dest" ] && [ -n "$known" ] && [ "$known" = "$based_on" ]; then
                in_step=1                   # files only, onto the copy this archive has
            fi
            ;;
        publish_version)
            call_content "$tid" "$keep/.page-$$" && new_page="$keep/.page-$$"
            ;;
        edit_version)
            if [ -z "$known" ] || [ "$known" != "$based_on" ]; then
                :                           # not the version these edits were made to
            elif [ "$arg" = index.html ]; then
                [ -f "$keep/index.html" ] && replay_edits "$tid" "$keep/index.html" "$keep/.page-$$" \
                    && new_page="$keep/.page-$$"
            elif [ -n "$dest" ] && _safe_rel "$arg" && [ -f "$dest/$arg" ]; then
                claude_rm_on_exit "$dest/.edit-$$"
                replay_edits "$tid" "$dest/$arg" "$dest/.edit-$$" \
                    && mv -f "$dest/.edit-$$" "$dest/$arg" 2>/dev/null && in_step=1
                rm -f "$dest/.edit-$$" 2>/dev/null
            fi
            ;;
        esac

        if [ -n "$new_page" ]; then
            if [ -z "$dest" ]; then
                name="${title,,}"
                name="${name//[^a-z0-9]/-}"
                while [[ $name == *--* ]]; do name="${name//--/-}"; done
                name="${name#-}"; name="${name:0:48}"; name="${name%-}"
                dest="$ARCHIVE/$project/${name:-page}-$aid"
            fi
            keep_page "$dest" "$new_page" index.html "$title" page || continue
            mv -f "$new_page" "$keep/index.html" 2>/dev/null
            in_step=1
            source=""
            [ "$tool" = publish_files ] && source="$arg"
            p="${dest%/*}"
            write_meta "$dest" --arg title "$kept_title" --arg url "$url" --arg page index.html \
                --arg session "$sid" --arg project "${p##*/}" --arg source "$source" \
                --arg published "$when" --arg slug "$slug" --arg version "$version" \
                --arg content_version "$version"
        elif [ -n "$dest" ]; then
            # Files only, or an edit: the page stays as it was. In step, it is this
            # version; not, the folder keeps the older copy and meta.json says which.
            titles+=("${title:-${dest##*/}}")
            if [ -n "$in_step" ]; then
                write_meta "$dest" --arg url "$url" --arg session "$sid" --arg published "$when" \
                    --arg slug "$slug" --arg version "$version" --arg content_version "$version"
            else
                write_meta "$dest" --arg url "$url" --arg slug "$slug" --arg version "$version"
            fi
        fi
        rm -f "$keep/.page-$$" 2>/dev/null
        # The version the kept page is, so the next edit can be checked against it.
        # Out of step, or with no version to give, there is nothing to replay onto.
        if [ -n "$in_step" ] && [ -n "$version" ]; then
            printf '%s\n' "$version" > "$keep/version"
        else
            rm -f "$keep/version" 2>/dev/null
        fi
        [ -n "$dest" ] || continue
        dest_of[$aid]="$dest"
        root_of[$aid]="$cwd"
        ;;
    F)
        dest="${dest_of[$aid]:-}" rel="$a" src="$b"
        [ -n "$dest" ] && _safe_rel "$rel" || continue
        if [ -z "$src" ]; then
            rm -f "$dest/$rel" 2>/dev/null
            continue
        fi
        [ "${src:0:1}" = "/" ] || src="${root_of[$aid]}/$src"
        [ -f "$src" ] || continue
        mkdir -p "$(dirname "$dest/$rel")" 2>/dev/null && cp -f "$src" "$dest/$rel" 2>/dev/null
        ;;
    esac
done <<< "$records"

save_offsets
[ "${#titles[@]}" -gt 0 ] || session_push

# INDEX.md, newest first, rebuilt from every meta.json in one jq.
"$CLAUDE_TIMEOUT" 5 "$CLAUDE_JQ" -n -r --arg root "$ARCHIVE/" '
    def cell: tostring | gsub("\\|"; "\\|") | gsub("[\r\n]+"; " ");
    [inputs as $m | $m + {dir: (input_filename | ltrimstr($root) | sub("/meta\\.json$"; ""))}]
    | "# Artifacts\n",
      "Every published page, newest first. Written by",
      "claude-cockpit'"'"'s `claude-artifact-archive.sh` (its decision 33).\n",
      "| Published (UTC) | Project | Page | claude.ai |", "|---|---|---|---|",
      (sort_by(.published) | reverse | .[]
       | "| \(.published[0:16] | sub("T"; " ")) | \(.project | cell) | [\(.title | cell)](\(.dir)/\(.page))\(if (.version // "") != (.content_version // .version // "") then " (older copy)" else "" end) | [link](\(.url)) |")
' "$ARCHIVE"/*/*/meta.json > "$ARCHIVE/INDEX.md" 2>/dev/null

# Each title once: a publish and an edit of the same page in one reply are one page.
declare -A seen_title=()
named=()
for t in "${titles[@]}"; do [ -n "${seen_title[$t]:-}" ] || { seen_title[$t]=1; named+=("$t"); }; done
summary=$(IFS=,; printf '%s' "${named[*]}")
summary="${summary//,/, }"
[ "${#summary}" -gt 60 ] && summary="${summary:0:57}..."
"$CLAUDE_TIMEOUT" 10 git -C "$ARCHIVE" add -A -- "${!touched[@]}" INDEX.md >/dev/null 2>&1
"$CLAUDE_TIMEOUT" 10 git -C "$ARCHIVE" commit -q -m "$project: $summary" \
    -m "Archived from session $sid." >/dev/null 2>&1 || session_push

if [ "$event" = SessionEnd ]; then archive_push now; else archive_push; fi
exit 0
