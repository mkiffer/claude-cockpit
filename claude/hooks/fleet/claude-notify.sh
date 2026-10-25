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
. "${BASH_SOURCE[0]%/*/*}/lib/claude-lib.sh"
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

# The bar's own glyphs lead, so a banner and the bar say the same thing -- and the
# text never starts with a digit, which keeps it clear of iTerm2's OSC 9;4 progress
# form for a repo called `4`.
case "$state" in
    permission) text="✋ $repo needs permission"; sound=/System/Library/Sounds/Ping.aiff ;;
    done)       text="✅ $repo finished";         sound="" ;;
esac

# THE BANNER IS iTERM2'S OWN, via OSC 9 -- `ESC ] 9 ; text BEL` -- and not osascript.
# Until 2026-09-27 this was `osascript -e 'display notification ...'`, which macOS
# attributes to Script Editor. On this machine Script Editor never appeared in System
# Settings -> Notifications at all, so there was nothing to allow: every banner since
# Phase 5 was accepted with exit 0 and never shown. Found by MANUAL-TEST Round 5b; the
# same text as OSC 9, written by hand to the client's tty with Finder in front, showed
# as an iTerm2 banner first time. iTerm2 is an app the user has already allowed.
#
# WRITTEN TO THE CLIENT'S TTY, NOT THE PANE'S. tmux swallows an OSC 9 from a pane
# unless allow-passthrough is on, and `all` -- which a pane that is not on screen
# needs, and that is the pane this is for -- would let any program in any pane send
# iTerm2 any escape at all, OSC 1337 file transfers included. The client's tty goes
# to iTerm2 directly and needs no setting. The cost is that the write can land in the
# middle of one of tmux's redraws, which spoils one frame, once.
#
# ONE CLIENT: the one with the latest activity. Every attached client is the same
# iTerm2, so writing to each would stack one banner per window. No client attached
# means no iTerm2 to post it, and nothing is sent.
#
# NOTHING BUT PRINTABLE TEXT GOES INSIDE THE SEQUENCE. The repo name is a directory
# name, and a BEL, an ESC or a C1 ST (U+009C) in it would end the OSC early and hand
# the rest to iTerm2 as escapes of its own. Under the C.UTF-8 that claude-lib.sh
# forces, [:print:] drops C0, DEL and C1 and keeps accents and emoji -- measured
# 2026-09-27. There is nothing to escape any more: OSC 9 has no quoting, and a quote
# or a backslash is only text.
text="${text//[![:print:]]/?}"

tty=""; best=-1
while read -r act t; do
    case "$act" in ''|*[!0-9]*) continue ;; esac
    [ "$act" -gt "$best" ] && { best=$act; tty=$t; }
done < <(ctmux list-clients -F '#{client_activity} #{client_tty}')

# BACKGROUNDED AND BOUNDED. A tty write can block when the terminal stops reading --
# a hung iTerm2, a stalled remote session -- and the Stop hook is on the path between
# the model finishing and the TUI saying so. /bin/sh rather than a builtin so the
# timeout has a process to kill; stdio to /dev/null so nothing keeps the hook's pipes
# open, which is how a hook that "finished" goes on blocking the thing reading it.
if [ -n "$tty" ] && [ -w "$tty" ]; then
    { "$CLAUDE_TIMEOUT" 3 /bin/sh -c 'printf "\033]9;%s\007" "$2" > "$1"' _ "$tty" "$text" \
        >/dev/null 2>&1 & } 2>/dev/null
    disown 2>/dev/null || :
fi

# OSC 9 carries no sound, so a permission prompt -- the one that blocks a turn --
# plays one itself. A finished turn stays silent, as it always has.
if [ -n "$sound" ]; then
    { "$CLAUDE_TIMEOUT" 5 /usr/bin/afplay "$sound" >/dev/null 2>&1 & } 2>/dev/null
    disown 2>/dev/null || :
fi

exit 0
