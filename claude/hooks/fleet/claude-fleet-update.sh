#!/opt/homebrew/bin/bash
# Single writer for the fleet summary. Writes ~/.claude/status/.rendered, which the
# tmux status bar `cat`s and nothing else.
#
# IT PRINTS NOTHING, ON EVERY PATH. The hooks are its callers, and Claude Code ADDS a
# SessionStart or UserPromptSubmit hook's stdout TO THE CONVERSATION (found on the
# Windows machine in the binary: history/2026-09-23-phase-2.md there). Until
# 2026-09-27 this printed the bar as well as writing it, so every prompt carried
# `#[fg=#6f9ef2,bold]●1#[default]` into the model's context as "UserPromptSubmit hook
# success: ...". The bar is drawn from the file; nothing read the stdout. Silence here
# rather than a `>/dev/null` in settings.json, so a hook wired up later cannot leak it
# again. tests/hooks-test.sh runs the hook commands out of settings.json and fails on
# any stdout.
#
# ---------------------------------------------------------------------------------
# WHY THIS SHAPE -- read before changing anything.
#
# On the Windows machine a status bar that COMPUTED on a 2-second timer took the box
# down twice: overlapping runs, MSYS fork() failures, the multiplexer server
# aborting, then system-wide process-creation failure. Five invariants came out of
# it and all five are kept here:
#
#   1. A LOCK, so two updates can never run concurrently.
#   2. A TIMEOUT on every external call (ctmux in claude-lib.sh).
#   3. A CAP on per-pane work, so cost cannot scale without bound.
#   4. Consumers NEVER compute. The bar is a `cat` and preflight fails if it is not.
#   5. Bound the SPAWN RATE, not just the work -- the rate gate below.
#
# On macOS a process creation is ~2ms and a bash-5 start ~11ms, against ~70ms there,
# so the crash risk is essentially nil. The invariants are kept as hygiene, not
# fear: a hook that fires on every event of every agent is still a rate, and a
# status bar that computes is still one that drifts under load.
#
# WHAT IS NOT PORTED: .pane-tabs and .instances. Both existed to avoid zellij's
# ~500ms list-panes. `tmux list-panes -a -F` measured ~6ms here, so the caches buy
# nothing and cost a staleness story. Only .rendered survives, because the bar must
# be a cat.
# ---------------------------------------------------------------------------------

# The locale, before anything else. This script sources nothing (its rate gate has
# to stay ahead of every statement), so it cannot get this from claude-lib.sh --
# and it captures panes and matches a multibyte regex, both of which need UTF-8
# character semantics. The long form of why is in claude-lib.sh; the short form is
# that tmux returns different bytes under LC_ALL=C. An export is a builtin.
export LC_ALL=C.UTF-8

dir="$HOME/.claude/status"
cache="$dir/.rendered"
gate="$dir/.next-update"

DONE_CAP=4
MAX_SCRAPE=8       # invariant 3
LOCK_STALE=60
FLEET_COLS=54      # invariant: bound the SEGMENT, not the label
NAME_MIN=6
HB_GRACE=10        # seconds -- see "the demote rule" below

# The palette, COPIED from claude-theme.sh rather than sourced, because the
# rate gate below has to stay ahead of every other statement and this script sources
# nothing at all. Preflight asserts these agree with claude-theme.sh.
C_RUN='#6f9ef2'; C_IDLE='#76c3db'; C_PERM='#f5993f'; C_DONE='#a6c06a'; C_NONE='#645e82'

# Identical to CLAUDE_WORKING_RE in claude-lib.sh, which carries the 115-frame
# measurement that produced it. Copied for the same reason the palette is; preflight
# asserts the two agree and that both match tests/fixtures/marker-rows.txt.
WORKING_RE='… [(][0-9][0-9hm ]*s[ )]|attempt [0-9]+ · esc to interrupt|· [0-9]+ shells? still running|(^|
)[^ ]+ [A-Z][a-z]+…'

# ---- invariant 5: the RATE GATE, ahead of every other statement -------------------
# NO SUBPROCESSES AT ALL in here: printf %()T is a builtin clock, the gate is read
# with the read builtin. Anything that forks here defeats the purpose.
#
# --refresh callers (the hooks -- the only writers now) skip it: they fire on real
# events, are already bounded to about one per turn, and gating a refresh away would
# leave no timer behind to catch up.
MIN_PERIOD=4
force=0; session_end=0
case "${1:-}" in
    --refresh|--force) force=1 ;;
    --session-end)     force=1; session_end=1 ;;
esac

printf -v _now '%(%s)T' -1
_next=0
[ -r "$gate" ] && { IFS= read -r _next < "$gate" || :; }
case "$_next" in ''|*[!0-9]*) _next=0 ;; esac
if [ "$force" -eq 0 ] && [ "$_now" -lt "$_next" ]; then
    exit 0
fi
printf '%s\n' "$(( _now + MIN_PERIOD ))" > "$gate" 2>/dev/null

set -u
. "${BASH_SOURCE[0]%/*/*}/lib/claude-lib.sh"
claude_dirs

# invariant 1: the lock EXITS rather than queues. Queueing is how the pile-up began.
# The holder is writing .rendered; the bar will pick that up.
claude_lock "$CLAUDE_LOCKS_DIR/fleet" "$LOCK_STALE" || exit 0

# ---- who is looking ---------------------------------------------------------------
# THE ACTIVE PANE IS THE ONE WITH BOTH FLAGS. #{pane_active} is per WINDOW and
# #{window_active} per SESSION, so filtering on pane_active alone silently returns
# one pane per window -- the same trap as zellij's is_focused being true once a tab.
#
# With no client attached nobody is looking, and nothing can be marked viewed.
#
# THIS RUNS ONLY ON THE REFRESH PATH. It used to sit above the branch, where it cost
# --session-end two tmux calls it has no budget for -- caught by tests/hooks-test.sh
# against the recording stub, which is the whole reason that test asserts on calls
# that must NOT happen.
focused=""
look_around() {
    [ -n "$(ctmux list-clients -F '#{client_tty}')" ] || return 0
    focused=$(ctmux list-panes -a -F '#{pane_active}#{window_active} #{pane_id}' | \
              while IFS=' ' read -r flags p; do [ "$flags" = "11" ] && { printf '%s' "$p"; break; }; done)
}

if [ "$session_end" -eq 1 ]; then
    # Claude Code gives the WHOLE SessionEnd batch 1500ms
    # (SESSION_END_HOOK_TIMEOUT_MS_DEFAULT in the binary, against 60000 for every
    # other event), so this path asks tmux nothing and scrapes nothing. It drops our
    # own row and re-renders from the state files.
    #
    # The trade, stated plainly: with no scrape, another instance that IS working
    # reads 👀 rather than ● until the next real hook corrects it. A bar that never
    # updated at all was worse.
    MAX_SCRAPE=0
    rows=""
    [ -n "${TMUX_PANE:-}" ] && rm -f "$CLAUDE_HB/${TMUX_PANE#%}" 2>/dev/null
else
    look_around
    rows=$("$CLAUDE_TIMEOUT" 5 "${BASH_SOURCE[0]%/*}/claude-live-panes.sh" 2>/dev/null)
fi

# The newest state file per pane.
declare -A ST TS SID
for f in "$dir"/*; do
    [ -f "$f" ] || continue
    base="${f##*/}"
    case "$base" in *.tmp-*|.*|git-refresh-*|edit-*|divider) continue ;; esac
    IFS='|' read -r _st _ts _pn _cw < "$f" || :
    case "${_pn:-}" in %[0-9]*) ;; *) continue ;; esac
    case "${_ts:-}" in ''|*[!0-9]*) _ts=0 ;; esac
    if [ -z "${TS[$_pn]+set}" ] || [ "$_ts" -gt "${TS[$_pn]}" ]; then
        TS[$_pn]=$_ts; ST[$_pn]=$_st; SID[$_pn]=$base
    fi
done

# ---- THE DEMOTE RULE --------------------------------------------------------------
# Hooks are authoritative and may only PROMOTE. The screen may only DEMOTE, and only
# when the heartbeat agrees. Neither witness is sufficient alone on this machine:
#
#   streaming    heartbeat FRESH, screen SILENT   -> still working
#   thinking     heartbeat STALE, screen LOUD     -> still working
#   interrupted  heartbeat STALE, screen SILENT   -> demote
#
# Esc fires no Stop hook, so an interrupted pane is the only thing this catches --
# and it is the whole reason for both the scrape and the heartbeat. The screen half
# misses 8 of 57 measured working frames on its own (all of them mid-stream); the
# heartbeat half covers exactly those.
scraped=0
still_working() {                                   # <pane>
    local pane="$1" hb=0 screen
    [ -r "$CLAUDE_HB/${pane#%}" ] && { IFS= read -r hb < "$CLAUDE_HB/${pane#%}" || :; }
    case "$hb" in ''|*[!0-9]*) hb=0 ;; esac
    [ "$(( _now - hb ))" -le "$HB_GRACE" ] && return 0    # heartbeat fresh: working
    [ "$scraped" -ge "$MAX_SCRAPE" ] && return 0          # capped: leave it as the hooks said
    scraped=$((scraped + 1))
    screen=$(ctmux capture-pane -p -t "$pane")
    [[ $screen =~ $WORKING_RE ]]
}

running=0; viewed=0; done_count=0
perm_names=(); done_names=()

while IFS=$'\t' read -r pane title cwd; do
    [ -n "$pane" ] || continue
    [ -n "$title" ] || title="claude"
    st="${ST[$pane]-}"; sid="${SID[$pane]-}"

    # You are looking at this pane, so it counts as seen. Double-gated so the
    # frontmost check -- an osascript round trip, and an Automation permission
    # prompt the first time -- only ever runs when there is something to mark.
    if [ -n "$sid" ] && [ "$pane" = "$focused" ]; then
        # THE NOTIFY MARKERS ARE PER STATE -- notify-<sid>-done and
        # notify-<sid>-permission. Phase 5 split them, because one marker per session
        # meant a permission prompt consumed it and the finish that followed was
        # never announced. Every reader has to match that shape: testing the bare
        # notify-<sid> here would find nothing, forever, and this branch would
        # silently stop retracting. Set the positional parameters from the glob
        # rather than shelling out -- an unmatched glob stays unexpanded, which is
        # not a file, so `[ -f "$1" ]` is the whole test.
        set -- "$CLAUDE_MARKERS/notify-$sid"-*
        if { [ "$st" = "done" ] && [ ! -f "$CLAUDE_MARKERS/viewed-$sid" ]; } || [ -f "$1" ]; then
            # PHASE 5 BUILT claude-is-foreground.sh AND THIS BRANCH CHANGED MEANING.
            # The file did not exist for Phases 1-4, so `[ ! -x "$fg" ]` was true and
            # the frontmost half of the handoff's "viewed" rule -- "done, its pane is
            # the active pane of the active window, AND iTerm2 is frontmost" -- was
            # never actually applied: a focused pane counted as viewed with the whole
            # terminal behind a browser. It now only counts when a terminal really is
            # in front. Exit 1 (something else is front) and exit 2 (could not tell)
            # both leave the ✅ standing, which is the safe direction here: showing a
            # ✅ you have already seen costs a glance, hiding one you have not costs
            # the notification's whole purpose.
            fg="${BASH_SOURCE[0]%/*}/claude-is-foreground.sh"
            if [ -x "$fg" ] && "$CLAUDE_TIMEOUT" 3 "$fg" >/dev/null 2>&1; then
                [ "$st" = "done" ] && : > "$CLAUDE_MARKERS/viewed-$sid"
                rm -f "$CLAUDE_MARKERS/notify-$sid" "$CLAUDE_MARKERS/notify-$sid"-* 2>/dev/null
            fi
        fi
    fi

    if [ "$st" = "running" ] && still_working "$pane"; then
        running=$((running + 1)); continue
    fi

    case "$st" in
        permission) perm_names+=("$title") ;;
        done)
            if [ -n "$sid" ] && [ -f "$CLAUDE_MARKERS/viewed-$sid" ]; then
                viewed=$((viewed + 1))
            else
                done_count=$((done_count + 1))
                [ "$done_count" -le "$DONE_CAP" ] && done_names+=("$title")
            fi ;;
        *) viewed=$((viewed + 1)) ;;
    esac
done <<< "$rows"

# ---- the segment has a width budget, and the labels give way to it ----------------
# Bound the SEGMENT, not the item: a fleet can always grow one more session, so
# shortening the label you actually read to buy room is the wrong trade.
clip() {
    local s="$1" n="$2" cut=0
    CLIP="${s%…}"; [ "$CLIP" = "$s" ] || cut=1
    if [ "${#CLIP}" -gt "$n" ]; then CLIP="${CLIP:0:$((n - 1))}"; cut=1; fi
    while [ -n "$CLIP" ] && [ "${CLIP: -1}" = "-" ]; do CLIP="${CLIP%-}"; done
    # BRACES ARE LOAD-BEARING. `"$CLIP…"` is not the same string: bash reads the
    # identifier byte by byte, absorbs the ellipsis's leading \342 into the NAME, and
    # looks up a variable called CLIP\342 -- which `set -u` then kills the hook over.
    # Measured 2026-09-12: it fails identically under en_US.UTF-8 and C.UTF-8, so it
    # is NOT the locale trap in README and no locale forcing can save it. Any
    # expansion touching one of this file's glyphs needs `${...}`.
    [ "$cut" -eq 1 ] && CLIP="${CLIP}…"
}

tokens=""
add() { tokens+="$1"$'\t'"$2"$'\n'; }

_named=$(( ${#perm_names[@]} + ${#done_names[@]} ))
_per=$FLEET_COLS
if [ "$_named" -gt 0 ]; then
    _per=$(( FLEET_COLS / _named - 3 ))       # 2 for the double-width glyph, 1 space
    [ "$_per" -lt "$NAME_MIN" ] && _per=$NAME_MIN
fi

[ "$running" -gt 0 ] && add "$C_RUN"  "●$running"
[ "$viewed"  -gt 0 ] && add "$C_IDLE" "👀 $viewed"
for n in "${perm_names[@]:-}"; do [ -n "$n" ] && { clip "$n" "$_per"; add "$C_PERM" "✋$CLIP"; }; done
for n in "${done_names[@]:-}"; do [ -n "$n" ] && { clip "$n" "$_per"; add "$C_DONE" "✅$CLIP"; }; done
[ "$done_count" -gt "$DONE_CAP" ] && add "$C_DONE" "✅+$((done_count - DONE_CAP))"
[ -z "$tokens" ] && add "$C_NONE" "· claude idle"

# ---- render. tmux's #[fg=...] markup, which is what zjstatus copied, so the Windows
# cache format drops straight in. printf and nothing else.
markup=""
while IFS=$'\t' read -r colour text; do
    [ -n "$text" ] || continue
    m="#[fg=${colour},bold]${text}#[default]"
    if [ -z "$markup" ]; then markup="$m"; else markup="$markup $m"; fi
done <<< "$tokens"

printf '%s' "$markup" > "$cache.tmp-$$" && mv -f "$cache.tmp-$$" "$cache"
