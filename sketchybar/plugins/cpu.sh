#!/opt/homebrew/bin/bash
# CPU use (sketchybarrc), on the bar's 30-second timer. $1 is the core count, which
# sketchybarrc reads once so this does not ask every tick.
#
# One ps, no sampling interval. macOS's %cpu is already a decaying average of the last
# minute or so, which is the right grain for a number read every 30s -- `top -l 2`
# would hold a process open for a second each time to measure the same thing. Summed
# over every process it is a share of ONE core, hence the divide.

. "${BASH_SOURCE[0]%/*}/../../lib/desk-lib.sh"
argb() { printf '0x%s%s' "${2:-ff}" "${1#\#}"; }

cores=${1:-1}
pct=$("$DESK_TIMEOUT" 2 /bin/ps -A -o %cpu= | awk -v n="$cores" '{s += $1} END {printf "%d", s / n + 0.5}')
[ -n "$pct" ] || exit 0
[ "$pct" -gt 100 ] && pct=100

if   [ "$pct" -ge 80 ]; then colour=$CT_RED
elif [ "$pct" -ge 50 ]; then colour=$CT_YELLOW
else                         colour=$CT_FG
fi
"$DESK_TIMEOUT" 2 /opt/homebrew/bin/sketchybar --set "$NAME" label="$pct%" icon.color="$(argb "$colour")"
