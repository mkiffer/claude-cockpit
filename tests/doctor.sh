#!/opt/homebrew/bin/bash
# Live state, at a glance. Its job is to separate "this feature is broken" from
# "this state is stale" -- which is most of what goes wrong.
#
#   bash tests/doctor.sh        once
#   bash tests/doctor.sh -w     redraw every 2s

set -u
. "$HOME/.claude/hooks/lib/claude-lib.sh" 2>/dev/null || . "$(dirname "$0")/../claude/hooks/lib/claude-lib.sh"

hdr() { printf '\n%s%s%s\n' "$CT_SGR_BLUE" "$1" "$CT_RESET"; }
dim() { printf '%s%s%s\n' "$CT_SGR_COMMENT" "$1" "$CT_RESET"; }

run_once() {
    printf '%s' "${CT_ESC}[H${CT_ESC}[2J"
    printf -v now '%(%s)T' -1

    hdr "install"
    for t in ~/.config/tmux/tmux.conf ~/.claude/settings.json ~/.claude/hooks ~/.claude/themes; do
        if [ -L "$t" ]; then printf '  %-32s -> %s\n' "${t/#$HOME/\~}" "$(readlink "$t")"
        elif [ -e "$t" ]; then printf '  %-32s %sNOT A LINK%s\n' "${t/#$HOME/\~}" "$CT_SGR_ORANGE" "$CT_RESET"
        else printf '  %-32s %smissing%s\n' "${t/#$HOME/\~}" "$CT_SGR_RED" "$CT_RESET"; fi
    done

    hdr "panes tmux knows about"
    ctmux list-panes -a -F '  #{pane_id}  #{window_name}  cmd=#{pane_current_command}  role=#{@claude-role}' 2>/dev/null \
        || dim "  no tmux server"

    hdr "instances discovered"
    rows=$("$HOME/.claude/hooks/fleet/claude-live-panes.sh" 2>/dev/null)
    if [ -n "$rows" ]; then printf '%s\n' "$rows" | while IFS=$'\t' read -r p l c; do printf '  %-6s %-18s %s\n' "$p" "$l" "$c"; done
    else dim "  none"; fi

    hdr "hook state"
    found=0
    for f in "$CLAUDE_DIR"/*; do
        [ -f "$f" ] || continue
        base="${f##*/}"
        case "$base" in *.tmp-*|.*|git-refresh-*|edit-*|divider) continue ;; esac
        IFS='|' read -r st ts pn cw < "$f" || :
        case "${pn:-}" in %[0-9]*) ;; *) continue ;; esac
        found=1
        age=$(( now - ${ts:-0} ))
        # A state file saying `running` may be an HOUR old: Stop does not fire on an
        # interrupt. Age is the thing to look at, not the word.
        hb=0; [ -r "$CLAUDE_HB/${pn#%}" ] && { IFS= read -r hb < "$CLAUDE_HB/${pn#%}" || :; }
        case "$hb" in ''|*[!0-9]*) hb=0 ;; esac
        hbage="never"; [ "$hb" -gt 0 ] && hbage="$(( now - hb ))s"
        printf '  %-6s %-11s %4ds ago   heartbeat %-8s %s\n' "$pn" "$st" "$age" "$hbage" "${base:0:8}"
    done
    [ "$found" -eq 1 ] || dim "  no state files"

    hdr "the editor"
    sock=""
    [ -r "$CLAUDE_DIR/edit-sock" ] && IFS= read -r sock < "$CLAUDE_DIR/edit-sock"
    if [ -n "$sock" ]; then
        # LIVE OR STALE IS THE WHOLE QUESTION HERE, and the file cannot answer it: a
        # killed editor leaves the socket behind and the next --listen then fails with
        # "address already in use". The probe is the only thing that tells them apart.
        if [ -S "$sock" ]; then
            if "$CLAUDE_TIMEOUT" 5 /opt/homebrew/bin/nvim --headless --server "$sock" --remote-expr 1 >/dev/null 2>&1; then
                printf '  socket  %s  %sanswering%s\n' "${sock/#$HOME/\~}" "$CT_SGR_GREEN" "$CT_RESET"
            else
                printf '  socket  %s  %sSTALE -- delete it and press Alt e%s\n' "${sock/#$HOME/\~}" "$CT_SGR_ORANGE" "$CT_RESET"
            fi
        else
            printf '  socket  %s  %snot on disk%s\n' "${sock/#$HOME/\~}" "$CT_SGR_RED" "$CT_RESET"
        fi
    else
        dim "  no editor has run since the last reset"
    fi
    div=60   # claude-divider.sh's default; doctor does not source it
    [ -r "$CLAUDE_DIR/divider" ] && { IFS= read -r div < "$CLAUDE_DIR/divider" || :; }
    printf '  centre  Claude %s%%\n' "${div:-60}"
    o=""; [ -r "$CLAUDE_DIR/edit-origin" ] && IFS= read -r o < "$CLAUDE_DIR/edit-origin"
    [ -n "$o" ] && printf '  Alt e returns to  %s\n' "$o"
    ctmux list-panes -a -F '  #{@claude-role}  #{pane_id}  #{window_name}  #{pane_width}x#{pane_height}' 2>/dev/null \
        | grep -E '^  editor' || dim "  no editor pane"
    # THE EDITOR'S WINDOW (README decision 24), found the way claude-edit-window.sh
    # finds it: an iTerm2 window whose title starts with $CLAUDE_EDIT_TITLE.
    "$CLAUDE_TIMEOUT" 3 "$CLAUDE_YABAI" -m query --windows 2>/dev/null \
        | "$CLAUDE_TIMEOUT" 3 "$CLAUDE_JQ" -r --arg t "$CLAUDE_EDIT_TITLE" \
            '.[] | select(.app == "iTerm2" and (.title | startswith($t)))
             | "  window  \(.id)  space \(.space)  \(.frame.w | floor)x\(.frame.h | floor)pt"' 2>/dev/null \
        | grep . || dim "  no editor window"
    t=""; [ -r "$CLAUDE_DIR/edit-term" ] && IFS= read -r t < "$CLAUDE_DIR/edit-term"
    [ -n "$t" ] && printf '  Alt e in the editor returns to window  %s\n' "$t"

    # The review panel's render cache. Files are prefixed with the picker's pid and
    # swept when it exits, so anything here belongs to a picker that is still open --
    # or to one that was killed, which is the only way they linger.
    n=0
    for f in "$CLAUDE_DIR"/diff-cache/*; do [ -f "$f" ] && n=$(( n + 1 )); done
    [ "$n" -gt 0 ] && printf '  diff cache  %d file(s) -- a live Alt d, or a killed one\n' "$n"

    hdr "the bar"
    if [ -r "$CLAUDE_DIR/.rendered" ]; then
        printf '  cache: %s\n' "$(sed 's/#\[[^]]*\]//g' "$CLAUDE_DIR/.rendered")"
    else dim "  .rendered does not exist -- no hook has fired yet"; fi

    hdr "breadcrumbs (last turn end, per window)"
    found=0
    for f in "$CLAUDE_DIR"/git-refresh-*; do
        [ -f "$f" ] || continue
        found=1
        IFS=' ' read -r tok pid rnd < "$f" || :
        printf '  window @%-4s %4ds ago\n' "${f##*git-refresh-}" "$(( now - ${tok:-0} ))"
    done
    [ "$found" -eq 1 ] || dim "  none -- no Stop hook has fired since the last reset"

    hdr "locks"
    found=0
    for d in "$CLAUDE_LOCKS_DIR"/*; do
        [ -d "$d" ] || continue
        found=1
        born=0; [ -r "$d/born" ] && { IFS= read -r born < "$d/born" || :; }
        printf '  %-14s held %ds\n' "${d##*/}" "$(( now - ${born:-0} ))"
    done
    [ "$found" -eq 1 ] || dim "  none held"
    printf '\n'
}

if [ "${1:-}" = "-w" ]; then
    while :; do run_once; sleep 2; done
else
    run_once
fi
