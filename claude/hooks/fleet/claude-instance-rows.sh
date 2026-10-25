#!/opt/homebrew/bin/bash
# One row per live Claude instance, with its status resolved:
#
#   <pane_id>\t<emoji>\t<project>\t<window>\t<when>
#
#   --switcher     pad the display fields the way claude-switcher.sh shows them
#   --no-scrape    draw every row from its state file alone, with no capture at all
#
# Shared by the switcher (Alt a) and the launcher (Alt s), so both render the same
# fleet from the same logic. Discovery and cwd resolution stay in
# claude-live-panes.sh; this adds only the status layer.
#
# ---------------------------------------------------------------------------------
# THERE IS NO .instances CACHE HERE, AND THAT IS A MEASUREMENT.
#
# On the Windows machine this read a file the hooks wrote, because
# `zellij action list-panes --json` cost ~500ms and building these rows cold was
# 1256-1645ms for three of them. `tmux list-panes -a -F` measured ~6ms here, so the
# cache would buy about nothing and cost a staleness story: a row whose pane had
# closed, a file that means "no instances" when empty and "unknown" when missing,
# and a fallback path to warm it. Discovery runs live on every press instead.
#
# THE TWO-PHASE DRAW STAYS. It is not about the pane list -- it is about the SCREEN
# CAPTURE, which is one tmux call per pane that could be mid-turn. --no-scrape draws
# every row from its state file at once, and fzf's start:reload re-runs this WITH
# the capture so the working marker arrives a beat later instead of holding up the
# list. One bounded spawn per draw, fired by the picker opening; it does not repeat.
# ---------------------------------------------------------------------------------

. "${BASH_SOURCE[0]%/*/*}/lib/claude-lib.sh"

opt_scrape=1; opt_switcher=0
for _ir_arg in "$@"; do
    case "$_ir_arg" in
        --no-scrape) opt_scrape=0 ;;
        --switcher)  opt_switcher=1 ;;
    esac
done

MAX_SCRAPE=8          # invariant 3: cap the per-pane work
_ir_scraped=0
printf -v _ir_now '%(%s)T' -1

# ONE pass over the state files, newest per pane wins -- not one pass PER ROW. On the
# Windows machine this scan sat inside the row loop and re-read every file in the
# directory for every instance: O(instances x sessions), and state files are never
# pruned, so both factors grow.
#
# WHAT COUNTS AS A STATE FILE is the SHAPE of the body -- field three is a pane id --
# rather than a list of names to keep in step as new marker files appear.
declare -A _ir_st=() _ir_ts=() _ir_sid=()
for _ir_f in "$CLAUDE_DIR"/*; do
    [ -f "$_ir_f" ] || continue
    case "${_ir_f##*/}" in *.tmp-*|.*|git-refresh-*|edit-*|divider) continue ;; esac
    IFS='|' read -r _fst _fts _fpn _fcw < "$_ir_f" || :
    case "${_fpn:-}" in %[0-9]*) ;; *) continue ;; esac
    case "${_fts:-}" in ''|*[!0-9]*) _fts=0 ;; esac
    if [ "$_fts" -gt "${_ir_ts[$_fpn]:--1}" ]; then
        _ir_st["$_fpn"]="$_fst"; _ir_ts["$_fpn"]="$_fts"; _ir_sid["$_fpn"]="${_ir_f##*/}"
    fi
done

while IFS=$'\t' read -r pane win cwd; do
    [ -n "$pane" ] || continue
    [ -n "$win" ] || win="claude"

    st="${_ir_st[$pane]:-}"; ts="${_ir_ts[$pane]:-0}"; sid="${_ir_sid[$pane]:-}"

    # Only a pane that COULD be mid-turn is captured: a pane whose last hook said
    # done or idle has not been prompted since, so there is nothing to look for.
    working=0
    if [ "$opt_scrape" -eq 1 ] && [ "$_ir_scraped" -lt "$MAX_SCRAPE" ]; then
        case "$st" in
            done|idle) ;;
            *)
                _ir_scraped=$((_ir_scraped + 1))
                screen=$(ctmux capture-pane -p -t "$pane")
                claude_working "$screen" && working=1 ;;
        esac
    fi

    if [ "$working" = 1 ]; then
        emoji="●"; when="working"
    else
        case "$st" in
            permission) emoji="✋"; when="needs approval" ;;
            done)
                if [ -n "$sid" ] && [ -f "$CLAUDE_MARKERS/viewed-$sid" ]; then emoji="👀"; when="idle"
                else emoji="✅"; when="done"; fi ;;
            *) emoji="👀"; when="idle" ;;
        esac
        if [ "$ts" -gt 0 ]; then
            age=$(( _ir_now - ts ))
            if   [ "$age" -lt 60 ];   then when="${age}s ago"
            elif [ "$age" -lt 3600 ]; then when="$((age / 60))m ago"
            else                           when="$((age / 3600))h ago"; fi
        fi
    fi

    proj="${cwd##*/}"
    [ -n "$proj" ] && [ "$proj" != "." ] || proj="-"

    # DISPLAY WIDTH, NOT BYTE COUNT. ● (U+25CF) is East-Asian-Width Ambiguous and
    # draws in ONE cell, while ✅ ✋ 👀 are all Wide and draw in TWO. Every consumer
    # pads this field with a fixed gap, so a narrow glyph started each following
    # column one cell early. Widen it once, here.
    case "$emoji" in ●) emoji="● " ;; esac

    if [ "$opt_switcher" -eq 1 ]; then
        printf '%s\t%s  %-24s %-18s %s\n' "$pane" "$emoji" "$proj" "$win" "$when"
    else
        printf '%s\t%s\t%s\t%s\t%s\n' "$pane" "$emoji" "$proj" "$win" "$when"
    fi
done < <("${BASH_SOURCE[0]%/*}/claude-live-panes.sh" 2>/dev/null)
