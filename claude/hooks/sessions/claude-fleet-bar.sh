#!/opt/homebrew/bin/bash
# The fleet bar: the single writer of ~/.claude/status/.rendered, the summary of
# every Claude instance that tmux's status-right `cat`s.
#
#   claude-fleet-bar.sh                 rate-gated: a no-op within MIN_PERIOD of the last run
#   claude-fleet-bar.sh --refresh       skips the gate; every hook calls it this way
#   claude-fleet-bar.sh --session-end   skips the gate; one pane list, no scrape (decision 44)
#
# It prints nothing on stdout, on every path: Claude Code adds SessionStart and
# UserPromptSubmit hook output to the conversation (hooks-test.sh section 9).
#
# Its cost is bounded on purpose (CLAUDE.md, "Bound the spawn rate"): a rate gate
# ahead of any file read, a lock that exits rather than queues, a timeout on every
# external call, and a cap on screen scrapes. The bar itself never computes.

# The rate gate comes before claude-lib.sh is sourced, so a gated call costs no file
# read and no fork: builtins only. Its path mirrors CLAUDE_STATUS_DIR for that reason.
# Hooks pass --refresh: they fire on real events, about once per turn, and nothing
# would catch up a refresh the gate dropped.
MIN_PERIOD=4
force=0; session_end=0
case "${1:-}" in
    --refresh|--force) force=1 ;;
    --session-end)     force=1; session_end=1 ;;
esac

rate_gate="$HOME/.claude/status/.next-update"
printf -v now '%(%s)T' -1
next_allowed=0
[ -r "$rate_gate" ] && { IFS= read -r next_allowed < "$rate_gate" || :; }
case "$next_allowed" in ''|*[!0-9]*) next_allowed=0 ;; esac
if [ "$force" -eq 0 ] && [ "$now" -lt "$next_allowed" ]; then
    exit 0
fi
printf '%s\n' "$(( now + MIN_PERIOD ))" 2>/dev/null > "$rate_gate"

set -u
. "${BASH_SOURCE[0]%/*/*}/lib/claude-lib.sh"
claude_dirs

DONE_CAP=4          # finished names shown before "+N"
MAX_SCRAPE=8        # screen captures per run
LOCK_STALE=60
FLEET_COLS=54       # width budget for the whole segment, not per name
NAME_MIN=6          # the narrowest a clipped name may get
HEARTBEAT_GRACE=10  # seconds a heartbeat still counts as "working"
bar_file="$CLAUDE_STATUS_DIR/.rendered"
frontmost_check="${BASH_SOURCE[0]%/*}/claude-terminal-frontmost.sh"

# Busy means another run is writing the bar right now, so this one has nothing to add.
claude_lock "$CLAUDE_LOCKS_DIR/fleet" "$LOCK_STALE" || exit 0

# The pane being looked at has both flags: #{pane_active} is per window and
# #{window_active} per session, so pane_active alone matches one pane per window.
# With no client attached nobody is looking.
focused_pane=""
find_focused_pane() {
    [ -n "$(ctmux list-clients -F '#{client_tty}')" ] || return 0
    focused_pane=$(ctmux list-panes -a -F '#{pane_active}#{window_active} #{pane_id}' | \
        while IFS=' ' read -r flags p; do [ "$flags" = "11" ] && { printf '%s' "$p"; break; }; done)
}

if [ "$session_end" -eq 1 ]; then
    # Claude Code gives the whole SessionEnd batch 1.5s, so this path skips the client
    # check and every scrape, and gives the pane list 1s. It used to ask tmux nothing,
    # which left it nothing to draw: every SessionEnd blanked the bar to "claude idle"
    # until the next hook (decision 44). State files alone will not do, because a
    # session that died without SessionEnd leaves one behind. The ending pane is left
    # out: its session is over whether or not its `clear` has landed yet.
    MAX_SCRAPE=0
    live_instances=$("$CLAUDE_TIMEOUT" 1 "${BASH_SOURCE[0]%/*}/claude-live-instances.sh" 2>/dev/null)
    if [ -n "${TMUX_PANE:-}" ]; then
        rm -f "$CLAUDE_HEARTBEATS/${TMUX_PANE#%}" 2>/dev/null
        kept=""
        while IFS= read -r l; do
            [ -n "$l" ] && [ "${l%%$'\t'*}" != "$TMUX_PANE" ] && kept+="$l"$'\n'
        done <<< "$live_instances"
        live_instances="$kept"
    fi
else
    find_focused_pane
    live_instances=$("$CLAUDE_TIMEOUT" 5 "${BASH_SOURCE[0]%/*}/claude-live-instances.sh" 2>/dev/null)
fi

claude_read_session_states

# Is a pane the hooks call `running` still working? Esc fires no Stop hook, so an
# interrupted pane says `running` forever, and neither witness is enough alone:
#
#   streaming    heartbeat fresh, screen silent  -> working
#   thinking     heartbeat stale, screen busy    -> working
#   interrupted  heartbeat stale, screen silent  -> demote to idle
#
# The screen may only demote, never promote. Past the scrape cap the hooks' word stands.
scrapes=0
still_working() {                                   # PANE
    local pane="$1" heartbeat=0 screen
    [ -r "$CLAUDE_HEARTBEATS/${pane#%}" ] && { IFS= read -r heartbeat < "$CLAUDE_HEARTBEATS/${pane#%}" || :; }
    case "$heartbeat" in ''|*[!0-9]*) heartbeat=0 ;; esac
    [ "$(( now - heartbeat ))" -le "$HEARTBEAT_GRACE" ] && return 0
    [ "$scrapes" -ge "$MAX_SCRAPE" ] && return 0
    scrapes=$((scrapes + 1))
    screen=$(ctmux capture-pane -p -t "$pane")
    claude_working "$screen"
}

running=0; idle=0; done_count=0
permission_names=(); done_names=()

while IFS=$'\t' read -r pane name cwd; do
    [ -n "$pane" ] || continue
    [ -n "$name" ] || name="claude"
    state="${SESSION_STATE[$pane]-}"; sid="${SESSION_ID[$pane]-}"

    # Looking at a pane counts as seeing it. The notify markers are per state
    # (notify-<sid>-done, notify-<sid>-permission), so the test is a glob; an
    # unmatched glob stays literal and fails `[ -f ]`.
    if [ -n "$sid" ] && [ "$pane" = "$focused_pane" ]; then
        set -- "$CLAUDE_MARKERS/notify-$sid"-*
        if { [ "$state" = "done" ] && [ ! -f "$CLAUDE_MARKERS/viewed-$sid" ]; } || [ -f "$1" ]; then
            # Only when a terminal really is in front. Exit 1 (another app) and 2
            # (could not tell) leave the ✅ standing: a tick already seen costs a
            # glance, a hidden one costs the notification its purpose.
            if [ -x "$frontmost_check" ] && "$CLAUDE_TIMEOUT" 3 "$frontmost_check" >/dev/null 2>&1; then
                [ "$state" = "done" ] && : > "$CLAUDE_MARKERS/viewed-$sid"
                rm -f "$CLAUDE_MARKERS/notify-$sid" "$CLAUDE_MARKERS/notify-$sid"-* 2>/dev/null
            fi
        fi
    fi

    if [ "$state" = "running" ] && still_working "$pane"; then
        running=$((running + 1)); continue
    fi

    case "$state" in
        permission) permission_names+=("$name") ;;
        done)
            if [ -n "$sid" ] && [ -f "$CLAUDE_MARKERS/viewed-$sid" ]; then
                idle=$((idle + 1))
            else
                done_count=$((done_count + 1))
                [ "$done_count" -le "$DONE_CAP" ] && done_names+=("$name")
            fi ;;
        *) idle=$((idle + 1)) ;;
    esac
done <<< "$live_instances"

# The names give way to the segment's width budget, because the fleet can always grow.
# clip_name NAME WIDTH -> CLIPPED, ending in … when anything was cut.
clip_name() {
    local s="$1" n="$2" cut=0
    CLIPPED="${s%…}"; [ "$CLIPPED" = "$s" ] || cut=1
    if [ "${#CLIPPED}" -gt "$n" ]; then CLIPPED="${CLIPPED:0:$((n - 1))}"; cut=1; fi
    while [ -n "$CLIPPED" ] && [ "${CLIPPED: -1}" = "-" ]; do CLIPPED="${CLIPPED%-}"; done
    # The braces are load-bearing: unbraced, bash reads the ellipsis's first byte as
    # part of the variable name, and `set -u` aborts the hook. No locale prevents it.
    [ "$cut" -eq 1 ] && CLIPPED="${CLIPPED}…"
}

segments=""
add_segment() { segments+="$1"$'\t'"$2"$'\n'; }   # COLOUR TEXT

named=$(( ${#permission_names[@]} + ${#done_names[@]} ))
name_width=$FLEET_COLS
if [ "$named" -gt 0 ]; then
    name_width=$(( FLEET_COLS / named - 3 ))       # 2 for the double-width glyph, 1 space
    [ "$name_width" -lt "$NAME_MIN" ] && name_width=$NAME_MIN
fi

[ "$running" -gt 0 ] && add_segment "$CT_BLUE" "●$running"
[ "$idle"    -gt 0 ] && add_segment "$CT_CYAN" "👀 $idle"
for n in "${permission_names[@]:-}"; do [ -n "$n" ] && { clip_name "$n" "$name_width"; add_segment "$CT_ORANGE" "✋$CLIPPED"; }; done
for n in "${done_names[@]:-}";       do [ -n "$n" ] && { clip_name "$n" "$name_width"; add_segment "$CT_GREEN"  "✅$CLIPPED"; }; done
[ "$done_count" -gt "$DONE_CAP" ] && add_segment "$CT_GREEN" "✅+$((done_count - DONE_CAP))"
[ -z "$segments" ] && add_segment "$CT_COMMENT" "· claude idle"

# tmux #[fg=...] markup, written atomically.
markup=""
while IFS=$'\t' read -r colour text; do
    [ -n "$text" ] || continue
    m="#[fg=${colour},bold]${text}#[default]"
    if [ -z "$markup" ]; then markup="$m"; else markup="$markup $m"; fi
done <<< "$segments"

printf '%s' "$markup" > "$bar_file.tmp-$$" && mv -f "$bar_file.tmp-$$" "$bar_file"
