#!/opt/homebrew/bin/bash
# Phase 3: the editor. Three rigs, because the claims are of three kinds.
#
#   A. NO TMUX AT ALL     the argv -> RPC expression path, including the cap
#   B. A RECORDING STUB   which tmux calls happen, in which order, and which do NOT
#   C. A LIVE SERVER      a real nvim, real panes, real UIs
#
# The stub is a `tmux` that appends its argv to a log and answers canned output.
# Verify it is actually being used before believing any result: on the Windows
# machine a shim that was silently ignored reported ZERO calls and read as proof.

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
SOCK="cockpit-editor-$$"
SOCK2="cockpit-editor-live-$$"
# THE EDITOR OUTLIVES ITS PANE. tmux hangs up a pane's process group on kill-server,
# and nvim keeps running -- so a run that did not clean up left an orphan holding a
# socket, which is precisely the state claude-edit.sh's live-socket branch exists for.
cleanup() {
    "$TM" -L "$SOCK" kill-server 2>/dev/null
    "$TM" -L "$SOCK2" kill-server 2>/dev/null
    pkill -f "nvim --listen $TMP" 2>/dev/null
    # THE EDITOR OUTLIVES ITS PANE -- tmux hangs up a pane's process group and nvim
    # keeps running -- so `rm -rf` races the kill and loses: the last line of this
    # test becomes `rm: Directory not empty`, and preflight prints THAT as the result
    # instead of the count. Wait for it to actually go, bounded.
    i=0
    while [ "$i" -lt 10 ] && pgrep -f "nvim --listen $TMP" >/dev/null 2>&1; do sleep 1; i=$((i+1)); done
    # A tmux socket FILE outlives the server it belonged to -- kill-server does not
    # unlink it. One per run, forever, in /tmp/tmux-$UID.
    rm -f "${TMUX_TMPDIR:-/tmp}/tmux-$(id -u)/$SOCK" "${TMUX_TMPDIR:-/tmp}/tmux-$(id -u)/$SOCK2"
    rm -rf "$TMP" 2>/dev/null
}
trap cleanup EXIT

printf '\n\033[1mA. the argv -> expression path\033[0m\n'

# --- 1. the expression, and repo-relative paths made absolute ---------------------
exp=$(CLAUDE_OPEN_DRYRUN=1 "$BASH5" "$REPO/claude/hooks/editor/claude-open.sh" /r/epo a.txt sub/b.txt)
[ "$exp" = "v:lua.require('claude').open('/r/epo', ['/r/epo/a.txt','/r/epo/sub/b.txt'], '')" ] \
  && ok "the expression carries repo and files, relative paths made absolute" \
  || bad "unexpected expression" "$exp"

# --- 2. no files is an EMPTY LIST, not an empty string ----------------------------
# Alt e sends none at all, and the Lua side reads [] as "just switch to the repo".
exp=$(CLAUDE_OPEN_DRYRUN=1 "$BASH5" "$REPO/claude/hooks/editor/claude-open.sh" /r/epo)
[ "$exp" = "v:lua.require('claude').open('/r/epo', [], '')" ] \
  && ok "no files gives an empty Vimscript list" || bad "unexpected empty-file expression" "$exp"

# --- 3. a quote in a path is DOUBLED, not escaped ---------------------------------
# Vimscript's own rule for single-quoted strings, and the only one that survives
# being written through a tool boundary -- there is no backslash in it.
exp=$(CLAUDE_OPEN_DRYRUN=1 "$BASH5" "$REPO/claude/hooks/editor/claude-open.sh" "/r/e'po" "x.txt")
case "$exp" in
    *"'/r/e''po'"*) ok "a single quote in the repo path is doubled" ;;
    *) bad "quote handling is wrong" "$exp" ;;
esac

# --- 4. THE CAP, through the real argument path -----------------------------------
# ctrl-a in the review picker marks every changed row; a mass reformat makes that a
# big number. What is dropped must be REPORTED, not swallowed.
files=(); for i in $(seq 1 60); do files+=("f$i.txt"); done
exp=$(CLAUDE_OPEN_DRYRUN=1 "$BASH5" "$REPO/claude/hooks/editor/claude-open.sh" /r/epo "${files[@]}")
n=$(printf '%s' "$exp" | tr ',' '\n' | grep -c "/r/epo/f")
[ "$n" -eq 50 ] && ok "the cap holds at 50 files" || bad "expected 50 files past the cap, got $n"
case "$exp" in
    *"opened the first 50 of 60 changed files"*) ok "what was dropped is named in the note" ;;
    *) bad "the cap said nothing about the 10 it dropped" "$exp" ;;
esac

printf '\n\033[1mB. against a recording stub\033[0m\n'

# --- the stub ---------------------------------------------------------------------
# The canned world:
#
#   @1 %1  main      -            the launcher window
#   @2 %2  edit      editor       the one Neovim's host
#   @3 %3  devdash   -            a conversation
#   @4 %5  lonely    -            another conversation
#
# Until README decision 24 this world also held `editor-view` panes beside the
# conversations, and the list shapes that found them.
mkdir -p "$TMP/bin"
cat > "$TMP/bin/tmux" <<'STUB'
#!/opt/homebrew/bin/bash
printf '%s\n' "$*" >> "$TMUX_CALL_LOG"
T=$'\t'
p_win()  { case "$1" in %1) printf '@1\n';; %2) printf '@2\n';; %3) printf '@3\n';;
                        %5) printf '@4\n';; *) printf '@3\n';; esac; }
# A pane's window name; a window id answers for itself.
w_name() { local w="$1"; case "$w" in %*) w=$(p_win "$w") ;; esac
           case "$w" in @1) printf 'main\n';; @2) printf 'edit\n';; @4) printf 'lonely\n';;
                        *) printf 'devdash\n';; esac; }
# The target, if there is one: everything after -t.
tgt=""; prev=""
for a in "$@"; do [ "$prev" = "-t" ] && { tgt="$a"; break; }; prev="$a"; done
case "$1 $2" in *list-clients*) printf '/dev/ttys001\n'; exit 0 ;; esac
case "$*" in
  *list-panes*)
    # claude-open.sh's one pass: window, pane, window name, role (LAST).
    printf '%s\n' "@1${T}%1${T}main${T}
@2${T}%2${T}edit${T}${EDITOR_ROLE-editor}
@3${T}%3${T}devdash${T}
@4${T}%5${T}lonely${T}" ;;
  *display*)
    case "$*" in
      *socket_path*)            printf "%s\n" "${STUB_SOCKET:-}" ;;
      # The follower's question. STUB_FOLLOW_SEQ is a queue, one "name<TAB>cwd" line
      # per call, so a test can move the window between the follower's rounds.
      *window_name*pane_current_path*)
        if [ -s "${STUB_FOLLOW_SEQ:-}" ]; then
          head -1 "$STUB_FOLLOW_SEQ"
          tail -n +2 "$STUB_FOLLOW_SEQ" > "$STUB_FOLLOW_SEQ.next"; mv "$STUB_FOLLOW_SEQ.next" "$STUB_FOLLOW_SEQ"
        fi ;;
      *window_id*)              p_win "$tgt" ;;
      *window_name*)            w_name "$tgt" ;;
      *window_width*)           printf '200\n' ;;
      *pane_current_path*)      printf '%s\n' "${STUB_CWD:-/tmp/fixture}" ;;
      *pane_id*)                printf '%%3\n' ;;
    esac ;;
  *new-window*)   printf '@9\n' ;;
  *"select-pane -t %99"*) exit 1 ;;
esac
exit 0
STUB
chmod +x "$TMP/bin/tmux"; cp "$TMP/bin/tmux" "$TMP/stub-full"
export TMUX_CALL_LOG="$TMP/calls.log"; : > "$TMUX_CALL_LOG"

export HOME="$TMP/home"; mkdir -p "$HOME/.claude/status/locks"
H="$TMP/hooks"; cp -R "$REPO/claude/hooks" "$H"
perl -pi -e "s{^CLAUDE_TMUX=.*}{CLAUDE_TMUX=$TMP/bin/tmux}" "$H/lib/claude-lib.sh"
[ -x "$TMP/bin/tmux" ] && grep -q "$TMP/bin/tmux" "$H/lib/claude-lib.sh" \
  && ok "the stub is in place and the lib points at it (verify before trusting a zero-call result)" \
  || bad "the stub is not wired in -- every result below would be meaningless"

# THE DESKTOP'S TWO TOOLS, stubbed the same way (README decision 24). yabai answers
# the window list from STUB_WINDOWS and a one-window query with STUB_NEW_SPACE;
# osascript "opens" window 51. Both log their argv. The tmux stub answers the
# socket-path question with STUB_SOCKET, empty by default, so every check before
# section B2 stays on the tmux path, as it must.
cat > "$TMP/bin/yabai" <<'YSTUB'
#!/opt/homebrew/bin/bash
printf 'yabai %s\n' "$*" >> "$DESK_CALL_LOG"
case "$*" in
  "-m query --windows --window "*) printf '{"id":%s,"space":%s}\n' "${@: -1}" "${STUB_NEW_SPACE:-1}" ;;
  "-m query --windows")            printf '%s\n' "${STUB_WINDOWS:-[]}" ;;
  "-m window --focus ${STUB_GONE:-none}") exit 1 ;;
esac
exit 0
YSTUB
cat > "$TMP/bin/osascript" <<'OSTUB'
#!/opt/homebrew/bin/bash
printf 'osascript %s\n' "$*" >> "$DESK_CALL_LOG"
printf '51\n'
OSTUB
chmod +x "$TMP/bin/yabai" "$TMP/bin/osascript"
perl -pi -e "s{^CLAUDE_YABAI=.*}{CLAUDE_YABAI=$TMP/bin/yabai}; s{^CLAUDE_OSASCRIPT=.*}{CLAUDE_OSASCRIPT=$TMP/bin/osascript}" "$H/lib/claude-lib.sh"
export DESK_CALL_LOG="$TMP/desk.log"; : > "$DESK_CALL_LOG"
grep -q "$TMP/bin/yabai" "$H/lib/claude-lib.sh" && grep -q "$TMP/bin/osascript" "$H/lib/claude-lib.sh" \
  && ok "yabai and osascript are stubbed too, so no rig can open a real window" \
  || bad "the desktop stubs are not wired in -- a check below could open a real iTerm window"

log_has()  { grep -qF "$1" "$TMUX_CALL_LOG"; }
log_line() { grep -nF "$1" "$TMUX_CALL_LOG" | head -1 | cut -d: -f1; }

# --- 5. off the desktop the divider does nothing -------------------------------
# README decision 26: the line is yabai's split between two windows, and a scratch
# server has neither. A press there must not move the stored number (no screen has
# honoured it) nor touch a pane. The tmux-pane divider this replaced resized a view
# per window; those checks went with the views.
: > "$TMUX_CALL_LOG"; : > "$DESK_CALL_LOG"
printf '60' > "$HOME/.claude/status/divider"
"$H/editor/claude-divider.sh" right
[ "$(cat "$HOME/.claude/status/divider")" = "60" ] && ok "off the desktop Alt . leaves the stored line alone" \
                                                   || bad "the stored line moved to $(cat "$HOME/.claude/status/divider") with no window to show it"
log_has 'resize-pane' && bad "the divider resized a tmux pane" "$(cat "$TMUX_CALL_LOG")" \
                      || ok "and resizes no tmux pane"

# --- 7. an unknown action is an error, not a quiet apply --------------------------
"$H/editor/claude-divider.sh" wider >/dev/null 2>&1
[ "$?" -eq 2 ] && ok "an out-of-date caller saying 'wider' is refused, not quietly applied" \
               || bad "an unknown action did not fail"

# --- 12. no editor: claude_open builds the `edit` window, right after main ---------
# The window is created with the repo already on nvim's argument list, so the first
# open needs no RPC against a server that is still booting. And it is PLACED: a
# rebuilt editor appended to the end of the row would be moved by every repo window
# opened afterwards. The world here has the `edit` window's pane carrying NO role --
# which is exactly what a `:qa` leaves behind, since the window dies with the editor.
export EDITOR_ROLE=""
: > "$TMUX_CALL_LOG"
STUB_CWD=/tmp/fixture "$H/editor/claude-open.sh" --origin %5 /tmp/fixture >/dev/null 2>&1
log_has 'new-window -n edit' && ok "with no editor anywhere, one is created" \
                            || bad "no editor was built" "$(cat "$TMUX_CALL_LOG")"
log_has 'move-window -a -s @9 -t @1' && ok "and it is placed immediately after main, in one call" \
                                    || bad "the new edit window was left wherever new-window put it"
unset EDITOR_ROLE
cp "$TMP/stub-full" "$TMP/bin/tmux"

# --- 14. with an editor, its pane is focused, and no second one is built -----------
: > "$TMUX_CALL_LOG"
"$H/editor/claude-open.sh" --origin %5 /tmp/fixture >/dev/null 2>&1
log_has 'select-window -t %2' && log_has 'select-pane -t %2' \
  && ok "off the desktop the editor's pane is focused, window first" \
  || bad "the editor's pane was not focused" "$(cat "$TMUX_CALL_LOG")"
log_has 'new-window' && bad "a second editor was created while one was live" \
                     || ok "and no second editor is created"

# --- 15. where Alt e sends you back to is written BEFORE the jump ------------------
[ "$(cat "$HOME/.claude/status/edit-origin" 2>/dev/null)" = "%5|@4" ] \
  && ok "the origin pane and its window are recorded" \
  || bad "edit-origin is '$(cat "$HOME/.claude/status/edit-origin" 2>/dev/null)', expected %5|@4"

# --- 17. Alt e in the edit window goes back where you came from --------------------
: > "$TMUX_CALL_LOG"
printf '%%5|@4' > "$HOME/.claude/status/edit-origin"
"$H/editor/claude-edit-toggle.sh" %2 >/dev/null 2>&1
log_has 'select-window -t %5' && log_has 'select-pane -t %5' \
  && ok "Alt e in the edit window returns to the recorded pane" \
  || bad "it did not go back" "$(cat "$TMUX_CALL_LOG")"

# --- 18. Alt e on a conversation brings the editor, and records the way back -------
: > "$TMUX_CALL_LOG"; rm -f "$HOME/.claude/status/edit-origin"
"$H/editor/claude-edit-toggle.sh" %3 >/dev/null 2>&1
log_has 'select-pane -t %2' && ok "Alt e on a conversation focuses the editor" \
                            || bad "the editor was not focused" "$(cat "$TMUX_CALL_LOG")"
[ "$(cat "$HOME/.claude/status/edit-origin" 2>/dev/null)" = "%3|@3" ] \
  && ok "and records the conversation it came from" \
  || bad "edit-origin is '$(cat "$HOME/.claude/status/edit-origin" 2>/dev/null)', expected %3|@3"

printf '\n\033[1mB2. the desktop: the editor is a window (README decision 24)\033[0m\n'

desk_has()  { grep -qF -- "$1" "$DESK_CALL_LOG"; }
desk_line() { grep -nF -- "$1" "$DESK_CALL_LOG" | head -1 | cut -d: -f1; }
# tmux in window 40, focused, on space 1; the editor window 50; a browser. yabai's
# JSON has more fields than these; the script reads only these.
W_TERM='{"id":40,"app":"iTerm2","title":"tmux","space":1,"has-focus":true,"frame":{"w":1272.0},"split-child":"first_child"}'
W_ED='{"id":50,"app":"iTerm2","title":"cockpit-editor","space":1,"has-focus":false,"frame":{"w":1272.0},"split-child":"second_child"}'
W_WEB='{"id":7,"app":"Google Chrome","title":"cockpit-editor docs","space":1,"has-focus":false}'

# --- 25. every check above ran with the gate shut --------------------------------
[ -s "$DESK_CALL_LOG" ] \
  && bad "the desktop was reached from a server that is not the user's own" "$(cat "$DESK_CALL_LOG")" \
  || ok "sections A and B never reached yabai or osascript"

export STUB_SOCKET="/private/tmp/tmux-$UID/default"

# --- 26. a live editor window is focused, and nothing is opened -------------------
: > "$TMUX_CALL_LOG"; : > "$DESK_CALL_LOG"
STUB_WINDOWS="[$W_TERM,$W_ED,$W_WEB]" "$H/editor/claude-open.sh" --origin %5 /tmp/fixture >/dev/null 2>&1
[ "$(cat "$HOME/.claude/status/edit-term" 2>/dev/null)" = "40" ] \
  && ok "the terminal the press came from is recorded for the way back" \
  || bad "edit-term is '$(cat "$HOME/.claude/status/edit-term" 2>/dev/null)', expected 40"
desk_has 'yabai -m window --focus 50' && ok "an open editor window is focused" \
                                      || bad "the editor window was not focused" "$(cat "$DESK_CALL_LOG")"
desk_has 'osascript' && bad "a second editor window was opened beside a live one" \
                     || ok "and no window is opened"
log_has 'select-pane' && bad "the tmux path ran as well" "$(cat "$TMUX_CALL_LOG")" \
                      || ok "and no tmux pane is selected"

# --- 27. the title is a prefix: iTerm2 appends the size during a resize -----------
: > "$DESK_CALL_LOG"
STUB_WINDOWS="[$W_TERM,${W_ED/cockpit-editor/cockpit-editor — 111✕77}]" \
    "$H/editor/claude-open.sh" --origin %5 /tmp/fixture >/dev/null 2>&1
desk_has 'yabai -m window --focus 50' && ! desk_has 'osascript' \
  && ok "a window mid-resize is still the editor" \
  || bad "a resized title lost the window" "$(cat "$DESK_CALL_LOG")"

# --- 28. no window: open one, east of the terminal, and move it if it strays -------
# The insert has to come BEFORE the window exists: yabai spends it on the next
# window to arrive in that space.
: > "$DESK_CALL_LOG"
STUB_WINDOWS="[$W_TERM,$W_WEB]" STUB_NEW_SPACE=2 "$H/editor/claude-open.sh" --origin %5 /tmp/fixture >/dev/null 2>&1
ins=$(desk_line 'yabai -m window 40 --insert east'); osa=$(desk_line 'osascript')
[ -n "$ins" ] && [ -n "$osa" ] && [ "$ins" -lt "$osa" ] \
  && ok "the terminal is told to take the next window east, before the window is opened" \
  || bad "insert/open order is wrong (insert line $ins, osascript line $osa)" "$(cat "$DESK_CALL_LOG")"
desk_has 'claude-edit-attach.sh' && ok "and the window runs the remote UI" \
                                 || bad "the window was opened on some other command" "$(cat "$DESK_CALL_LOG")"
desk_has 'yabai -m window 51 --space 1' && ok "a window that opened on another space is moved to the terminal's" \
                                        || bad "the window was left on the space macOS picked" "$(cat "$DESK_CALL_LOG")"
desk_has 'yabai -m window --focus 51' && ok "and the new window is focused" \
                                      || bad "the new window was not focused" "$(cat "$DESK_CALL_LOG")"

# --- 29. on the terminal's space already, it is not moved --------------------------
: > "$DESK_CALL_LOG"
STUB_WINDOWS="[$W_TERM]" STUB_NEW_SPACE=1 "$H/editor/claude-open.sh" --origin %5 /tmp/fixture >/dev/null 2>&1
desk_has ' --space ' && bad "a window already beside the terminal was moved" "$(cat "$DESK_CALL_LOG")" \
                      || ok "a window that opened beside the terminal stays put"

# --- 30. Alt e on the desktop goes to the window, not to a pane --------------------
: > "$TMUX_CALL_LOG"; : > "$DESK_CALL_LOG"
STUB_WINDOWS="[$W_TERM,$W_ED]" "$H/editor/claude-edit-toggle.sh" %5 >/dev/null 2>&1
desk_has 'yabai -m window --focus 50' && ok "Alt e on a conversation focuses the editor window" \
                                      || bad "Alt e did not reach the editor window" "$(cat "$DESK_CALL_LOG")"
log_has 'select-pane' && bad "Alt e also moved tmux into the headless editor's pane" "$(cat "$TMUX_CALL_LOG")" \
                      || ok "and leaves tmux on the conversation"

# --- 31. no editor at all: the server is built out of sight, the window opened ----
export EDITOR_ROLE=""
: > "$TMUX_CALL_LOG"; : > "$DESK_CALL_LOG"
STUB_WINDOWS="[$W_TERM]" "$H/editor/claude-open.sh" --origin %5 /tmp/fixture >/dev/null 2>&1
log_has 'new-window -d -n edit' && ok "the headless server's tmux window is built without taking the screen" \
                                || bad "the edit window was not built with -d" "$(cat "$TMUX_CALL_LOG")"
desk_has 'osascript' && ok "and the editor window is opened for it" \
                     || bad "the server was built and no window opened" "$(cat "$DESK_CALL_LOG")"
unset EDITOR_ROLE STUB_SOCKET

# --- 33. Alt e in the editor: back to the recorded terminal, or the first one -------
: > "$DESK_CALL_LOG"; printf '40' > "$HOME/.claude/status/edit-term"
STUB_WINDOWS="[$W_TERM,$W_ED]" "$H/editor/claude-edit-back.sh"
desk_has 'yabai -m window --focus 40' && ! desk_has 'query' \
  && ok "the way back focuses the recorded terminal, with no scan" \
  || bad "the recorded terminal was not focused directly" "$(cat "$DESK_CALL_LOG")"
: > "$DESK_CALL_LOG"; printf '41' > "$HOME/.claude/status/edit-term"
STUB_GONE=41 STUB_WINDOWS="[$W_ED,$W_TERM]" "$H/editor/claude-edit-back.sh"
desk_has 'yabai -m window --focus 40' \
  && ok "a recorded terminal that has gone falls back to the iTerm2 window that is not the editor" \
  || bad "the way back gave up when its record was stale" "$(cat "$DESK_CALL_LOG")"
desk_has 'yabai -m window --focus 50' && bad "the way back focused the editor itself" \
                                      || ok "and never the editor itself"

# --- 34. the centre line on the desktop is yabai's ratio ---------------------------
# README decision 26. The stub's terminal is 200 columns in 1272 points and the
# editor is as wide again, so the pair is 400 columns: the clamp allows 30..80.
export STUB_SOCKET="/private/tmp/tmux-$UID/default"
DIVF="$HOME/.claude/status/divider"
: > "$TMUX_CALL_LOG"; : > "$DESK_CALL_LOG"; printf '60' > "$DIVF"
STUB_WINDOWS="[$W_TERM,$W_ED]" "$H/editor/claude-divider.sh" right
desk_has 'yabai -m window 40 --ratio abs:0.65' && ok "Alt . moves yabai's split, 60 -> 65" \
  || bad "the split was not set to 0.65" "$(cat "$DESK_CALL_LOG")"
[ "$(cat "$DIVF")" = "65" ] && ok "and the one stored percentage moves with it" \
                            || bad "the stored target is $(cat "$DIVF"), expected 65"
log_has 'resize-pane' && bad "the tmux views were resized as well" "$(cat "$TMUX_CALL_LOG")" \
                      || ok "and no tmux pane is resized"

# The windows swapped: the terminal is the second child, so its share is 1 - R.
: > "$DESK_CALL_LOG"; printf '60' > "$DIVF"
STUB_WINDOWS="[${W_TERM/first_child/second_child},${W_ED/second_child/first_child}]" "$H/editor/claude-divider.sh" apply
desk_has 'yabai -m window 40 --ratio abs:0.40' && ok "a terminal on the right of the split still gets its 60%" \
  || bad "the ratio ignored which side the terminal is on" "$(cat "$DESK_CALL_LOG")"

# ACROSS BOTH WINDOWS: the pair is 400 columns, so 65 -> 70 is allowed. Counting the
# terminal's 200 alone would cap it at 65.
: > "$DESK_CALL_LOG"; printf '65' > "$DIVF"
STUB_WINDOWS="[$W_TERM,$W_ED]" "$H/editor/claude-divider.sh" right
desk_has 'yabai -m window 40 --ratio abs:0.70' \
  && ok "the columns are counted across both windows, not the terminal's alone" \
  || bad "the clamp measured the terminal alone (stored $(cat "$DIVF"))" "$(cat "$DESK_CALL_LOG")"

# THE CLAMP COUNTS COLUMNS. An editor 0 points wide leaves 200 columns in all, where
# the editor's 60-column floor caps Claude at 65%, not the 80% of the pair above.
: > "$DESK_CALL_LOG"; printf '65' > "$DIVF"
STUB_WINDOWS="[$W_TERM,${W_ED/1272.0/0}]" "$H/editor/claude-divider.sh" right
desk_has 'yabai -m window 40 --ratio abs:0.65' && [ "$(cat "$DIVF")" = "65" ] \
  && ok "the clamp holds the editor's 60 columns, measured across both windows" \
  || bad "the clamp let the line past the editor's floor (stored $(cat "$DIVF"))" "$(cat "$DESK_CALL_LOG")"

# The editor on another space: there is no split between them, so no ratio.
: > "$DESK_CALL_LOG"; printf '60' > "$DIVF"
STUB_WINDOWS="[$W_TERM,${W_ED/\"space\":1/\"space\":2}]" "$H/editor/claude-divider.sh" right
desk_has ' --ratio ' && bad "a ratio was set between windows on different spaces" "$(cat "$DESK_CALL_LOG")" \
                        || ok "an editor on another space leaves yabai's splits alone"

# A window just opened lands on the stored line, not on yabai's 50/50.
: > "$DESK_CALL_LOG"; printf '60' > "$DIVF"
STUB_WINDOWS="[$W_TERM]" STUB_NEW_SPACE=1 "$H/editor/claude-open.sh" --origin %5 /tmp/fixture >/dev/null 2>&1
osa=$(desk_line 'osascript'); rat=$(desk_line 'yabai -m window 40 --ratio abs:0.60')
[ -n "$osa" ] && [ -n "$rat" ] && [ "$rat" -gt "$osa" ] \
  && ok "a newly opened editor window is put on the stored centre line" \
  || bad "the new window was left at yabai's split (osascript line $osa, ratio line $rat)" "$(cat "$DESK_CALL_LOG")"
unset STUB_SOCKET
printf '60' > "$DIVF"

# --- 35. the editor follows the conversation (README decision 25) -----------------
# A REAL Neovim, with the module preloaded as claude-edit.sh does it, so each check
# reads the tabpage the editor is actually on rather than an argv.
FS="$HOME/.claude/status/edit.sock"; rm -f "$FS"
printf '%s' "$FS" > "$HOME/.claude/status/edit-sock"
CLAUDE_NVIM_LUA="$REPO/nvim/lua/claude/init.lua" "$NVIM" -u NONE --headless --listen "$FS" \
  --cmd "lua package.preload['claude'] = loadfile(vim.env.CLAUDE_NVIM_LUA)" >/dev/null 2>&1 &
FPID=$!
for i in 1 2 3 4 5 6 7 8 9 10; do [ -S "$FS" ] && break; sleep 0.5; done
FR2="$TMP/follow"; mkdir -p "$FR2/alpha/.git" "$FR2/alpha/src/deep" "$FR2/beta/.git" "$FR2/plain"
FR2R=$(cd "$FR2" && pwd -P)
tabcwd() { "$NVIM" --headless --server "$FS" --remote-expr "getcwd(-1, tabpagenr())" 2>/dev/null; }
SEQ="$TMP/follow.seq"; export STUB_FOLLOW_SEQ="$SEQ"
seq_of() { : > "$SEQ"; for l in "$@"; do printf '%s\n' "$l" >> "$SEQ"; done; }
start=$(tabcwd)

# Not the user's server: nothing moves.
seq_of "alpha${T}$FR2/alpha"
"$H/editor/claude-edit-follow.sh" '$0'
[ "$(tabcwd)" = "$start" ] && ok "a scratch server's window switch does not reach the editor" \
                           || bad "the follower acted for a server that is not the user's" "$(tabcwd)"

export STUB_SOCKET="/private/tmp/tmux-$UID/default"
seq_of "alpha${T}$FR2/alpha/src/deep"
"$H/editor/claude-edit-follow.sh" '$0'
[ "$(tabcwd)" = "$FR2R/alpha" ] && ok "switching to a window deep in a repo puts the editor on that repo" \
                                || bad "the editor is on '$(tabcwd)', expected $FR2R/alpha"

seq_of "main${T}$FR2/beta"
"$H/editor/claude-edit-follow.sh" '$0'
[ "$(tabcwd)" = "$FR2R/alpha" ] && ok "the launcher window leaves the editor where it was" \
                                || bad "switching to main moved the editor to '$(tabcwd)'"

seq_of "notes${T}$FR2/plain"
"$H/editor/claude-edit-follow.sh" '$0'
[ "$(tabcwd)" = "$FR2R/alpha" ] && ok "a window outside any repo leaves the editor where it was" \
                                || bad "a non-repo window moved the editor to '$(tabcwd)'"

# THE TRAILING EDGE: the window moved on while the first switch was in flight. The
# follower's second look sees alpha, follows it, and its third sees alpha again and
# stops. One round would have left the editor on beta.
seq_of "beta${T}$FR2/beta" "alpha${T}$FR2/alpha" "alpha${T}$FR2/alpha"
"$H/editor/claude-edit-follow.sh" '$0'
[ "$(tabcwd)" = "$FR2R/alpha" ] && ok "a window that moved during the switch is followed to where it settled" \
                                || bad "the editor stopped at '$(tabcwd)', expected $FR2R/alpha"

# THE LOCK EXITS: with another follower holding it, this one does nothing at all.
mkdir -p "$HOME/.claude/status/locks/edit-follow"
printf '%(%s)T\n' -1 > "$HOME/.claude/status/locks/edit-follow/born"
seq_of "beta${T}$FR2/beta"
"$H/editor/claude-edit-follow.sh" '$0'
[ "$(tabcwd)" = "$FR2R/alpha" ] && ok "a second follower exits while the first holds the lock" \
                                || bad "a follower queued behind the lock and moved the editor to '$(tabcwd)'"
rm -rf "$HOME/.claude/status/locks/edit-follow"

# An argument tmux did not expand is refused, not guessed at.
seq_of "beta${T}$FR2/beta"
"$H/editor/claude-edit-follow.sh" '#{session_id}'
[ "$(tabcwd)" = "$FR2R/alpha" ] && ok "an unexpanded session id is refused" \
                                || bad "a literal #{session_id} was acted on"
unset STUB_SOCKET STUB_FOLLOW_SEQ
kill "$FPID" 2>/dev/null; rm -f "$FS" "$HOME/.claude/status/edit-sock"
cp "$TMP/stub-full" "$TMP/bin/tmux"
ls "$HOME/.claude/status/locks" 2>/dev/null | grep -q . \
  && bad "the desktop path left a lock behind" "$(ls "$HOME/.claude/status/locks")" \
  || ok "the desktop path leaves no lock behind"

# --- 19/20. the socket decision in claude-edit.sh ---------------------------------
# The two halves of it are only observable by killing a real editor, so nvim is
# stubbed the same way tmux is -- by rewriting the absolute path the script names.
cat > "$TMP/bin/nvim" <<'NVSTUB'
#!/opt/homebrew/bin/bash
printf '%s\n' "$*" >> "$NVIM_CALL_LOG"
printf 'env CLAUDE_EDIT_BACK=%s\n' "${CLAUDE_EDIT_BACK:-}" >> "$NVIM_CALL_LOG"
# WHETHER THE FILE WAS STILL THERE WHEN WE WERE ASKED TO BIND is the only observable
# form of "the stale one was cleared": the script removes its own socket on the way
# out either way, so looking afterwards proves nothing.
prev=""
for a in "$@"; do
  if [ "$prev" = "--listen" ]; then
    [ -e "$a" ] && printf 'listen %s present\n' "$a" >> "$NVIM_CALL_LOG" \
                || printf 'listen %s absent\n'  "$a" >> "$NVIM_CALL_LOG"
    break
  fi
  prev="$a"
done
case "$*" in *--remote-expr*) exit "${PROBE_RC:-2}" ;; esac
exit 0
NVSTUB
chmod +x "$TMP/bin/nvim"
perl -pi -e "s{^NVIM=.*}{NVIM=$TMP/bin/nvim}" "$H/editor/claude-edit.sh"
export NVIM_CALL_LOG="$TMP/nvim.log"
ESOCK="$HOME/.claude/status/edit.sock"

# STALE: the probe fails, so the file is a corpse and is removed rather than worked
# around. Without this a single crash costs the editor permanently.
: > "$NVIM_CALL_LOG"; : > "$TMUX_CALL_LOG"; : > "$ESOCK"
PROBE_RC=2 TMUX_PANE=%3 "$H/editor/claude-edit.sh" /tmp/fixture >/dev/null 2>&1
grep -qF "listen $ESOCK absent" "$NVIM_CALL_LOG" \
  && ok "a stale socket is gone by the time the editor binds the conventional name" \
  || bad "the editor bound the conventional socket with the corpse still in place" "$(cat "$NVIM_CALL_LOG")"
grep -qF "set -p -t %3 @claude-role editor" "$TMUX_CALL_LOG" \
  && ok "the editor pane says what it is" || bad "the editor pane carries no role"
# THE HOST DRAWS NOTHING, AND NAMES THE WINDOW (README decision 24). Matched on the
# argv the stub logged, never on the script's text, which says both words in prose.
grep -qE -- "^--headless --listen $ESOCK " "$NVIM_CALL_LOG" \
  && ok "the editor server runs headless" \
  || bad "the editor server draws a UI of its own" "$(cat "$NVIM_CALL_LOG")"
grep -qF -- "-c set title titlestring=cockpit-editor" "$NVIM_CALL_LOG" \
  && ok "and it titles the window yabai finds it by" \
  || bad "the server sets no window title" "$(cat "$NVIM_CALL_LOG")"
grep -qF -- "-c lua require('claude').desktop()" "$NVIM_CALL_LOG" \
  && ok "and it maps the way back to the terminal after the user's config" \
  || bad "the server never calls desktop(), so Alt e in the editor goes nowhere" "$(cat "$NVIM_CALL_LOG")"
grep -qE "^env CLAUDE_EDIT_BACK=.*/claude-edit-back\.sh$" "$NVIM_CALL_LOG" \
  && ok "and it tells the editor where the back script is" \
  || bad "CLAUDE_EDIT_BACK is not set for the editor" "$(cat "$NVIM_CALL_LOG")"

# LIVE: the probe answers, so something is behind it. NOT EVICTED -- sending :qa to a
# socket we have not verified is a stranger's editor away.
: > "$NVIM_CALL_LOG"; : > "$ESOCK"
PROBE_RC=0 TMUX_PANE=%3 "$H/editor/claude-edit.sh" /tmp/fixture >/dev/null 2>&1
grep -qE -- "--listen $HOME/.claude/status/edit-[0-9]+\.sock" "$NVIM_CALL_LOG" \
  && ok "a socket someone is holding is left alone and a private name is taken" \
  || bad "the live socket was not stepped around" "$(cat "$NVIM_CALL_LOG")"
[ -e "$ESOCK" ] && ok "and the holder's socket is still there" \
                || bad "a live editor's socket was deleted out from under it"
rm -f "$ESOCK"

printf '\n\033[1mC. against a live server\033[0m\n'

# --- 12. package.preload survives the user's REAL nvim config ---------------------
# The handoff assumes nvim/ is linked to ~/.config/nvim so require('claude') resolves
# off the runtimepath. It is not: ~/.config/nvim is the user's own config and
# install.sh refuses to clobber it. THIS is the assertion that the injection works
# anyway -- with whatever that config does to the module system.
LSOCK="/tmp/cockpit-test-$$.sock"
rm -f "$LSOCK"
HOME=$(printf '%s' ~) CLAUDE_NVIM_LUA="$REPO/nvim/lua/claude/init.lua" \
  "$NVIM" --headless --listen "$LSOCK" \
  --cmd "lua package.preload['claude'] = loadfile(vim.env.CLAUDE_NVIM_LUA)" >/dev/null 2>&1 &
NVPID=$!
for i in 1 2 3 4 5 6 7 8 9 10; do [ -S "$LSOCK" ] && break; sleep 1; done
pong=$("$NVIM" --headless --server "$LSOCK" --remote-expr "v:lua.require('claude').ping()" 2>/dev/null)
[ "$pong" = "pong" ] && ok "require('claude') answers with the user's own config loaded" \
                     || bad "the module is not reachable -- package.preload did not survive the config" "$pong"

# --- 13. the module: a tabpage per repo, every file listed, the first on screen ----
FIX="$TMP/fixture"; mkdir -p "$FIX/one" "$FIX/two"
# THE RESOLVED PATH IS WHAT THE EDITOR WILL REPORT BACK, and the difference is the
# point rather than an inconvenience: mktemp -d hands out /var/folders/..., which is
# a symlink to /private/var/folders/..., and `:tcd` stores the resolved form. Before
# the module resolved the path itself, its own tabpage lookup could not match what it
# had just set, so every open on this repo made another tabpage.
FIXR=$(cd "$FIX" && pwd -P)
for f in a b c; do printf 'x\n' > "$FIX/one/$f.txt"; done
printf 'y\n' > "$FIX/two/d.txt"
"$NVIM" --headless --server "$LSOCK" --remote-expr \
  "v:lua.require('claude').open('$FIX/one', ['a.txt','b.txt','c.txt'], '')" >/dev/null 2>&1
listed=$("$NVIM" --headless --server "$LSOCK" --remote-expr \
  "join(map(filter(getbufinfo(), {_,b -> b.listed && b.name =~ 'fixture'}), {_,b -> fnamemodify(b.name, ':t')}), ',')" 2>/dev/null)
[ "$listed" = "a.txt,b.txt,c.txt" ] && ok "every marked file is a listed buffer, in the order it was marked" \
                                    || bad "buffers are '$listed', expected a.txt,b.txt,c.txt"
shown=$("$NVIM" --headless --server "$LSOCK" --remote-expr "fnamemodify(bufname('%'), ':t')" 2>/dev/null)
[ "$shown" = "a.txt" ] && ok "the first marked file is the one in the window" || bad "the window shows '$shown'"
cwd=$("$NVIM" --headless --server "$LSOCK" --remote-expr "getcwd(-1, tabpagenr())" 2>/dev/null)
[ "$cwd" = "$FIXR/one" ] && ok "the tabpage is :tcd'd to the repo (resolved, symlinks and all)" || bad "tabpage cwd is '$cwd'"

t1=$("$NVIM" --headless --server "$LSOCK" --remote-expr "tabpagenr('$')" 2>/dev/null)
"$NVIM" --headless --server "$LSOCK" --remote-expr \
  "v:lua.require('claude').open('$FIX/two', ['d.txt'], '')" >/dev/null 2>&1
t2=$("$NVIM" --headless --server "$LSOCK" --remote-expr "tabpagenr('$')" 2>/dev/null)
[ "$t2" -eq $(( t1 + 1 )) ] && ok "a second repo takes a second tabpage" || bad "tabpages went $t1 -> $t2"
"$NVIM" --headless --server "$LSOCK" --remote-expr \
  "v:lua.require('claude').open('$FIX/one', [], '')" >/dev/null 2>&1
t3=$("$NVIM" --headless --server "$LSOCK" --remote-expr "tabpagenr('$')" 2>/dev/null)
back=$("$NVIM" --headless --server "$LSOCK" --remote-expr "getcwd(-1, tabpagenr())" 2>/dev/null)
[ "$t3" -eq "$t2" ] && [ "$back" = "$FIXR/one" ] \
  && ok "coming back to a repo reuses its tabpage rather than making another" \
  || bad "tabpages $t2 -> $t3, now in '$back'"

# --- 32. the way back: Alt e and Alt h, mapped after the user's config ------------
# README decision 26. desktop() is called the way claude-edit.sh's -c calls it, with
# the user's real config already loaded, so a map of theirs on the same key would
# show here as the wrong description.
"$NVIM" --headless --server "$LSOCK" --remote-expr "v:lua.require('claude').desktop()" >/dev/null 2>&1
maps=""; foreign=0
for m in n i t; do
    for k in M-e M-h M-, M-.; do
        d=$("$NVIM" --headless --server "$LSOCK" --remote-expr "get(maparg('<$k>', '$m', 0, 1), 'desc', '')" 2>/dev/null)
        maps="$maps $m:$k=${d:-none}"
        case "$d" in "claude: "*) ;; *) foreign=1 ;; esac
    done
done
[ "$foreign" -eq 0 ] && ok "Alt e and Alt h are the cockpit's in normal, insert and terminal mode" \
                     || bad "the way back is not mapped in every mode" "$maps"

# The back script is a stub that logs; the server is told where it is the way
# claude-edit.sh tells the real one, through the environment.
printf '#!/opt/homebrew/bin/bash\nprintf "back\\n" >> "%s"\n' "$TMP/back.log" > "$TMP/back.sh"
# The divider is found BESIDE the back script, so its stub goes in the same directory.
printf '#!/opt/homebrew/bin/bash\nprintf "divider %%s\\n" "$1" >> "%s"\n' "$TMP/divider.log" > "$TMP/claude-divider.sh"
chmod +x "$TMP/back.sh" "$TMP/claude-divider.sh"; : > "$TMP/back.log"; : > "$TMP/divider.log"
"$NVIM" --headless --server "$LSOCK" --remote-expr \
  "luaeval('(function() vim.env.CLAUDE_EDIT_BACK = _A; return 1 end)()', '$TMP/back.sh')" >/dev/null 2>&1
backs() { local n; n=$(wc -l < "$TMP/back.log"); printf '%s' "${n// /}"; }
wait_backs() {   # <count>: jobstart is detached, so wait for the stub, bounded
    local i=0
    while [ "$i" -lt 20 ] && [ "$(backs)" -lt "$1" ]; do sleep 0.1; i=$((i+1)); done
}

# One window: the leftmost, so Alt h crosses.
"$NVIM" --headless --server "$LSOCK" --remote-expr "execute('only')" >/dev/null 2>&1
r=$("$NVIM" --headless --server "$LSOCK" --remote-expr "v:lua.require('claude').left()" 2>/dev/null)
wait_backs 1
[ "$r" = "cross" ] && [ "$(backs)" -eq 1 ] \
  && ok "Alt h in the leftmost window crosses to the terminal" \
  || bad "Alt h at the edge did not cross (returned '$r', back script ran $(backs) times)"

# Two windows, cursor in the right one: Alt h moves within nvim and crosses nothing.
"$NVIM" --headless --server "$LSOCK" --remote-expr "execute('vsplit | wincmd l')" >/dev/null 2>&1
r=$("$NVIM" --headless --server "$LSOCK" --remote-expr "v:lua.require('claude').left()" 2>/dev/null)
sleep 0.5
[ "$r" = "move" ] && [ "$(backs)" -eq 1 ] \
  && ok "Alt h with a window to the left moves to it and stays in nvim" \
  || bad "Alt h crossed with a window to its left (returned '$r', back script ran $(backs) times)"

r=$("$NVIM" --headless --server "$LSOCK" --remote-expr "v:lua.require('claude').back()" 2>/dev/null)
wait_backs 2
[ "$(backs)" -eq 2 ] && ok "Alt e starts the back script" \
                     || bad "Alt e did not start the back script (returned '$r')"
"$NVIM" --headless --server "$LSOCK" --remote-expr "v:lua.require('claude').divider('right')" >/dev/null 2>&1
i=0; while [ "$i" -lt 20 ] && ! grep -q . "$TMP/divider.log"; do sleep 0.1; i=$((i+1)); done
[ "$(cat "$TMP/divider.log")" = "divider right" ] && ok "Alt . in the editor runs the divider beside the back script" \
  || bad "the editor's Alt . did not reach the divider" "$(cat "$TMP/divider.log")"
kill "$NVPID" 2>/dev/null; rm -f "$LSOCK"

# --- 14. two UIs, one grid, at min() --------------------------------------------
# A measurement of nvim, not of this repo: README decision 24 rests on it. With a
# second UI attached, the one grid shrinks to the smaller, which is why the editor
# now has ONE UI (its own window) and a headless host. It used to justify the global
# centre line across the side views. Driven on a real tmux server, in real panes,
# because a UI learns its size from the terminal it is attached to.
"$TM" -L "$SOCK" -f /dev/null new-session -d -s e -x 200 -y 50
"$TM" -L "$SOCK" new-window -n host
VSOCK="/tmp/cockpit-view-$$.sock"; rm -f "$VSOCK"
"$TM" -L "$SOCK" send-keys -t host "$NVIM -u NONE --listen $VSOCK" Enter
for i in 1 2 3 4 5 6 7 8 9 10; do [ -S "$VSOCK" ] && break; sleep 1; done
cols_alone=$("$NVIM" --headless --server "$VSOCK" --remote-expr '&columns' 2>/dev/null)
"$TM" -L "$SOCK" new-window -n repo
# BY PANE ID. `repo.2` assumes pane-base-index 1, which this server -- started with
# -f /dev/null so the test does not depend on the live config -- does not have.
VPANE=$("$TM" -L "$SOCK" split-window -h -t repo -l 60 -P -F '#{pane_id}')
"$TM" -L "$SOCK" send-keys -t "$VPANE" "$NVIM --server $VSOCK --remote-ui" Enter
sleep 3
uis=$("$NVIM" --headless --server "$VSOCK" --remote-expr 'len(nvim_list_uis())' 2>/dev/null)
cols_both=$("$NVIM" --headless --server "$VSOCK" --remote-expr '&columns' 2>/dev/null)
[ "${uis:-0}" -eq 2 ] && ok "a second UI of one server is a UI, not a second editor" \
                      || bad "expected 2 UIs, got '$uis'"
[ "${cols_alone:-0}" -eq 200 ] && [ "${cols_both:-0}" -eq 60 ] \
  && ok "one grid at min() across UIs: 200 alone, 60 once a 60-column UI attaches" \
  || bad "grid went $cols_alone -> $cols_both, expected 200 -> 60"
# AND THE SHRINK IS NOT STICKY HERE, which is the whole reason there is no reaper and
# no re-raise nudge in this tree. On the Windows machine closing the narrow UI
# re-raised nothing.
"$TM" -L "$SOCK" kill-pane -t "$VPANE" 2>/dev/null; sleep 2
cols_after=$("$NVIM" --headless --server "$VSOCK" --remote-expr '&columns' 2>/dev/null)
[ "${cols_after:-0}" -eq 200 ] && ok "closing the second UI re-raises the grid on its own -- no nudge needed" \
                               || bad "the grid stayed at $cols_after after the second UI closed"
rm -f "$VSOCK"

# --- 15. a stale socket file is removed; a live one is never evicted ---------------
# SIGKILL leaves the socket behind and the next --listen fails with `address already
# in use`, so a crash would otherwise cost the editor permanently.
ESOCK="$HOME/.claude/status/edit.sock"
mkdir -p "$HOME/.claude/status"
"$NVIM" -u NONE --headless --listen "$ESOCK" >/dev/null 2>&1 &
VPID=$!
for i in 1 2 3 4 5; do [ -S "$ESOCK" ] && break; sleep 1; done
kill -9 "$VPID" 2>/dev/null; wait "$VPID" 2>/dev/null; sleep 1
[ -S "$ESOCK" ] && ok "a killed editor leaves its socket file behind (the trap this guards)" \
                || bad "no stale socket to test with"
"$NVIM" -u NONE --headless --listen "$ESOCK" -c qa >/dev/null 2>"$TMP/listen.err"
grep -q 'address already in use' "$TMP/listen.err" \
  && ok "and --listen on it fails with 'address already in use'" \
  || bad "the stale socket did not reproduce the failure" "$(cat "$TMP/listen.err")"
"$NVIM" --headless --server "$ESOCK" --remote-expr 1 >/dev/null 2>&1
[ "$?" -ne 0 ] && ok "the probe tells stale from live -- non-zero on a dead socket" \
               || bad "the probe said a dead socket was alive, so a live editor would be displaced"
rm -f "$ESOCK"

printf '\n\033[1mD. the whole flow, on a real server\033[0m\n'

# Everything above drives one script at a time. This drives the KEYS' OWN PATH: a
# real tmux server, real panes, a real nvim, and the scripts run from INSIDE a pane
# so `$TMUX` points them at this server rather than the user's live one -- which is
# also exactly how they run in production.
# THE SAME $HOME AS PART B, and that is not laziness. A window created by
# `new-window` inherits the tmux SERVER'S environment, not the caller's -- the same
# fact the locale trap rests on -- so exporting HOME inside a pane before running
# claude-open.sh does NOT reach the editor the server then spawns. The first version
# of this section did exactly that and spent its assertions querying a socket that
# was never going to exist. The server here was started by this script, so it already
# carries the scratch HOME.
FR="$TMP/repofix"; mkdir -p "$FR"
( cd "$FR" && git init -q . && git commit -q --allow-empty -m init ) >/dev/null 2>&1
printf 'hello\n' > "$FR/a.txt"

"$TM" -L "$SOCK2" -f /dev/null new-session -d -s c -n main -x 200 -y 50
# A REAL CLIENT, because claude-open.sh refuses to build a window nobody is looking
# at -- and because that refusal is itself worth exercising rather than stubbing out.
# See tests/attach-client.exp for why a pipe will not do.
( /usr/bin/expect -f "$REPO/tests/attach-client.exp" "$TM" "$SOCK2" c 90 50 200 >/dev/null 2>&1 & )
for i in 1 2 3 4 5 6 7 8 9 10; do
    [ -n "$("$TM" -L "$SOCK2" list-clients -F '#{client_tty}' 2>/dev/null)" ] && break
    sleep 1
done
[ -n "$("$TM" -L "$SOCK2" list-clients -F '#{client_tty}' 2>/dev/null)" ] \
  && ok "a client is attached (without one, every creation path below refuses by design)" \
  || bad "no client attached -- the rest of this section proves nothing"
"$TM" -L "$SOCK2" new-window -n repo1 -c "$FR"
CONV=$("$TM" -L "$SOCK2" display -p -t repo1 '#{pane_id}')
run_in_pane() { "$TM" -L "$SOCK2" send-keys -t "$CONV" "$*" Enter; }
wait_for() {   # <seconds> <format> <pattern>
    local n="$1" fmt="$2" pat="$3" i=0
    while [ "$i" -lt "$n" ]; do
        "$TM" -L "$SOCK2" list-panes -a -F "$fmt" 2>/dev/null | grep -q "$pat" && return 0
        i=$((i+1)); sleep 1
    done
    return 1
}

# --- 21. no editor: the key builds one, and puts it where it belongs ---------------
run_in_pane "'$REPO/claude/hooks/editor/claude-open.sh' --origin $CONV '$FR' a.txt"
if wait_for 20 '#{@claude-role}' '^editor$'; then
    ok "claude-open builds the editor when there is none"
else
    bad "no editor appeared" "$("$TM" -L "$SOCK2" list-panes -a -F '#{window_name} #{pane_current_command} [#{@claude-role}]' 2>/dev/null)"
fi
wins=$("$TM" -L "$SOCK2" list-windows -F '#{window_name}' | tr '\n' ' ')
case "$wins" in
    "main edit "*) ok "and it sits immediately after main ($wins)" ;;
    *) bad "the edit window is in the wrong place" "$wins" ;;
esac

# --- 22. the file the caller asked for is the one on screen ------------------------
ESOCK2="$HOME/.claude/status/edit.sock"
opened=""
for i in 1 2 3 4 5 6 7 8 9 10; do
    opened=$("$NVIM" --headless --server "$ESOCK2" --remote-expr "fnamemodify(bufname('%'), ':t')" 2>/dev/null)
    [ -n "$opened" ] && break
    sleep 1
done
[ "$opened" = "a.txt" ] && ok "the file is open in the editor the first time, with no RPC round trip" \
                        || bad "the editor shows '$opened', expected a.txt"

# --- 23. the rebuilt editor is headless, and a scratch server opens no window -----
# README decision 24: the host draws nothing, and the editor's window is opened only
# for the user's own server. So on this scratch server the server exists and no UI is
# attached to it at all.
uis=$("$NVIM" --headless --server "$ESOCK2" --remote-expr 'len(nvim_list_uis())' 2>/dev/null)
[ "$uis" = "0" ] && ok "the editor built on a scratch server is headless, with no window attached" \
                 || bad "the server reports '${uis}' UIs, expected 0"

printf '\n%d passed, %d failed\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
