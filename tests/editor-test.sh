#!/opt/homebrew/bin/bash
# The editors: one Neovim per tmux window, in a pane beside the conversation (decision
# 30, docs/decisions.md). Four rigs, because the claims are of four kinds.
#
#   A. NO TMUX AT ALL     the argv -> RPC expression path, including the cap
#   B. A RECORDING STUB   which tmux calls happen, in which order, and which do NOT
#   C. A LIVE NVIM        the module, against a real server
#   D. A LIVE TMUX        real panes, real editors, two windows that must not mix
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

TMP=$(mktemp -d)
SOCK2="cockpit-editor-live-$$"
# AN EDITOR CAN OUTLIVE ITS PANE. tmux hangs up a pane's process group on
# kill-server, and a run that did not clean up left an orphan holding a socket --
# precisely the state claude-editor-pane.sh's live-socket branch exists for. So every nvim
# this run started, by the socket directory they share, is killed and waited for:
# `rm -rf` races the kill otherwise, and the last line of this test becomes
# `rm: Directory not empty` instead of the count preflight reads.
cleanup() {
    "$TM" -L "$SOCK2" kill-server 2>/dev/null
    pkill -f "nvim --listen $TMP" 2>/dev/null
    pkill -f "nvim --clean --headless --listen $TMP" 2>/dev/null
    i=0
    while [ "$i" -lt 10 ] && pgrep -f "nvim.*--listen $TMP" >/dev/null 2>&1; do sleep 1; i=$((i+1)); done
    # A tmux socket FILE outlives the server it belonged to -- kill-server does not
    # unlink it. One per run, forever, in /tmp/tmux-$UID.
    rm -f "${TMUX_TMPDIR:-/tmp}/tmux-$(id -u)/$SOCK2"
    rm -rf "$TMP" 2>/dev/null
}
trap cleanup EXIT

printf '\n\033[1mA. the argv -> expression path\033[0m\n'

# --- 1. the expression, and repo-relative paths made absolute ---------------------
exp=$(CLAUDE_OPEN_DRYRUN=1 "$BASH5" "$REPO/claude/hooks/editor/claude-editor-open.sh" /r/epo a.txt sub/b.txt)
[ "$exp" = "v:lua.require('claude').open('/r/epo', ['/r/epo/a.txt','/r/epo/sub/b.txt'], '')" ] \
  && ok "the expression carries repo and files, relative paths made absolute" \
  || bad "unexpected expression" "$exp"

# --- 2. no files is an EMPTY LIST, not an empty string ----------------------------
exp=$(CLAUDE_OPEN_DRYRUN=1 "$BASH5" "$REPO/claude/hooks/editor/claude-editor-open.sh" /r/epo)
[ "$exp" = "v:lua.require('claude').open('/r/epo', [], '')" ] \
  && ok "no files gives an empty Vimscript list" || bad "unexpected empty-file expression" "$exp"

# --- 3. a quote in a path is DOUBLED, not escaped ---------------------------------
# Vimscript's own rule for single-quoted strings, and the only one that survives
# being written through a tool boundary -- there is no backslash in it.
exp=$(CLAUDE_OPEN_DRYRUN=1 "$BASH5" "$REPO/claude/hooks/editor/claude-editor-open.sh" "/r/e'po" "x.txt")
case "$exp" in
    *"'/r/e''po'"*) ok "a single quote in the repo path is doubled" ;;
    *) bad "quote handling is wrong" "$exp" ;;
esac

# --- 4. THE CAP, through the real argument path -----------------------------------
# ctrl-a in the review picker marks every changed row; a mass reformat makes that a
# big number. What is dropped must be REPORTED, not swallowed.
files=(); for i in $(seq 1 60); do files+=("f$i.txt"); done
exp=$(CLAUDE_OPEN_DRYRUN=1 "$BASH5" "$REPO/claude/hooks/editor/claude-editor-open.sh" /r/epo "${files[@]}")
n=$(printf '%s' "$exp" | tr ',' '\n' | grep -c "/r/epo/f")
[ "$n" -eq 50 ] && ok "the cap holds at 50 files" || bad "expected 50 files past the cap, got $n"
case "$exp" in
    *"opened the first 50 of 60 changed files"*) ok "what was dropped is named in the note" ;;
    *) bad "the cap said nothing about the 10 it dropped" "$exp" ;;
esac

printf '\n\033[1mB. against a recording stub\033[0m\n'

# --- the stub ---------------------------------------------------------------------
# The canned world, every window 200 columns unless a test says otherwise:
#
#   @1 %1  main                  the launcher window
#   @3 %3  myapp                 a conversation
#   @3 %4  myapp     editor      ITS editor, socket /tmp/stub-4.sock
#   @4 %5  lonely                another conversation, with no editor of its own
#   @4 %6  lonely    editor      only when STUB_ED6 is set; @4 is then 120 wide
#
# EDITOR_ROLE="" takes %4's role away (no editor anywhere). STUB_ORIGIN is what %4's
# @claude-edit-origin reads. STUB_NOCLIENT detaches everybody. STUB_SPLIT_L_FAILS
# makes a split with -l fail, as tmux does when the width does not fit.
mkdir -p "$TMP/bin"
cat > "$TMP/bin/tmux" <<'STUB'
#!/opt/homebrew/bin/bash
printf '%s\n' "$*" >> "$TMUX_CALL_LOG"
T=$'\t'
p_win() { case "$1" in %1) printf '@1\n';; %3|%4) printf '@3\n';; %5|%6) printf '@4\n';; esac; }
# The target, if there is one: everything after -t.
tgt=""; prev=""
for a in "$@"; do [ "$prev" = "-t" ] && { tgt="$a"; break; }; prev="$a"; done
w4=200; [ -n "${STUB_ED6:-}" ] && w4=120
case "$1" in
  list-clients) [ -n "${STUB_NOCLIENT:-}" ] || printf '/dev/ttys001\n'; exit 0 ;;
  list-panes)
    if [ "$2" = -a ]; then
      # window, pane, window width, role (LAST)
      printf '%s\n' "@1${T}%1${T}200${T}" "@3${T}%3${T}200${T}" "@3${T}%4${T}200${T}${EDITOR_ROLE-editor}" \
                    "@4${T}%5${T}${w4}${T}"
      [ -n "${STUB_ED6:-}" ] && printf '%s\n' "@4${T}%6${T}${w4}${T}editor"
    else
      # one window's panes: pane, role (LAST)
      case "$tgt" in
        @3) printf '%s\n' "%3${T}" "%4${T}${EDITOR_ROLE-editor}" ;;
        @4) printf '%s\n' "%5${T}" ;;
        @1) printf '%s\n' "%1${T}" ;;
      esac
    fi
    exit 0 ;;
  split-window)
    case "$*" in *" -l "*) [ -n "${STUB_SPLIT_L_FAILS:-}" ] && exit 1 ;; esac
    printf '%%9\n'; exit 0 ;;
  select-pane) case "$tgt" in %99) exit 1 ;; esac; exit 0 ;;
  display*)
    case "$*" in
      *@claude-edit-origin*) [ "$tgt" = %4 ] && printf '%s\n' "${STUB_ORIGIN:-}" ;;
      *@claude-edit-sock*)   [ "$tgt" = %4 ] && printf '/tmp/stub-4.sock\n' ;;
      *@claude-role*)        case "$tgt" in %4) printf '%s\n' "${EDITOR_ROLE-editor}" ;; %6) printf 'editor\n' ;; *) printf '\n' ;; esac ;;
      *window_id*)           p_win "$tgt" ;;
      *pane_current_path*)   printf '%s\n' "${STUB_CWD:-/tmp/fixture}" ;;
      *'#{pid}'*)            printf '777\n' ;;
      *pane_id*)             printf '%%3\n' ;;
    esac
    exit 0 ;;
esac
exit 0
STUB
chmod +x "$TMP/bin/tmux"
export TMUX_CALL_LOG="$TMP/calls.log"; : > "$TMUX_CALL_LOG"

# nvim, stubbed the same way: it logs its argv, and answers a probe with PROBE_RC.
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
export NVIM_CALL_LOG="$TMP/nvim.log"; : > "$NVIM_CALL_LOG"

export HOME="$TMP/home"; mkdir -p "$HOME/.claude/status/locks"
H="$TMP/hooks"; cp -R "$REPO/claude/hooks" "$H"
perl -pi -e "s{^CLAUDE_TMUX=.*}{CLAUDE_TMUX=$TMP/bin/tmux}" "$H/lib/claude-lib.sh"
perl -pi -e "s{^NVIM=.*}{NVIM=$TMP/bin/nvim}" "$H/editor/claude-editor-pane.sh" "$H/editor/claude-editor-open.sh"
[ -x "$TMP/bin/tmux" ] && grep -q "$TMP/bin/tmux" "$H/lib/claude-lib.sh" \
  && [ "$(grep -c "^NVIM=$TMP/bin/nvim$" "$H/editor/claude-editor-pane.sh" "$H/editor/claude-editor-open.sh" | grep -c ':1$')" -eq 2 ] \
  && ok "the tmux and nvim stubs are in place (verify before trusting a zero-call result)" \
  || bad "the stubs are not wired in -- every result below would be meaningless"

log_has() { grep -qF -- "$1" "$TMUX_CALL_LOG"; }
DIV="$HOME/.claude/status/divider"

# --- 5. with no editor anywhere, the divider does nothing --------------------------
# Not even move the stored number: a line no screen has shown is worse than a
# dropped press.
: > "$TMUX_CALL_LOG"; printf '60' > "$DIV"
EDITOR_ROLE="" "$H/editor/claude-divider.sh" right 200
[ "$(cat "$DIV")" = "60" ] && ok "with no editor, Alt . leaves the stored line alone" \
                           || bad "the stored line moved to $(cat "$DIV") with no editor to show it"
log_has 'resize-pane' && bad "the divider resized a pane with no editor anywhere" "$(cat "$TMUX_CALL_LOG")" \
                      || ok "and resizes nothing"

# --- 6. Alt . moves the line in every window, each clamped to its own width -------
# 200 wide: Claude 65% = 130, the border 1, the editor 69. 120 wide is too narrow
# for both floors, so Claude falls to its narrow floor and the editor keeps its 60
# (rounded inward to a step: Claude 45% = 54, editor 120-1-54 = 65). ONE tmux call for both.
: > "$TMUX_CALL_LOG"; printf '60' > "$DIV"
STUB_ED6=1 "$H/editor/claude-divider.sh" right 200
[ "$(cat "$DIV")" = "65" ] && ok "Alt . moves the stored line one step right" \
                           || bad "the stored line is $(cat "$DIV"), expected 65"
log_has 'resize-pane -t %4 -x 69 ; resize-pane -t %6 -x 65' \
  && ok "and resizes every window's editor, each clamped to its own width, in one call" \
  || bad "the editors were not resized as one call to 69 and 65" "$(cat "$TMUX_CALL_LOG")"

# --- 7. the stored line is clamped against the window the key was pressed in ------
# At 200 columns Claude may have at most 65% (the editor keeps 60), so a press at 65
# stays at 65 rather than storing a number this window cannot show.
: > "$TMUX_CALL_LOG"
"$H/editor/claude-divider.sh" right 200
[ "$(cat "$DIV")" = "65" ] && ok "a press past the clamp stores the clamp" \
                           || bad "the stored line went to $(cat "$DIV") past the editor's floor"

# --- 7b. a window too narrow for both floors still moves the line ------------------
# 149 columns cannot hold Claude's 110 and the editor's 60, so Claude's floor drops
# to 40 (30%). Pinning both bounds at the editor's 55% left Alt , and Alt . as
# silent no-ops on the user's own window: a press at 55 must reach 50.
: > "$TMUX_CALL_LOG"; printf '55' > "$DIV"
"$H/editor/claude-divider.sh" left 149
[ "$(cat "$DIV")" = "50" ] && ok "at 149 columns Alt , still moves the line (55 -> 50)" \
                           || bad "at 149 columns the stored line is $(cat "$DIV"), expected 50: the keys are pinned"
log_has 'display-message' && bad "a press that moved the line also claimed it was at its limit" "$(cat "$TMUX_CALL_LOG")" \
                          || ok "and a press that moves the line says nothing"
# At the narrow floor, a press says so instead of looking like a dead key.
: > "$TMUX_CALL_LOG"; printf '30' > "$DIV"
"$H/editor/claude-divider.sh" left 149
[ "$(cat "$DIV")" = "30" ] && log_has 'display-message' \
  && ok "a press at the limit stays there and says so" \
  || bad "a press at the limit was silent or moved the line to $(cat "$DIV")" "$(cat "$TMUX_CALL_LOG")"

# --- 8. an unknown action is an error, not a quiet apply --------------------------
"$H/editor/claude-divider.sh" wider >/dev/null 2>&1
[ "$?" -eq 2 ] && ok "an out-of-date caller saying 'wider' is refused, not quietly applied" \
               || bad "an unknown action did not fail"

# --- 9. a window with no editor gets its OWN, never another window's --------------
# THE POINT OF DECISION 30. %5's window has none; %3's has one. Opening from %5 must
# split %5, at the stored line, and must not go anywhere near %4.
: > "$TMUX_CALL_LOG"; : > "$NVIM_CALL_LOG"; printf '60' > "$DIV"
"$H/editor/claude-editor-open.sh" --origin %5 /tmp/fixture a.txt >/dev/null 2>&1
log_has 'split-window -h -t %5 -l 79 ' \
  && ok "a window with no editor gets one split off the origin, at the stored line (200: 79 columns)" \
  || bad "no editor was split off the origin at 79 columns" "$(cat "$TMUX_CALL_LOG")"
grep -F 'split-window' "$TMUX_CALL_LOG" | grep -qF "claude-editor-pane.sh /tmp/fixture /tmp/fixture/a.txt" \
  && ok "and its command carries the repo and the file, made absolute" \
  || bad "the new editor's command lost the repo or the file" "$(grep -F split-window "$TMUX_CALL_LOG")"
log_has 'select-pane -t %4' && bad "the open went to another window's editor" "$(cat "$TMUX_CALL_LOG")" \
                            || ok "and another window's editor is left alone"
log_has 'set -p -t %9 @claude-role editor ; set -p -t %9 @claude-edit-origin %5' \
  && ok "the new pane is marked an editor, with its way back, in one call inside the lock" \
  || bad "the new pane was not tagged by claude-open" "$(cat "$TMUX_CALL_LOG")"
[ -s "$NVIM_CALL_LOG" ] && bad "an RPC was sent to an editor that is only being built" "$(cat "$NVIM_CALL_LOG")" \
                        || ok "and no RPC is sent to an editor that is still starting"

# --- 10. a width that does not fit falls back to half the pane --------------------
: > "$TMUX_CALL_LOG"
STUB_SPLIT_L_FAILS=1 "$H/editor/claude-editor-open.sh" --origin %5 /tmp/fixture >/dev/null 2>&1
grep -F 'split-window' "$TMUX_CALL_LOG" | grep -vqF -- ' -l ' \
  && ok "when tmux refuses the stored width, the split is made without one" \
  || bad "a refused width left the window with no editor" "$(cat "$TMUX_CALL_LOG")"

# --- 11. a window WITH an editor: that one is used, and nothing is built ----------
: > "$TMUX_CALL_LOG"; : > "$NVIM_CALL_LOG"
"$H/editor/claude-editor-open.sh" --origin %3 /tmp/fixture a.txt >/dev/null 2>&1
log_has 'select-window -t %4' && log_has 'select-pane -t %4' \
  && ok "the window's own editor is focused, window first" \
  || bad "the window's editor was not focused" "$(cat "$TMUX_CALL_LOG")"
log_has 'split-window' && bad "a second editor was split off while the window had one" \
                       || ok "and no second editor is built"
grep -qF -- "--server /tmp/stub-4.sock --remote-expr v:lua.require('claude').open('/tmp/fixture', ['/tmp/fixture/a.txt'], '')" "$NVIM_CALL_LOG" \
  && ok "the file is sent to the socket that editor's pane records" \
  || bad "the RPC did not go to the window's own editor" "$(cat "$NVIM_CALL_LOG")"
log_has 'set -p -t %4 @claude-edit-origin %3' && ok "and the way back is recorded on the editor" \
                                             || bad "@claude-edit-origin was not set" "$(cat "$TMUX_CALL_LOG")"

# --- 12. plain Alt e on an existing editor sends no RPC ---------------------------
: > "$NVIM_CALL_LOG"
"$H/editor/claude-editor-open.sh" --origin %3 /tmp/fixture >/dev/null 2>&1
[ -s "$NVIM_CALL_LOG" ] && bad "a bare focus spent a process on an empty RPC" "$(cat "$NVIM_CALL_LOG")" \
                        || ok "focusing an editor with no files to open sends no RPC"

# --- 13. an open from inside the editor does not record the editor as its origin ---
: > "$TMUX_CALL_LOG"
"$H/editor/claude-editor-open.sh" --origin %4 /tmp/fixture >/dev/null 2>&1
log_has '@claude-edit-origin %4' && bad "the editor was recorded as its own way back" \
                                 || ok "the editor is never recorded as its own way back"

# --- 14. with nobody attached, nothing is built or focused -------------------------
: > "$TMUX_CALL_LOG"
STUB_NOCLIENT=1 "$H/editor/claude-editor-open.sh" --origin %5 /tmp/fixture >/dev/null 2>&1
log_has 'split-window' || log_has 'select-pane' \
  && bad "an editor was built or focused with no client attached" "$(cat "$TMUX_CALL_LOG")" \
  || ok "with no client attached, nothing is built"

# --- 15. Alt e in the editor goes back to the recorded pane -----------------------
: > "$TMUX_CALL_LOG"
STUB_ORIGIN=%3 "$H/editor/claude-editor-toggle.sh" %4 >/dev/null 2>&1
log_has 'select-pane -t %3' && ok "Alt e in the editor returns to the recorded pane" \
                            || bad "it did not go back" "$(cat "$TMUX_CALL_LOG")"
log_has 'split-window' && bad "Alt e in the editor built something" || ok "and builds nothing"

# --- 16. a recorded pane that is gone, or in another window, is not followed -------
: > "$TMUX_CALL_LOG"
STUB_ORIGIN=%99 "$H/editor/claude-editor-toggle.sh" %4 >/dev/null 2>&1
log_has 'select-pane -t %3' && ok "a vanished origin falls back to the window's first non-editor pane" \
                            || bad "a vanished origin left the keyboard in the editor" "$(cat "$TMUX_CALL_LOG")"
: > "$TMUX_CALL_LOG"
STUB_ORIGIN=%5 "$H/editor/claude-editor-toggle.sh" %4 >/dev/null 2>&1
log_has 'select-pane -t %5' && bad "Alt e followed an origin into another window" "$(cat "$TMUX_CALL_LOG")" \
                            || ok "an origin moved to another window is not followed"

# --- 17. Alt e anywhere else is this window's editor ------------------------------
: > "$TMUX_CALL_LOG"
"$H/editor/claude-editor-toggle.sh" %3 >/dev/null 2>&1
log_has 'select-pane -t %4' && ok "Alt e on a conversation focuses its window's editor" \
                            || bad "the window's editor was not focused" "$(cat "$TMUX_CALL_LOG")"
: > "$TMUX_CALL_LOG"
"$H/editor/claude-editor-toggle.sh" %1 >/dev/null 2>&1
log_has 'split-window -h -t %1 ' && ok "and on main, which is refused nothing, it builds one there" \
                                 || bad "Alt e on main built no editor" "$(cat "$TMUX_CALL_LOG")"

# --- 18. claude-editor-pane.sh: the socket, the pane options, the command ----------------
# STALE: the probe fails, so the file is a corpse and is removed rather than worked
# around. Without this a single crash costs that pane's socket name for good.
ESOCK="$HOME/.claude/status/edit-777-4.sock"
: > "$NVIM_CALL_LOG"; : > "$TMUX_CALL_LOG"; : > "$ESOCK"
PROBE_RC=2 TMUX_PANE=%4 "$H/editor/claude-editor-pane.sh" /tmp/fixture >/dev/null 2>&1
grep -qF "listen $ESOCK absent" "$NVIM_CALL_LOG" \
  && ok "the socket is named for the server and the pane, and a stale one is gone before the bind" \
  || bad "the editor did not bind edit-777-4.sock with the corpse cleared" "$(cat "$NVIM_CALL_LOG")"
log_has 'set -p -t %4 @claude-role editor' && ok "the editor pane says what it is" \
                                           || bad "the editor pane carries no role"
log_has "set -p -t %4 @claude-edit-sock $ESOCK" && ok "and records its socket on the pane" \
                                                || bad "@claude-edit-sock was not set" "$(cat "$TMUX_CALL_LOG")"
# Matched on the argv the stub logged, never on the script's text, whose comments
# name every one of these flags.
grep -qE -- "^--listen $ESOCK --cmd " "$NVIM_CALL_LOG" \
  && ok "the editor is an ordinary nvim that draws in its pane, not a headless server" \
  || bad "the editor was not started as --listen <sock> --cmd ..." "$(cat "$NVIM_CALL_LOG")"
grep -qF -- "--cmd lua require('claude').setup() " "$NVIM_CALL_LOG" \
  && ok "and setup() runs with --cmd, before the files are read" \
  || bad "setup() is not called with --cmd" "$(cat "$NVIM_CALL_LOG")"
grep -qE -- "^--listen .* \.$" "$NVIM_CALL_LOG" \
  && ok "with no files it opens the repo directory, the file explorer" \
  || bad "with no files the editor was not pointed at ." "$(cat "$NVIM_CALL_LOG")"

: > "$NVIM_CALL_LOG"
PROBE_RC=2 TMUX_PANE=%4 "$H/editor/claude-editor-pane.sh" /tmp/fixture /tmp/fixture/a.txt >/dev/null 2>&1
grep -qE -- "^--listen .* /tmp/fixture/a\.txt$" "$NVIM_CALL_LOG" && ! grep -qE -- " \.$" "$NVIM_CALL_LOG" \
  && ok "with files, the files and not the directory" \
  || bad "the files did not reach nvim's argument list" "$(cat "$NVIM_CALL_LOG")"

# LIVE: the probe answers, so something is behind it. NOT EVICTED -- sending :qa to a
# socket we have not verified is a stranger's editor away.
: > "$NVIM_CALL_LOG"; : > "$ESOCK"
PROBE_RC=0 TMUX_PANE=%4 "$H/editor/claude-editor-pane.sh" /tmp/fixture >/dev/null 2>&1
grep -qE -- "--listen $HOME/.claude/status/edit-777-4-[0-9]+\.sock" "$NVIM_CALL_LOG" \
  && ok "a socket someone is holding is left alone and a private name is taken" \
  || bad "the live socket was not stepped around" "$(cat "$NVIM_CALL_LOG")"
[ -e "$ESOCK" ] && ok "and the holder's socket is still there" \
                || bad "a live editor's socket was deleted out from under it"
rm -f "$ESOCK"

printf '\n\033[1mC. against a live nvim\033[0m\n'

# --- 19. package.preload survives the user's REAL nvim config ---------------------
# ~/.config/nvim is the user's own config and install.sh refuses to clobber it, so
# require('claude') is injected rather than found. THIS is the assertion that the
# injection works anyway -- with whatever that config does to the module system.
LSOCK="$TMP/live.sock"
REALHOME=$(dscl . -read "/Users/$(id -un)" NFSHomeDirectory 2>/dev/null | awk '{print $2}')
HOME="$REALHOME" CLAUDE_NVIM_LUA="$REPO/nvim/lua/claude/init.lua" \
  "$NVIM" --headless --listen "$LSOCK" \
  --cmd "lua package.preload['claude'] = loadfile(vim.env.CLAUDE_NVIM_LUA)" >/dev/null 2>&1 &
NVPID=$!
for i in 1 2 3 4 5 6 7 8 9 10; do [ -S "$LSOCK" ] && break; sleep 1; done
rx() { "$NVIM" --headless --server "$LSOCK" --remote-expr "$1" 2>/dev/null; }
pong=$(rx "v:lua.require('claude').ping()")
[ "$pong" = "pong" ] && ok "require('claude') answers with the user's own config loaded" \
                     || bad "the module is not reachable -- package.preload did not survive the config" "$pong"

# --- 20. two editors on one file: nvim's own swap handling is there ---------------
# Decision 30 leans on this rather than code of ours: since 0.10 nvim skips
# the swap prompt when the swapfile's owner is a RUNNING nvim. Asserted with the
# user's config loaded, because a config that cleared it would bring the prompt back
# in front of every second editor.
sw=$(rx "exists('#nvim.swapfile#SwapExists')")
[ "$sw" = "1" ] && ok "nvim's own SwapExists handler survives the user's config" \
                || bad "the nvim.swapfile autocmd is gone; a second editor on a file will prompt" "$sw"

# --- 21. open(): every file listed, the first on screen, the cwd the repo ----------
FIX="$TMP/fixture"; mkdir -p "$FIX/one" "$FIX/two"
# THE RESOLVED PATH IS WHAT THE EDITOR WILL REPORT BACK: mktemp -d hands out
# /var/folders/..., a symlink to /private/var/folders/..., and :cd stores the
# resolved form.
FIXR=$(cd "$FIX" && pwd -P)
for f in a b c; do printf 'x\n' > "$FIX/one/$f.txt"; done
printf 'y\n' > "$FIX/two/d.txt"
rx "v:lua.require('claude').open('$FIX/one', ['a.txt','b.txt','c.txt'], '')" >/dev/null
listed=$(rx "join(map(filter(getbufinfo(), {_,b -> b.listed && b.name =~ 'fixture'}), {_,b -> fnamemodify(b.name, ':t')}), ',')")
[ "$listed" = "a.txt,b.txt,c.txt" ] && ok "every marked file is a listed buffer, in the order it was marked" \
                                    || bad "buffers are '$listed', expected a.txt,b.txt,c.txt"
shown=$(rx "fnamemodify(bufname('%'), ':t')")
[ "$shown" = "a.txt" ] && ok "the first marked file is the one in the window" || bad "the window shows '$shown'"
cwd=$(rx "getcwd(-1, -1)")
[ "$cwd" = "$FIXR/one" ] && ok "the editor's cwd is the repo (resolved, symlinks and all)" || bad "cwd is '$cwd'"

# ONE EDITOR, ONE REPO: no tabpage per repo any more. Naming another repo moves the
# cwd and opens the file, in the same tabpage.
t1=$(rx "tabpagenr('$')")
rx "v:lua.require('claude').open('$FIX/two', ['d.txt'], '')" >/dev/null
t2=$(rx "tabpagenr('$')"); cwd=$(rx "getcwd(-1, -1)")
[ "$t1" = "$t2" ] && [ "$cwd" = "$FIXR/two" ] \
  && ok "another repo moves the cwd and makes no tabpage" \
  || bad "tabpages $t1 -> $t2, cwd '$cwd'"
kill "$NVPID" 2>/dev/null

# --- 22. setup(): a file changed on disk is reloaded when you come back ------------
# On a --clean server: nvim with no config does NOT reload on FocusGained (measured
# 2026-11-08 -- 'autoread' is on but nothing runs checktime), so this fails without
# setup(). The user's config is NOT loaded here on purpose: LazyVim has its own
# checktime on FocusGained, and with it loaded this check could not fail.
CSOCK="$TMP/clean.sock"
printf 'old\n' > "$FIX/one/r.txt"
CLAUDE_NVIM_LUA="$REPO/nvim/lua/claude/init.lua" "$NVIM" --clean --headless --listen "$CSOCK" \
  --cmd "lua package.preload['claude'] = loadfile(vim.env.CLAUDE_NVIM_LUA)" \
  --cmd "lua require('claude').setup()" "$FIX/one/r.txt" >/dev/null 2>&1 &
CPID=$!
for i in 1 2 3 4 5 6 7 8 9 10; do [ -S "$CSOCK" ] && break; sleep 1; done
crx() { "$NVIM" --headless --server "$CSOCK" --remote-expr "$1" 2>/dev/null; }
printf 'new\n' > "$FIX/one/r.txt"; touch -t 203001010000 "$FIX/one/r.txt"
crx "execute('doautocmd FocusGained')" >/dev/null
l=$(crx "getline(1)")
[ "$l" = "new" ] && ok "a file Claude rewrote is reloaded when the editor pane gains focus" \
                 || bad "the editor still shows '$l' after FocusGained"
kill "$CPID" 2>/dev/null

# --- 23. what --listen does with a socket file already there ---------------------
# A measurement of nvim, and the reason for claude-editor-pane.sh's probe. Re-measured
# 2026-11-08 on 0.12.6, and it has CHANGED since 2026-09-10: a STALE file (its nvim
# SIGKILLed) is now bound over without complaint, where it used to fail. A LIVE one
# still fails with `address already in use` -- and that is the case that matters,
# because an editor that cannot bind does not start. So the private name stays, and
# the stale removal is now belt and braces for an older nvim.
SSOCK="$TMP/stale.sock"
"$NVIM" -u NONE --headless --listen "$SSOCK" >/dev/null 2>&1 &
VPID=$!
for i in 1 2 3 4 5; do [ -S "$SSOCK" ] && break; sleep 1; done
"$NVIM" -u NONE --headless --listen "$SSOCK" -c qa >/dev/null 2>"$TMP/listen.err"
grep -q 'address already in use' "$TMP/listen.err" \
  && ok "--listen on a socket a live nvim holds fails with 'address already in use'" \
  || bad "a second nvim bound a live editor's socket" "$(cat "$TMP/listen.err")"
"$NVIM" --headless --server "$SSOCK" --remote-expr 1 >/dev/null 2>&1 \
  && ok "the probe answers 0 for a live socket" || bad "the probe said a live socket was dead"
kill -9 "$VPID" 2>/dev/null; wait "$VPID" 2>/dev/null; sleep 1
[ -S "$SSOCK" ] && ok "a killed editor leaves its socket file behind" \
                || bad "no stale socket to test with"
"$NVIM" --headless --server "$SSOCK" --remote-expr 1 >/dev/null 2>&1
[ "$?" -ne 0 ] && ok "and the probe tells it from a live one -- non-zero on a dead socket" \
               || bad "the probe said a dead socket was alive, so a live editor would be displaced"
rm -f "$SSOCK"

printf '\n\033[1mD. two windows, two editors, on a real server\033[0m\n'

# Everything above drives one script at a time. This drives the keys' own path: a
# real tmux server, real panes, real nvims, and the scripts run from INSIDE a pane so
# `$TMUX` points them at this server rather than the user's live one -- which is also
# exactly how they run in production.
#
# THE SAME $HOME AS PART B, and that is not laziness. A pane inherits the tmux
# SERVER'S environment, not the caller's, so the server is started by this script
# with the scratch HOME already exported -- every editor's socket lands under it.
for d in r1 r2; do
    mkdir -p "$TMP/$d"
    ( cd "$TMP/$d" && git init -q . && git commit -q --allow-empty -m init ) >/dev/null 2>&1
    printf '%s a\n' "$d" > "$TMP/$d/a.txt"; printf '%s b\n' "$d" > "$TMP/$d/b.txt"
done

"$TM" -L "$SOCK2" -f /dev/null new-session -d -s c -n main -x 200 -y 50
# A REAL CLIENT, because claude-editor-open.sh refuses to build a pane nobody is looking at
# -- and because that refusal is itself worth exercising rather than stubbing out.
( /usr/bin/expect -f "$REPO/tests/attach-client.exp" "$TM" "$SOCK2" c 120 50 200 >/dev/null 2>&1 & )
for i in 1 2 3 4 5 6 7 8 9 10; do
    [ -n "$("$TM" -L "$SOCK2" list-clients -F '#{client_tty}' 2>/dev/null)" ] && break
    sleep 1
done
[ -n "$("$TM" -L "$SOCK2" list-clients -F '#{client_tty}' 2>/dev/null)" ] \
  && ok "a client is attached (without one, every creation path below refuses by design)" \
  || bad "no client attached -- the rest of this section proves nothing"
"$TM" -L "$SOCK2" new-window -n w1 -c "$TMP/r1"
"$TM" -L "$SOCK2" new-window -n w2 -c "$TMP/r2"
C1=$("$TM" -L "$SOCK2" display -p -t w1 '#{pane_id}')
C2=$("$TM" -L "$SOCK2" display -p -t w2 '#{pane_id}')
W1=$("$TM" -L "$SOCK2" display -p -t w1 '#{window_id}')
W2=$("$TM" -L "$SOCK2" display -p -t w2 '#{window_id}')
OPEN="$REPO/claude/hooks/editor/claude-editor-open.sh"
in_pane() { "$TM" -L "$SOCK2" send-keys -t "$1" "$2" Enter; }
# The editor pane of a window, by role.
ed_of() { "$TM" -L "$SOCK2" list-panes -t "$1" -F '#{pane_id} #{@claude-role}' 2>/dev/null | awk '$2=="editor"{print $1; exit}'; }
eds_in() { "$TM" -L "$SOCK2" list-panes -t "$1" -F '#{@claude-role}' 2>/dev/null | grep -c '^editor$'; }
wait_ed() {   # <window> -> the pane id, once its nvim answers
    local i=0 e s
    while [ "$i" -lt 20 ]; do
        e=$(ed_of "$1")
        if [ -n "$e" ]; then
            s=$("$TM" -L "$SOCK2" display -p -t "$e" '#{@claude-edit-sock}')
            [ -n "$s" ] && "$NVIM" --headless --server "$s" --remote-expr 1 >/dev/null 2>&1 && { printf '%s' "$e"; return 0; }
        fi
        i=$((i+1)); sleep 1
    done
    return 1
}
erx() {   # <pane> <expr>
    local s; s=$("$TM" -L "$SOCK2" display -p -t "$1" '#{@claude-edit-sock}')
    "$NVIM" --headless --server "$s" --remote-expr "$2" 2>/dev/null
}
# The editor answers before it has finished reading its arguments, so wait until it
# shows what it was asked to.
wait_shown() {   # <pane> <name>
    local i=0
    while [ "$i" -lt 10 ]; do
        [ "$(erx "$1" "fnamemodify(bufname('%'), ':t')")" = "$2" ] && return 0
        i=$((i+1)); sleep 1
    done
    return 1
}

# --- 24. the first open in a window builds that window's editor, beside it --------
in_pane "$C1" "'$OPEN' --origin $C1 '$TMP/r1' a.txt"
E1=$(wait_ed "$W1") \
  && ok "the first open in a window builds its editor" \
  || bad "no editor appeared in the first window" "$("$TM" -L "$SOCK2" list-panes -a -F '#{window_name} #{pane_id} [#{@claude-role}]')"
lft=$("$TM" -L "$SOCK2" display -p -t "${E1:-%0}" '#{pane_left}')
[ "${lft:-0}" -gt 0 ] && ok "on the right of the conversation, in the same window" \
                      || bad "the editor is not to the right of the conversation (left=$lft)"
wait_shown "${E1:-%0}" a.txt && ok "and the file asked for is on screen" \
                             || bad "the first editor shows '$(erx "${E1:-%0}" "bufname('%')")'"

# --- 25. the second window gets its own, and the two do not mix --------------------
in_pane "$C2" "'$OPEN' --origin $C2 '$TMP/r2' b.txt"
E2=$(wait_ed "$W2") \
  && ok "an open in another window builds that window's own editor" \
  || bad "no editor appeared in the second window"
[ -n "${E1:-}" ] && [ -n "${E2:-}" ] && [ "$E1" != "$E2" ] \
  && [ "$(erx "$E1" "getcwd()")" != "$(erx "$E2" "getcwd()")" ] \
  && ok "two windows, two nvims, each in its own repo" \
  || bad "the two windows share an editor or a cwd ($E1 / $E2)"
wait_shown "${E2:-%0}" b.txt
has_b=$(erx "${E1:-%0}" "len(filter(getbufinfo({'buflisted':1}), {_,b -> b.name =~ 'r2/b.txt'}))")
[ "$has_b" = "0" ] && ok "the second window's file did not land in the first window's editor" \
                   || bad "the first editor holds the second window's file"

# --- 26. a second open in the first window reuses its editor over RPC --------------
in_pane "$C1" "'$OPEN' --origin $C1 '$TMP/r1' b.txt"
wait_shown "${E1:-%0}" b.txt && ok "a second open sends the file to the window's existing editor" \
                             || bad "the first editor shows '$(erx "${E1:-%0}" "fnamemodify(bufname('%'), ':t')")', expected b.txt"
[ "$(eds_in "$W1")" -eq 1 ] && ok "and builds no second editor in that window" \
                            || bad "the first window has $(eds_in "$W1") editors"

# --- 27. Alt e back and forth -----------------------------------------------------
# The script runs from C1's shell with the editor's pane id, as run-shell would pass
# it from the editor.
act() { "$TM" -L "$SOCK2" display -p -t "$1" '#{pane_id}'; }
in_pane "$C1" "'$REPO/claude/hooks/editor/claude-editor-toggle.sh' ${E1:-%0}"
i=0; while [ "$i" -lt 10 ] && [ "$(act "$W1")" != "$C1" ]; do sleep 0.5; i=$((i+1)); done
[ "$(act "$W1")" = "$C1" ] && ok "Alt e in the editor puts the keyboard back on the conversation" \
                          || bad "the active pane is $(act "$W1"), expected $C1"
in_pane "$C1" "'$REPO/claude/hooks/editor/claude-editor-toggle.sh' $C1"
i=0; while [ "$i" -lt 10 ] && [ "$(act "$W1")" != "${E1:-}" ]; do sleep 0.5; i=$((i+1)); done
[ "$(act "$W1")" = "${E1:-}" ] && ok "and Alt e on the conversation goes to its editor" \
                              || bad "the active pane is $(act "$W1"), expected $E1"

# --- 28. the divider resizes both windows' editors --------------------------------
printf '60' > "$HOME/.claude/status/divider"
in_pane "$C1" "'$REPO/claude/hooks/editor/claude-divider.sh' right 200"
i=0; while [ "$i" -lt 10 ] && [ "$(cat "$HOME/.claude/status/divider")" != 65 ]; do sleep 0.5; i=$((i+1)); done
sleep 0.5
w1=$("$TM" -L "$SOCK2" display -p -t "${E1:-%0}" '#{pane_width}')
w2=$("$TM" -L "$SOCK2" display -p -t "${E2:-%0}" '#{pane_width}')
[ "$w1" = 69 ] && [ "$w2" = 69 ] && ok "Alt . sets every window's editor to the new line (69 of 200)" \
                                 || bad "editor widths are $w1 and $w2, expected 69 and 69"

# --- 29. the editor dies with its window -----------------------------------------
S2=$("$TM" -L "$SOCK2" display -p -t "${E2:-%0}" '#{@claude-edit-sock}')
"$TM" -L "$SOCK2" kill-window -t "$W2"
i=0; while [ "$i" -lt 10 ] && "$NVIM" --headless --server "$S2" --remote-expr 1 >/dev/null 2>&1; do sleep 1; i=$((i+1)); done
"$NVIM" --headless --server "$S2" --remote-expr 1 >/dev/null 2>&1 \
  && bad "the second window's nvim is still answering after its window closed" \
  || ok "closing a window ends its editor"
[ -n "$(erx "${E1:-%0}" 1)" ] && ok "and the other window's editor is untouched" \
                              || bad "closing one window took the other window's editor with it"

printf '\n%d passed, %d failed\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
