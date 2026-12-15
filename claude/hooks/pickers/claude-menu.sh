#!/opt/homebrew/bin/bash
# Alt /: every cockpit key with its hint, grouped NAVIGATION, TOGGLES, WINDOWS and
# MODES. Enter presses the key for you, so the menu stays useful after the keys are
# learnt.
#
#   claude-menu.sh [origin-pane]    the menu (the origin is accepted and unused)
#   claude-menu.sh --rows           print the rows and exit (pickers-test.sh)
#
# THERE IS NO TABLE HERE. The rows are the -N notes in tmux/tmux.conf, read back from
# the running server with `list-keys -N`, so a key and its hint are one line of
# tmux.conf and cannot drift. Only notes shaped "GROUP: label" are listed, which
# leaves out tmux's own default notes ("Select next layout" and eighty more).
#
# ENTER REPLAYS THE KEY with `send-keys -K`, which feeds it to the client's key
# tables as if typed. So a row does exactly what its key does, whatever the binding
# is, and nothing here has to know. It goes through `run-shell -b -C`, a tmux
# command queued in the server, so it spawns no process. A 0.2s wait for the popup
# to close was tried and removed: a replay sent from inside this popup, with the
# popup held open a second longer, still fired (measured 2026-12-13).

set -u
. "${BASH_SOURCE[0]%/*/*}/lib/claude-lib.sh"
TAB=$'\t'

# Groups in the order they are shown. A group tmux.conf uses that is not named here
# is listed after these rather than dropped.
GROUP_ORDER=(NAVIGATION TOGGLES WINDOWS MODES)

# key_label <key> -> how a person names it: M-a is "Alt a", C-x is "Ctrl x".
key_label() {
    local k="$1"
    case "$k" in
        M-?*) printf 'Alt %s' "${k#M-}" ;;
        C-?*) printf 'Ctrl %s' "${k#C-}" ;;
        *)    printf '%s' "$k" ;;
    esac
}

# key_arg <key> -> the key quoted for a tmux command string. A bare ; would end the
# command, and ' and " need the other quote.
key_arg() {
    case "$1" in
        *"'"*) printf '"%s"' "$1" ;;
        *)     printf "'%s'" "$1" ;;
    esac
}

# rows -> "replay<TAB>group  keys  label", one per noted key, in group order.
rows() {
    local prefix="" line key note group label replay g
    local -A by_group=()
    local -a order=("${GROUP_ORDER[@]}")
    local first=1

    # One tmux call: the prefix, then both tables. -P marks the prefix table's lines.
    while IFS= read -r line; do
        if [ "$first" = 1 ]; then prefix="$line"; first=0; continue; fi
        if [ "${line#'P: '}" != "$line" ]; then
            line="${line#'P: '}"
            read -r key note <<< "$line"
            replay="$(key_arg "$prefix") $(key_arg "$key")"
            label="$(key_label "$prefix") $(key_label "$key")"
        else
            read -r key note <<< "$line"
            replay="$(key_arg "$key")"
            label="$(key_label "$key")"
        fi
        [[ "$note" =~ ^([A-Z]+):\ (.*)$ ]] || continue
        group="${BASH_REMATCH[1]}"
        [ -n "${by_group[$group]+x}" ] || {
            case " ${order[*]} " in *" $group "*) ;; *) order+=("$group") ;; esac
            by_group[$group]=""
        }
        by_group[$group]+=$(printf '%s%s%-11s %-14s %s' "$replay" "$TAB" "$group" "$label" "${BASH_REMATCH[2]}")$'\n'
    done < <(ctmux show -gv prefix ';' list-keys -N -T root ';' list-keys -N -P 'P: ' -T prefix)

    for g in "${order[@]}"; do
        printf '%s' "${by_group[$g]:-}"
    done
}

if [ "${1:-}" = "--rows" ]; then
    rows
    exit 0
fi

all=$(rows)
[ -n "$all" ] || exit 0

# --no-preview comes last so it overrides the shared preview options.
sel=$(printf '%s' "$all" | fzf \
    --with-shell "$CLAUDE_HOOKS_BASH -c" \
    "${CLAUDE_FZF_OPTS[@]}" \
    --delimiter="$TAB" --with-nth=2.. \
    --prompt='keys > ' \
    --header='Enter presses it - Esc closes - j/k moves, i filters' \
    --no-preview) || exit 0

[ -n "$sel" ] || exit 0
replay="${sel%%"$TAB"*}"
client=$(ctmux display -p '#{client_name}')
[ -n "$client" ] || exit 0

ctmux run-shell -b -C "send-keys -K -c '$client' $replay"
exit 0
