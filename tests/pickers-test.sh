#!/opt/homebrew/bin/bash
# The pickers. Drives the real fzf in a real pane on a scratch tmux server
# and reads the screen back, because a picker's wiring -- the reload binding, the
# preview command, what Enter carries -- cannot be checked by reading the source.
#
# It cannot use display-popup: that needs an attached client, and one cannot be
# attached from a non-interactive session. A pane has a tty and fzf does not care
# which it is, so the picker logic is driven here and the POPUP GEOMETRY is the one
# thing left for MANUAL-TEST.md.
#
# The fixture's project directory name deliberately STARTS WITH A DASH, because
# that is how Claude Code encodes a cwd on this machine and it broke two commands.

set -u
cd "$(dirname "$0")/.." || exit 1
REPO=$(pwd)
TM=/opt/homebrew/bin/tmux
BASH5=/opt/homebrew/bin/bash
SOCK="cockpit-pickers-$$"
PASS=0; FAIL=0
ok()  { PASS=$((PASS+1)); printf '  \033[32mok\033[0m   %s\n' "$1"; }
bad() { FAIL=$((FAIL+1)); printf '  \033[31mFAIL\033[0m %s\n' "$1"; [ $# -gt 1 ] && printf '       %s\n' "$2"; }

TMP=$(mktemp -d)
# A tmux socket FILE outlives the server it belonged to -- kill-server does not
# unlink it, so a rig without this line leaves one per run in /tmp/tmux-$UID forever.
cleanup() {
    "$TM" -L "$SOCK" kill-server 2>/dev/null
    [ -n "${MS:-}" ] && "$TM" -L "$MS" kill-server 2>/dev/null && rm -f "${TMUX_TMPDIR:-/tmp}/tmux-$(id -u)/$MS"
    [ -n "${WS:-}" ] && wtm kill-server 2>/dev/null
    rm -f "${TMUX_TMPDIR:-/tmp}/tmux-$(id -u)/$SOCK"
    rm -rf "$TMP"
}
trap cleanup EXIT

# --- a fixture world --------------------------------------------------------------
ROOT="$TMP/repos"; mkdir -p "$ROOT/alpha" "$ROOT/beta"
for r in alpha beta; do ( cd "$ROOT/$r" && git init -q . && git commit -q --allow-empty -m init ); done
# a worktree under alpha, whose .git is a FILE
( cd "$ROOT/alpha" && git worktree add -q -b wt ".claude/worktrees/wt" >/dev/null 2>&1 ) || true

# A SCRATCH HOME, from here on -- after the commits above, which need the real
# ~/.gitconfig for an identity. The launcher reads LIVE rows out of
# ~/.claude/status, and the scratch server's only pane is %0, which on the real
# server is usually a Claude pane. With the real HOME the rig's own pane was listed
# as a live instance, sorted first, and its preview was a capture of the rig's own
# fzf -- so "the preview is blank" failed whenever a real Claude sat in %0, and
# passed otherwise. It also rewrote the real .resume-titles with fixture entries.
export HOME="$TMP/home"; mkdir -p "$HOME/.claude/status"

PROJ="$TMP/projects"; mkdir -p "$PROJ"
enc() { printf '%s' "${1//[^A-Za-z0-9]/-}"; }
mk_conv() {   # <cwd> <session-id> <first user message>
    local d="$PROJ/$(enc "$1")"; mkdir -p "$d"
    printf '%s\n' "{\"type\":\"user\",\"message\":{\"content\":\"$3\"}}" > "$d/$2.jsonl"
}
mk_conv "$ROOT/alpha" 11111111-1111-1111-1111-111111111111 "alpha first conversation"
mk_conv "$ROOT/alpha" 22222222-2222-2222-2222-222222222222 "alpha second conversation"
mk_conv "$ROOT/alpha/.claude/worktrees/wt" 33333333-3333-3333-3333-333333333333 "worktree conversation"
mk_conv "$ROOT/beta"  44444444-4444-4444-4444-444444444444 "beta conversation"

export CLAUDE_REPO_ROOTS="$ROOT"
export CLAUDE_PROJECTS_DIR="$PROJ"

# THE FIXTURE'S DIRECTORY NAMES START WITH A DASH, which is the point.
first=$(ls "$PROJ" | head -1)
case "$first" in -*) ok "fixture project dirs start with a dash, like the real ones" ;;
                  *) bad "fixture is not reproducing the real encoding: $first" ;; esac

# --- 1. repos: worktrees carry an owner, and never a NEW row ----------------------
repos=$("$BASH5" "$REPO/claude/hooks/pickers/claude-repos.sh")
n_wt=$(printf '%s\n' "$repos" | awk -F'\t' '$3 != ""' | wc -l | tr -d ' ')
[ "$n_wt" -eq 1 ] && ok "the worktree is found, with its owner in column three" \
                  || bad "expected 1 worktree row, got $n_wt" "$repos"

# THE DASHBOARD'S ROWS, which are the only ones that still carry RESUME -- Alt s
# lists NEW alone (section 1b). Sections 2-4 read these.
rows=$(CLAUDE_LAUNCHER_STARTUP=1 "$BASH5" "$REPO/claude/hooks/pickers/claude-launcher.sh" --rows 2>/dev/null)
printf '%s\n' "$rows" | grep -q '^new.*wt$' \
  && bad "a worktree offered a NEW row" \
  || ok "a worktree contributes no NEW row"

# --- 1b. Alt s: NEW rows and nothing else ------------------------------------------
# The fixture has conversations in both repos, so a RESUME row would be here if the
# new-only path were not taken. The worktree guard is checked again because this
# path reads claude-repos.sh on its own.
alt_s=$("$BASH5" "$REPO/claude/hooks/pickers/claude-launcher.sh" --rows 2>/dev/null)
kinds=$(printf '%s\n' "$alt_s" | awk -F'\t' '{print $1}' | sort | uniq -c | tr -s ' ' | tr '\n' ';')
[ "$kinds" = " 2 new;" ] && ok "Alt s lists the two repos as NEW and nothing else" \
                         || bad "Alt s rows are not NEW-only: [$kinds]" "$alt_s"

# --- 2. RESUME groups by family ----------------------------------------------------
# alpha's family is alpha PLUS its worktree: one row, counting three conversations.
fam=$(printf '%s\n' "$rows" | awk -F'\t' '$1=="family"' | grep -c "$ROOT/alpha")
[ "$fam" -eq 1 ] && ok "one RESUME row per repo family" || bad "expected 1 alpha family row, got $fam"
cnt=$(printf '%s\n' "$rows" | awk -F'\t' '$1=="family" && $2=="'"$ROOT"'/alpha"{print $3}' | grep -oE '[0-9]+' | head -1)
[ "${cnt:-0}" -eq 3 ] && ok "the family count includes the worktree's conversations ($cnt)" \
                      || bad "family count is ${cnt:-0}, expected 3"

# --- 3. the drill reaches the worktree ---------------------------------------------
# This is the case that read as a LOST CONVERSATION on the Windows machine: Claude
# Code keys sessions by cwd, so a worktree's live in their own directory and
# `claude --resume` from the main repo never lists them.
drill=$(CLAUDE_LAUNCHER_STARTUP=1 CLAUDE_LAUNCHER_DRILL="$ROOT/alpha" "$BASH5" "$REPO/claude/hooks/pickers/claude-launcher.sh" --rows 2>/dev/null)
printf '%s\n' "$drill" | grep -q '33333333-3333-3333-3333-333333333333' \
  && ok "the drill lists the worktree's conversation" \
  || bad "the worktree conversation is unreachable" "$drill"
printf '%s\n' "$drill" | grep -q '^back' && ok "the drill offers a way back up" || bad "no back row in the drill"
printf '%s\n' "$drill" | grep -q '^new' && bad "the drill offered a NEW row" || ok "the drill offers nothing to start"

# --- 4. titles are read, and the dash guard is what allows it ----------------------
# A family row is labelled by the family's NEWEST conversation, whichever checkout
# that belongs to -- so alpha's row reads "worktree conversation" here. Assert that
# every family row carries SOME title from the fixture rather than naming one.
n_titled=$(printf '%s\n' "$rows" | awk -F'\t' '$1=="family"' | grep -c 'conversation$')
[ "$n_titled" -eq 2 ] && ok "both family rows carry a conversation title" \
  || bad "only $n_titled of 2 family rows are titled -- the ls/grep dash guard is the usual cause" "$rows"

# --- 5. the picker actually draws, driven through a real fzf ----------------------
"$TM" -L "$SOCK" new-session -d -s p -x 200 -y 50 -c "$TMP"
"$TM" -L "$SOCK" send-keys -t p "export CLAUDE_REPO_ROOTS='$ROOT' CLAUDE_PROJECTS_DIR='$PROJ'; $BASH5 '$REPO/claude/hooks/pickers/claude-launcher.sh' > $TMP/sel.out 2>$TMP/sel.err" Enter
sleep 3
screen=$("$TM" -L "$SOCK" capture-pane -p -t p)
printf '%s' "$screen" | grep -q 'claude >' && ok "the launcher draws its prompt" \
                                           || bad "the launcher did not draw" "$(printf '%s' "$screen" | tail -5)"
printf '%s' "$screen" | grep -qE 'RESUME|LIVE' && bad "Alt s drew a RESUME or LIVE row" || ok "Alt s draws no RESUME or LIVE row"
printf '%s' "$screen" | grep -q 'NEW' && ok "NEW rows are on screen" || bad "no NEW rows on screen"
# The preview runs in fzf's own shell -- this is what --with-shell exists for.
printf '%s' "$screen" | grep -qE 'On branch|No commits|## ' && ok "the preview rendered (git status)" \
                                                            || bad "the preview is blank -- check --with-shell"

# --- 5b. vim modes (claude-theme.sh) -----------------------------------------------
# The witnesses are the prompt line and the PREVIEW, read off the pane's grid. Not
# the pointer: fzf 0.66 draws its gutter with the same '▌' the theme uses for one,
# so every row carries it. The preview of a NEW row opens "<name>  <path>", and the
# rows are alpha then beta.
#
# ESC AND THE NEXT KEY GO IN SEPARATE send-keys CALLS. Sent together they arrive as
# one ESC-prefixed sequence, which is Alt-j and not Esc then j.
prompt_line() { "$TM" -L "$SOCK" capture-pane -p -t p | grep -m1 -E 'claude [>/]'; }
pointed()     { "$TM" -L "$SOCK" capture-pane -p -t p | grep -m1 -oE '│ (alpha|beta)  '; }
keys()        { "$TM" -L "$SOCK" send-keys -t p "$@"; sleep 0.6; }
keys x z
case "$(prompt_line)" in *'claude > '[[:alnum:]]*) bad "normal mode typed into the query" "$(prompt_line)" ;;
                         *'claude > '*) ok "normal mode: letters do not type into the query" ;;
                         *) bad "the picker did not open in normal mode" "$(prompt_line)" ;; esac
keys j
case "$(pointed)" in *beta*) ok "j moves the cursor down" ;; *) bad "j did not move down" "$(pointed)" ;; esac
keys k
case "$(pointed)" in *alpha*) ok "k moves it back up" ;; *) bad "k did not move up" "$(pointed)" ;; esac
keys i b e t
case "$(prompt_line)" in *'claude / bet'*) ok "i enters insert mode, and keys filter" ;;
                         *) bad "insert mode did not filter" "$(prompt_line)" ;; esac
"$TM" -L "$SOCK" capture-pane -p -t p | grep -q 'NEW.*alpha' \
  && bad "the filter left alpha on screen" || ok "the filter hides the rows it excludes"
keys Escape; keys j
case "$(prompt_line)" in *'claude > bet '*) ok "Esc returns to normal mode and keeps the filter" ;;
                         *) bad "Esc from insert mode did not return to normal" "[$(prompt_line)]" ;; esac

# Esc in normal mode closes.
"$TM" -L "$SOCK" send-keys -t p Escape; sleep 2
err=$(cat "$TMP/sel.err" 2>/dev/null | head -3)
[ -z "$err" ] && ok "the picker ran with no errors on stderr" || bad "stderr from the picker" "$err"

# --- 6. every root-table key in tmux.conf carries a hint for Alt / -----------------
# The menu has no table of its own: its rows are tmux.conf's -N notes. So a binding
# added without a note is a key the menu never shows. Read from the FILE, because
# list-keys -T root also holds tmux's default mouse bindings.
unnoted=$(grep -E '^bind ' "$REPO/tmux/tmux.conf" | grep -E ' -n ' | grep -vE ' -N "[A-Z]+: ' || true)
[ -z "$unnoted" ] && ok "every root-table binding in tmux.conf carries a GROUP: note" \
                  || bad "a root-table binding has no GROUP: note, so Alt / does not list it" "$unnoted"

# --- 6b. the menu lists every noted key, from the running server -------------------
# A server loaded with this repo's tmux.conf. The count to match comes from the file,
# so a parse that drops the prefix table (or anything else) comes up short.
MS="cockpit-menu-$$"
mtm() { "$TM" -L "$MS" "$@"; }
mtm -f "$REPO/tmux/tmux.conf" new-session -d -s m -x 160 -y 40 -c "$TMP"
want=$(grep -cE '^bind .*-N "[A-Z]+: ' "$REPO/tmux/tmux.conf")
msock=$(mtm display -p '#{socket_path}')
mrows=$(TMUX="$msock,1,0" "$BASH5" "$REPO/claude/hooks/pickers/claude-menu.sh" --rows)
got=$(printf '%s' "$mrows" | grep -c .)
[ "$want" -gt 0 ] && [ "$got" -eq "$want" ] \
  && ok "Alt / lists all $want noted keys, root and prefix tables both" \
  || bad "Alt / listed $got rows; tmux.conf notes $want keys" "$mrows"
printf '%s\n' "$mrows" | grep -qE $'\tNAVIGATION +Alt Space ; +back to the previous pane$' \
  && ok "a prefix row is named the way it is pressed (Alt Space ;)" \
  || bad "the prefix row for ; is missing or mislabelled" "$mrows"

# --- 6c. Enter presses the key: a real client, a real popup, a replayed key -------
# The witness is tmux's own state after the popup has gone, not anything the menu
# drew. z is a prefix key (two keys replayed); ; is the one a bare tmux command
# string would swallow as a separator, so it checks the quoting.
mtm split-window -h -t m
mtm bind -n M-/ display-popup -E -w 70% -h 70% -e "PATH=/usr/bin:/bin:/usr/sbin:/sbin" \
    "$BASH5 $REPO/claude/hooks/pickers/claude-menu.sh"
mpress() { /usr/bin/expect -f "$REPO/tests/press-keys.exp" "$TM" "$MS" m 40 160 "$@" >/dev/null 2>&1; }
mpress 1 alt-slash 2 i 0 'zoom this' 1 enter 2
[ "$(mtm display -p -t m '#{window_zoomed_flag}')" = 1 ] \
  && ok "Enter on 'zoom this pane' zoomed the window (Alt Space z, replayed)" \
  || bad "Enter on 'zoom this pane' did not zoom the window"
mtm resize-pane -Z -t m
before=$(mtm display -p -t m '#{pane_id}')
mpress 1 alt-slash 2 i 0 'previous pane' 1 enter 2
after=$(mtm display -p -t m '#{pane_id}')
[ -n "$before" ] && [ "$after" != "$before" ] \
  && ok "Enter on 'back to the previous pane' moved focus (Alt Space ; survives quoting)" \
  || bad "Enter on 'back to the previous pane' left focus on $after"
mtm kill-server 2>/dev/null
rm -f "${TMUX_TMPDIR:-/tmp}/tmux-$(id -u)/$MS"

# --- 7. both choosers exit after acting, and neither loops on success -------------
# ANCHORED ON THE fzf --bind LINE, not on the string anywhere in the file. Both
# scripts explain alt-a:abort in a comment, so a bare grep for it matched the PROSE
# and stayed green with the binding deleted. The binding is built by
# ct_fzf_close_bind (claude-theme.sh), which ignores the key while it is still the
# repeat of the press that opened the picker -- section 8 drives that for real.
for fk in pickers/claude-switcher.sh:alt-a pickers/claude-launcher.sh:alt-s review/claude-diff-picker.sh:alt-d artifacts/claude-artifact-picker.sh:alt-v artifacts/claude-artifact-picker.sh:alt-V; do
    f="${fk%%:*}"; k="${fk#*:}"
    grep -qF -- "--bind \"\$(ct_fzf_close_bind $k)\"" "$REPO/claude/hooks/$f" \
      && ok "$f carries its own close-again binding for $k (a popup is modal)" \
      || bad "$f has no $k close binding -- a second press cannot close it"
done
# Anchored on the code, not the words: both also appear in the script's comments.
grep -qF -- '--bind "start:reload($rows_cmd --switcher)"' "$REPO/claude/hooks/pickers/claude-switcher.sh" \
  && grep -qF -- '"$rows_cmd" --switcher --no-scrape' "$REPO/claude/hooks/pickers/claude-switcher.sh" \
  && ok "the switcher pairs a scrape-free first draw with start:reload" \
  || bad "the switcher's two-phase draw is broken"

# --- 8. a held Alt s does not close the picker it just opened ---------------------
# One of two causes of "Alt s flashes open but then closes" (2026-09-26); the other
# is the PATH below. A key held a beat too long auto-repeats, and the repeat lands in the popup the first press opened -- a
# bare alt-s:abort took it as "press again to close". A delay of 0 sends the second
# Alt s straight behind the first, which is the repeat at its most hostile: it is
# waiting in the pty before fzf has even started.
#
# THE WITNESS IS WHERE TYPED TEXT LANDS, NOT WHAT THE PICKER DREW. Keys typed after
# the presses go into fzf while the popup is up and into the pane's shell once it is
# gone, and capture-pane reads the pane. Matching "claude > qqz" in the client's log
# looked like the obvious check and could not pass: fzf redraws only what changed,
# so the query never appears on the same line as the prompt.
#
# DELAYS ARE WHOLE SECONDS. press-keys.exp hands them to `expect -timeout`, which
# rejects 0.25 with an error that kills the client -- and a dead client takes its
# popup with it, which reads exactly like the bug. Every sub-second schedule tried
# while chasing this was measuring that instead.
#
# THE POPUP GETS THE LIVE SERVER'S PATH, NOT THIS SHELL'S. iTerm starts the real
# server with no login shell, so its PATH has no /opt/homebrew/bin -- and a popup
# built from this rig's PATH found fzf regardless, which is how "fzf: command not
# found" shipped with this whole section green. claude-lib.sh puts brew back.
"$TM" -L "$SOCK" bind -n M-s display-popup -E -w 70% -h 70% \
    -e "PATH=/usr/bin:/bin:/usr/sbin:/sbin" \
    -e "CLAUDE_REPO_ROOTS=$ROOT" -e "CLAUDE_PROJECTS_DIR=$PROJ" \
    "$BASH5 $REPO/claude/hooks/pickers/claude-launcher.sh"
LOG="$TMP/press.log"
press() {   # <key-schedule...> -> $LOG; the pane's input line is cleared first
    "$TM" -L "$SOCK" send-keys -t p C-u; sleep 0.3
    rm -f "$LOG"
    CLAUDE_PRESS_LOG="$LOG" /usr/bin/expect -f "$REPO/tests/press-keys.exp" \
        "$TM" "$SOCK" p 50 200 "$@" >/dev/null 2>&1
}
drew()   { sed -e 's/\x1b\[[0-9;?]*[a-zA-Z]//g' "$LOG" 2>/dev/null | tr -d '\r' | grep -ac 'claude >'; }
landed() { "$TM" -L "$SOCK" capture-pane -p -t p | grep -c qqz; }
press 2 alt-s 0 alt-s 3 qqz 1 esc
[ "$(drew)" -ge 1 ] && [ "$(landed)" -eq 0 ] \
  && ok "a repeated Alt s is ignored -- the picker is still up to type into" \
  || bad "the repeat of the opening Alt s closed the picker (drew $(drew), typed text in the pane $(landed))"
# And the guard must not have eaten the toggle: a real second press, well after the
# first, still closes it. The drew check keeps "it never opened" from passing here.
press 2 alt-s 2 alt-s 2 qqz
[ "$(drew)" -ge 1 ] && [ "$(landed)" -ge 1 ] \
  && ok "a deliberate second Alt s still closes it" \
  || bad "the second press did not close the picker (drew $(drew), typed text in the pane $(landed))"

# --- 9. the profile command: what a window opens onto ----------------------------
# The script names no socket, so its scratch server comes from TMUX_TMPDIR. `env -u TMUX`
# IS WHAT KEEPS THIS OFF THE LIVE SERVER when the suite runs inside tmux: with $TMUX set,
# every call below would talk to the real cockpit. The bare PATH is iTerm's.
WS="$TMP/ws"; mkdir -p "$WS"
wtm() { env -u TMUX -u TMUX_PANE TMUX_TMPDIR="$WS" "$TM" "$@"; }
win_open() {   # <script>: a pty running it, as iTerm would; holds until killed
    env -u TMUX -u TMUX_PANE TMUX_TMPDIR="$WS" PATH=/usr/bin:/bin:/usr/sbin:/sbin SHELL=/bin/zsh \
        TERM=xterm-256color /usr/bin/expect -c \
        "set timeout 120; set stty_init {rows 50 columns 200}; spawn -noecho $1; expect timeout" \
        >/dev/null 2>&1 &
    CLIENT=$!
    sleep 4
}
win_close() { kill "$CLIENT" 2>/dev/null; wait "$CLIENT" 2>/dev/null; sleep 1; }
win_cap()   { wtm capture-pane -p -t "$1"; }
pane_args() { /bin/ps -o command= -p "$(wtm display -p -t "$1" '#{pane_pid}')"; }
WIN="$REPO/iterm/cockpit-window.sh"

win_open "$WIN"
PANE0=$(wtm list-panes -t '=claude:' -F '#{pane_id}' | head -1)
screen=$(win_cap "$PANE0")
case "$screen" in *'Esc drops to a shell'*RESUME*|*RESUME*'Esc drops to a shell'*)
    ok "a window with no server opens on the dashboard, RESUME rows and all" ;;
    *) bad "a fresh session did not open on the dashboard" "$(printf '%s' "$screen" | head -5)" ;; esac
[ "$(wtm display -p -t "$PANE0" '#{window_name}')" = main ] \
  && ok "the window is called main" || bad "the window is not called main"

# The dashboard's mode must stop at its own pane, or Alt s becomes the dashboard.
wtm new-window -d -t '=claude:' "printenv CLAUDE_LAUNCHER_STARTUP > '$TMP/leak'"; sleep 1
[ -e "$TMP/leak" ] && [ ! -s "$TMP/leak" ] \
  && ok "a later window does not inherit the dashboard's mode" \
  || bad "the dashboard's mode leaked into a later window: [$(cat "$TMP/leak" 2>/dev/null)]"

# All the way through: family -> drill -> conversation -> a window running --resume.
wtm send-keys -t "$PANE0" Enter; sleep 2
wtm send-keys -t "$PANE0" j; sleep 1
wtm send-keys -t "$PANE0" Enter; sleep 3
active=$(wtm display -p -t '=claude:' '#{pane_id}')
screen=$(win_cap "$active")
if [ "$active" != "$PANE0" ] && printf '%s' "$screen" | grep -qE 'claude --resume [0-9a-f-]{36}'; then
    ok "a RESUME row opens a new window running claude --resume"
else
    bad "the dashboard did not open a resume window (active $active)" "$(printf '%s' "$screen" | head -5)"
fi
wtm kill-window -t "$active" 2>/dev/null; sleep 1

# Esc: a login shell in the same pane, not a closed session. TWO, because the resume
# above left the loop in that repo's drill: the first goes up a level, the second closes.
wtm select-pane -t "$PANE0" 2>/dev/null
wtm send-keys -t "$PANE0" Escape; sleep 2
wtm send-keys -t "$PANE0" Escape; sleep 2
case "$(pane_args "$PANE0")" in
    -*zsh*) ok "Esc on the dashboard leaves a login shell, so ~/.zprofile runs" ;;
    *) bad "Esc on the dashboard did not leave a login shell" "[$(pane_args "$PANE0")]" ;; esac

# Closing the window and reopening it attaches, and must not boot a second dashboard.
pid_before=$(wtm display -p -t "$PANE0" '#{pane_pid}')
win_close
[ "$(wtm display -p -t '=claude:' '#{session_attached}')" = 0 ] \
  && ok "closing the window leaves the session running, with nobody attached" \
  || bad "the session did not survive its window closing"
win_open "$WIN"
if [ "$(wtm display -p -t '=claude:' '#{session_attached}')" = 1 ] \
   && [ "$(wtm display -p -t "$PANE0" '#{pane_pid}')" = "$pid_before" ] \
   && [ "$(wtm display -p -t '=claude:' '#{session_windows}')" = 1 ]; then
    ok "reopening attaches the same session, with no second dashboard"
else
    bad "reopening did not attach the same session"
fi
# `exit` at that shell closes it. An earlier build left a wrapper waiting underneath
# the shell, which then opened a second one.
wtm send-keys -t "$PANE0" exit Enter; sleep 2
[ -z "$(wtm list-sessions -F '#S' 2>/dev/null)" ] \
  && ok "typing exit at that shell ends the session" \
  || bad "typing exit at the dashboard's shell did not end the session"
win_close; wtm kill-server 2>/dev/null; sleep 1

# A launcher that cannot start must not take the session with it: this is the profile
# command, so every new window would die the same way.
mkdir -p "$TMP/nolauncher/iterm"; cp "$WIN" "$TMP/nolauncher/iterm/"
win_open "$TMP/nolauncher/iterm/cockpit-window.sh"
case "$(wtm list-sessions -F '#S' 2>/dev/null)/$(pane_args '=claude:' 2>/dev/null)" in
    claude/-*zsh*) ok "with no launcher to run, the window is still a shell" ;;
    *) bad "a launcher that could not start took the session with it" ;; esac
win_close

printf '\n%d passed, %d failed\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
