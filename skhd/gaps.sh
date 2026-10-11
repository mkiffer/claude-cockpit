#!/opt/homebrew/bin/bash
# OPT-SHIFT-G (skhdrc): the window gaps, large <-> small.
#
#   gaps.sh            flip between LARGE and SMALL
#
# Two sizes because one screen is seen two ways (2026-10-05): 10 points suits the
# 32-inch panel at the desk, 5 suits the same screen scaled down onto the iPad
# through Jump Desktop. Nothing here can tell the two apart -- Jump streams the one
# display at its own resolution -- so it is a key, not a detector.
#
# The current size is read back from yabai, so there is no state file to drift. A
# yabai restart re-runs yabairc, which starts at LARGE; keep the two in step.
#
# skhd runs this under launchd: no /opt/homebrew/bin on PATH, so absolute paths.

Y=/opt/homebrew/bin/yabai
LARGE=10
SMALL=5

now=$("$Y" -m config window_gap 2>/dev/null) || exit 1
[ "$now" = "$LARGE" ] && n=$SMALL || n=$LARGE

for k in top_padding bottom_padding left_padding right_padding window_gap; do
    "$Y" -m config "$k" "$n"
done
