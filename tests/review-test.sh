#!/opt/homebrew/bin/bash
# The review panel (Alt d). Four rigs, and the last one is the reason the others are
# not enough.
#
#   A. NO TMUX            the changed-file list
#   B. NO TMUX            the delta preview and its render cache
#   C. A RECORDING STUB   the popup geometry, and which pane it anchors on
#   D. A LIVE CLIENT      the whole gesture, driven by real key presses
#
# D EXISTS BECAUSE A POPUP IS NOT A PANE. There is nothing to `capture-pane`, so the
# only way to see what the picker drew is to read the CLIENT'S OWN pty -- which
# tests/press-keys.exp logs. That is not a luxury: this picker shipped its first
# version drawing "No changes" over a dirty tree, and on screen that is
# indistinguishable from a correct empty state.

set -u
cd "$(dirname "$0")/.." || exit 1
REPO=$(pwd)
BASH5=/opt/homebrew/bin/bash
TM=/opt/homebrew/bin/tmux
NVIM=/opt/homebrew/bin/nvim
PASS=0; FAIL=0
ok()  { PASS=$((PASS+1)); printf '  \033[32mok\033[0m   %s\n' "$1"; }
bad() { FAIL=$((FAIL+1)); printf '  \033[31mFAIL\033[0m %s\n' "$1"; [ $# -gt 1 ] && printf '       %s\n' "$2"; }
T=$'\t'

TMP=$(mktemp -d)
SOCK="cockpit-review-$$"
cleanup() {
    "$TM" -L "$SOCK" kill-server 2>/dev/null
    pkill -f "nvim --listen $TMP" 2>/dev/null
    # THE EDITOR OUTLIVES ITS PANE -- tmux hangs up a pane's process group and nvim
    # keeps running -- so `rm -rf` races the kill and loses: the last line of this
    # test becomes `rm: Directory not empty`, and preflight prints THAT as the result
    # instead of the count. Wait for it to actually go, bounded.
    i=0
    while [ "$i" -lt 10 ] && pgrep -f "nvim --listen $TMP" >/dev/null 2>&1; do sleep 1; i=$((i+1)); done
    rm -f "${TMUX_TMPDIR:-/tmp}/tmux-$(id -u)/$SOCK"
    rm -rf "$TMP" 2>/dev/null
}
trap cleanup EXIT

# --- a dirty fixture repo ---------------------------------------------------------
FIX="$TMP/fix"; mkdir -p "$FIX"
( cd "$FIX" && git init -q . \
  && printf 'one\ntwo\nthree\n' > tracked.txt \
  && printf 'keep\n' > "spaced name.txt" \
  && git add . && git commit -q -m init ) >/dev/null 2>&1
printf 'one\nTWO\nthree\nfour\n' > "$FIX/tracked.txt"
printf 'changed\n' > "$FIX/spaced name.txt"
printf 'brand new\n' > "$FIX/untracked.txt"
mkdir -p "$FIX/newdir" && printf 'deep\n' > "$FIX/newdir/deep.txt"
python3 -c "print('x'*400)" > "$FIX/long.txt"
( cd "$FIX" && git add long.txt && git commit -q -m long ) >/dev/null 2>&1
python3 -c "print('y'*400)" > "$FIX/long.txt"

printf '\n\033[1mA. the changed-file list\033[0m\n'

rows=$(cd "$FIX" && "$BASH5" "$REPO/claude/hooks/review/claude-changed-files.sh")

n=$(printf '%s\n' "$rows" | awk -F"$T" 'NF==2' | wc -l | tr -d ' ')
tot=$(printf '%s\n' "$rows" | wc -l | tr -d ' ')
[ "$n" -eq "$tot" ] && ok "every row is exactly <XY><TAB><path> ($n rows)" \
                    || bad "$((tot-n)) of $tot rows are not two tab-separated fields" "$rows"

# --- 2. tracked first, then untracked ---------------------------------------------
# git reports them in that order and nothing here re-sorts, which is what lets the
# picker open on the edits rather than on whatever sorts first alphabetically.
first_untracked=$(printf '%s\n' "$rows" | grep -n '^??' | head -1 | cut -d: -f1)
last_tracked=$(printf '%s\n' "$rows" | grep -vn '^??' | tail -1 | cut -d: -f1)
[ "${last_tracked:-0}" -lt "${first_untracked:-99}" ] \
  && ok "tracked changes come before untracked ones" \
  || bad "the groups are interleaved" "$rows"

# --- 3. THE -z TRAP: a path with a space is UNQUOTED ------------------------------
# `git status --porcelain` quotes any path containing a space, because its own format
# is space-delimited -- and those quotes would reach `git diff -- <path>` and
# claude-editor-open.sh as real characters. That made every preview render blank on the
# Windows machine.
spaced=$(printf '%s\n' "$rows" | awk -F"$T" '$2 ~ /spaced/ {print $2}')
[ "$spaced" = "spaced name.txt" ] \
  && ok "a path with a space comes back unquoted (this is what -z buys)" \
  || bad "the spaced path came back as [$spaced]"

# --- 4. -uall: a file in an untracked DIRECTORY is listed individually -------------
# Without it git collapses the whole directory to "newdir/", and `git diff HEAD`
# cannot see an untracked file at all -- so a whole added file goes missing from the
# panel with nothing to click on.
printf '%s\n' "$rows" | grep -q 'newdir/deep.txt' \
  && ok "a file inside an untracked directory is listed on its own" \
  || bad "the untracked directory was collapsed -- -uall is missing" "$rows"

printf '\n\033[1mB. the preview\033[0m\n'

# delta reads ~/.gitconfig THROUGH $HOME (measured -- GIT_CONFIG_GLOBAL does not
# reach it), so the two fixtures below are how this rig controls delta's mode. Without
# them these assertions would depend on whatever the person running them has in their
# own gitconfig, and this machine's turns side-by-side on.
mkdir -p "$TMP/h-unified" "$TMP/h-sbs"
printf '[delta]\n\tside-by-side = false\n' > "$TMP/h-unified/.gitconfig"
printf '[delta]\n\tside-by-side = true\n'  > "$TMP/h-sbs/.gitconfig"

pv() { ( cd "$FIX" && HOME="${4:-$TMP/h-unified}" FZF_PREVIEW_COLUMNS="${3:-100}" \
         "$BASH5" -c ". '$REPO/claude/hooks/review/claude-diff-preview.sh' '$1' '$2'" ); }

# The widest row and how much of a long line survived, in CHARACTERS. `awk` counts
# BYTES, and delta's rules are box-drawing characters at three bytes each -- a
# 100-column rule measures as 300 and every width assertion built on it is fiction.
runlen() { python3 -c "
import sys,re
d=sys.stdin.buffer.read().decode('utf8','replace')
d=re.sub(r'\x1b\[[0-9;]*[a-zA-Z]','',d)
d=re.sub(r'\x1b\]8;;[^\x1b]*\x1b\\\\','',d)
rows=[l for l in d.split('\n') if 'xxx' in l or 'yyy' in l]
print(max((len(l) for l in rows), default=0), sum(max((len(m) for m in re.findall(r'[xy]+',l)), default=0) for l in rows))
"; }
plain() { sed -e 's/\x1b\[[0-9;]*m//g' -e 's/\x1b\]8;;[^\x1b]*\x1b\\//g'; }

# --- 5. a tracked file renders its diff -------------------------------------------
out=$(pv " M" tracked.txt | plain)
printf '%s' "$out" | grep -q 'TWO' && ok "a tracked file's diff renders" \
                                   || bad "no diff for a tracked file" "$(printf '%s' "$out" | head -3)"

# --- 6. AN UNTRACKED FILE RENDERS TOO, and that is the whole reason the status is
# carried on the row: `git diff HEAD -- untracked.txt` returns nothing at all, so a
# preview that only knew the path would show a blank pane for every added file.
out=$(pv "??" untracked.txt | plain)
printf '%s' "$out" | grep -q 'brand new' && ok "an untracked file renders as a whole-file diff" \
                                         || bad "an added file previewed blank" "$(printf '%s' "$out" | head -3)"

# --- 7. --max-line-length is THE WRAP FIX, and it is always passed ----------------
# In unified mode delta does not wrap at any width, so without the flag the TERMINAL
# wraps a long line and the continuation lands across the line-number gutter.
read -r w_uni c_uni < <(pv " M" long.txt 100 "$TMP/h-unified" | runlen)
[ "${w_uni:-0}" -le 100 ] && ok "unified: a 400-character line is truncated to the pane ($w_uni columns)" \
                          || bad "unified: the row is $w_uni columns wide in a 100-column pane"

# AND IT IS INERT IN SIDE-BY-SIDE AT THE WIDTHS THIS PANEL RUNS AT, which is why
# there is no mode detection: delta's own --wrap-max-lines truncation reaches the line
# first, so the output is identical with the flag and without it. 118 is the popup at
# the default centre line.
read -r w_sbs c_sbs < <(pv " M" long.txt 118 "$TMP/h-sbs" | runlen)
[ "${w_sbs:-0}" -le 118 ] && [ "${c_sbs:-0}" -gt "${c_uni:-0}" ] \
  && ok "side-by-side: delta wraps it inside the pane, showing more of it ($c_sbs characters against $c_uni)" \
  || bad "side-by-side render is $w_sbs wide showing $c_sbs characters"

# --- 8. the render cache: sealed, reused, and an unsealed file is ignored ----------
CACHE="$TMP/cache/"; mkdir -p "$TMP/cache"
c1=$( cd "$FIX" && FZF_PREVIEW_COLUMNS=100 CLAUDE_DIFF_CACHE="$CACHE" \
      "$BASH5" -c ". '$REPO/claude/hooks/review/claude-diff-preview.sh' ' M' tracked.txt" )
n=$(ls "$TMP/cache" | wc -l | tr -d ' ')
[ "$n" -eq 1 ] && ok "a render leaves exactly one cache file" || bad "$n cache files after one render"
cf=$(ls "$TMP/cache"/* | head -1)
[ "$(tail -1 "$cf")" = '#claude-diff-preview:complete' ] \
  && ok "and it is SEALED with the sentinel written after the render finished" \
  || bad "the cache file has no sentinel -- a killed render would be served as a whole one"
c2=$( cd "$FIX" && FZF_PREVIEW_COLUMNS=100 CLAUDE_DIFF_CACHE="$CACHE" \
      "$BASH5" -c ". '$REPO/claude/hooks/review/claude-diff-preview.sh' ' M' tracked.txt" )
[ "$c1" = "$c2" ] && ok "a second visit renders identically from the cache" \
                  || bad "the cached render differs from the fresh one"
# Break the seal: the file must be ignored rather than served short.
perl -pi -e 's/^#claude-diff-preview:complete\n$//' "$cf"
c3=$( cd "$FIX" && FZF_PREVIEW_COLUMNS=100 CLAUDE_DIFF_CACHE="$CACHE" \
      "$BASH5" -c ". '$REPO/claude/hooks/review/claude-diff-preview.sh' ' M' tracked.txt" )
[ "$c3" = "$c1" ] && ok "an unsealed cache file is ignored and the diff is rendered again" \
                  || bad "an unsealed file was served as a complete render"

printf '\n\033[1mC. the popup, against a recording stub\033[0m\n'

mkdir -p "$TMP/bin"
cat > "$TMP/bin/tmux" <<'STUB'
#!/opt/homebrew/bin/bash
printf '%s\n' "$*" >> "$TMUX_CALL_LOG"
T=$'\t'
tgt=""; prev=""
for a in "$@"; do [ "$prev" = "-t" ] && { tgt="$a"; break; }; prev="$a"; done
case "$*" in
  *list-clients*) printf '/dev/ttys001\n' ;;
  *list-panes*)   printf '%%0%s\n%%1%seditor\n' "$T" "$T" ;;
  *display*)
    case "$*" in
      *pane_left*) printf '%s\n' "$STUB_GEOM" ;;
      *window_id*) printf '@3\n' ;;
      *claude-role*) case "$tgt" in %1) printf 'editor\n' ;; *) printf '\n' ;; esac ;;
      *pane_current_path*) printf '%s\n' "$STUB_CWD" ;;
      *pane_id*) printf '%%0\n' ;;
    esac ;;
esac
exit 0
STUB
chmod +x "$TMP/bin/tmux"
export TMUX_CALL_LOG="$TMP/calls.log"; : > "$TMUX_CALL_LOG"
export HOME="$TMP/home"; mkdir -p "$HOME/.claude/status"
H="$TMP/hooks"; cp -R "$REPO/claude/hooks" "$H"
perl -pi -e "s{^CLAUDE_TMUX=.*}{CLAUDE_TMUX=$TMP/bin/tmux}" "$H/lib/claude-lib.sh"
grep -q "$TMP/bin/tmux" "$H/lib/claude-lib.sh" && ok "the stub is wired in (verify before trusting a zero-call result)" \
                                           || bad "the stub is not wired in"

# --- 9. the geometry is the PANE'S, as integers -----------------------------------
# display-popup does NOT format-expand its size arguments -- `-w '#{pane_width}'`
# answers `height invalid` and exits 1 (measured) -- so the handoff's recipe cannot
# be a binding at all. Asking the pane also means the panel follows the centre line
# for free, because the divider is what set that pane's width.
: > "$TMUX_CALL_LOG"
STUB_GEOM="0 0 120 49 200 50" STUB_CWD="$FIX" "$H/review/claude-diff-popup.sh" %0 >/dev/null 2>&1
grep -q 'display-popup -E -x 0 -y 0 -w 120 -h 49' "$TMUX_CALL_LOG" \
  && ok "the popup covers the conversation pane exactly, in integers" \
  || bad "wrong geometry" "$(grep display-popup "$TMUX_CALL_LOG")"

# --- 10. pressed in a pane with a role, it anchors on the conversation -----------
# A pane that carries @claude-role -- the editor's host, or any tool pane -- is not
# the conversation. (Written for the editor views beside each conversation, which
# went with decision 24; the rule still holds for any role.)
: > "$TMUX_CALL_LOG"
STUB_GEOM="0 0 120 49 200 50" STUB_CWD="$FIX" "$H/review/claude-diff-popup.sh" %1 >/dev/null 2>&1
grep -q 'display-popup.*claude-diff-picker.sh %0' "$TMUX_CALL_LOG" \
  && ok "Alt d in a pane with a role still reviews from the conversation beside it" \
  || bad "the panel anchored on the editor" "$(grep display-popup "$TMUX_CALL_LOG")"

# --- 11. a popup bigger than the client is REFUSED by tmux, so it is clamped -------
: > "$TMUX_CALL_LOG"
STUB_GEOM="0 0 120 60 200 50" STUB_CWD="$FIX" "$H/review/claude-diff-popup.sh" %0 >/dev/null 2>&1
grep -q 'display-popup -E -x 0 -y 0 -w 120 -h 50' "$TMUX_CALL_LOG" \
  && ok "a pane taller than the client is clamped rather than refused" \
  || bad "no clamp" "$(grep display-popup "$TMUX_CALL_LOG")"

# --- 12. THE PICKER'S OWN ARGUMENT MUST NOT REACH THE SOURCED LIST ----------------
# claude-changed-files.sh is SOURCED, so it sees claude-diff-picker.sh's arguments as its
# own -- and its first line is "a repo was given, cd to it". claude-diff-picker.sh's $1 is a
# PANE ID: it cd'd to `%0`, failed, and exit-0'd out of the command substitution, so
# the picker drew "No changes" over a dirty tree with nothing on stderr.
: > "$TMUX_CALL_LOG"
out=$(cd "$FIX" && CLAUDE_DIFF_DRYRUN=1 STUB_GEOM="0 0 120 49 200 50" STUB_CWD="$FIX" "$H/review/claude-diff-picker.sh" %0 2>/dev/null)
printf '%s\n' "$out" | grep -q 'tracked.txt' \
  && ok "the picker builds its rows with a pane id in \$1" \
  || bad "the picker's list is empty -- the sourced helper ate the pane id" "[$out]"

printf '\n\033[1mD. the whole gesture, at a real keyboard\033[0m\n'

# The scratch server inherits THIS shell's HOME, which part C already pointed at the
# scratch tree -- and that matters, because the editor claude-editor-open.sh builds is
# spawned by the SERVER and would otherwise write into the real ~/.claude/status.
"$TM" -L "$SOCK" -f "$REPO/tmux/tmux.conf" new-session -d -s r -n main -x 200 -y 50
"$TM" -L "$SOCK" new-window -n repo1 -c "$FIX"
"$TM" -L "$SOCK" bind -n M-d run-shell -b "$REPO/claude/hooks/review/claude-diff-popup.sh '#{pane_id}'"
# Alt a is bound only so that the Enter test has a key whose effect is VISIBLE: a key
# that reaches tmux draws something, and a key swallowed by a still-open popup draws
# nothing. That difference is the only way to see a popup that should have closed.
"$TM" -L "$SOCK" bind -n M-a display-popup -E -w 70% -h 70% "$REPO/claude/hooks/pickers/claude-switcher.sh '#{pane_id}'"
LOG="$TMP/press.log"

press() {   # <key-schedule...>  -> the client's own screen in $LOG
    rm -f "$LOG"
    CLAUDE_PRESS_LOG="$LOG" /usr/bin/expect -f "$REPO/tests/press-keys.exp" \
        "$TM" "$SOCK" r 50 200 "$@" >/dev/null 2>&1
}
saw() { sed -e 's/\x1b\[[0-9;?]*[a-zA-Z]//g' "$LOG" 2>/dev/null | tr -d '\r' | grep -aq "$1"; }

# --- 13. Alt d draws the picker, inside the popup ---------------------------------
press 2 alt-d 4 esc
saw 'changes >'   && ok "Alt d opens the picker (read off the client's own pty)" || bad "no picker on screen"
saw 'tracked.txt' && ok "and the changed files are in it" || bad "the list drew no files"
saw 'Tab marks'   && ok "with the header that says what the keys do" || bad "no header"

# --- 14. THE SECOND PRESS CLOSES IT, and it has to be an fzf binding because a tmux
# popup is modal: while one is up, no root binding fires at all.
press 2 alt-d 3 alt-d 2 alt-d 3 esc
[ "$(sed -e 's/\x1b\[[0-9;?]*[a-zA-Z]//g' "$LOG" | tr -d '\r' | grep -ac 'changes >')" -ge 2 ] \
  && ok "Alt d closes it and Alt d opens it again (alt-d:abort inside fzf)" \
  || bad "the second press did not close the picker"

# --- 15. Enter opens every marked file, in the order they were marked --------------
# ONE ATTACHMENT FOR THE WHOLE GESTURE, and that is not tidiness. A tmux popup
# belongs to the CLIENT that opened it and dies when that client detaches -- so a
# check that presses Enter in one `press` call and looks for the consequence in the
# next cannot tell "Enter closed the popup" from "the popup closed because the test
# went away". Measured the hard way: deleting `+abort` from the Enter binding left
# this whole section green until the two halves were driven through one client.
# THE EDITOR IS THE REVIEWED WINDOW'S OWN (decision 30): a pane in that
# window, found by role, reached through the socket that pane records.
ed_sock() {   # <window> -> the socket of the editor pane in it, if any
    "$TM" -L "$SOCK" list-panes -t "$1" -F '#{@claude-role} #{@claude-edit-sock}' 2>/dev/null \
        | awk '$1=="editor"{print $2; exit}'
}
press 2 alt-d 3 tab 1 tab 1 tab 1 enter 6 alt-a 4 esc 1 esc
wins=$("$TM" -L "$SOCK" list-windows -F '#{window_name}' | tr '\n' ' ')
ES=$(ed_sock repo1)
[ "$wins" = "main repo1 " ] && [ -n "$ES" ] \
  && ok "Enter built the editor as a pane in the reviewed window, and no new window" \
  || bad "the editor is in the wrong place or absent" "windows [$wins], editor socket [$ES]"
opened=""
for i in 1 2 3 4 5 6 7 8; do
    opened=$("$NVIM" --headless --server "${ES:-none}" --remote-expr \
        "join(map(filter(getbufinfo(), {_,b -> b.listed && b.name != ''}), {_,b -> fnamemodify(b.name, ':t')}), ',')" 2>/dev/null)
    [ -n "$opened" ] && break
    sleep 1
done
# git lists tracked changes in path order -- long.txt, spaced name.txt, tracked.txt --
# and Tab marks the row then moves down, so two presses take the first two.
[ "$opened" = "long.txt,spaced name.txt,tracked.txt" ] \
  && ok "all three marked files are listed buffers, in the order they were marked" \
  || bad "the editor holds [$opened]"
# ONLY THE FIRST GOES IN THE WINDOW. The rest are listed buffers you can reach with
# the bufferline; loading all fifty would attach an LSP to each off one keypress.
shown=$("$NVIM" --headless --server "${ES:-none}" --remote-expr \
    "fnamemodify(bufname('%'), ':t')" 2>/dev/null)
[ "$shown" = "long.txt" ] && ok "and the first one is the one on screen" \
                          || bad "the window shows [$shown], expected the first marked file"
# AND THE PICKER IS GONE, which is shape (a): Enter opens and closes. The proof is
# the Alt a in the SAME press schedule above -- a popup is modal, so with one still
# open that key is swallowed by fzf and no switcher can draw. With no Claude session
# running in this fixture the switcher draws its empty state rather than a list, and
# that is proof enough: it is a screen only the switcher paints.
{ saw 'claude >' || saw 'No Claude instances'; } \
  && ok "Enter closed the popup -- the next key reaches tmux again" \
  || bad "a key after Enter went nowhere, so the picker is still up"

act=$("$TM" -L "$SOCK" display -p '#{@claude-role}')
[ "$act" = editor ] \
  && ok "and the keyboard ends up in the editor, with the popup gone" \
  || bad "focus ended on a pane with role [$act]"

# --- 16. A REPO PATH WITH A QUOTE AND PARENTHESES IN IT ---------------------------
# fzf's action string is taken apart by fzf and then by a shell, so a path written
# into it literally has to survive both: a single quote ends the quoting, and a
# parenthesis is counted by fzf's own scanner looking for the end of execute(...).
# The Windows version pasted the path in and documented the quote case as a known
# break. The repo travels in the environment here, so neither character is ours to
# escape.
NASTY="$TMP/we'ird (repo)"; mkdir -p "$NASTY"
( cd "$NASTY" && git init -q . && printf 'a\n' > f.txt && git add . && git commit -q -m i \
  && printf 'b\n' > f.txt ) >/dev/null 2>&1
"$TM" -L "$SOCK" new-window -n nasty -c "$NASTY"
press 2 alt-d 3 enter 6 esc
# A window of its own, so an editor of its own -- and repo1's is not the one used.
NS=$(ed_sock nasty)
landed=""
for i in 1 2 3 4 5 6 7 8; do
    landed=$("$NVIM" --headless --server "${NS:-none}" --remote-expr \
        "getcwd() . '|' . fnamemodify(bufname('%'), ':t')" 2>/dev/null)
    case "$landed" in *f.txt) break ;; esac
    sleep 1
done
case "$landed" in
    *"we'ird (repo)|f.txt") ok "a repo path with a quote AND parentheses opens correctly" ;;
    *) bad "the editor landed on [$landed]" ;;
esac
[ -n "$NS" ] && [ "$NS" != "$ES" ] \
  && ok "in that window's own editor, not the first window's" \
  || bad "the nasty repo's Enter did not build its own editor" "[$NS] vs [$ES]"

# --- 17. a clean repo gets the empty state, not an empty list ----------------------
CLEAN="$TMP/clean"; mkdir -p "$CLEAN"
( cd "$CLEAN" && git init -q . && git commit -q --allow-empty -m init ) >/dev/null 2>&1
"$TM" -L "$SOCK" new-window -n clean -c "$CLEAN"
press 2 alt-d 4 esc
saw 'No changes in clean' && ok "a clean repo says so, and offers a refresh" \
                          || bad "no empty state for a clean repo"

# --- 18. and somewhere that is not a repo says THAT, with no refresh to offer ------
NOREPO="$TMP/norepo"; mkdir -p "$NOREPO"
"$TM" -L "$SOCK" new-window -n norepo -c "$NOREPO"
press 2 alt-d 4 esc
saw 'Not a git repository' && ok "outside a repo it says so rather than drawing an empty picker" \
                           || bad "no not-a-repo screen"

printf '\n%d passed, %d failed\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
