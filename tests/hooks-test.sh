#!/opt/homebrew/bin/bash
# The session hooks against a recording tmux stub. Most claims here are about calls
# that must not happen, which a live server cannot show.
#
# The stub appends its argv to a log and answers canned output. Check it is really
# in use before trusting a zero-call result: an ignored stub also logs zero calls.

set -u
cd "$(dirname "$0")/.." || exit 1
REPO=$(pwd)
PASS=0; FAIL=0
ok()  { PASS=$((PASS+1)); printf '  \033[32mok\033[0m   %s\n' "$1"; }
bad() { FAIL=$((FAIL+1)); printf '  \033[31mFAIL\033[0m %s\n' "$1"; [ $# -gt 1 ] && printf '       %s\n' "$2"; }

TMP=$(mktemp -d); trap 'rm -rf "$TMP"' EXIT
export HOME="$TMP/home"; mkdir -p "$HOME/.claude"
ln -s "$REPO/claude/hooks" "$HOME/.claude/hooks"
mkdir -p "$HOME/.claude/status"

# --- the stub -------------------------------------------------------------------
mkdir -p "$TMP/bin"
cat > "$TMP/bin/tmux" <<'STUB'
#!/opt/homebrew/bin/bash
printf '%s\n' "$*" >> "$TMUX_CALL_LOG"
case "$*" in
  *list-clients*) printf '/dev/ttys001\n' ;;
  *list-panes*)   printf '%%9\tclaude\tzz-fixture\t/tmp/zz-fixture\t\n' ;;
  *capture-pane*) printf 'nothing here\n' ;;
  *display*)      printf '@1\n' ;;
esac
exit 0
STUB
chmod +x "$TMP/bin/tmux"
export TMUX_CALL_LOG="$TMP/calls.log"; : > "$TMUX_CALL_LOG"

# Point the lib's absolute tmux at the stub for the duration.
STUBBED="$TMP/hooks"; cp -R "$REPO/claude/hooks" "$STUBBED"
perl -pi -e "s{^CLAUDE_TMUX=.*}{CLAUDE_TMUX=$TMP/bin/tmux}" "$STUBBED/lib/claude-lib.sh"
"$STUBBED/../bin/tmux" -V >/dev/null 2>&1 || true
[ -x "$TMP/bin/tmux" ] && ok "stub is executable (verify before trusting a zero-call result)" \
                       || bad "stub missing"

# --- 1. --session-end asks tmux for the pane list and nothing else ----------------
# Claude Code gives the whole SessionEnd batch 1.5s: no client check, no scrape
# (decision 44). Asking nothing at all left the bar nothing to draw.
: > "$TMUX_CALL_LOG"
TMUX_PANE='%9' "$STUBBED/sessions/claude-fleet-bar.sh" --session-end >/dev/null 2>&1
other=$(grep -v 'list-panes' "$TMUX_CALL_LOG")
[ -z "$other" ] && ok "--session-end makes no tmux call but the pane list" \
                || bad "--session-end asked tmux for more than the pane list" "$other"
[ "$(grep -c 'list-panes' "$TMUX_CALL_LOG")" -eq 1 ] && ok "--session-end lists the panes exactly once" \
                || bad "--session-end listed the panes $(grep -c 'list-panes' "$TMUX_CALL_LOG") times"

# --- 1b. --session-end still draws the other sessions -----------------------------
# The ending pane %9 is left out, and the other two are drawn by name: the bar used
# to read "claude idle" after every SessionEnd. A state file for a pane tmux does not
# list (a session that died without SessionEnd) is not drawn.
SE="$TMP/sehome"; mkdir -p "$SE/.claude/status"
ln -s "$STUBBED" "$SE/.claude/hooks"
cat > "$TMP/bin/tmux" <<'STUB1B'
#!/opt/homebrew/bin/bash
printf '%s\n' "$*" >> "$TMUX_CALL_LOG"
case "$*" in
  *list-panes*) printf '%%7\tclaude\tse-perm\t/tmp/p\t\n'
                printf '%%8\tclaude\tse-done\t/tmp/d\t\n'
                printf '%%9\tclaude\tse-ending\t/tmp/e\t\n' ;;
esac
exit 0
STUB1B
chmod +x "$TMP/bin/tmux"
_now=$(date +%s)
printf 'permission|%s|%%7|/tmp/p' "$_now" > "$SE/.claude/status/se-sid-7"
printf 'done|%s|%%8|/tmp/d'       "$_now" > "$SE/.claude/status/se-sid-8"
printf 'done|%s|%%9|/tmp/e'       "$_now" > "$SE/.claude/status/se-sid-9"
printf 'done|%s|%%42|/tmp/ghost'  "$_now" > "$SE/.claude/status/se-sid-ghost"
HOME="$SE" TMUX_PANE='%9' "$STUBBED/sessions/claude-fleet-bar.sh" --session-end >/dev/null 2>&1
se_bar=$(cat "$SE/.claude/status/.rendered" 2>/dev/null)
case "$se_bar" in
  *se-perm*se-done*|*se-done*se-perm*) ok "--session-end draws the other sessions by name" ;;
  *) bad "--session-end drew the bar without the other sessions" "$se_bar" ;;
esac
case "$se_bar" in
  *se-ending*) bad "--session-end drew the pane whose session is ending" "$se_bar" ;;
  *)           ok "--session-end leaves the ending pane out" ;;
esac
case "$se_bar" in
  *ghost*) bad "--session-end drew a state file whose pane is gone" "$se_bar" ;;
  *)       ok "--session-end draws no state file whose pane is gone" ;;
esac

# --- 2. a refresh DOES ask, and caps its scraping ---------------------------------
: > "$TMUX_CALL_LOG"
"$STUBBED/sessions/claude-fleet-bar.sh" --refresh >/dev/null 2>&1
grep -q 'list-panes' "$TMUX_CALL_LOG" && ok "--refresh asks tmux for the pane list" \
                                      || bad "--refresh never called list-panes"

# --- 4. the working regex against the measured fixtures ----------------------------
# Every row was captured from a live turn (tests/fixtures/marker-rows.txt). The fleet
# bar and the picker rows both use this one pattern through claude_working.
. "$REPO/claude/hooks/lib/claude-lib.sh"
want_working=1; miss=0; fp=0
while IFS= read -r line; do
    case "$line" in
        '# WORKING')  want_working=1; continue ;;
        '# FINISHED'*) want_working=0; continue ;;
        ''|'#'*) continue ;;
    esac
    if claude_working "$line"; then
        [ "$want_working" -eq 1 ] || { fp=$((fp+1)); bad "finished row matched: $line"; }
    else
        [ "$want_working" -eq 1 ] && { miss=$((miss+1)); bad "working row did not match: $line"; }
    fi
done < "$REPO/tests/fixtures/marker-rows.txt"
[ "$miss" -eq 0 ] && [ "$fp" -eq 0 ] && ok "the working regex agrees with every measured fixture row"

# --- 5. discovery prints exactly three tab-separated columns ----------------------
: > "$TMUX_CALL_LOG"
cols=$("$STUBBED/sessions/claude-live-instances.sh" 2>/dev/null | head -1 | awk -F'\t' '{print NF}')
[ "${cols:-0}" -eq 3 ] && ok "discovery prints <pane><TAB><label><TAB><cwd>" \
                       || bad "discovery printed ${cols:-0} columns, expected 3"

# --- 6. a pane carrying @claude-role is never an instance -------------------------
cat > "$TMP/bin/tmux" <<'STUB2'
#!/opt/homebrew/bin/bash
printf '%s\n' "$*" >> "$TMUX_CALL_LOG"
case "$*" in
  *list-panes*) printf '%%9\tclaude\tzz\t/tmp/zz\teditor-view\n' ;;
esac
exit 0
STUB2
chmod +x "$TMP/bin/tmux"
out=$("$STUBBED/sessions/claude-live-instances.sh" 2>/dev/null)
[ -z "$out" ] && ok "a pane with @claude-role is excluded" || bad "an editor view was counted as an instance" "$out"

# --- 7. a shell is not an instance, whatever it is called --------------------------
# Discovery keys on the state file and on pane_current_command, never on a name.
cat > "$TMP/bin/tmux" <<'STUB3'
#!/opt/homebrew/bin/bash
case "$*" in *list-panes*) printf '%%9\tzsh\tclaude-ish\t/Users/mk\t\n' ;; esac
exit 0
STUB3
chmod +x "$TMP/bin/tmux"
out=$("$STUBBED/sessions/claude-live-instances.sh" 2>/dev/null)
[ -z "$out" ] && ok "a plain shell is not an instance, whatever it is called" \
              || bad "a shell was counted as an instance" "$out"

# --- 8. the lib sets its own locale and PATH ----------------------------------------
# Under LC_ALL=C tmux returns a tab as `_`, and popups inherit the server's
# environment, which may have no locale (docs/macos-traps.md, the locale trap).
cat > "$TMP/bin/tmux" <<'STUB4'
#!/opt/homebrew/bin/bash
case "$*" in *list-panes*) printf '%%9\tclaude\tzz\t/tmp/zz\t\n' ;; esac
exit 0
STUB4
chmod +x "$TMP/bin/tmux"
hostile=0
for L in C POSIX; do
    out=$(LC_ALL="$L" "$STUBBED/sessions/claude-live-instances.sh" 2>/dev/null)
    [ -n "$out" ] || { hostile=$((hostile+1)); bad "discovery returns nothing under LC_ALL=$L"; }
done
[ "$hostile" -eq 0 ] && ok "discovery survives a hostile locale (it sets its own)"
grep -q '^export LC_ALL=' "$REPO/claude/hooks/lib/claude-lib.sh" \
  && ok "lib/claude-lib.sh sets LC_ALL itself" \
  || bad "lib/claude-lib.sh does not set LC_ALL -- tmux output depends on it"

# The PATH the live server really has (launchd's, no login shell), sourced for real
# rather than grepped: the comment above the block names both directories.
out=$(env -i HOME="$HOME" PATH=/usr/bin:/bin:/usr/sbin:/sbin /opt/homebrew/bin/bash \
      -c '. "$1" && printf "%s" "$PATH"' _ "$REPO/claude/hooks/lib/claude-lib.sh" 2>&1)
miss=""
for d in "$HOME/.cabal/bin" "$HOME/.ghcup/bin" /opt/homebrew/bin; do
    case ":$out:" in *":$d:"*) ;; *) miss="$miss $d" ;; esac
done
[ -z "$miss" ] && ok "claude-lib.sh gives a bare launchd PATH brew and ghcup" \
               || bad "claude-lib.sh left a bare PATH without:$miss" "$out"

# --- 12. the clip path actually renders -------------------------------------------
# Clipping only happens with two or more named instances (each then gets
# FLEET_COLS/2 - 3 columns) and a long name, which no check above renders. An
# unbraced expansion before the ellipsis aborts the hook under `set -u`. Asserted as
# "exits 0 and an ellipsis comes out", not a byte-exact bar.
cat > "$TMP/bin/tmux" <<'STUB5'
#!/opt/homebrew/bin/bash
case "$*" in
  *list-clients*) printf '/dev/ttys001\n' ;;
  *list-panes*)   printf '%%8\tclaude\ta-window-name-well-over-the-24-column-budget\t/tmp/a\t\n'
                  printf '%%9\tclaude\tanother-name-also-well-over-that-budget\t/tmp/b\t\n' ;;
  *capture-pane*) printf 'nothing here\n' ;;
  *display*)      printf '@1\n' ;;
esac
exit 0
STUB5
chmod +x "$TMP/bin/tmux"
_now=$(date +%s)
printf 'done|%s|%%8|/tmp/a' "$_now" > "$HOME/.claude/status/clipsid-a"
printf 'done|%s|%%9|/tmp/b' "$_now" > "$HOME/.claude/status/clipsid-b"
rm -f "$HOME/.claude/status/.rendered"   # section 2's bar must not stand in for this one
clip_err=$("$STUBBED/sessions/claude-fleet-bar.sh" --refresh 2>&1 >"$TMP/clip.out"); clip_rc=$?
# The bar is the file: the updater prints nothing (section 9), so read it where tmux does.
clip_out=$(cat "$HOME/.claude/status/.rendered" 2>/dev/null)
rm -f "$HOME/.claude/status/clipsid-a" "$HOME/.claude/status/clipsid-b"

[ "$clip_rc" -eq 0 ] \
  && ok "two long names: the renderer exits 0 (the unbound-variable abort)" \
  || bad "two long names: renderer exited $clip_rc" "$clip_err"

case "$clip_err" in
  *"unbound variable"*) bad "two long names: 'unbound variable' on stderr" "$clip_err" ;;
  *)                    ok "two long names: nothing unbound on stderr" ;;
esac

case "$clip_out" in
  *…*) ok "two long names: a clipped label reached the bar" ;;
  *)        bad "two long names: no ellipsis in the bar" "$clip_out" ;;
esac

# --- 13. one reader for the session state files --------------------------------------
# Every scanner goes through claude_read_session_states: newest file per pane wins,
# a half-written temp file and a dotfile are skipped although they have the shape,
# and the directory's other residents are rejected by shape.
SH13="$TMP/statehome"; SD="$SH13/.claude/status"; mkdir -p "$SD"
printf 'idle|100|%%5|/old\n'      > "$SD/old-sid"
printf 'done|200|%%5|/new\n'      > "$SD/new-sid"
printf 'running|300|%%5|/half\n'  > "$SD/new-sid.tmp-123"
printf 'running|400|%%5|/dot\n'   > "$SD/.cache"
printf '1700000000 123 456\n'     > "$SD/turn-ended-3"
printf '60'                       > "$SD/divider"
mkdir -p "$SD/statusline-cache"
out=$(HOME="$SH13" /opt/homebrew/bin/bash -c '. "$1"; claude_read_session_states
      printf "%s %s %s %s" "${SESSION_STATE[%5]-}" "${SESSION_ID[%5]-}" "${SESSION_CWD[%5]-}" "${#SESSION_STATE[@]}"' \
      _ "$REPO/claude/hooks/lib/claude-lib.sh" 2>&1)
[ "$out" = "done new-sid /new 1" ] \
  && ok "the state reader keeps the newest file per pane and skips temp files, dotfiles and non-state files" \
  || bad "the state reader returned [$out], expected [done new-sid /new 1]"

# --- 14. the state writer's session id ---------------------------------------------
# No session id but a cwd: `read` with a TAB IFS dropped the empty id and moved the
# cwd into its place, so the write went to a path named after the cwd. And the id is
# a file name, so one holding `/` must not leave the status directory.
RS="$TMP/rshome"; mkdir -p "$RS/.claude"
rs() { printf '%s' "$1" | HOME="$RS" TMUX_PANE='%77' "$REPO/claude/hooks/sessions/claude-record-state.sh" idle >/dev/null 2>&1; }
rs '{"cwd":"/work/alpha"}'
[ "$(cut -d'|' -f1,3,4 "$RS/.claude/status/unknown" 2>/dev/null)" = "idle|%77|/work/alpha" ] \
  && ok "no session id: written as unknown, with the cwd in its own field" \
  || bad "no session id: the cwd moved into the session id" "$(ls "$RS/.claude/status" 2>&1)"
rm -f "$RS/.claude/status/unknown"
rs '{"session_id":"../escape","cwd":"/w"}'
[ ! -e "$RS/.claude/escape" ] && [ -f "$RS/.claude/status/unknown" ] \
  && ok "a session id holding / is treated as none, and nothing is written outside status/" \
  || bad "a session id holding / was used as a path" "$(ls -R "$RS/.claude" 2>&1 | head -12)"

# --- 15. an empty window name does not shift the instance list ---------------------
# TAB is IFS whitespace, so `read` dropped an empty window name and the path became
# the name. The list writes `claude` for it and keeps the path in the path's place.
cat > "$TMP/bin/tmux" <<'STUB15'
#!/opt/homebrew/bin/bash
case "$*" in
  *list-panes*) printf '%%5\tclaude\t\t/tmp/empty-name\t\n' ;;
esac
exit 0
STUB15
chmod +x "$TMP/bin/tmux"
li=$("$STUBBED/sessions/claude-live-instances.sh" 2>/dev/null)
[ "$li" = "%5"$'\t'"claude"$'\t'"/tmp/empty-name" ] \
  && ok "an empty window name is listed as claude, with the path in its place" \
  || bad "an empty window name shifted the instance list" "$(printf '%s' "$li" | od -c | head -3)"

# --- 9. a hook whose stdout Claude Code keeps prints nothing -----------------------
# Claude Code adds SessionStart and UserPromptSubmit stdout to the conversation. The
# commands run exactly as settings.json spells them (through sh, with `~`), so a new
# hook on either event is covered automatically. They run against the stubbed hooks
# through a HOME of their own, so the tab labeller never renames a real window.
CH="$TMP/ctxhome"; mkdir -p "$CH/.claude/status"
ln -s "$STUBBED" "$CH/.claude/hooks"
cat > "$TMP/bin/tmux" <<'STUB9'
#!/opt/homebrew/bin/bash
case "$*" in
  *list-clients*) printf '/dev/ttys001\n' ;;
  *list-panes*)   printf '%%9\tclaude\tzz-fixture\t/tmp/zz-fixture\t\n' ;;
  *capture-pane*) printf 'nothing here\n' ;;
  *display*)      printf '@1\n' ;;
esac
exit 0
STUB9
chmod +x "$TMP/bin/tmux"
payload='{"session_id":"ctxsid","cwd":"/tmp/zz-fixture","transcript_path":"/nonexistent","prompt":"hi"}'
ran=0; loud=""
for ev in SessionStart UserPromptSubmit; do
    while IFS= read -r cmd; do
        [ -n "$cmd" ] || continue
        ran=$((ran+1))
        out=$(printf '%s' "$payload" | HOME="$CH" TMUX_PANE='%9' /bin/sh -c "$cmd" 2>/dev/null)
        [ -z "$out" ] || loud+="$ev: $cmd"$'\n'"    printed: $out"$'\n'
    done < <(jq -r --arg e "$ev" '.hooks[$e][]?.hooks[]?.command' "$REPO/claude/settings.json")
done
# A loop that ran nothing passes every time: assert it ran what the file holds.
[ "$ran" -ge 4 ] && ok "ran all $ran SessionStart/UserPromptSubmit hook commands from settings.json" \
                 || bad "ran only $ran hook commands out of settings.json -- the check below is inert"
[ -z "$loud" ] && ok "none of them prints to stdout, so nothing reaches the conversation" \
               || bad "a hook's stdout goes into the conversation" "$loud"
# And the run was real: the updater under test wrote the bar it no longer prints.
[ -s "$CH/.claude/status/.rendered" ] && ok "the fleet updater still wrote .rendered" \
                                      || bad "the fleet updater wrote no .rendered -- it did not run"

printf '\n%d passed, %d failed\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
