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
exp=$(CLAUDE_OPEN_DRYRUN=1 "$BASH5" "$REPO/claude/hooks/claude-open.sh" /r/epo a.txt sub/b.txt)
[ "$exp" = "v:lua.require('claude').open('/r/epo', ['/r/epo/a.txt','/r/epo/sub/b.txt'], '')" ] \
  && ok "the expression carries repo and files, relative paths made absolute" \
  || bad "unexpected expression" "$exp"

# --- 2. no files is an EMPTY LIST, not an empty string ----------------------------
# Alt e sends none at all, and the Lua side reads [] as "just switch to the repo".
exp=$(CLAUDE_OPEN_DRYRUN=1 "$BASH5" "$REPO/claude/hooks/claude-open.sh" /r/epo)
[ "$exp" = "v:lua.require('claude').open('/r/epo', [], '')" ] \
  && ok "no files gives an empty Vimscript list" || bad "unexpected empty-file expression" "$exp"

# --- 3. a quote in a path is DOUBLED, not escaped ---------------------------------
# Vimscript's own rule for single-quoted strings, and the only one that survives
# being written through a tool boundary -- there is no backslash in it.
exp=$(CLAUDE_OPEN_DRYRUN=1 "$BASH5" "$REPO/claude/hooks/claude-open.sh" "/r/e'po" "x.txt")
case "$exp" in
    *"'/r/e''po'"*) ok "a single quote in the repo path is doubled" ;;
    *) bad "quote handling is wrong" "$exp" ;;
esac

# --- 4. THE CAP, through the real argument path -----------------------------------
# ctrl-a in the review picker marks every changed row; a mass reformat makes that a
# big number. What is dropped must be REPORTED, not swallowed.
files=(); for i in $(seq 1 60); do files+=("f$i.txt"); done
exp=$(CLAUDE_OPEN_DRYRUN=1 "$BASH5" "$REPO/claude/hooks/claude-open.sh" /r/epo "${files[@]}")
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
#   @2 %2  edit      editor       the one Neovim
#   @3 %3  devdash   -            a conversation, WITH a view beside it
#   @3 %4  devdash   editor-view  ON the 60% target for a 200-column window (79)
#   @5 %6  other     editor-view  in a window whose conversation is elsewhere, 100
#                                 columns wide -- off target, so it must move
#   @4 %5  lonely    -            a conversation with NO view
mkdir -p "$TMP/bin"
cat > "$TMP/bin/tmux" <<'STUB'
#!/opt/homebrew/bin/bash
printf '%s\n' "$*" >> "$TMUX_CALL_LOG"
T=$'\t'
w_name() { case "$1" in @1) printf 'main\n';; @2) printf 'edit\n';; @3) printf 'devdash\n';;
                        @4) printf 'lonely\n';; @5) printf 'other\n';; *) printf 'devdash\n';; esac; }
p_win()  { case "$1" in %1) printf '@1\n';; %2) printf '@2\n';; %3|%4) printf '@3\n';;
                        %5) printf '@4\n';; %6) printf '@5\n';; *) printf '@3\n';; esac; }
p_role() { case "$1" in %2) printf 'edit%seditor\n' "$T";; %4) printf 'devdash%seditor-view\n' "$T";;
                        %5) printf 'lonely%s\n' "$T";; *) printf 'devdash%s\n' "$T";; esac; }
# The target, if there is one: everything after -t.
tgt=""; prev=""
for a in "$@"; do [ "$prev" = "-t" ] && { tgt="$a"; break; }; prev="$a"; done
case "$1 $2" in *list-clients*) printf '/dev/ttys001\n'; exit 0 ;; esac
case "$*" in
  *list-panes*)
    # WHICH SHAPE IS BEING ASKED FOR is read off the format string itself, because
    # three callers want different fields of the same list.
    case "$*" in
      *pane_width*)
        rows="@1${T}%1${T}200${T}200${T}
@2${T}%2${T}200${T}200${T}${EDITOR_ROLE-editor}
@3${T}%3${T}120${T}200${T}
@3${T}%4${T}79${T}200${T}editor-view
@5${T}%6${T}100${T}200${T}editor-view
@4${T}%5${T}200${T}200${T}" ;;
      *window_name*)
        rows="@1${T}%1${T}main${T}
@2${T}%2${T}edit${T}${EDITOR_ROLE-editor}
@3${T}%3${T}devdash${T}
@3${T}%4${T}devdash${T}editor-view
@5${T}%6${T}other${T}editor-view
@4${T}%5${T}lonely${T}" ;;
      *)
        # pane_id + role, always narrowed to one window by the caller.
        case "$tgt" in
          @3) rows="%3${T}
%4${T}editor-view" ;;
          @4) rows="%5${T}" ;;
          *)  rows="%3${T}" ;;
        esac
        printf '%s\n' "$rows"; exit 0 ;;
    esac
    case "$tgt" in
      -a|"") printf '%s\n' "$rows" ;;
      @*)    printf '%s\n' "$rows" | grep "^$tgt$T" ;;
      *)     printf '%s\n' "$rows" ;;
    esac ;;
  *display*)
    case "$*" in
      *window_id*)              p_win "$tgt" ;;
      *window_name*claude-role*) p_role "$tgt" ;;
      *window_name*)            w_name "$tgt" ;;
      *window_width*)           printf '200\n' ;;
      *pane_current_path*)      printf '%s\n' "${STUB_CWD:-/tmp/fixture}" ;;
      *pane_id*)                printf '%%3\n' ;;
    esac ;;
  *split-window*) printf '%%77\n' ;;
  *new-window*)   printf '@9\n' ;;
  *"select-pane -t %99"*) exit 1 ;;
esac
exit 0
STUB
chmod +x "$TMP/bin/tmux"; cp "$TMP/bin/tmux" "$TMP/stub-full"
export TMUX_CALL_LOG="$TMP/calls.log"; : > "$TMUX_CALL_LOG"

export HOME="$TMP/home"; mkdir -p "$HOME/.claude/status/locks"
H="$TMP/hooks"; cp -R "$REPO/claude/hooks" "$H"
perl -pi -e "s{^CLAUDE_TMUX=.*}{CLAUDE_TMUX=$TMP/bin/tmux}" "$H/claude-lib.sh"
[ -x "$TMP/bin/tmux" ] && grep -q "$TMP/bin/tmux" "$H/claude-lib.sh" \
  && ok "the stub is in place and the lib points at it (verify before trusting a zero-call result)" \
  || bad "the stub is not wired in -- every result below would be meaningless"

log_has()  { grep -qF "$1" "$TMUX_CALL_LOG"; }
log_line() { grep -nF "$1" "$TMUX_CALL_LOG" | head -1 | cut -d: -f1; }

# --- 5. the divider sets absolutely, and leaves a pane already on target alone -----
# The resize is one call per view per press, not a walk toward the number -- and a
# pane already right is not touched, because a resize is a redraw event in every
# editor on the machine.
: > "$TMUX_CALL_LOG"
"$H/claude-divider.sh" apply
log_has 'resize-pane -t %6 -x 79' && ok "the off-target view is set to the target width in one call" \
                                 || bad "the off-target view was not resized" "$(cat "$TMUX_CALL_LOG")"
log_has 'resize-pane -t %4' && bad "a view already on target was resized anyway" \
                           || ok "a view already on target is not touched"

# --- 6. the stored target moves, and the clamp holds at both ends -----------------
: > "$TMUX_CALL_LOG"
printf '60' > "$HOME/.claude/status/divider"
"$H/claude-divider.sh" right
[ "$(cat "$HOME/.claude/status/divider")" = "65" ] && ok "Alt . moves the line right, 60 -> 65" \
                                                   || bad "target is $(cat "$HOME/.claude/status/divider"), expected 65"
"$H/claude-divider.sh" left; "$H/claude-divider.sh" left
[ "$(cat "$HOME/.claude/status/divider")" = "55" ] && ok "Alt , moves it back, 65 -> 55" \
                                                   || bad "target is $(cat "$HOME/.claude/status/divider"), expected 55"
# Claude keeps >= 110 content columns of 200, so the line cannot go below 55%; the
# editor keeps >= 60 of the 199 the border leaves, so it cannot go above 65%.
for i in 1 2 3 4 5 6; do "$H/claude-divider.sh" left >/dev/null; done
lo=$(cat "$HOME/.claude/status/divider")
[ "$lo" = "55" ] && ok "the clamp holds Claude at its 110-column floor (55% of 200)" \
                 || bad "the low clamp let the target reach $lo"
for i in 1 2 3 4 5 6 7 8; do "$H/claude-divider.sh" right >/dev/null; done
hi=$(cat "$HOME/.claude/status/divider")
[ "$hi" = "65" ] && ok "the clamp holds the editor at its 60-column floor (65% of 200)" \
                 || bad "the high clamp let the target reach $hi"
printf '60' > "$HOME/.claude/status/divider"

# --- 7. an unknown action is an error, not a quiet apply --------------------------
"$H/claude-divider.sh" wider >/dev/null 2>&1
[ "$?" -eq 2 ] && ok "an out-of-date caller saying 'wider' is refused, not quietly applied" \
               || bad "an unknown action did not fail"

# --- 8. the split refuses where a split makes no sense ----------------------------
: > "$TMUX_CALL_LOG"
out=$("$H/claude-split.sh" @1 2>/dev/null); rc=$?
[ "$rc" -ne 0 ] && ok "no split on the launcher window" || bad "claude-split built one on main" "$out"
out=$("$H/claude-split.sh" @2 2>/dev/null); rc=$?
[ "$rc" -ne 0 ] && ok "no split on the edit window" || bad "claude-split built one on edit" "$out"
log_has 'split-window' && bad "a refusal still created a pane" || ok "neither refusal touched the layout"

# --- 9. an existing view is reused, not doubled -----------------------------------
: > "$TMUX_CALL_LOG"
out=$("$H/claude-split.sh" @3 2>/dev/null)
[ "$out" = "%4" ] && ok "a window that already has a view reports it" || bad "expected %4, got '$out'"
log_has 'split-window' && bad "a second view was built beside the first" || ok "no second view is built"

# --- 10. and a window without one gets it, tagged, at the stored width -------------
: > "$TMUX_CALL_LOG"
out=$("$H/claude-split.sh" @4 2>/dev/null)
[ "$out" = "%77" ] && ok "a window with no view gets one" || bad "expected the new pane %77, got '$out'"
log_has 'split-window -h -d -t %5 -l 79' && ok "the new view is created straight onto the divider target" \
                                         || bad "the split did not use the stored target" "$(cat "$TMUX_CALL_LOG")"
log_has 'set -p -t %77 @claude-role editor-view' && ok "the new pane is tagged as a view" \
                                                 || bad "the new pane carries no role -- discovery would count it"

# --- 11. NO EDITOR is a DIFFERENT refusal, and it is the one the caller can fix ----
# A view onto a dead socket is worse than no view: the caller then tells claude_open
# "the editor is THIS pane", which skips the gate that would have rebuilt the real
# one. On the Windows machine that made the editor unrebuildable after a :qa.
# The same world with the `edit` window's pane carrying NO role -- which is exactly
# what a `:qa` leaves behind, since the window dies with the editor.
export EDITOR_ROLE=""
: > "$TMUX_CALL_LOG"
( . "$H/claude-split.sh"; claude_split @3; printf 'rc=%s no_editor=%s\n' "$?" "$SPLIT_NO_EDITOR" ) > "$TMP/nosplit.out"
grep -q 'rc=1 no_editor=1' "$TMP/nosplit.out" && ok "with no editor anywhere the split refuses and says which refusal it is" \
                                              || bad "SPLIT_NO_EDITOR was not set" "$(cat "$TMP/nosplit.out")"
log_has 'split-window' && bad "a view was built onto a socket with nothing behind it" \
                       || ok "no view is built onto a dead socket"
ls "$HOME/.claude/status/locks" 2>/dev/null | grep -q . \
  && bad "the no-editor refusal left a lock behind -- the caller's second call would be refused" \
  || ok "the no-editor refusal happens before the lock, so the rebuild can call straight back in"

# --- 12. no editor: claude_open builds the `edit` window, right after main ---------
# The window is created with the repo already on nvim's argument list, so the first
# open needs no RPC against a server that is still booting. And it is PLACED: a
# rebuilt editor appended to the end of the row would be moved by every repo window
# opened afterwards.
: > "$TMUX_CALL_LOG"
STUB_CWD=/tmp/fixture "$H/claude-open.sh" --origin %5 /tmp/fixture >/dev/null 2>&1
log_has 'new-window -n edit' && ok "with no editor anywhere, one is created" \
                            || bad "no editor was built" "$(cat "$TMUX_CALL_LOG")"
log_has 'move-window -a -s @9 -t @1' && ok "and it is placed immediately after main, in one call" \
                                    || bad "the new edit window was left wherever new-window put it"
unset EDITOR_ROLE
cp "$TMP/stub-full" "$TMP/bin/tmux"

# --- 13. Enter's lookup prefers the view in YOUR OWN window ------------------------
# The file you picked is already on screen in the split beside you, because every
# view mirrors the same grid. Walking you to another window for it was the sharpest
# regression the permanent split introduced on the Windows machine.
: > "$TMUX_CALL_LOG"
"$H/claude-open.sh" --origin %3 /tmp/fixture >/dev/null 2>&1
log_has 'select-pane -t %4' && ok "with a view in the origin's window, that is what is focused" \
                           || bad "the view beside the origin was not focused" "$(cat "$TMUX_CALL_LOG")"
log_has 'select-pane -t %2' && bad "Enter walked to the edit window with the file already beside it" \
                           || ok "and the edit window is not visited at all"

# --- 14. without one, the editor itself is the answer ------------------------------
: > "$TMUX_CALL_LOG"
"$H/claude-open.sh" --origin %5 /tmp/fixture >/dev/null 2>&1
log_has 'select-pane -t %2' && ok "a window with no view falls back to the one Neovim" \
                           || bad "nothing was focused" "$(cat "$TMUX_CALL_LOG")"
log_has 'new-window' && bad "a second editor was created while one was live" \
                     || ok "and no second editor is created"

# --- 15. where Alt e sends you back to is written BEFORE the jump ------------------
[ "$(cat "$HOME/.claude/status/edit-origin" 2>/dev/null)" = "%5|@4" ] \
  && ok "the origin pane and its window are recorded" \
  || bad "edit-origin is '$(cat "$HOME/.claude/status/edit-origin" 2>/dev/null)', expected %5|@4"

# --- 16. Alt e in the view PUTS IT AWAY, and focuses before it zooms ---------------
# Order matters: a zoom shows the ACTIVE pane, so zooming first would leave the
# keyboard in a pane the window is hiding.
: > "$TMUX_CALL_LOG"
"$H/claude-edit-toggle.sh" %4 >/dev/null 2>&1
log_has 'resize-pane -Z -t %3' && ok "Alt e in the view zooms the conversation" \
                              || bad "the conversation was not zoomed" "$(cat "$TMUX_CALL_LOG")"
sp=$(log_line 'select-pane -t %3'); rz=$(log_line 'resize-pane -Z -t %3')
[ -n "$sp" ] && [ -n "$rz" ] && [ "$sp" -lt "$rz" ] \
  && ok "and it focuses the conversation BEFORE zooming it" \
  || bad "focus/zoom order is wrong (select-pane line $sp, resize line $rz)"
log_has 'kill-pane' && bad "the view was closed rather than zoomed -- every other window's grid follows it down" \
                    || ok "the view is zoomed away, never closed"

# --- 17. Alt e in the edit window goes back where you came from --------------------
: > "$TMUX_CALL_LOG"
printf '%%5|@4' > "$HOME/.claude/status/edit-origin"
"$H/claude-edit-toggle.sh" %2 >/dev/null 2>&1
log_has 'select-window -t %5' && log_has 'select-pane -t %5' \
  && ok "Alt e in the edit window returns to the recorded pane" \
  || bad "it did not go back" "$(cat "$TMUX_CALL_LOG")"
log_has 'split-window' && bad "the return trip built a pane" || ok "and builds nothing on the way"

# --- 18. Alt e on a conversation that already has a view just focuses it -----------
: > "$TMUX_CALL_LOG"
"$H/claude-edit-toggle.sh" %3 >/dev/null 2>&1
log_has 'select-pane -t %4' && ok "Alt e on the conversation focuses the view beside it" \
                            || bad "the view was not focused" "$(cat "$TMUX_CALL_LOG")"
log_has 'split-window' && bad "a second view was built on top of the existing one" \
                       || ok "and no second view is built"

# --- 19/20. the socket decision in claude-edit.sh ---------------------------------
# The two halves of it are only observable by killing a real editor, so nvim is
# stubbed the same way tmux is -- by rewriting the absolute path the script names.
cat > "$TMP/bin/nvim" <<'NVSTUB'
#!/opt/homebrew/bin/bash
printf '%s\n' "$*" >> "$NVIM_CALL_LOG"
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
perl -pi -e "s{^NVIM=.*}{NVIM=$TMP/bin/nvim}" "$H/claude-edit.sh"
export NVIM_CALL_LOG="$TMP/nvim.log"
ESOCK="$HOME/.claude/status/edit.sock"

# STALE: the probe fails, so the file is a corpse and is removed rather than worked
# around. Without this a single crash costs the editor permanently.
: > "$NVIM_CALL_LOG"; : > "$TMUX_CALL_LOG"; : > "$ESOCK"
PROBE_RC=2 TMUX_PANE=%3 "$H/claude-edit.sh" /tmp/fixture >/dev/null 2>&1
grep -qF "listen $ESOCK absent" "$NVIM_CALL_LOG" \
  && ok "a stale socket is gone by the time the editor binds the conventional name" \
  || bad "the editor bound the conventional socket with the corpse still in place" "$(cat "$NVIM_CALL_LOG")"
grep -qF "set -p -t %3 @claude-role editor" "$TMUX_CALL_LOG" \
  && ok "the editor pane says what it is" || bad "the editor pane carries no role"

# LIVE: the probe answers, so something is behind it. NOT EVICTED -- sending :qa to a
# socket we have not verified is a stranger's editor away.
: > "$NVIM_CALL_LOG"; : > "$ESOCK"
PROBE_RC=0 TMUX_PANE=%3 "$H/claude-edit.sh" /tmp/fixture >/dev/null 2>&1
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
kill "$NVPID" 2>/dev/null; rm -f "$LSOCK"

# --- 14. the view is a VIEW: two UIs, one grid, at min() --------------------------
# This is what the whole global centre line rests on. Driven on a real tmux server,
# in real panes, because a UI learns its size from the terminal it is attached to.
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
[ "${uis:-0}" -eq 2 ] && ok "the split is a second UI of the one server, not a second editor" \
                      || bad "expected 2 UIs, got '$uis'"
[ "${cols_alone:-0}" -eq 200 ] && [ "${cols_both:-0}" -eq 60 ] \
  && ok "one grid at min() across UIs: 200 alone, 60 once a 60-column view attaches" \
  || bad "grid went $cols_alone -> $cols_both, expected 200 -> 60"
# AND THE SHRINK IS NOT STICKY HERE, which is the whole reason there is no reaper and
# no re-raise nudge in this tree. On the Windows machine closing the narrow UI
# re-raised nothing.
"$TM" -L "$SOCK" kill-pane -t "$VPANE" 2>/dev/null; sleep 2
cols_after=$("$NVIM" --headless --server "$VSOCK" --remote-expr '&columns' 2>/dev/null)
[ "${cols_after:-0}" -eq 200 ] && ok "closing the view re-raises the grid on its own -- no nudge needed" \
                               || bad "the grid stayed at $cols_after after the view closed"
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
RWIN=$("$TM" -L "$SOCK2" display -p -t repo1 '#{window_id}')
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
run_in_pane "'$REPO/claude/hooks/claude-open.sh' --origin $CONV '$FR' a.txt"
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

# --- 23. and now the split: a second UI of that same server ------------------------
run_in_pane "'$REPO/claude/hooks/claude-split.sh' $RWIN"
if wait_for 25 '#{@claude-role}' 'editor-view'; then
    ok "the conversation window gets its view"
else
    bad "no view appeared" "$("$TM" -L "$SOCK2" list-panes -a -F '#{window_name} [#{@claude-role}]' 2>/dev/null)"
fi
VW=""
for i in 1 2 3 4 5 6 7 8 9 10; do
    VW=$("$TM" -L "$SOCK2" list-panes -t "$RWIN" -F '#{pane_width} #{@claude-role}' | awk '$2=="editor-view"{print $1}')
    [ -n "$VW" ] && break; sleep 1
done
# 200 columns, one to the border, 60% of 200 to Claude: the editor gets 79.
[ "${VW:-0}" -eq 79 ] && ok "and it arrives on the stored centre line (79 of 200), not at tmux's 50/50" \
                      || bad "the view is $VW columns wide, expected 79"
uis=""
for i in 1 2 3 4 5 6 7 8 9 10; do
    uis=$("$NVIM" --headless --server "$ESOCK2" --remote-expr 'len(nvim_list_uis())' 2>/dev/null)
    [ "${uis:-0}" -ge 2 ] && break; sleep 1
done
[ "${uis:-0}" -eq 2 ] && ok "the view attached to the one Neovim -- two UIs, not two editors" \
                      || bad "the server reports ${uis:-0} UIs, expected 2"

# --- 24. Alt e in the view puts it away, and the view survives it ------------------
VPANE2=$("$TM" -L "$SOCK2" list-panes -t "$RWIN" -F '#{pane_id} #{@claude-role}' | awk '$2=="editor-view"{print $1}')
run_in_pane "'$REPO/claude/hooks/claude-edit-toggle.sh' $VPANE2"
sleep 2
z=$("$TM" -L "$SOCK2" display -p -t "$RWIN" '#{window_zoomed_flag}')
[ "$z" = "1" ] && ok "Alt e in the view zooms the conversation" || bad "the window is not zoomed (flag $z)"
still=$("$TM" -L "$SOCK2" list-panes -t "$RWIN" -F '#{@claude-role}' | grep -c editor-view)
[ "$still" -eq 1 ] && ok "and the view is still there behind the zoom, keeping its size" \
                   || bad "the view was closed -- every other window's grid would follow it down"

printf '\n%d passed, %d failed\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
