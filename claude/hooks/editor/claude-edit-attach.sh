#!/opt/homebrew/bin/bash
# THE EDITOR'S WINDOW: what runs in it. claude-edit-window.sh opens an iTerm2 window
# with this as its command (README decision 24).
#
# There is exactly ONE Neovim, running headless in tmux's `edit` window, and this does
# not start another. It attaches a terminal UI to it -- `nvim --server <sock>
# --remote-ui` -- so the window shows the one editor's buffers, tabpages, LSP clients
# and undo history. Closing the window ends only this UI; the server and its buffers
# stay, and Alt e opens a fresh window onto them.
#
# ONE UI, AND THAT IS THE POINT. The server draws one grid at min() across every
# attached UI (measured 2026-09-10: a 60-column UI pulled a 200-column one down to
# 60). The side views beside each conversation that this script used to run made
# that a standing cost; with the host headless and one window, the grid is simply the
# window's size.
#
# ---------------------------------------------------------------------------------
# THE SERVER MAY NOT BE UP YET, and --remote-ui does not wait. claude-open.sh builds
# the `edit` window and opens this window in the same breath, so this usually loses
# that race. Measured: against a dead socket, `--remote-ui` prints
# `Remote ui failed to start: connection refused` and exits 1 -- so the status is
# usable and the retry is bounded.
#
# ONE PROCESS PER SECOND, never a spin: a spin inside a long-lived window is a spawn
# rate like any other, which is the rule this stack's Windows ancestor went down
# twice for.

set -u
. "${BASH_SOURCE[0]%/*/*}/lib/claude-lib.sh"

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
    # tree without one. A connected UI is meant to live as long as the window; a
    # timeout would close the editor out from under you at whatever number was picked.
    # What is bounded here is the RETRY COUNT -- an unbounded WAIT on something that
    # may never answer is the thing to avoid, and this call either fails in
    # milliseconds or succeeds and becomes the window.
    "$NVIM" --server "$sock" --remote-ui 2>/dev/null && exit 0
    tries=$((tries + 1))
    sleep 1
done

# Never connected. Name the socket that was tried, and hand over a shell rather than
# closing the window on a message nobody had time to read.
printf '\n  The editor did not answer on:\n    %s\n\n' "$sock"
printf '  The editor runs in tmux'"'"'s `edit` window; this window is only its screen.\n'
printf '  Close this window, then press Alt e in tmux: it rebuilds the editor when\n'
printf '  it has gone, and opens a fresh window onto it.\n\n'
exec "$SHELL"
