#!/opt/homebrew/bin/bash
# Renames this instance's tmux window to "<alias>: <topic>", once per session.
#
#   claude-tab-label.sh <session-id> <cwd>     run by claude-record-state.sh on `running`
#
# The topic is the session's first user message, read from its transcript. That never
# changes, so the label is stable. The title extraction is shared with the launcher's
# RESUME rows (lib/claude-prompt-title.jq).

set -u
. "${BASH_SOURCE[0]%/*/*}/lib/claude-lib.sh"
claude_dirs

sid="${1:-}"
cwd="${2:-}"
[ -n "$sid" ] || exit 0
[ -n "${TMUX_PANE:-}" ] || exit 0

# A tab gets what status-left and status-right leave over; 24 fits beside a repo name.
TOPIC_MAX=24

# Written only after a successful rename. UserPromptSubmit can fire before Claude Code
# has flushed the prompt to the transcript, so a marker written up front could make a
# lost race permanent. Until it exists, every turn tries again.
marker="$CLAUDE_MARKERS/label-$sid"
[ -e "$marker" ] && exit 0

# Claude Code names a project directory by replacing every non-alphanumeric
# character of the cwd with a dash.
[ -n "$cwd" ] || exit 0
transcript="$HOME/.claude/projects/${cwd//[^a-zA-Z0-9]/-}/$sid.jsonl"
[ -r "$transcript" ] || exit 0

# `--` before the path: transcript paths can start with a dash (see the launcher).
topic=$("$CLAUDE_TIMEOUT" 3 grep -m1 '"type":"user"' -- "$transcript" 2>/dev/null | \
    "$CLAUDE_TIMEOUT" 3 jq -L "$CLAUDE_HOOKS/lib" -r 'include "claude-prompt-title"; prompt_title' 2>/dev/null)

# A session that opened with a slash command has no topic worth a tab.
case "$topic" in
    ''|'(local command session)') exit 0 ;;
esac

# The alias is the window's current name up to its first colon. That makes a second
# run idempotent, and keeps the launcher's `name~2` suffix that tells two windows on
# one repo apart.
read -r wid wname < <(ctmux display -p -t "$TMUX_PANE" '#{window_id} #{window_name}')
[ -n "${wid:-}" ] || exit 0
alias_part="${wname%%:*}"
alias_part="${alias_part% }"
[ -n "$alias_part" ] || alias_part="${cwd##*/}"
[ -n "$alias_part" ] || alias_part="claude"

# Sliced by character, which the forced UTF-8 locale guarantees, so a multibyte
# character is never cut in half.
topic="${topic:0:TOPIC_MAX}"
topic="${topic% }"

# Every `#` is doubled: rename-window format-expands its argument, and the name is
# drawn through #W, where `#[...]` would apply as style (tmux fact 4). The topic is
# arbitrary text. Escaped after the cut, so TOPIC_MAX counts what the user typed.
topic="${topic//#/##}"

# `--` before the name: the alias is user-settable and may begin with a dash.
# rename-window also turns the window's automatic-rename off by itself.
ctmux rename-window -t "$wid" -- "$alias_part: $topic" || exit 0

: > "$marker" 2>/dev/null
exit 0
