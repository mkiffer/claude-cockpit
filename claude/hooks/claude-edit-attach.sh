#!/opt/homebrew/bin/bash
# THE EDITOR VIEW for a repo window's right-hand split. claude-split.sh creates the
# pane and tags it; this is what runs in it.
#
# There is still exactly ONE Neovim, in the window named `edit`, and this does not
# start another. It attaches a SECOND terminal UI to the running one --
# `nvim --server <sock> --remote-ui` -- so the split shows the same buffers, the same
# tabpages, the same LSP clients and the same undo history, with no second config
# boot and no second swap file to argue with the first.
#
# ---------------------------------------------------------------------------------
# ONE GRID, AT min() ACROSS EVERY ATTACHED UI. Measured here, 2026-09-10, on two
# tmux panes of a scratch server:
#
#   host alone, 200x50 pane          ->  &columns 200
#   + a view in a 60-column pane     ->  &columns 60, and the 200-column host pane
#                                        drew 60 columns of content
#
# So a narrow view drags every other view down, which is why the centre line is
# GLOBAL (claude-divider.sh): every view is kept at one width, and min() then costs
# nothing.
#
# WHAT DOES NOT HAPPEN HERE IS THE STICKY SHRINK, and that is a real divergence from
# the Windows tree. There, closing a narrow UI re-raised nothing and a whole
# apparatus existed to reap orphaned 80x24 UIs and nudge the host back up. Measured
# on this machine, both directions: resizing the view pane 60 -> 100 moved the grid
# to 100 at once, and KILLING the view pane restored 200x50 on its own with no
# intervention at all. tmux resizes every pane it owns, so a UI that never learns its
# size does not arise. No reaper, no nudge, and no _split_settle.
#
# ---------------------------------------------------------------------------------
# THE SERVER MAY NOT BE UP YET, and --remote-ui does not wait. claude-open.sh builds
# the `edit` window and the view in the same breath, so the view usually loses that
# race. Measured: against a dead socket, `--remote-ui` prints
# `Remote ui failed to start: connection refused` and exits 1 -- so the status is
# usable and the retry is bounded.
#
# ONE PROCESS PER SECOND, never a spin: a spin inside a long-lived pane is a spawn
# rate like any other, which is the rule this stack's Windows ancestor went down
# twice for.

set -u
. "${BASH_SOURCE[0]%/*}/claude-lib.sh"

NVIM=/opt/homebrew/bin/nvim
TRIES="${CLAUDE_ATTACH_TRIES:-20}"

# The socket nvim ACTUALLY bound, not the one we would have guessed: claude-edit.sh
# falls back to a private name when the conventional one is held, and records what it
# took. No `||` on the read -- the body has no trailing newline, so read returns 1
# having assigned a perfectly good value. Check the VALUE.
sock=""
[ -r "$CLAUDE_DIR/edit-sock" ] && IFS= read -r sock < "$CLAUDE_DIR/edit-sock"
[ -n "$sock" ] || sock="$CLAUDE_DIR/edit.sock"

tries=0
while [ "$tries" -lt "$TRIES" ]; do
    # NO TIMEOUT ON THIS ONE, deliberately, and it is the only external call in this
    # tree without one. A connected view is meant to live for the rest of the
    # session; a timeout would close the editor out from under you at whatever number
    # was picked. What is bounded here is the RETRY COUNT -- an unbounded WAIT on
    # something that may never answer is the thing to avoid, and this call either
    # fails in milliseconds or succeeds and becomes the pane.
    "$NVIM" --server "$sock" --remote-ui 2>/dev/null && exit 0
    tries=$((tries + 1))
    sleep 1
done

# Never connected. Name the socket that was tried, and hand over a shell rather than
# vanishing.
#
# THE PANE KEEPS ITS @claude-role, which makes it a squatter in the editor slot: Alt e
# will focus this shell and call the job done. That is deliberate -- the alternative,
# clearing the role, has Alt e build a second view beside a shell nobody asked for --
# and it is why the message says exactly which two keys get you out.
printf '\n  The editor did not answer on:\n    %s\n\n' "$sock"
printf '  The `edit` window holds the one Neovim; this pane is only a view of it.\n'
printf '  Type `exit` to close this pane -- the window goes back to full width --\n'
printf '  then press Alt e: it rebuilds the editor and opens a fresh view beside you.\n\n'
exec "$SHELL"
