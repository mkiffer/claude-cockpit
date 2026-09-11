#!/opt/homebrew/bin/bash
# Desktop notification when an instance you are NOT looking at wants you.
#
#   claude-notify.sh <done|permission> <session-id> <cwd>
#
# Called by claude-status.sh, which owns the seam and has always had the call --
# `[ -x ] && run it` -- so this file appearing is the whole of the wiring. It is
# not registered in settings.json and must not be: a second Stop hook would be a
# second process per turn for something the first one can hand off in a builtin
# test.
#
# ---------------------------------------------------------------------------------
# THE ONLY INTERESTING QUESTION IS WHEN **NOT** TO NOTIFY.
#
# A notifier that fires every time a turn ends is noise, and noise gets muted --
# at which point the one notification that mattered is muted too. Three gates, in
# increasing order of what they cost, and the order is the design:
#
#   1. THE MARKER.        Free (one open). Once per work cycle, not once per Stop.
#   2. IS THE PANE ON SCREEN?   One tmux call, ~6ms. Answers "could they see it".
#   3. IS THE TERMINAL FRONTMOST?  claude-is-foreground.sh, ~17ms. Only ever
#                                  reached when gate 2 already said it is visible.
#
# Gate 3 is skipped entirely whenever gate 2 says the pane is not on screen, which
# is the common case for the fleet this exists to serve -- a second instance in
# another window is by definition not the one you are watching. So the expensive
# check runs only in the one situation where it can change the answer.
#
# Why gate 3 is not an osascript, and why it is its own file, is written up in
# claude-is-foreground.sh -- claude-fleet-update.sh needs the same answer and has
# had a seam waiting for that file since Phase 1.
#
# EVERY UNCERTAINTY RESOLVES TOWARDS NOTIFYING. A tmux call that fails, a frontmost
# check that cannot tell, a bundle id nobody recognises: all of them fall through to
# "notify". A notification you did not need is a glance; a notification you needed
# and did not get is the failure this is for. The fleet updater reads the same
# signals the opposite way round, and says so.
# ---------------------------------------------------------------------------------

set -u
. "${BASH_SOURCE[0]%/*}/claude-lib.sh"
claude_dirs

state="${1:-}"
sid="${2:-}"
cwd="${3:-}"

case "$state" in
    done|permission) ;;
    *) exit 0 ;;
esac
[ -n "$sid" ] || exit 0

# --- gate 1: once per work cycle --------------------------------------------------
#
# claude-status.sh REMOVES these markers on idle and on running, so the next finish
# notifies again. That is what makes the unit a work cycle rather than a Stop: a
# turn that ends, gets a follow-up question, and ends again is one thing you need
# telling about, not two.
#
# PER SESSION **PER STATE**, AND THE FIRST DRAFT GOT THIS WRONG. With one marker per
# session, a `permission` notification consumed it and the `done` that followed was
# suppressed -- so you were told the thing had stopped to ask you something, and
# never told it had finished. That is exactly backwards: the finish is the one you
# are waiting for. Approving a permission prompt fires no UserPromptSubmit, so
# nothing cleared the marker in between and the two really did collide.
#
# The cost of the fix is that a SECOND permission prompt in the same turn is still
# silent, because it is the same state. That is the handoff's specified behaviour
# ("deduped per session per state") and it is left as specified, but it is a
# judgement worth revisiting: an unanswered permission prompt blocks the turn, so
# there is an argument for notifying every time.
#
# `set -C` MAKES THE TEST AND THE CREATE ONE OPERATION. Checking `[ -e ]` and then
# writing is two, and the Stop hook and the idle_prompt Notification hook can both
# reach here for the same session within a few milliseconds of each other -- which
# is exactly the window a two-step check loses. noclobber fails the redirect if the
# file exists, atomically, in the kernel.
notify="$CLAUDE_MARKERS/notify-$sid-$state"
# THE `2>/dev/null` GOES FIRST, AND THAT ORDER IS THE WHOLE TRICK. Redirections are
# applied left to right, so `: > "$file" 2>/dev/null` fails the noclobber redirect
# BEFORE stderr has been silenced, and bash prints "cannot overwrite existing file"
# to the hook's stderr on every single deduplicated call. Claude Code surfaces hook
# stderr, so that is a visible error message for the one path that is working
# exactly as designed.
set -C
: 2>/dev/null > "$notify" || { set +C; exit 0; }
set +C

# --- gate 2: is the pane on screen? -----------------------------------------------
#
# $TMUX_PANE is INHERITED from claude-status.sh, which inherited it from the Claude
# process itself, so it names the instance that just finished -- not whatever the
# user is looking at now. That is the pane whose visibility matters.
#
# Three conditions, one tmux call:
#   pane_active       the active pane of its own window (not the editor beside it)
#   window_active     its window is the current window of its session
#   session_attached  a client is actually attached to that session
#
# session_attached is a COUNT, not a flag, so it is tested with -gt rather than
# =1: a session with two clients attached is still being watched.
visible=0
pane="${TMUX_PANE:-}"
if [ -n "$pane" ]; then
    read -r p_act w_act s_att < <(ctmux display -p -t "$pane" \
        '#{pane_active} #{window_active} #{session_attached}')
    case "${s_att:-0}" in ''|*[!0-9]*) s_att=0 ;; esac
    [ "${p_act:-0}" = 1 ] && [ "${w_act:-0}" = 1 ] && [ "$s_att" -gt 0 ] && visible=1
fi

# --- gate 3: is the terminal frontmost? -------------------------------------------
#
# Only reached when the pane is on screen. Being on screen inside a tmux session
# whose terminal is behind a browser is still not being looked at.
#
# THE CHECK LIVES IN claude-is-foreground.sh AND IS NOT INLINED HERE, because
# claude-fleet-update.sh needs exactly the same answer to decide whether an
# instance counts as "viewed" -- and it has had a seam expecting that file since
# Phase 1, which was never filled. Two copies of a frontmost check is two places to
# add a terminal to when the user changes terminals.
#
# ITS THREE EXIT CODES MATTER HERE. 0 means a known terminal really is in front, and
# only that suppresses. 1 (something else is in front) and 2 (could not tell) both
# notify: every uncertainty on this path resolves towards notifying, because a
# notification you did not need is a glance and one you needed and did not get is
# the failure this whole file exists to prevent. The fleet updater reads the same
# three codes the opposite way round, which is why they are three and not two.
if [ "$visible" -eq 1 ]; then
    fg="${BASH_SOURCE[0]%/*}/claude-is-foreground.sh"
    if [ -x "$fg" ] && "$CLAUDE_TIMEOUT" 5 "$fg" >/dev/null 2>&1; then
        exit 0
    fi
fi

# --- the notification -------------------------------------------------------------
#
# The repo name, not the path: a notification is two lines on a lock screen and
# `/Users/mk/projects/claude-cockpit` spends all of one of them on characters that
# are the same for every instance.
repo="${cwd##*/}"
[ -n "$repo" ] || repo="claude"

case "$state" in
    permission) title="$repo needs permission"; body="A tool call is waiting."; sound="Ping" ;;
    done)       title="$repo finished";         body="The turn is done.";      sound="" ;;
esac

# APPLESCRIPT STRING ESCAPING, AND IT IS NOT OPTIONAL. These strings are
# interpolated into an AppleScript source literal, so a repo directory containing a
# double quote or a backslash would end the literal and run the rest as code. The
# review panel already documents a real repo path here with a quote and parentheses
# in it, so this is a path shape that exists on this machine rather than a
# hypothetical. Backslash FIRST -- escaping the quotes first would then have their
# new backslashes escaped again.
esc() {
    local v="$2"
    v="${v//\\/\\\\}"
    v="${v//\"/\\\"}"
    printf -v "$1" '%s' "$v"
}
esc title "$title"
esc body "$body"

script="display notification \"$body\" with title \"$title\""
[ -n "$sound" ] && script="$script sound name \"$sound\""

# BACKGROUNDED, AND THAT IS THE POINT OF THE WHOLE FILE BEING SEPARATE.
# osascript measured ~140ms here. The Stop hook is on the path between the model
# finishing and the TUI saying so, and 140ms there is visible. Everything above
# this line is builtins and two cheap lookups; only the slow part detaches.
#
# `disown` so the shell does not wait, and stdio to /dev/null so nothing keeps the
# hook's pipes open -- a backgrounded child holding stdout is how a hook that
# "finished" goes on blocking the thing reading it.
{ "$CLAUDE_TIMEOUT" 10 /usr/bin/osascript -e "$script" >/dev/null 2>&1 & } 2>/dev/null
disown 2>/dev/null || :

exit 0
