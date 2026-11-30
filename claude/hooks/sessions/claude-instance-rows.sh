#!/opt/homebrew/bin/bash
# One picker row per live Claude instance, with its status resolved:
#
#   <pane_id>\t<emoji>\t<project>\t<window>\t<when>
#
#   --switcher     pad the display fields the way claude-switcher.sh shows them
#   --no-scrape    status from the state files alone, with no screen capture
#
# Shared by the switcher (Alt a) and the launcher's dashboard so both show the same
# fleet. Discovery is claude-live-instances.sh; this adds only the status.
#
# The pickers draw first with --no-scrape and then reload without it, so the
# working marker arrives a beat later instead of holding up the list.

. "${BASH_SOURCE[0]%/*/*}/lib/claude-lib.sh"

scrape=1; switcher_layout=0
for arg in "$@"; do
    case "$arg" in
        --no-scrape) scrape=0 ;;
        --switcher)  switcher_layout=1 ;;
    esac
done

MAX_SCRAPE=8
scrapes=0
printf -v now '%(%s)T' -1

claude_read_session_states

while IFS=$'\t' read -r pane win cwd; do
    [ -n "$pane" ] || continue
    [ -n "$win" ] || win="claude"
    state="${SESSION_STATE[$pane]:-}"; written="${SESSION_TIME[$pane]:-0}"; sid="${SESSION_ID[$pane]:-}"

    # Only a pane that could be mid-turn is captured: after done or idle, no prompt
    # has been sent since.
    working=0
    if [ "$scrape" -eq 1 ] && [ "$scrapes" -lt "$MAX_SCRAPE" ]; then
        case "$state" in
            done|idle) ;;
            *)
                scrapes=$((scrapes + 1))
                screen=$(ctmux capture-pane -p -t "$pane")
                claude_working "$screen" && working=1 ;;
        esac
    fi

    if [ "$working" = 1 ]; then
        emoji="●"; when="working"
    else
        case "$state" in
            permission) emoji="✋"; when="needs approval" ;;
            done)
                if [ -n "$sid" ] && [ -f "$CLAUDE_MARKERS/viewed-$sid" ]; then emoji="👀"; when="idle"
                else emoji="✅"; when="done"; fi ;;
            *) emoji="👀"; when="idle" ;;
        esac
        if [ "$written" -gt 0 ]; then
            age=$(( now - written ))
            if   [ "$age" -lt 60 ];   then when="${age}s ago"
            elif [ "$age" -lt 3600 ]; then when="$((age / 60))m ago"
            else                           when="$((age / 3600))h ago"; fi
        fi
    fi

    project="${cwd##*/}"
    [ -n "$project" ] && [ "$project" != "." ] || project="-"

    # ● draws one cell wide and the other glyphs two, so it is padded to match.
    case "$emoji" in ●) emoji="● " ;; esac

    if [ "$switcher_layout" -eq 1 ]; then
        printf '%s\t%s  %-24s %-18s %s\n' "$pane" "$emoji" "$project" "$win" "$when"
    else
        printf '%s\t%s\t%s\t%s\t%s\n' "$pane" "$emoji" "$project" "$win" "$when"
    fi
done < <("${BASH_SOURCE[0]%/*}/claude-live-instances.sh" 2>/dev/null)
