#!/opt/homebrew/bin/bash
# Alt e INSIDE THE EDITOR: back to the terminal (README decision 26).
#
#   claude-edit-back.sh
#
# Run by the editor, not by tmux: in the editor's own iTerm2 window nothing eats
# Alt e, so nvim sees it, and nvim/lua/claude/init.lua maps it (and Alt h at the
# left edge) to start this, detached.
#
# The terminal is the one claude-edit-window.sh recorded when it last brought the
# editor forward. The iTerm2 window id is yabai's window id too, so the record
# can be focused directly. When the record is missing, or names a window that has
# gone, the fall-back is the same scan claude-edit-window.sh makes: the first iTerm2
# window that is not the editor.
#
# One process per press, and it EXITS if another press is still running, because a
# held key repeats.

set -u
. "${BASH_SOURCE[0]%/*}/claude-edit-window.sh"

claude_dirs
claude_lock "$CLAUDE_LOCKS_DIR/edit-back" || exit 0

term=""
# No `||` on the read: the body has no trailing newline. Check the VALUE.
[ -r "$CLAUDE_DIR/edit-term" ] && IFS= read -r term < "$CLAUDE_DIR/edit-term"
ew_num "$term"; term="$EW_N"

# yabai's focus fails for a window that is gone, so the call is also the liveness
# test.
[ -n "$term" ] && ew_yabai -m window --focus "$term" && exit 0

ew_scan
[ -n "$EW_TERM" ] && ew_yabai -m window --focus "$EW_TERM"
exit 0
