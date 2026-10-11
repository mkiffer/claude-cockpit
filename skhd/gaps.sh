#!/opt/homebrew/bin/bash
# OPT-SHIFT-G (skhdrc): the window gaps, large <-> small.
#
#   gaps.sh            flip between LARGE and SMALL
#
# Two sizes (2026-10-05): 10 points suits the 32-inch panel at the desk, 5 suits
# the iPad. The iPad is a Sidecar display of its own (1376x1032 points, left of the
# panel), not a stream of this one; that was learnt on 2026-10-08, after this was
# written as a key. yabai pads per space, so a per-display size is possible; this
# key sets every space at once.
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
