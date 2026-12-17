#!/opt/homebrew/bin/bash
# Golden fixtures: what the bash scripts do today, recorded so that each Rust port is
# tested against the bash rather than against someone's memory of it.
#
#   bash cockpit/tests/capture.sh            rewrite every fixture under cockpit/tests/fixtures/
#   bash cockpit/tests/capture.sh GROUP...   only those groups (record-state, fleet-bar, picker-rows)
#
# Throwaway tooling (cockpit/sections/02-golden-fixtures.md). It changes no script: it
# copies claude/hooks/ into a temporary directory, points the copy's lib at a recording
# tmux stub, swaps the notifier, the tab labeller and the frontmost check for recording
# stubs, and runs each case under `env -i` with a temporary HOME. The live
# ~/.claude/status/ is never named.
#
# Each case is data, in the CASES heredocs below, and each becomes one JSON file:
# cockpit/tests/fixtures/README.md has the schema and the placeholders.
#
# Determinism. Every value that differs between runs is replaced by a placeholder:
# the temporary HOME by {home} (and its encoded form by {home-encoded}), the temp root
# by {tmp}, and every epoch within ten days of the run by {epoch}, {epoch-N} or
# {epoch+N}, relative to the second the case ran in. A case is retried until setup,
# run and the clock check all land in one second, so those offsets are exact.
#
# No literal tab anywhere here or in the fixtures (CLAUDE.md): a tab in a case is
# written as the JSON escape, and the stub's pane list is built with jq's "\t".

set -u
cd "$(dirname "$0")/../.." || exit 1
REPO=$(pwd)
OUT="$REPO/cockpit/tests/fixtures"
TAB=$'\t'

# The hooks find jq on PATH after the lib adds brew's bin; this does the same, so the
# recorder and the recorded agree on which jq they are.
PATH="/opt/homebrew/bin:$PATH"
JQ=$(command -v jq) || { printf 'capture.sh: jq not found\n' >&2; exit 1; }
GTIMEOUT=/opt/homebrew/bin/gtimeout
[ -x "$GTIMEOUT" ] || { printf 'capture.sh: gtimeout not found (brew install coreutils)\n' >&2; exit 1; }

TMP=$(mktemp -d "${TMPDIR:-/tmp}/cockpit-capture.XXXXXX") || exit 1
TMP=$(cd "$TMP" && pwd -P)
trap 'rm -rf "$TMP"' EXIT
HOME_DIR="$TMP/home"
HOME_ENC="${HOME_DIR//[^A-Za-z0-9]/-}"
HOOKS="$TMP/hooks"
STUB="$TMP/stub"
PRISTINE="$TMP/stubs"        # fresh stub copies, restored before every case
SAFE_PATH=/usr/bin:/bin:/usr/sbin:/sbin

# --- the copy and its stubs ---------------------------------------------------------
cp -R "$REPO/claude/hooks" "$HOOKS"
perl -pi -e "s{^CLAUDE_TMUX=.*}{CLAUDE_TMUX=$TMP/bin/tmux}" "$HOOKS/lib/claude-lib.sh"
grep -q "^CLAUDE_TMUX=$TMP/bin/tmux\$" "$HOOKS/lib/claude-lib.sh" \
    || { printf 'capture.sh: could not point the lib at the tmux stub\n' >&2; exit 1; }

mkdir -p "$TMP/bin" "$PRISTINE" "$TMP/run"

# Every stub appends one JSON line {program, argv} to $STUB/calls, so the fixture
# holds the calls in the order they happened.
cat > "$TMP/bin/tmux" <<'STUB_TMUX'
#!/opt/homebrew/bin/bash
@JQ@ -nc '{program:"tmux", argv:$ARGS.positional}' --args -- "$@" >> "$STUB/calls"
case "$*" in
    *list-clients*)
        cat "$STUB/clients" 2>/dev/null ;;
    *list-panes*pane_active*)
        focused=$(cat "$STUB/focused" 2>/dev/null)
        while IFS=$'\t' read -r id _; do
            [ -n "$id" ] || continue
            if [ "$id" = "$focused" ]; then printf '11 %s\n' "$id"; else printf '00 %s\n' "$id"; fi
        done < "$STUB/panes.tsv" ;;
    *list-panes*)
        cat "$STUB/panes.tsv" 2>/dev/null ;;
    *capture-pane*)
        target="${!#}"
        cat "$STUB/screens/${target#%}" 2>/dev/null ;;
esac
exit 0
STUB_TMUX

cat > "$PRISTINE/recorder" <<'STUB_REC'
#!/opt/homebrew/bin/bash
@JQ@ -nc --arg p "${0##*/}" '{program:$p, argv:$ARGS.positional}' --args -- "$@" >> "$STUB/calls"
code=0
[ -r "$STUB/exit-${0##*/}" ] && read -r code < "$STUB/exit-${0##*/}"
exit "$code"
STUB_REC

perl -pi -e "s{\@JQ\@}{$JQ}g" "$TMP/bin/tmux" "$PRISTINE/recorder"
chmod +x "$TMP/bin/tmux" "$PRISTINE/recorder"
STUBBED_SCRIPTS=(claude-notify.sh claude-tab-label.sh claude-terminal-frontmost.sh)

# --- helpers --------------------------------------------------------------------------

# expand: {epoch±N}, {home} and {home-encoded} in a case's input, stdin to stdout.
expand() {
    perl -pe 'BEGIN { $n = shift; $h = shift; ($e = $h) =~ s/[^A-Za-z0-9]/-/g }
              s/\{epoch([+-]\d+)?\}/$n + ($1 || 0)/ge;
              s/\{home-encoded\}/$e/g; s/\{home\}/$h/g' "$NOW" "$HOME_DIR"
}

# normalise: the inverse, over a whole fixture's JSON text.
normalise() {
    perl -pe 'BEGIN { $n = shift; $t = shift; $h = shift; $e = shift }
              s/\Q$e\E/{home-encoded}/g; s/\Q$h\E/{home}/g; s/\Q$t\E/{tmp}/g;
              s/\.tmp-[0-9]+/.tmp-{pid}/g;
              s{(?<![0-9])([0-9]{10})(?![0-9])}{
                  my $d = $1 - $n;
                  abs($d) > 864000 ? $1 : $d == 0 ? "{epoch}" : $d > 0 ? "{epoch+$d}" : "{epoch$d}"
              }ge' "$NOW" "$TMP" "$HOME_DIR" "$HOME_ENC"
}

# snapshot DIR -> a JSON object: each file's path relative to DIR mapped to its
# content, and each directory's path, with a trailing /, mapped to null.
snapshot() {
    local root="$1" p rel
    [ -d "$root" ] || { printf '{}'; return 0; }
    {
        while IFS= read -r -d '' p; do
            rel="${p#"$root"/}"
            if [ -L "$p" ]; then
                "$JQ" -nc --arg k "$rel" --arg v "$(readlink "$p")" '{($k): {symlink: $v}}'
            elif [ -d "$p" ]; then
                "$JQ" -nc --arg k "$rel/" '{($k): null}'
            else
                "$JQ" -nc --arg k "$rel" --rawfile v "$p" '{($k): $v}'
            fi
        done < <(find "$root" -mindepth 1 -print0 | LC_ALL=C sort -z)
    } | "$JQ" -sc 'add // {}'
}

# to_next_second: sleep until just past the next whole second.
to_next_second() {
    local frac="${EPOCHREALTIME#*.}"
    frac=$((10#${frac:0:3}))
    local ms=$((1005 - frac))
    sleep "$(printf '%d.%03d' $((ms / 1000)) $((ms % 1000)))"
}

# prepare CASE: a fresh HOME and stub state, materialised from the case's inputs.
prepare() {
    local c="$1" k path s mode
    rm -rf "$HOME_DIR" "$STUB"
    mkdir -p "$HOME_DIR" "$STUB/screens"
    : > "$STUB/calls"

    while IFS= read -r -d '' k; do
        path="$HOME_DIR/$(printf '%s' "$k" | expand)"
        case "$k" in
            */) mkdir -p "$path" ;;
            *)  mkdir -p "${path%/*}"
                "$JQ" -j --arg k "$k" '.files[$k]' <<< "$c" | expand > "$path" ;;
        esac
    done < <("$JQ" -j '.files | keys_unsorted[] | ., "\u0000"' <<< "$c")

    while IFS= read -r -d '' k; do
        path="$HOME_DIR/$(printf '%s' "$k" | expand)"
        s=$("$JQ" -r --arg k "$k" '.mtimes[$k]' <<< "$c" | expand)
        perl -e 'utime $ARGV[0], $ARGV[0], $ARGV[1] or exit 1' "$s" "$path"
    done < <("$JQ" -j '.mtimes | keys_unsorted[] | ., "\u0000"' <<< "$c")

    for s in "${STUBBED_SCRIPTS[@]}"; do
        cp -p "$PRISTINE/recorder" "$HOOKS/sessions/$s"
        mode=$("$JQ" -r --arg s "$s" '.stubs[$s] // "record"' <<< "$c")
        case "$mode" in
            record) ;;
            missing) rm -f "$HOOKS/sessions/$s" ;;
            not-executable) chmod -x "$HOOKS/sessions/$s" ;;
            exit:*) printf '%s\n' "${mode#exit:}" > "$STUB/exit-$s" ;;
        esac
    done

    "$JQ" -r '.tmux.panes[] | [.id, .cmd, .window, .path, (.role // "")] | join("\t")' <<< "$c" \
        | expand > "$STUB/panes.tsv"
    "$JQ" -r '.tmux.clients[]' <<< "$c" > "$STUB/clients"
    "$JQ" -j '.tmux.focused' <<< "$c" > "$STUB/focused"
    while IFS= read -r -d '' k; do
        "$JQ" -j --arg k "$k" '.tmux.screens[$k]' <<< "$c" > "$STUB/screens/${k#%}"
    done < <("$JQ" -j '.tmux.screens | keys_unsorted[] | ., "\u0000"' <<< "$c")

    "$JQ" -j '.stdin' <<< "$c" > "$STUB/stdin"
}

# execute CASE: run the script under test; sets RC.
execute() {
    local c="$1" script v
    local -a argv=() envv=()
    script=$("$JQ" -r '.script' <<< "$c")
    while IFS= read -r -d '' v; do argv+=("$(printf '%s' "$v" | expand)"); done \
        < <("$JQ" -j '.argv[] | ., "\u0000"' <<< "$c")
    while IFS= read -r -d '' v; do envv+=("$(printf '%s' "$v" | expand)"); done \
        < <("$JQ" -j '.env | to_entries[] | "\(.key)=\(.value)", "\u0000"' <<< "$c")
    (
        cd "$TMP/run" || exit 99
        env -i HOME="$HOME_DIR" PATH="$SAFE_PATH" STUB="$STUB" "${envv[@]}" \
            "$GTIMEOUT" 20 "$HOOKS/$script" "${argv[@]}"
    ) < "$STUB/stdin" > "$STUB/stdout" 2> "$STUB/stderr"
    RC=$?
}

DEFAULTS='{"argv": [], "env": {}, "stdin": "", "files": {}, "mtimes": {}, "stubs": {},
           "tmux": {"clients": [], "panes": [], "focused": "", "screens": {}}}'

run_case() {                                    # GROUP CASE_JSON
    local group="$1" c name attempt end before after calls
    c=$("$JQ" -c --argjson d "$DEFAULTS" '$d * .' <<< "$2")
    name=$("$JQ" -r '.name' <<< "$c")
    # Setup is done for the coming second and the run starts as that second does, so
    # the script under test has a whole second to itself.
    for attempt in 1 2 3 4 5 6; do
        printf -v NOW '%(%s)T' -1
        NOW=$((NOW + 1))
        prepare "$c"
        rm -rf "$TMP/before"; cp -Rp "$HOME_DIR" "$TMP/before"
        printf -v end '%(%s)T' -1
        [ "$end" -lt "$NOW" ] || continue
        to_next_second
        printf -v end '%(%s)T' -1
        [ "$end" = "$NOW" ] || continue
        execute "$c"
        printf -v end '%(%s)T' -1
        [ "$end" = "$NOW" ] && break
    done
    if [ "$end" != "$NOW" ]; then
        printf '  FAIL %s/%s: never ran inside one second; epochs would not be exact\n' "$group" "$name" >&2
        FAILED=$((FAILED + 1)); return
    fi
    before=$(snapshot "$TMP/before")
    after=$(snapshot "$HOME_DIR")
    calls=$("$JQ" -sc '.' "$STUB/calls")
    mkdir -p "$OUT/$group"
    "$JQ" -n --argjson case "$c" --argjson before "$before" --argjson after "$after" \
        --argjson calls "$calls" --argjson exit "$RC" \
        --rawfile stdout "$STUB/stdout" --rawfile stderr "$STUB/stderr" \
        '$case + {result: {exit: $exit, stdout: $stdout, stderr: $stderr,
                           calls: $calls, before: $before, after: $after}}' \
        | normalise > "$OUT/$group/$name.json"
    CAPTURED=$((CAPTURED + 1))
}

run_group() {                                   # GROUP, cases as a JSON array on stdin
    local group="$1" all n i
    all=$(cat)
    "$JQ" -e 'type == "array"' <<< "$all" >/dev/null || { printf 'capture.sh: %s cases are not valid JSON\n' "$group" >&2; exit 1; }
    "$JQ" -e '[.[].name] | length == (unique | length)' <<< "$all" >/dev/null \
        || { printf 'capture.sh: duplicate case name in %s\n' "$group" >&2; exit 1; }
    rm -rf "${OUT:?}/$group"
    n=$("$JQ" 'length' <<< "$all")
    printf '%s: %s cases\n' "$group" "$n"
    for (( i = 0; i < n; i++ )); do
        run_case "$group" "$("$JQ" -c ".[$i]" <<< "$all")"
    done
}

wanted() { [ "${#GROUPS_WANTED[@]}" -eq 0 ] || [[ " ${GROUPS_WANTED[*]} " == *" $1 "* ]]; }
GROUPS_WANTED=("$@")
CAPTURED=0; FAILED=0

# =====================================================================================
# 1. claude-record-state.sh  (claude/hooks/sessions/SPEC.md)
# =====================================================================================
wanted record-state && run_group record-state <<'CASES'
[
{"name": "idle-first-run",
 "describes": "idle into an empty HOME: creates markers/, hb/ and locks/, writes the state file, calls nothing",
 "script": "sessions/claude-record-state.sh", "argv": ["idle"], "env": {"TMUX_PANE": "%9"},
 "stdin": "{\"session_id\":\"fx-s1\",\"cwd\":\"/work/alpha\"}"},

{"name": "idle-clears-markers",
 "describes": "idle removes notify-<sid>, notify-<sid>-* and viewed-<sid>; keeps label-<sid>, the heartbeat and other sessions' markers",
 "script": "sessions/claude-record-state.sh", "argv": ["idle"], "env": {"TMUX_PANE": "%9"},
 "stdin": "{\"session_id\":\"fx-s1\",\"cwd\":\"/work/alpha\"}",
 "files": {".claude/status/fx-s1": "done|{epoch-60}|%9|/work/alpha\n",
           ".claude/status/fx-s2": "done|{epoch-60}|%12|/work/beta\n",
           ".claude/status/markers/notify-fx-s1": "",
           ".claude/status/markers/notify-fx-s1-done": "",
           ".claude/status/markers/notify-fx-s1-permission": "",
           ".claude/status/markers/viewed-fx-s1": "",
           ".claude/status/markers/label-fx-s1": "",
           ".claude/status/markers/notify-fx-s2-done": "",
           ".claude/status/markers/viewed-fx-s2": "",
           ".claude/status/hb/9": "{epoch-5}\n",
           ".claude/status/locks/": null}},

{"name": "running-labels",
 "describes": "running with no label-<sid> marker: clears notify/viewed markers and calls claude-tab-label.sh <sid> <cwd>",
 "script": "sessions/claude-record-state.sh", "argv": ["running"], "env": {"TMUX_PANE": "%9"},
 "stdin": "{\"session_id\":\"fx-s1\",\"cwd\":\"/work/alpha\",\"prompt\":\"ignored\"}",
 "files": {".claude/status/fx-s1": "idle|{epoch-60}|%9|/work/alpha\n",
           ".claude/status/markers/notify-fx-s1-done": "",
           ".claude/status/markers/viewed-fx-s1": "",
           ".claude/status/hb/": null, ".claude/status/locks/": null}},

{"name": "running-already-labelled",
 "describes": "running with label-<sid> present: no labeller call",
 "script": "sessions/claude-record-state.sh", "argv": ["running"], "env": {"TMUX_PANE": "%9"},
 "stdin": "{\"session_id\":\"fx-s1\",\"cwd\":\"/work/alpha\"}",
 "files": {".claude/status/fx-s1": "idle|{epoch-60}|%9|/work/alpha\n",
           ".claude/status/markers/label-fx-s1": "",
           ".claude/status/hb/": null, ".claude/status/locks/": null}},

{"name": "running-labeller-missing",
 "describes": "running, no label marker, claude-tab-label.sh absent: nothing is called and the write still happens",
 "script": "sessions/claude-record-state.sh", "argv": ["running"], "env": {"TMUX_PANE": "%9"},
 "stdin": "{\"session_id\":\"fx-s1\",\"cwd\":\"/work/alpha\"}",
 "stubs": {"claude-tab-label.sh": "missing"}},

{"name": "running-labeller-fails",
 "describes": "the labeller exiting 1 changes nothing: record-state still exits 0 and prints nothing",
 "script": "sessions/claude-record-state.sh", "argv": ["running"], "env": {"TMUX_PANE": "%9"},
 "stdin": "{\"session_id\":\"fx-s1\",\"cwd\":\"/work/alpha\"}",
 "stubs": {"claude-tab-label.sh": "exit:1"}},

{"name": "permission-notifies",
 "describes": "permission: writes the state, keeps every marker, calls claude-notify.sh permission <sid> <cwd>",
 "script": "sessions/claude-record-state.sh", "argv": ["permission"], "env": {"TMUX_PANE": "%9"},
 "stdin": "{\"session_id\":\"fx-s1\",\"cwd\":\"/work/alpha\"}",
 "files": {".claude/status/fx-s1": "running|{epoch-30}|%9|/work/alpha\n",
           ".claude/status/markers/notify-fx-s1-done": "",
           ".claude/status/markers/viewed-fx-s1": "",
           ".claude/status/hb/9": "{epoch-2}\n", ".claude/status/locks/": null}},

{"name": "done-notifies",
 "describes": "done: writes the state, keeps every marker, calls claude-notify.sh done <sid> <cwd>; no labeller even without a label marker",
 "script": "sessions/claude-record-state.sh", "argv": ["done"], "env": {"TMUX_PANE": "%9"},
 "stdin": "{\"session_id\":\"fx-s1\",\"cwd\":\"/work/alpha\"}",
 "files": {".claude/status/fx-s1": "running|{epoch-30}|%9|/work/alpha\n",
           ".claude/status/markers/notify-fx-s1-permission": "",
           ".claude/status/hb/9": "{epoch-2}\n", ".claude/status/locks/": null}},

{"name": "done-notifier-not-executable",
 "describes": "done with claude-notify.sh present but not executable: not called",
 "script": "sessions/claude-record-state.sh", "argv": ["done"], "env": {"TMUX_PANE": "%9"},
 "stdin": "{\"session_id\":\"fx-s1\",\"cwd\":\"/work/alpha\"}",
 "stubs": {"claude-notify.sh": "not-executable"}},

{"name": "done-notifier-missing",
 "describes": "done with no claude-notify.sh: not called, still exit 0",
 "script": "sessions/claude-record-state.sh", "argv": ["done"], "env": {"TMUX_PANE": "%9"},
 "stdin": "{\"session_id\":\"fx-s1\",\"cwd\":\"/work/alpha\"}",
 "stubs": {"claude-notify.sh": "missing"}},

{"name": "done-overwrites-state",
 "describes": "an existing state file for the session is replaced whole, pane and cwd included",
 "script": "sessions/claude-record-state.sh", "argv": ["done"], "env": {"TMUX_PANE": "%14"},
 "stdin": "{\"session_id\":\"fx-s1\",\"cwd\":\"/work/moved\"}",
 "files": {".claude/status/fx-s1": "running|{epoch-100}|%9|/work/alpha\n",
           ".claude/status/markers/": null, ".claude/status/hb/": null, ".claude/status/locks/": null}},

{"name": "clear",
 "describes": "clear: removes the state file, notify-<sid> and notify-<sid>-*, viewed-<sid> and hb/<this pane>; keeps label-<sid>, other panes' heartbeats and other sessions",
 "script": "sessions/claude-record-state.sh", "argv": ["clear"], "env": {"TMUX_PANE": "%9"},
 "stdin": "{\"session_id\":\"fx-s1\",\"cwd\":\"/work/alpha\",\"reason\":\"exit\"}",
 "files": {".claude/status/fx-s1": "done|{epoch-60}|%9|/work/alpha\n",
           ".claude/status/fx-s2": "idle|{epoch-60}|%12|/work/beta\n",
           ".claude/status/markers/notify-fx-s1": "",
           ".claude/status/markers/notify-fx-s1-done": "",
           ".claude/status/markers/notify-fx-s1-permission": "",
           ".claude/status/markers/viewed-fx-s1": "",
           ".claude/status/markers/label-fx-s1": "",
           ".claude/status/markers/notify-fx-s2-done": "",
           ".claude/status/hb/9": "{epoch-5}\n",
           ".claude/status/hb/12": "{epoch-5}\n",
           ".claude/status/locks/": null}},

{"name": "clear-nothing-there",
 "describes": "clear with nothing to remove: creates the directories, writes nothing, calls nothing",
 "script": "sessions/claude-record-state.sh", "argv": ["clear"], "env": {"TMUX_PANE": "%9"},
 "stdin": "{\"session_id\":\"fx-s1\",\"cwd\":\"/work/alpha\"}"},

{"name": "clear-other-pane",
 "describes": "clear takes the heartbeat of $TMUX_PANE, not of the pane the state file names",
 "script": "sessions/claude-record-state.sh", "argv": ["clear"], "env": {"TMUX_PANE": "%12"},
 "stdin": "{\"session_id\":\"fx-s1\",\"cwd\":\"/work/alpha\"}",
 "files": {".claude/status/fx-s1": "done|{epoch-60}|%9|/work/alpha\n",
           ".claude/status/hb/9": "{epoch-5}\n",
           ".claude/status/hb/12": "{epoch-5}\n",
           ".claude/status/markers/": null, ".claude/status/locks/": null}},

{"name": "no-tmux-pane",
 "describes": "TMUX_PANE unset: no state file, no calls -- but claude_dirs runs first, so the directories are created",
 "script": "sessions/claude-record-state.sh", "argv": ["done"],
 "stdin": "{\"session_id\":\"fx-s1\",\"cwd\":\"/work/alpha\"}"},

{"name": "tmux-pane-empty",
 "describes": "TMUX_PANE set but empty: same as unset",
 "script": "sessions/claude-record-state.sh", "argv": ["running"], "env": {"TMUX_PANE": ""},
 "stdin": "{\"session_id\":\"fx-s1\",\"cwd\":\"/work/alpha\"}"},

{"name": "no-tmux-pane-clear",
 "describes": "TMUX_PANE unset with clear: nothing is removed",
 "script": "sessions/claude-record-state.sh", "argv": ["clear"],
 "stdin": "{\"session_id\":\"fx-s1\",\"cwd\":\"/work/alpha\"}",
 "files": {".claude/status/fx-s1": "done|{epoch-60}|%9|/work/alpha\n",
           ".claude/status/markers/viewed-fx-s1": "",
           ".claude/status/hb/9": "{epoch-5}\n", ".claude/status/locks/": null}},

{"name": "unknown-state",
 "describes": "an unknown state argument: silent exit 0, nothing written (the directories are still created)",
 "script": "sessions/claude-record-state.sh", "argv": ["bogus"], "env": {"TMUX_PANE": "%9"},
 "stdin": "{\"session_id\":\"fx-s1\",\"cwd\":\"/work/alpha\"}"},

{"name": "no-argument",
 "describes": "no state argument at all: as unknown",
 "script": "sessions/claude-record-state.sh", "argv": [], "env": {"TMUX_PANE": "%9"},
 "stdin": "{\"session_id\":\"fx-s1\",\"cwd\":\"/work/alpha\"}"},

{"name": "state-wrong-case",
 "describes": "IDLE is not idle: the match is case-sensitive",
 "script": "sessions/claude-record-state.sh", "argv": ["IDLE"], "env": {"TMUX_PANE": "%9"},
 "stdin": "{\"session_id\":\"fx-s1\",\"cwd\":\"/work/alpha\"}"},

{"name": "extra-arguments",
 "describes": "arguments after the state are ignored",
 "script": "sessions/claude-record-state.sh", "argv": ["idle", "--shadow", "x"], "env": {"TMUX_PANE": "%9"},
 "stdin": "{\"session_id\":\"fx-s1\",\"cwd\":\"/work/alpha\"}"},

{"name": "empty-stdin",
 "describes": "empty stdin: session id unknown, cwd empty; running still calls the labeller with them",
 "script": "sessions/claude-record-state.sh", "argv": ["running"], "env": {"TMUX_PANE": "%9"},
 "stdin": ""},

{"name": "invalid-json",
 "describes": "stdin that is not JSON: as empty",
 "script": "sessions/claude-record-state.sh", "argv": ["idle"], "env": {"TMUX_PANE": "%9"},
 "stdin": "not json {"},

{"name": "json-not-an-object",
 "describes": "valid JSON that is not an object: jq errors, so as empty",
 "script": "sessions/claude-record-state.sh", "argv": ["idle"], "env": {"TMUX_PANE": "%9"},
 "stdin": "[1,2,3]"},

{"name": "missing-session-id-and-cwd",
 "describes": "{}: session id unknown, cwd empty",
 "script": "sessions/claude-record-state.sh", "argv": ["done"], "env": {"TMUX_PANE": "%9"},
 "stdin": "{}"},

{"name": "missing-session-id",
 "describes": "no session_id but a cwd: the payload row is split by expansion, so nothing shifts; the session id is unknown, the cwd is kept, and done notifies with sid=unknown",
 "script": "sessions/claude-record-state.sh", "argv": ["done"], "env": {"TMUX_PANE": "%9"},
 "stdin": "{\"cwd\":\"/work/alpha\"}"},

{"name": "missing-session-id-relative-cwd",
 "describes": "the same with a cwd that is a plain name: the state file is unknown, not named after the cwd",
 "script": "sessions/claude-record-state.sh", "argv": ["idle"], "env": {"TMUX_PANE": "%9"},
 "stdin": "{\"cwd\":\"alpha\"}"},

{"name": "null-session-id",
 "describes": "session_id null: as missing (unknown, cwd kept)",
 "script": "sessions/claude-record-state.sh", "argv": ["idle"], "env": {"TMUX_PANE": "%9"},
 "stdin": "{\"session_id\":null,\"cwd\":\"/work/alpha\"}"},

{"name": "empty-session-id",
 "describes": "session_id \"\" with no cwd: unknown",
 "script": "sessions/claude-record-state.sh", "argv": ["idle"], "env": {"TMUX_PANE": "%9"},
 "stdin": "{\"session_id\":\"\"}"},

{"name": "numeric-session-id",
 "describes": "a number as session_id is printed by @tsv as its digits",
 "script": "sessions/claude-record-state.sh", "argv": ["idle"], "env": {"TMUX_PANE": "%9"},
 "stdin": "{\"session_id\":42,\"cwd\":\"/work/alpha\"}"},

{"name": "missing-cwd",
 "describes": "a session id and no cwd: the state line ends in an empty field",
 "script": "sessions/claude-record-state.sh", "argv": ["running"], "env": {"TMUX_PANE": "%9"},
 "stdin": "{\"session_id\":\"fx-s1\"}"},

{"name": "cwd-pipe",
 "describes": "a | in the cwd is written as is (readers take everything after the third | as the cwd)",
 "script": "sessions/claude-record-state.sh", "argv": ["done"], "env": {"TMUX_PANE": "%9"},
 "stdin": "{\"session_id\":\"fx-s1\",\"cwd\":\"/work/a|b|c\"}"},

{"name": "cwd-tab",
 "describes": "a tab in the cwd: @tsv writes it as backslash-t and read -r keeps both characters, so the state file and the notifier see a two-character \\t",
 "script": "sessions/claude-record-state.sh", "argv": ["done"], "env": {"TMUX_PANE": "%9"},
 "stdin": "{\"session_id\":\"fx-s1\",\"cwd\":\"/work/a\\tb\"}"},

{"name": "cwd-newline",
 "describes": "a newline in the cwd: @tsv writes backslash-n, so the state file stays one line and holds a literal \\n",
 "script": "sessions/claude-record-state.sh", "argv": ["running"], "env": {"TMUX_PANE": "%9"},
 "stdin": "{\"session_id\":\"fx-s1\",\"cwd\":\"/work/a\\nb\"}"},

{"name": "cwd-backslash",
 "describes": "a backslash in the cwd: @tsv doubles it, and read -r keeps both",
 "script": "sessions/claude-record-state.sh", "argv": ["idle"], "env": {"TMUX_PANE": "%9"},
 "stdin": "{\"session_id\":\"fx-s1\",\"cwd\":\"/work/a\\\\b\"}"},

{"name": "cwd-raw-tab",
 "describes": "a raw tab inside a JSON string is not valid JSON (control characters must be escaped), so jq fails and this is as empty stdin",
 "script": "sessions/claude-record-state.sh", "argv": ["done"], "env": {"TMUX_PANE": "%9"},
 "stdin": "{\"session_id\":\"fx-s1\",\"cwd\":\"/work/a\tb\"}"},

{"name": "cwd-pipe-tab-newline",
 "describes": "all three at once",
 "script": "sessions/claude-record-state.sh", "argv": ["permission"], "env": {"TMUX_PANE": "%9"},
 "stdin": "{\"session_id\":\"fx-s1\",\"cwd\":\"/work/x|y\\tz\\nw\"}"},

{"name": "cwd-space-unicode",
 "describes": "spaces and non-ASCII in the cwd pass through untouched",
 "script": "sessions/claude-record-state.sh", "argv": ["running"], "env": {"TMUX_PANE": "%9"},
 "stdin": "{\"session_id\":\"fx-s1\",\"cwd\":\"/work/my project/café ✅\"}"},

{"name": "session-id-with-slash",
 "describes": "a session id outside [A-Za-z0-9._-] (here ../escape) is unknown, so nothing is written outside the status directory",
 "script": "sessions/claude-record-state.sh", "argv": ["idle"], "env": {"TMUX_PANE": "%9"},
 "stdin": "{\"session_id\":\"../escape\",\"cwd\":\"/work/alpha\"}"},

{"name": "pane-without-percent",
 "describes": "TMUX_PANE is written as given; clear strips a leading % only if there is one",
 "script": "sessions/claude-record-state.sh", "argv": ["clear"], "env": {"TMUX_PANE": "9"},
 "stdin": "{\"session_id\":\"fx-s1\",\"cwd\":\"/work/alpha\"}",
 "files": {".claude/status/fx-s1": "idle|{epoch-60}|%9|/work/alpha\n",
           ".claude/status/hb/9": "{epoch-5}\n",
           ".claude/status/markers/": null, ".claude/status/locks/": null}}
]
CASES

# =====================================================================================
# 2. claude-fleet-bar.sh -> .rendered  (claude/hooks/sessions/SPEC.md)
# =====================================================================================
wanted fleet-bar && run_group fleet-bar <<'CASES'
[
{"name": "no-instances",
 "describes": "no Claude pane: '· claude idle' in CT_COMMENT",
 "script": "sessions/claude-fleet-bar.sh", "argv": ["--refresh"]},

{"name": "four-states",
 "describes": "one pane in each state: running (fresh heartbeat), idle, permission, done",
 "script": "sessions/claude-fleet-bar.sh", "argv": ["--refresh"],
 "files": {".claude/status/fx-a": "running|{epoch-5}|%1|/work/alpha\n",
           ".claude/status/fx-b": "idle|{epoch-50}|%2|/work/beta\n",
           ".claude/status/fx-c": "permission|{epoch-20}|%3|/work/gamma\n",
           ".claude/status/fx-d": "done|{epoch-10}|%4|/work/delta\n",
           ".claude/status/hb/1": "{epoch-2}\n"},
 "tmux": {"panes": [{"id": "%1", "cmd": "claude", "window": "alpha", "path": "/work/alpha"},
                    {"id": "%2", "cmd": "claude", "window": "beta",  "path": "/work/beta"},
                    {"id": "%3", "cmd": "claude", "window": "gamma", "path": "/work/gamma"},
                    {"id": "%4", "cmd": "claude", "window": "delta", "path": "/work/delta"}]}},

{"name": "running-fresh-heartbeat",
 "describes": "running written long ago, heartbeat 3s old: running, and no screen capture",
 "script": "sessions/claude-fleet-bar.sh", "argv": ["--refresh"],
 "files": {".claude/status/fx-a": "running|{epoch-600}|%1|/work/alpha\n",
           ".claude/status/hb/1": "{epoch-3}\n"},
 "tmux": {"panes": [{"id": "%1", "cmd": "claude", "window": "alpha", "path": "/work/alpha"}],
          "screens": {"%1": "nothing here\n"}}},

{"name": "running-heartbeat-at-grace",
 "describes": "heartbeat exactly HEARTBEAT_GRACE (10s) old still counts as working",
 "script": "sessions/claude-fleet-bar.sh", "argv": ["--refresh"],
 "files": {".claude/status/fx-a": "running|{epoch-600}|%1|/work/alpha\n",
           ".claude/status/hb/1": "{epoch-10}\n"},
 "tmux": {"panes": [{"id": "%1", "cmd": "claude", "window": "alpha", "path": "/work/alpha"}],
          "screens": {"%1": "nothing here\n"}}},

{"name": "running-stale-heartbeat-screen-busy",
 "describes": "heartbeat 11s old, screen shows a working spinner: running (the screen confirms)",
 "script": "sessions/claude-fleet-bar.sh", "argv": ["--refresh"],
 "files": {".claude/status/fx-a": "running|{epoch-600}|%1|/work/alpha\n",
           ".claude/status/hb/1": "{epoch-11}\n"},
 "tmux": {"panes": [{"id": "%1", "cmd": "claude", "window": "alpha", "path": "/work/alpha"}],
          "screens": {"%1": "some output\n✻ Ionizing… (5s · thinking)\n"}}},

{"name": "running-stale-heartbeat-screen-silent",
 "describes": "heartbeat 60s old, screen shows a finished turn: demoted to idle",
 "script": "sessions/claude-fleet-bar.sh", "argv": ["--refresh"],
 "files": {".claude/status/fx-a": "running|{epoch-600}|%1|/work/alpha\n",
           ".claude/status/hb/1": "{epoch-60}\n"},
 "tmux": {"panes": [{"id": "%1", "cmd": "claude", "window": "alpha", "path": "/work/alpha"}],
          "screens": {"%1": "✻ Worked for 5s\n> \n"}}},

{"name": "running-no-heartbeat-screen-silent",
 "describes": "running with no heartbeat file and a silent screen: demoted to idle (an Esc-interrupted pane)",
 "script": "sessions/claude-fleet-bar.sh", "argv": ["--refresh"],
 "files": {".claude/status/fx-a": "running|{epoch-5}|%1|/work/alpha\n"},
 "tmux": {"panes": [{"id": "%1", "cmd": "claude", "window": "alpha", "path": "/work/alpha"}],
          "screens": {"%1": "⎿  Interrupted · What should Claude do instead?\n"}}},

{"name": "running-no-heartbeat-screen-busy",
 "describes": "running with no heartbeat file and a busy screen: running",
 "script": "sessions/claude-fleet-bar.sh", "argv": ["--refresh"],
 "files": {".claude/status/fx-a": "running|{epoch-5}|%1|/work/alpha\n"},
 "tmux": {"panes": [{"id": "%1", "cmd": "claude", "window": "alpha", "path": "/work/alpha"}],
          "screens": {"%1": "✢ Tomfoolering…\n"}}},

{"name": "running-heartbeat-garbage",
 "describes": "a heartbeat that is not a number counts as 0, so the screen decides",
 "script": "sessions/claude-fleet-bar.sh", "argv": ["--refresh"],
 "files": {".claude/status/fx-a": "running|{epoch-5}|%1|/work/alpha\n",
           ".claude/status/hb/1": "soon\n"},
 "tmux": {"panes": [{"id": "%1", "cmd": "claude", "window": "alpha", "path": "/work/alpha"}],
          "screens": {"%1": "> \n"}}},

{"name": "scrape-cap",
 "describes": "ten stale running panes, all with silent screens: MAX_SCRAPE (8) are captured and demoted, the last two keep the hooks' word",
 "script": "sessions/claude-fleet-bar.sh", "argv": ["--refresh"],
 "files": {".claude/status/fx-01": "running|{epoch-90}|%1|/work/p1\n",
           ".claude/status/fx-02": "running|{epoch-90}|%2|/work/p2\n",
           ".claude/status/fx-03": "running|{epoch-90}|%3|/work/p3\n",
           ".claude/status/fx-04": "running|{epoch-90}|%4|/work/p4\n",
           ".claude/status/fx-05": "running|{epoch-90}|%5|/work/p5\n",
           ".claude/status/fx-06": "running|{epoch-90}|%6|/work/p6\n",
           ".claude/status/fx-07": "running|{epoch-90}|%7|/work/p7\n",
           ".claude/status/fx-08": "running|{epoch-90}|%8|/work/p8\n",
           ".claude/status/fx-09": "running|{epoch-90}|%9|/work/p9\n",
           ".claude/status/fx-10": "running|{epoch-90}|%10|/work/p10\n"},
 "tmux": {"panes": [{"id": "%1", "cmd": "claude", "window": "p1", "path": "/work/p1"},
                    {"id": "%2", "cmd": "claude", "window": "p2", "path": "/work/p2"},
                    {"id": "%3", "cmd": "claude", "window": "p3", "path": "/work/p3"},
                    {"id": "%4", "cmd": "claude", "window": "p4", "path": "/work/p4"},
                    {"id": "%5", "cmd": "claude", "window": "p5", "path": "/work/p5"},
                    {"id": "%6", "cmd": "claude", "window": "p6", "path": "/work/p6"},
                    {"id": "%7", "cmd": "claude", "window": "p7", "path": "/work/p7"},
                    {"id": "%8", "cmd": "claude", "window": "p8", "path": "/work/p8"},
                    {"id": "%9", "cmd": "claude", "window": "p9", "path": "/work/p9"},
                    {"id": "%10", "cmd": "claude", "window": "p10", "path": "/work/p10"}]}},

{"name": "done-viewed",
 "describes": "done with viewed-<sid>: counted idle, no name",
 "script": "sessions/claude-fleet-bar.sh", "argv": ["--refresh"],
 "files": {".claude/status/fx-d": "done|{epoch-10}|%4|/work/delta\n",
           ".claude/status/markers/viewed-fx-d": ""},
 "tmux": {"panes": [{"id": "%4", "cmd": "claude", "window": "delta", "path": "/work/delta"}]}},

{"name": "two-sessions-one-window",
 "describes": "two panes of one window, each with its own done session: the window name appears twice",
 "script": "sessions/claude-fleet-bar.sh", "argv": ["--refresh"],
 "files": {".claude/status/fx-a": "done|{epoch-10}|%1|/work/alpha\n",
           ".claude/status/fx-b": "done|{epoch-20}|%2|/work/alpha\n"},
 "tmux": {"panes": [{"id": "%1", "cmd": "claude", "window": "alpha", "path": "/work/alpha"},
                    {"id": "%2", "cmd": "claude", "window": "alpha", "path": "/work/alpha"}]}},

{"name": "two-sessions-one-pane",
 "describes": "two state files naming one pane: the newer (running, fresh heartbeat) wins over the older done",
 "script": "sessions/claude-fleet-bar.sh", "argv": ["--refresh"],
 "files": {".claude/status/fx-old": "done|{epoch-100}|%1|/work/alpha\n",
           ".claude/status/fx-new": "running|{epoch-5}|%1|/work/alpha\n",
           ".claude/status/hb/1": "{epoch-1}\n"},
 "tmux": {"panes": [{"id": "%1", "cmd": "claude", "window": "alpha", "path": "/work/alpha"}]}},

{"name": "two-sessions-one-pane-same-second",
 "describes": "two state files naming one pane with the same epoch: the first in glob order is kept (-gt, not -ge)",
 "script": "sessions/claude-fleet-bar.sh", "argv": ["--refresh"],
 "files": {".claude/status/fx-aaa": "done|{epoch-5}|%1|/work/alpha\n",
           ".claude/status/fx-bbb": "permission|{epoch-5}|%1|/work/alpha\n"},
 "tmux": {"panes": [{"id": "%1", "cmd": "claude", "window": "alpha", "path": "/work/alpha"}]}},

{"name": "focused-done-frontmost",
 "describes": "a client attached, the focused pane done with a notify marker, a terminal in front: writes viewed-<sid>, clears its notify markers, counts it idle",
 "script": "sessions/claude-fleet-bar.sh", "argv": ["--refresh"],
 "files": {".claude/status/fx-d": "done|{epoch-10}|%4|/work/delta\n",
           ".claude/status/fx-e": "done|{epoch-10}|%5|/work/echo\n",
           ".claude/status/markers/notify-fx-d-done": "",
           ".claude/status/markers/notify-fx-e-done": ""},
 "tmux": {"clients": ["/dev/ttys001"], "focused": "%4",
          "panes": [{"id": "%4", "cmd": "claude", "window": "delta", "path": "/work/delta"},
                    {"id": "%5", "cmd": "claude", "window": "echo", "path": "/work/echo"}]}},

{"name": "focused-done-not-frontmost",
 "describes": "the same with another app in front (frontmost check exits 1): nothing marked, the tick stays",
 "script": "sessions/claude-fleet-bar.sh", "argv": ["--refresh"],
 "stubs": {"claude-terminal-frontmost.sh": "exit:1"},
 "files": {".claude/status/fx-d": "done|{epoch-10}|%4|/work/delta\n",
           ".claude/status/markers/notify-fx-d-done": ""},
 "tmux": {"clients": ["/dev/ttys001"], "focused": "%4",
          "panes": [{"id": "%4", "cmd": "claude", "window": "delta", "path": "/work/delta"}]}},

{"name": "focused-done-frontmost-unknown",
 "describes": "frontmost check exits 2 (could not tell): treated as not in front",
 "script": "sessions/claude-fleet-bar.sh", "argv": ["--refresh"],
 "stubs": {"claude-terminal-frontmost.sh": "exit:2"},
 "files": {".claude/status/fx-d": "done|{epoch-10}|%4|/work/delta\n"},
 "tmux": {"clients": ["/dev/ttys001"], "focused": "%4",
          "panes": [{"id": "%4", "cmd": "claude", "window": "delta", "path": "/work/delta"}]}},

{"name": "focused-done-already-viewed",
 "describes": "focused, done, viewed, no notify marker: the frontmost check is not even asked",
 "script": "sessions/claude-fleet-bar.sh", "argv": ["--refresh"],
 "files": {".claude/status/fx-d": "done|{epoch-10}|%4|/work/delta\n",
           ".claude/status/markers/viewed-fx-d": ""},
 "tmux": {"clients": ["/dev/ttys001"], "focused": "%4",
          "panes": [{"id": "%4", "cmd": "claude", "window": "delta", "path": "/work/delta"}]}},

{"name": "focused-permission-with-marker",
 "describes": "focused permission pane with a notify marker, terminal in front: the marker is cleared, no viewed marker, still drawn ✋",
 "script": "sessions/claude-fleet-bar.sh", "argv": ["--refresh"],
 "files": {".claude/status/fx-c": "permission|{epoch-10}|%3|/work/gamma\n",
           ".claude/status/markers/notify-fx-c-permission": ""},
 "tmux": {"clients": ["/dev/ttys001"], "focused": "%3",
          "panes": [{"id": "%3", "cmd": "claude", "window": "gamma", "path": "/work/gamma"}]}},

{"name": "no-client-no-focus",
 "describes": "no client attached: no focus query, nothing marked viewed even with a notify marker",
 "script": "sessions/claude-fleet-bar.sh", "argv": ["--refresh"],
 "files": {".claude/status/fx-d": "done|{epoch-10}|%4|/work/delta\n",
           ".claude/status/markers/notify-fx-d-done": ""},
 "tmux": {"focused": "%4",
          "panes": [{"id": "%4", "cmd": "claude", "window": "delta", "path": "/work/delta"}]}},

{"name": "done-cap-and-clip",
 "describes": "six done panes with long names: DONE_CAP (4) names, each clipped to 54/4-3 = 10 columns with …, then ✅+2",
 "script": "sessions/claude-fleet-bar.sh", "argv": ["--refresh"],
 "files": {".claude/status/fx-1": "done|{epoch-10}|%1|/work/a\n",
           ".claude/status/fx-2": "done|{epoch-10}|%2|/work/b\n",
           ".claude/status/fx-3": "done|{epoch-10}|%3|/work/c\n",
           ".claude/status/fx-4": "done|{epoch-10}|%4|/work/d\n",
           ".claude/status/fx-5": "done|{epoch-10}|%5|/work/e\n",
           ".claude/status/fx-6": "done|{epoch-10}|%6|/work/f\n"},
 "tmux": {"panes": [{"id": "%1", "cmd": "claude", "window": "short", "path": "/work/a"},
                    {"id": "%2", "cmd": "claude", "window": "exactly-10", "path": "/work/b"},
                    {"id": "%3", "cmd": "claude", "window": "a-very-long-window-name", "path": "/work/c"},
                    {"id": "%4", "cmd": "claude", "window": "trailing-dash-at-cut", "path": "/work/d"},
                    {"id": "%5", "cmd": "claude", "window": "fifth", "path": "/work/e"},
                    {"id": "%6", "cmd": "claude", "window": "sixth", "path": "/work/f"}]}},

{"name": "clip-one-name",
 "describes": "two names share the 54 columns, so each gets 54/2-3 = 24 (23 and …); a name already ending in … is not given a second",
 "script": "sessions/claude-fleet-bar.sh", "argv": ["--refresh"],
 "files": {".claude/status/fx-1": "permission|{epoch-10}|%1|/work/a\n",
           ".claude/status/fx-2": "done|{epoch-10}|%2|/work/b\n"},
 "tmux": {"panes": [{"id": "%1", "cmd": "claude", "window": "the-quick-brown-fox-jumps-over-the-lazy-dog-and-keeps-running-far", "path": "/work/a"},
                    {"id": "%2", "cmd": "claude", "window": "already…", "path": "/work/b"}]}},

{"name": "clip-many-names-floor",
 "describes": "twelve permission panes: 54/12-3 is 1, raised to NAME_MIN (6)",
 "script": "sessions/claude-fleet-bar.sh", "argv": ["--refresh"],
 "files": {".claude/status/fx-01": "permission|{epoch-10}|%1|/w\n", ".claude/status/fx-02": "permission|{epoch-10}|%2|/w\n",
           ".claude/status/fx-03": "permission|{epoch-10}|%3|/w\n", ".claude/status/fx-04": "permission|{epoch-10}|%4|/w\n",
           ".claude/status/fx-05": "permission|{epoch-10}|%5|/w\n", ".claude/status/fx-06": "permission|{epoch-10}|%6|/w\n",
           ".claude/status/fx-07": "permission|{epoch-10}|%7|/w\n", ".claude/status/fx-08": "permission|{epoch-10}|%8|/w\n",
           ".claude/status/fx-09": "permission|{epoch-10}|%9|/w\n", ".claude/status/fx-10": "permission|{epoch-10}|%10|/w\n",
           ".claude/status/fx-11": "permission|{epoch-10}|%11|/w\n", ".claude/status/fx-12": "permission|{epoch-10}|%12|/w\n"},
 "tmux": {"panes": [{"id": "%1", "cmd": "claude", "window": "window-01", "path": "/w"}, {"id": "%2", "cmd": "claude", "window": "window-02", "path": "/w"},
                    {"id": "%3", "cmd": "claude", "window": "window-03", "path": "/w"}, {"id": "%4", "cmd": "claude", "window": "window-04", "path": "/w"},
                    {"id": "%5", "cmd": "claude", "window": "window-05", "path": "/w"}, {"id": "%6", "cmd": "claude", "window": "window-06", "path": "/w"},
                    {"id": "%7", "cmd": "claude", "window": "window-07", "path": "/w"}, {"id": "%8", "cmd": "claude", "window": "window-08", "path": "/w"},
                    {"id": "%9", "cmd": "claude", "window": "window-09", "path": "/w"}, {"id": "%10", "cmd": "claude", "window": "window-10", "path": "/w"},
                    {"id": "%11", "cmd": "claude", "window": "window-11", "path": "/w"}, {"id": "%12", "cmd": "claude", "window": "abc", "path": "/w"}]}},

{"name": "discovery-rules",
 "describes": "node with no state file counts (idle); a pane with @claude-role never counts; zsh with no state file does not; zsh with a state file does (the state file is authoritative)",
 "script": "sessions/claude-fleet-bar.sh", "argv": ["--refresh"],
 "files": {".claude/status/fx-4": "permission|{epoch-10}|%4|/work/delta\n",
           ".claude/status/fx-2": "done|{epoch-10}|%2|/work/beta\n"},
 "tmux": {"panes": [{"id": "%1", "cmd": "node", "window": "alpha", "path": "/work/alpha"},
                    {"id": "%2", "cmd": "claude", "window": "beta", "path": "/work/beta", "role": "editor-view"},
                    {"id": "%3", "cmd": "zsh", "window": "gamma", "path": "/work/gamma"},
                    {"id": "%4", "cmd": "zsh", "window": "delta", "path": "/work/delta"}]}},

{"name": "state-file-for-dead-pane",
 "describes": "a state file naming a pane tmux no longer lists is not drawn",
 "script": "sessions/claude-fleet-bar.sh", "argv": ["--refresh"],
 "files": {".claude/status/fx-gone": "done|{epoch-10}|%77|/work/gone\n"}},

{"name": "not-state-files",
 "describes": "files in the status directory that are not state files by shape are ignored: a dotfile, a temp file, a third field that is not a pane id",
 "script": "sessions/claude-fleet-bar.sh", "argv": ["--refresh"],
 "files": {".claude/status/.hidden": "done|{epoch-10}|%1|/work/alpha\n",
           ".claude/status/fx-a.tmp-123": "done|{epoch-10}|%1|/work/alpha\n",
           ".claude/status/git-refresh-3": "{epoch-10}\n",
           ".claude/status/fx-bad": "done|{epoch-10}|9|/work/alpha\n"},
 "tmux": {"panes": [{"id": "%1", "cmd": "claude", "window": "alpha", "path": "/work/alpha"}]}},

{"name": "window-name-empty",
 "describes": "an empty window name: the tab-separated read in claude-live-instances.sh collapses the empty field, so the path is taken as the window name",
 "script": "sessions/claude-fleet-bar.sh", "argv": ["--refresh"],
 "files": {".claude/status/fx-a": "done|{epoch-10}|%1|/work/alpha\n"},
 "tmux": {"panes": [{"id": "%1", "cmd": "claude", "window": "", "path": "/work/alpha"}]}},

{"name": "name-with-hash",
 "describes": "a window name holding # is written into the markup unescaped",
 "script": "sessions/claude-fleet-bar.sh", "argv": ["--refresh"],
 "files": {".claude/status/fx-a": "done|{epoch-10}|%1|/work/alpha\n"},
 "tmux": {"panes": [{"id": "%1", "cmd": "claude", "window": "fix #12 #[fg=red]", "path": "/work/alpha"}]}},

{"name": "session-end",
 "describes": "--session-end: one pane list, removes hb/<TMUX_PANE>, and draws the fleet with the ending pane left out (decision 44)",
 "script": "sessions/claude-fleet-bar.sh", "argv": ["--session-end"], "env": {"TMUX_PANE": "%1"},
 "files": {".claude/status/fx-a": "running|{epoch-5}|%1|/work/alpha\n",
           ".claude/status/fx-c": "permission|{epoch-20}|%3|/work/gamma\n",
           ".claude/status/fx-d": "done|{epoch-10}|%4|/work/delta\n",
           ".claude/status/hb/1": "{epoch-2}\n",
           ".claude/status/hb/3": "{epoch-2}\n"},
 "tmux": {"panes": [{"id": "%1", "cmd": "claude", "window": "alpha", "path": "/work/alpha"},
                    {"id": "%3", "cmd": "claude", "window": "gamma", "path": "/work/gamma"},
                    {"id": "%4", "cmd": "claude", "window": "delta", "path": "/work/delta"}]}},

{"name": "session-end-no-pane",
 "describes": "--session-end without TMUX_PANE: removes no heartbeat",
 "script": "sessions/claude-fleet-bar.sh", "argv": ["--session-end"],
 "files": {".claude/status/hb/1": "{epoch-2}\n"}},

{"name": "rate-gated",
 "describes": "no flag, .next-update in the future: exits before sourcing anything; nothing changes",
 "script": "sessions/claude-fleet-bar.sh", "argv": [],
 "files": {".claude/status/.next-update": "{epoch+3}\n",
           ".claude/status/.rendered": "old"},
 "tmux": {"panes": [{"id": "%1", "cmd": "claude", "window": "alpha", "path": "/work/alpha"}]}},

{"name": "rate-gate-open",
 "describes": "no flag, .next-update now: the gate is open (now < next is false), so it runs and sets .next-update to now+4",
 "script": "sessions/claude-fleet-bar.sh", "argv": [],
 "files": {".claude/status/.next-update": "{epoch}\n",
           ".claude/status/.rendered": "old"},
 "tmux": {"panes": [{"id": "%1", "cmd": "claude", "window": "alpha", "path": "/work/alpha"}]}},

{"name": "force-flag",
 "describes": "--force is --refresh: skips a closed gate",
 "script": "sessions/claude-fleet-bar.sh", "argv": ["--force"],
 "files": {".claude/status/.next-update": "{epoch+3}\n"},
 "tmux": {"panes": [{"id": "%1", "cmd": "claude", "window": "alpha", "path": "/work/alpha"}]}},

{"name": "lock-held",
 "describes": "the fleet lock is held and fresh: exits after the gate without drawing (but .next-update was already written)",
 "script": "sessions/claude-fleet-bar.sh", "argv": ["--refresh"],
 "files": {".claude/status/locks/fleet/born": "{epoch-5}\n",
           ".claude/status/.rendered": "old"},
 "tmux": {"panes": [{"id": "%1", "cmd": "claude", "window": "alpha", "path": "/work/alpha"}]}},

{"name": "lock-stale",
 "describes": "a fleet lock older than LOCK_STALE (60s) is broken and the run proceeds",
 "script": "sessions/claude-fleet-bar.sh", "argv": ["--refresh"],
 "files": {".claude/status/locks/fleet/born": "{epoch-61}\n",
           ".claude/status/.rendered": "old"},
 "tmux": {"panes": [{"id": "%1", "cmd": "claude", "window": "alpha", "path": "/work/alpha"}]}}
]
CASES

# =====================================================================================
# 3. Picker rows  (claude/hooks/pickers/SPEC.md)
# =====================================================================================
INSTANCE_FILES='{
  ".claude/status/fx-1": "running|{epoch-40}|%1|{home}/projects/alpha\n",
  ".claude/status/fx-2": "idle|{epoch-30}|%2|{home}/projects/beta\n",
  ".claude/status/fx-3": "permission|{epoch-300}|%3|/work/gamma\n",
  ".claude/status/fx-4": "done|{epoch-7200}|%4|/work/delta\n",
  ".claude/status/fx-5": "done|{epoch-59}|%5|/work/echo\n",
  ".claude/status/fx-6": "running|{epoch-3599}|%6|/work/foxtrot\n",
  ".claude/status/fx-8": "idle|{epoch-10}|%8|/\n",
  ".claude/status/markers/viewed-fx-5": ""}'
INSTANCE_TMUX='{
  "panes": [{"id": "%1", "cmd": "claude", "window": "alpha",   "path": "/elsewhere"},
            {"id": "%2", "cmd": "claude", "window": "beta",    "path": "{home}/projects/beta"},
            {"id": "%3", "cmd": "claude", "window": "gamma",   "path": "/work/gamma"},
            {"id": "%4", "cmd": "claude", "window": "delta",   "path": "/work/delta"},
            {"id": "%5", "cmd": "claude", "window": "echo",    "path": "/work/echo"},
            {"id": "%6", "cmd": "claude", "window": "a-window-name-past-eighteen", "path": "/work/foxtrot"},
            {"id": "%7", "cmd": "node",   "window": "golf",    "path": "/work/golf"},
            {"id": "%8", "cmd": "claude", "window": "root",    "path": "/"}],
  "screens": {"%1": "✻ Ionizing… (5s · thinking)\n", "%3": "Do you want to proceed?\n",
              "%6": "✻ Worked for 5s\n", "%7": "✢ Tomfoolering…\n"}}'

PROJECTS_FILES='{
  "projects/alpha/.git/": null,
  "projects/beta/.git/": null,
  "projects/notgit/": null,
  "projects/README": "not a directory\n",
  "projects/owner/.git/": null,
  "projects/owner/.claude/worktrees/feat-x/.git": "gitdir: {home}/projects/owner/.git/worktrees/feat-x\n",
  "projects/owner/.claude/worktrees/no-git-here/": null,
  "projects/my repo/.git/": null,

  ".claude/status/": null,
  ".claude/projects/{home-encoded}-projects-alpha/a1.jsonl": "{\"type\":\"summary\"}\n{\"type\":\"user\",\"message\":{\"content\":\"Fix the   login\\nbug <b>now</b>\"}}\n",
  ".claude/projects/{home-encoded}-projects-alpha/a2.jsonl": "{\"type\":\"user\",\"message\":{\"content\":[{\"type\":\"image\"},{\"type\":\"text\",\"text\":\"<command-name>/x</command-name> array   content\"},{\"type\":\"text\",\"text\":\"second part\"}]}}\n",
  ".claude/projects/{home-encoded}-projects-alpha/a3.jsonl": "{\"type\":\"assistant\"}\n",
  ".claude/projects/{home-encoded}-projects-alpha/a4.jsonl": "{\"type\":\"user\",\"message\":{\"content\":\"A title that is longer than fifty-eight characters, so the launcher cuts it\"}}\n",
  ".claude/projects/{home-encoded}-projects-alpha/a5.jsonl": "{\"type\":\"user\",\"message\":{\"content\":\"Caveat: The messages below were generated by the user while running local commands.\"}}\n",
  ".claude/projects/{home-encoded}-projects-owner/o1.jsonl": "{\"type\":\"user\",\"message\":{\"content\":\"owner repo work\"}}\n",
  ".claude/projects/{home-encoded}-projects-owner--claude-worktrees-feat-x/w1.jsonl": "{\"type\":\"user\",\"message\":{\"content\":\"worktree work\"}}\n",
  ".claude/projects/{home-encoded}-projects-my-repo/m1.jsonl": "{\"type\":\"user\",\"message\":{\"content\":\"space repo\"}}\n",
  ".claude/projects/-somewhere-else/x1.jsonl": "{\"type\":\"user\",\"message\":{\"content\":\"not a repo of ours\"}}\n"}'
PROJECTS_MTIMES='{
  ".claude/projects/{home-encoded}-projects-alpha/a1.jsonl": "{epoch-500}",
  ".claude/projects/{home-encoded}-projects-alpha/a2.jsonl": "{epoch-400}",
  ".claude/projects/{home-encoded}-projects-alpha/a3.jsonl": "{epoch-100}",
  ".claude/projects/{home-encoded}-projects-alpha/a4.jsonl": "{epoch-600}",
  ".claude/projects/{home-encoded}-projects-alpha/a5.jsonl": "{epoch-700}",
  ".claude/projects/{home-encoded}-projects-owner/o1.jsonl": "{epoch-300}",
  ".claude/projects/{home-encoded}-projects-owner--claude-worktrees-feat-x/w1.jsonl": "{epoch-200}",
  ".claude/projects/{home-encoded}-projects-my-repo/m1.jsonl": "{epoch-900}",
  ".claude/projects/-somewhere-else/x1.jsonl": "{epoch-50}"}'

# The title cache: one `<path relative to ~/.claude/projects><TAB><title>` per line.
# a2's cached title differs from its file, so the family row shows the cache won.
# w1 is cached as <none> but its file is newer than the cache, so it is re-read and
# titles the owner family. m1 is cached as <none> and older, so it stays untitled and
# its family drops out of RESUME.
CACHE_FILES='{
  ".claude/status/.resume-titles": "{home-encoded}-projects-alpha/a2.jsonl\tCACHED alpha title\n{home-encoded}-projects-owner--claude-worktrees-feat-x/w1.jsonl\t<none>\n{home-encoded}-projects-my-repo/m1.jsonl\t<none>\n"}'
CACHE_MTIMES='{".claude/status/.resume-titles": "{epoch-450}"}'

if wanted picker-rows; then
"$JQ" --argjson inst "$INSTANCE_FILES" --argjson itmux "$INSTANCE_TMUX" \
      --argjson proj "$PROJECTS_FILES" --argjson mt "$PROJECTS_MTIMES" \
      --argjson cache "$CACHE_FILES" --argjson cachemt "$CACHE_MTIMES" \
      '[.[] | (.files |= (if . == "@instances" then $inst elif . == "@projects" then $proj
                         elif . == "@projects-with-cache" then $proj + $cache
                         elif . == "@all" then $proj + $inst else . end))
            | (.tmux  |= (if . == "@instances" then $itmux else . end))
            | (.mtimes |= (if . == "@projects" then $mt
                          elif . == "@projects-with-cache" then $mt + $cachemt
                          elif . == "@all" then $mt else . end))
            | with_entries(select(.value != null))]' <<'CASES' > "$TMP/picker-cases.json"
[
{"name": "instance-rows",
 "describes": "claude-instance-rows.sh, scraping: working beats state for panes not done/idle; ages in s/m/h; viewed done is idle; node without a state file has no age; cwd / gives project -; the session cwd wins over the pane path",
 "script": "sessions/claude-instance-rows.sh", "argv": [],
 "files": "@instances", "tmux": "@instances"},

{"name": "instance-rows-no-scrape",
 "describes": "--no-scrape: the same fleet from state files alone, no capture-pane",
 "script": "sessions/claude-instance-rows.sh", "argv": ["--no-scrape"],
 "files": "@instances", "tmux": "@instances"},

{"name": "instance-rows-switcher",
 "describes": "--switcher: the padded layout claude-switcher.sh shows",
 "script": "sessions/claude-instance-rows.sh", "argv": ["--switcher"],
 "files": "@instances", "tmux": "@instances"},

{"name": "instance-rows-switcher-no-scrape",
 "describes": "--switcher --no-scrape: the switcher's first draw",
 "script": "sessions/claude-instance-rows.sh", "argv": ["--switcher", "--no-scrape"],
 "files": "@instances", "tmux": "@instances"},

{"name": "instance-rows-none",
 "describes": "no instances: prints nothing at all",
 "script": "sessions/claude-instance-rows.sh", "argv": []},

{"name": "live-instances",
 "describes": "claude-live-instances.sh, the discovery the rows and the bar share: <pane> <window> <cwd>",
 "script": "sessions/claude-live-instances.sh", "argv": [],
 "files": "@instances", "tmux": "@instances"},

{"name": "repos-default-root",
 "describes": "claude-repos.sh with no knobs: direct children of ~/projects with a .git (dir or file), worktrees under .claude/worktrees with their owner; not-git dirs, plain files and worktree dirs without .git skipped",
 "script": "pickers/claude-repos.sh", "argv": [],
 "files": "@projects"},

{"name": "repos-roots-and-subdir",
 "describes": "CLAUDE_REPO_ROOTS with two roots and a missing one, and CLAUDE_WORKTREE_SUBDIR=wt",
 "script": "pickers/claude-repos.sh", "argv": [],
 "env": {"CLAUDE_REPO_ROOTS": "{home}/b-root;{home}/missing;{home}/a-root", "CLAUDE_WORKTREE_SUBDIR": "wt"},
 "files": {"a-root/one/.git/": null, "a-root/one/wt/w1/.git": "gitdir: x\n",
           "a-root/one/.claude/worktrees/ignored/.git": "gitdir: x\n",
           "b-root/two/.git/": null}},

{"name": "repos-none",
 "describes": "no ~/projects: prints nothing",
 "script": "pickers/claude-repos.sh", "argv": []},

{"name": "launcher-alt-s",
 "describes": "claude-launcher.sh --rows from Alt s: NEW rows only, repos never worktrees, in glob order; no tmux call",
 "script": "pickers/claude-launcher.sh", "argv": ["--rows"],
 "files": "@projects", "mtimes": "@projects", "tmux": "@instances"},

{"name": "launcher-dashboard",
 "describes": "the dashboard (CLAUDE_LAUNCHER_STARTUP=1): LIVE (scraped), RESUME one row per family labelled by its newest titled conversation with the family's count, then NEW; writes .resume-titles",
 "script": "pickers/claude-launcher.sh", "argv": ["--rows"],
 "env": {"CLAUDE_LAUNCHER_STARTUP": "1"},
 "files": "@all", "mtimes": "@all", "tmux": "@instances"},

{"name": "launcher-dashboard-cached-titles",
 "describes": "a .resume-titles cache is trusted over the files: a cached title wins (alpha); a cached <none> older than its file is re-read (owner); a cached <none> newer than its file stays (my repo drops out)",
 "script": "pickers/claude-launcher.sh", "argv": ["--rows"],
 "env": {"CLAUDE_LAUNCHER_STARTUP": "1"},
 "files": "@projects-with-cache", "mtimes": "@projects-with-cache"},

{"name": "launcher-dashboard-max-resume",
 "describes": "CLAUDE_MAX_RESUME=1 and CLAUDE_TITLE_PROBE=1: one family row, read from one file per family",
 "script": "pickers/claude-launcher.sh", "argv": ["--rows"],
 "env": {"CLAUDE_LAUNCHER_STARTUP": "1", "CLAUDE_MAX_RESUME": "1", "CLAUDE_TITLE_PROBE": "1"},
 "files": "@projects", "mtimes": "@projects"},

{"name": "launcher-drill",
 "describes": "inside a drill (CLAUDE_LAUNCHER_DRILL=<family>): a back row, then that family's titled conversations newest first, repo and worktree told apart; no LIVE, no NEW",
 "script": "pickers/claude-launcher.sh", "argv": ["--rows"],
 "env": {"CLAUDE_LAUNCHER_STARTUP": "1", "CLAUDE_LAUNCHER_DRILL": "{home}/projects/owner"},
 "files": "@projects", "mtimes": "@projects", "tmux": "@instances"},

{"name": "launcher-drill-alpha",
 "describes": "a drill into a family: untitled conversations skipped, tags stripped, whitespace collapsed, titles cut to 58 characters, a local-command session titled as such",
 "script": "pickers/claude-launcher.sh", "argv": ["--rows"],
 "env": {"CLAUDE_LAUNCHER_STARTUP": "1", "CLAUDE_LAUNCHER_DRILL": "{home}/projects/alpha"},
 "files": "@projects", "mtimes": "@projects"},

{"name": "launcher-drill-max",
 "describes": "CLAUDE_DRILL_MAX=2: the two newest conversations are the candidates, and the untitled one of them is dropped rather than replaced",
 "script": "pickers/claude-launcher.sh", "argv": ["--rows"],
 "env": {"CLAUDE_LAUNCHER_STARTUP": "1", "CLAUDE_LAUNCHER_DRILL": "{home}/projects/alpha", "CLAUDE_DRILL_MAX": "2"},
 "files": "@projects", "mtimes": "@projects"},

{"name": "launcher-no-repos",
 "describes": "the dashboard with no repos: LIVE rows still print; RESUME and NEW are empty",
 "script": "pickers/claude-launcher.sh", "argv": ["--rows"],
 "env": {"CLAUDE_LAUNCHER_STARTUP": "1"},
 "files": "@instances", "tmux": "@instances"}
]
CASES
run_group picker-rows < "$TMP/picker-cases.json"
fi

# The README's case list, rebuilt from every fixture on disk (not only this run's
# groups), between its two marker comments.
index=$(
    for dir in "$OUT"/*/; do
        group="${dir%/}"; group="${group##*/}"
        printf '\n### %s\n\n' "$group"
        "$JQ" -r '"- **`\(.name)`** (`\(.script)` \(.argv | map(@json) | join(" "))): \(.describes)"' \
            "$dir"*.json
    done
)
INDEX="$index" perl -0pi -e 's/(<!-- cases:begin -->\n).*?(<!-- cases:end -->)/$1$ENV{INDEX}\n\n$2/s' "$OUT/README.md"

printf 'captured %s cases' "$CAPTURED"
[ "$FAILED" -gt 0 ] && printf ', %s FAILED' "$FAILED"
printf '\n'
[ "$FAILED" -eq 0 ]
