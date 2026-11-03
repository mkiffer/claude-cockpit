#!/opt/homebrew/bin/bash
# Phase 1, against a RECORDING tmux STUB. The claims that matter here are mostly
# about calls that must NOT happen, which a live server cannot demonstrate.
#
# The stub is a `tmux` first on PATH that appends its argv to a log and answers
# canned output. Verify it is actually being used before believing any result: on
# the Windows machine a shim directory that was silently ignored reported ZERO
# calls and read as proof.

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

# --- 1. --session-end asks tmux NOTHING -------------------------------------------
# Claude Code gives the whole SessionEnd batch 1500ms
# (SESSION_END_HOOK_TIMEOUT_MS_DEFAULT in the binary, against 60000 for every other
# event). A full refresh there was cancelled on every exit on the Windows machine.
: > "$TMUX_CALL_LOG"
TMUX_PANE='%9' "$STUBBED/fleet/claude-fleet-update.sh" --session-end >/dev/null 2>&1
n=$(wc -l < "$TMUX_CALL_LOG" | tr -d ' ')
[ "$n" -eq 0 ] && ok "--session-end makes no tmux calls" \
               || bad "--session-end made $n tmux calls" "$(cat "$TMUX_CALL_LOG")"

# --- 2. a refresh DOES ask, and caps its scraping ---------------------------------
: > "$TMUX_CALL_LOG"
"$STUBBED/fleet/claude-fleet-update.sh" --refresh >/dev/null 2>&1
grep -q 'list-panes' "$TMUX_CALL_LOG" && ok "--refresh asks tmux for the pane list" \
                                      || bad "--refresh never called list-panes"

# --- 3. the two copies of the working regex agree ---------------------------------
a=$(grep -A2 "^CLAUDE_WORKING_RE='" "$REPO/claude/hooks/lib/claude-lib.sh"          | sed "s/^CLAUDE_WORKING_RE='//")
b=$(grep -A2 "^WORKING_RE='"        "$REPO/claude/hooks/fleet/claude-fleet-update.sh" | sed "s/^WORKING_RE='//")
[ "$a" = "$b" ] && ok "the working regex is identical in both files" \
                || bad "the two working-regex copies have drifted" "lib: $a"$'\n'"       bar: $b"

# --- 4. the regex against the measured fixtures -----------------------------------
# Every row here was captured from a live turn on this machine's Claude Code
# 2.1.236 -- see tests/fixtures/marker-rows.txt and the note on CLAUDE_WORKING_RE.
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
cols=$("$STUBBED/fleet/claude-live-panes.sh" 2>/dev/null | head -1 | awk -F'\t' '{print NF}')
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
out=$("$STUBBED/fleet/claude-live-panes.sh" 2>/dev/null)
[ -z "$out" ] && ok "a pane with @claude-role is excluded" || bad "an editor view was counted as an instance" "$out"

# --- 7. the Windows false positive cannot happen here -----------------------------
# A shell in the home directory whose title mentions claude was counted as an
# instance there (their finding 11). Discovery here keys on the state file and on
# pane_current_command, so a zsh is a zsh whatever it calls itself.
cat > "$TMP/bin/tmux" <<'STUB3'
#!/opt/homebrew/bin/bash
case "$*" in *list-panes*) printf '%%9\tzsh\tclaude-ish\t/Users/mk\t\n' ;; esac
exit 0
STUB3
chmod +x "$TMP/bin/tmux"
out=$("$STUBBED/fleet/claude-live-panes.sh" 2>/dev/null)
[ -z "$out" ] && ok "a plain shell is not an instance, whatever it is called" \
              || bad "a shell was counted as an instance" "$out"

# --- 8. the scripts set their own locale -----------------------------------------
# `tmux list-panes -F` sanitises its output by locale: under LC_ALL=C a TAB in the
# format comes back as an UNDERSCORE, so the whole row reads as one field and
# discovery matches nothing -- silently, with no error anywhere. A tmux popup and a
# `#()` status command inherit the tmux SERVER'S environment, which carries no
# guarantee of a locale, so this is the production case rather than a corner.
cat > "$TMP/bin/tmux" <<'STUB4'
#!/opt/homebrew/bin/bash
case "$*" in *list-panes*) printf '%%9\tclaude\tzz\t/tmp/zz\t\n' ;; esac
exit 0
STUB4
chmod +x "$TMP/bin/tmux"
hostile=0
for L in C POSIX; do
    out=$(LC_ALL="$L" "$STUBBED/fleet/claude-live-panes.sh" 2>/dev/null)
    [ -n "$out" ] || { hostile=$((hostile+1)); bad "discovery returns nothing under LC_ALL=$L"; }
done
[ "$hostile" -eq 0 ] && ok "discovery survives a hostile locale (it sets its own)"
for f in lib/claude-lib.sh fleet/claude-fleet-update.sh; do
    grep -q '^export LC_ALL=' "$REPO/claude/hooks/$f" \
      && ok "$f sets LC_ALL itself" \
      || bad "$f does not set LC_ALL -- tmux output depends on it"
done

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

# --- 12. THE CLIP PATH ACTUALLY RENDERS -------------------------------------------
# FOUND BY HAND ON 2026-09-12, DURING ROUND 2, AND NOTHING HERE COULD HAVE FOUND IT.
# `clip()` ended with CLIP="$CLIP<ellipsis>" -- unbraced -- and bash absorbs the
# ellipsis's leading \342 into the IDENTIFIER, looks up a variable named CLIP\342,
# and `set -u` kills the whole hook. The Stop hook died with
# "CLIP?: unbound variable" and the bar stopped updating.
#
# WHY IT SURVIVED EVERY EXISTING CHECK, which is the part worth keeping: the line
# only runs when cut=1, and _per is FLEET_COLS/_named - 3. With ONE named instance
# that is 51 columns and nothing clips; it takes TWO named instances (24 columns)
# and a window name longer than that to reach the line at all. Every check above
# renders one pane. So this is the second failure mode in CLAUDE.md -- the subject
# was live code, but the two states were indistinguishable where the checks looked.
#
# The assertion is deliberately "the hook exits 0 and an ellipsis comes out", not a
# byte-exact bar: the bug was an ABORT, and a width tweak must not fail this.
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
clip_err=$("$STUBBED/fleet/claude-fleet-update.sh" --refresh 2>&1 >"$TMP/clip.out"); clip_rc=$?
# The bar is the FILE. The updater prints nothing (section 9 says why), so what
# reached the bar is read where tmux reads it.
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

# --- 9. a hook whose stdout Claude Code keeps prints nothing -----------------------
# Claude Code adds a SessionStart or UserPromptSubmit hook's stdout to the
# conversation. The fleet updater printed the bar there until 2026-09-27, so every
# prompt carried tmux markup into the model's context. This runs the commands
# exactly as settings.json spells them -- through sh, with `~` -- so a new hook added
# to either event is covered without anyone remembering to add it here.
#
# They run against the STUBBED hooks. `~/.claude/hooks` resolves through a HOME of
# their own, and the real tmux is never reached: `running` calls the tab labeller,
# and against the live server that would rename a real window.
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
