#!/opt/homebrew/bin/bash
# The Stop hook that keeps every published artifact (decision 33), run again at
# SessionEnd to catch what the last Stop missed (decision 35). Reads the part of
# the transcript it has not read yet, finds each page published with the Artifact
# tool, and copies it into the artifacts repo, then commits and pushes.
#
#   ~/projects/claude-artifacts/<project>/<page name>-<artifact id>/
#       <page>.html            the published file, as it is on disk at the turn's end
#       <published paths>      the publish's `files`, at the paths the page asks for
#       meta.json              title, claude.ai link, session, source path, time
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
# A Stop hook, not PostToolUse: tool-use hooks are banned here (CLAUDE.md). Costs one
# perl per turn when no Artifact call is new; jq and git run only when one is.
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

chunk="$state_dir/.archive-chunk-$$"
claude_rm_on_exit "$chunk"
# Complete lines after the offset; the new offset goes to fd 3. The chunk is written
# only if it mentions the Artifact tool, so most turns end here. A transcript shorter
# than the offset was replaced, and is read again from the start.
new_offset=$("$CLAUDE_TIMEOUT" 10 "$CLAUDE_PERL" -e '
    my ($path, $off, $out) = @ARGV;
    open(my $f, "<", $path) or exit 1;
    $off = 0 if -s $f < $off;
    seek($f, $off, 0);
    local $/; my $d = <$f>; $d = "" unless defined $d;
    my $n = rindex($d, "\n") + 1;
    $d = substr($d, 0, $n);
    if (index($d, q("name":"Artifact")) >= 0) {
        open(my $o, ">", $out) or exit 1; print $o $d; close $o;
    }
    print $off + $n;
' "$transcript" "$offset" "$chunk")
case "$new_offset" in ''|*[!0-9]*) exit 0 ;; esac

if [ ! -s "$chunk" ]; then
    printf '%s\n' "$new_offset" > "$state_dir/.archived-offset"
    session_push
fi

# Each successful file publish, paired with its result by tool_use id, in fields
# split by the unit separator (0x1f). Not TAB: TAB is IFS whitespace, so `read`
# folds an empty field (no `root`, a removal) into its neighbour and shifts the rest.
#   P <id> <url> <file_path> <root> <time>
#   F <id> <published path> <source path, empty to remove>
# A publish whose result does not say "Published ... at <url>" failed, and is skipped.
records=$("$CLAUDE_TIMEOUT" 10 "$CLAUDE_JQ" -n -R -r '
    [inputs | fromjson? // empty] as $rows
    | ([$rows[] | select(.type == "user") | .message.content[]?
        | select(type == "object" and .type == "tool_result")
        | {key: .tool_use_id,
           value: (.content | if type == "array" then (map(.text? // "") | join("\n"))
                              else (. // "" | tostring) end)}]
       | from_entries) as $results
    | $rows[] | select(.type == "assistant") | (.timestamp // "") as $ts
    | .message.content[]?
    | select(type == "object" and .type == "tool_use" and .name == "Artifact")
    | .input as $in
    | select((($in.action // "publish") == "publish") and ($in.asset | not)
             and ($in.type_url | not) and (($in.file_path // "") | test("\\.(html?|md)$")))
    | (($results[.id] // "")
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

declare -A dest_of=() root_of=()
titles=()
rows_file="$state_dir/.published"
while IFS=$'\x1f' read -r kind aid a b c d; do
    case "$kind" in
    P)
        url="$a" src="$b" root="$c" when="$d"
        [ -f "$src" ] || continue           # the scratchpad was cleared: nothing to keep
        base="${src##*/}"
        name="${base%.*}"
        name="${name//[^a-zA-Z0-9._-]/_}"
        dest="$ARCHIVE/$project/$name-$aid"
        mkdir -p "$dest" 2>/dev/null || continue
        # Made beside the page and renamed over it, never written in place: the
        # viewer watches the page's folder, sees the rename, and reloads where it was
        # scrolled to (decision 37). A write in place it would miss.
        claude_rm_on_exit "$dest/.$base.tmp-$$"
        cp -f "$src" "$dest/.$base.tmp-$$" 2>/dev/null || continue
        [[ $base == *.htm* ]] && archive_offline "$dest/.$base.tmp-$$"
        mv -f "$dest/.$base.tmp-$$" "$dest/$base" 2>/dev/null || continue
        dest_of[$aid]="$dest"
        root_of[$aid]="${root:-${cwd:-${src%/*}}}"
        [ "${root_of[$aid]:0:1}" = "/" ] || root_of[$aid]="${cwd}/${root_of[$aid]}"

        title=""
        if [[ $base == *.htm* ]]; then
            IFS= read -r -d '' -n 8192 head < "$dest/$base" || :
            [[ $head =~ \<title[^\>]*\>([^\<]*)\</title\> ]] && title="${BASH_REMATCH[1]}"
        fi
        [ -n "$title" ] || title="$name"
        titles+=("$title")

        "$CLAUDE_TIMEOUT" 3 "$CLAUDE_JQ" -n --arg title "$title" --arg url "$url" \
            --arg page "$base" --arg session "$sid" --arg project "$project" \
            --arg source "$src" --arg published "$when" \
            '{title: $title, url: $url, page: $page, published: $published,
              project: $project, session: $session, source: $source}' \
            > "$dest/meta.json" 2>/dev/null

        # Alt v's list for this session: newest first, one row per page.
        if [[ $base == *.htm* ]]; then
            row="published"$'\t'"$dest/$base"$'\t'"claude.ai  $title"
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

printf '%s\n' "$new_offset" > "$state_dir/.archived-offset"
[ "${#titles[@]}" -gt 0 ] || session_push

# INDEX.md, newest first, rebuilt from every meta.json in one jq.
"$CLAUDE_TIMEOUT" 5 "$CLAUDE_JQ" -n -r --arg root "$ARCHIVE/" '
    def cell: tostring | gsub("\\|"; "\\|") | gsub("[\r\n]+"; " ");
    [inputs as $m | $m + {dir: (input_filename | ltrimstr($root) | sub("/meta\\.json$"; ""))}]
    | "# Artifacts\n",
      "Every page published with the Artifact tool, newest first. Written by",
      "claude-cockpit'"'"'s `claude-artifact-archive.sh` (its decision 33).\n",
      "| Published (UTC) | Project | Page | claude.ai |", "|---|---|---|---|",
      (sort_by(.published) | reverse | .[]
       | "| \(.published[0:16] | sub("T"; " ")) | \(.project | cell) | [\(.title | cell)](\(.dir)/\(.page)) | [link](\(.url)) |")
' "$ARCHIVE"/*/*/meta.json > "$ARCHIVE/INDEX.md" 2>/dev/null

summary=$(IFS=,; printf '%s' "${titles[*]}")
summary="${summary//,/, }"
[ "${#summary}" -gt 60 ] && summary="${summary:0:57}..."
"$CLAUDE_TIMEOUT" 10 git -C "$ARCHIVE" add -A -- "$project" INDEX.md >/dev/null 2>&1
"$CLAUDE_TIMEOUT" 10 git -C "$ARCHIVE" commit -q -m "$project: $summary" \
    -m "Archived from session $sid." >/dev/null 2>&1 || session_push

if [ "$event" = SessionEnd ]; then archive_push now; else archive_push; fi
exit 0
