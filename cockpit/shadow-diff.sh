#!/opt/homebrew/bin/bash
# Do the shadow state files agree with the real ones? Throwaway: delete it after the
# swap (section 04).
#
#   bash cockpit/shadow-diff.sh      exit 0 all agree, 1 something differs, 2 no shadow yet
#
# `cockpit hook state <s> --shadow` writes status/shadow/<sid> beside the bash hook's
# status/<sid>. State, pane and cwd must match exactly. The epochs come from two
# processes, so they may be MAX_SKEW seconds apart. It reads files and changes nothing.
#
# A session that last wrote before shadow mode began has no shadow file. That is listed
# but is not a difference. A run during a hook can catch one file written and the other
# not, so run it again before believing a difference.

set -u
. "$(dirname "$0")/../claude/hooks/lib/claude-lib.sh"

SHADOW_DIR="$CLAUDE_STATUS_DIR/shadow"
MAX_SKEW=2

if [ ! -d "$SHADOW_DIR" ]; then
    printf 'no %s yet: no shadow hook has run\n' "$SHADOW_DIR"
    exit 2
fi
shadow_began=$(/opt/homebrew/bin/gstat -c %W "$SHADOW_DIR") || exit 2

agree=0; differ=0; older=0

report() { differ=$((differ+1)); printf 'DIFFERS  %s: %s\n' "$1" "$2"; }

for real in "$CLAUDE_STATUS_DIR"/*; do
    claude_parse_state_file "$real" || continue
    sid=$PARSED_SID
    real_fields="$PARSED_STATE|$PARSED_PANE|$PARSED_CWD"; real_time=$PARSED_TIME
    if ! claude_parse_state_file "$SHADOW_DIR/$sid"; then
        if [ "$real_time" -lt "$shadow_began" ]; then
            older=$((older+1)); printf 'older    %s: last wrote before shadow mode began\n' "$sid"
        else
            report "$sid" "no shadow file"
        fi
        continue
    fi
    shadow_fields="$PARSED_STATE|$PARSED_PANE|$PARSED_CWD"
    skew=$((PARSED_TIME - real_time)); skew=${skew#-}
    if [ "$real_fields" != "$shadow_fields" ]; then
        report "$sid" "real $real_fields, shadow $shadow_fields"
    elif [ "$skew" -gt "$MAX_SKEW" ]; then
        report "$sid" "the epochs are ${skew}s apart"
    else
        agree=$((agree+1))
    fi
done

# The other direction: a session the bash cleared and the shadow did not.
for shadow in "$SHADOW_DIR"/*; do
    [ -e "$shadow" ] || continue
    [ -e "$CLAUDE_STATUS_DIR/${shadow##*/}" ] || report "${shadow##*/}" "only in shadow"
done

printf '%d agree, %d differ, %d older than shadow mode\n' "$agree" "$differ" "$older"
[ "$differ" -eq 0 ]
