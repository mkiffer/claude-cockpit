#!/opt/homebrew/bin/bash
# Wi-Fi (sketchybarrc), on sketchybar's own wifi_change event and on wake: no timer.
# $1 is the Wi-Fi device, which sketchybarrc looks up once (en1 on this Mac, not en0).
#
# CONNECTED MEANS THE DEVICE HAS AN ADDRESS, and the label is that address. The network
# NAME is not available: from macOS 15 the SSID reads "<redacted>" from networksetup,
# ipconfig and system_profiler alike unless the asking app has Location Services, and
# sketchybar is not an app that can be granted it. Measured on 15.7.4, 2026-09-30.

. "${BASH_SOURCE[0]%/*}/../../lib/desk-lib.sh"
argb() { printf '0x%s%s' "${2:-ff}" "${1#\#}"; }

dev=${1:-en0}
ip=$("$DESK_TIMEOUT" 2 /usr/sbin/ipconfig getifaddr "$dev" 2>/dev/null)

if [ -n "$ip" ]; then
    set_args=(icon=󰖩 icon.color="$(argb "$CT_GREEN")" label="$ip" label.drawing=on)
else
    set_args=(icon=󰖪 icon.color="$(argb "$CT_RED")" label.drawing=off)
fi
"$DESK_TIMEOUT" 2 /opt/homebrew/bin/sketchybar --set "$NAME" "${set_args[@]}"
