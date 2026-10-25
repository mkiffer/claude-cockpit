#!/opt/homebrew/bin/bash
# Rename this instance's tmux window to "<alias>: <topic>".
#
#   claude-tab-label.sh <session-id> <cwd>
#
# ---------------------------------------------------------------------------------
# THE HANDOFF SAID THIS FEATURE HAD NO SOURCE ON THIS MACHINE. IT HAS A BETTER ONE.
#
# The Windows tree took the topic from the terminal TITLE Claude Code sets, and
# claude-live-panes.sh records the measurement that killed that here: a live Claude
# pane's #{pane_title} stayed at the shell's own hostname across a whole turn on
# 2.1.236, while #{pane_current_command} did change. The setting schema has
# terminalTitleFromRename, so the feature exists somewhere ahead of this build, and
# homebrew-cask has nothing newer. So the README recorded tab labelling as blocked.
#
# It is not blocked, because THE TRANSCRIPT IS A SOURCE and this repo was already
# reading it. claude-launcher.sh builds every RESUME row by pulling the first user
# message out of ~/.claude/projects/<encoded-cwd>/<session>.jsonl, and
# claude-status.sh already writes the session id as its state file's own name. The
# same two facts name the same file from a hook. No Claude Code upgrade needed, and
# the source is better than the title would have been: a title is whatever the TUI
# last drew, while the first user message is FIXED for the life of the conversation
# -- so the label is stable, which is the property a tab label actually needs.
#
# THE EXTRACTION IS DELIBERATELY THE LAUNCHER'S, character for character in its jq.
# There is one shape of a transcript line in this repo and it should stay one shape:
# the string-or-array content, the <...> strip, the whitespace collapse and the
# "Caveat: The messages below" local-command detection were each a separate bug
# found once. Two copies of that is two places for the next one to be fixed in only
# one of.
# ---------------------------------------------------------------------------------

set -u
. "${BASH_SOURCE[0]%/*/*}/lib/claude-lib.sh"
claude_dirs

sid="${1:-}"
cwd="${2:-}"
[ -n "$sid" ] || exit 0
[ -n "${TMUX_PANE:-}" ] || exit 0

# HOW LONG A TOPIC GETS. The launcher takes 58 characters because it draws one
# conversation per ROW in a full-width picker. A tab is not a row: tmux gives the
# window list whatever is left after status-left (20) and status-right (60), so on
# this 200-column terminal three windows share about forty columns each. 24 is what
# fits with a repo name in front of it and still says something.
TOPIC_MAX=24

# --- the marker -------------------------------------------------------------------
#
# CREATED ONLY ON SUCCESS, and that is the opposite of the notifier's marker
# deliberately.
#
# This runs from claude-status.sh's `running` branch, which is UserPromptSubmit --
# and UserPromptSubmit fires as the prompt is submitted, with NO GUARANTEE that
# Claude Code has flushed that message to the transcript yet. A marker written up
# front would make the very first attempt the only attempt, and a race lost by
# milliseconds would leave the window unlabelled for the whole session with nothing
# to retry it.
#
# So: no topic found, no marker, and the next turn tries again. The cost of being
# wrong is one grep per turn until it works, on a file whose first matching line is
# at the top; the cost of the other order is a feature that silently does not
# happen. claude-status.sh's own `[ -e ]` test is an OPTIMISATION that saves the
# process once this has succeeded -- this file is what decides.
marker="$CLAUDE_MARKERS/label-$sid"
[ -e "$marker" ] && exit 0

# --- find the transcript ----------------------------------------------------------
#
# Claude Code encodes a cwd into a project-directory name by replacing every
# non-alphanumeric character with a dash. ${var//[^a-zA-Z0-9]/-} is that rule
# exactly, as a builtin substitution -- no sed, no tr, no subshell.
[ -n "$cwd" ] || exit 0
enc="${cwd//[^a-zA-Z0-9]/-}"
tr_file="$HOME/.claude/projects/$enc/$sid.jsonl"
[ -r "$tr_file" ] || exit 0

# `--` EVEN THOUGH THIS PATH IS ABSOLUTE. It starts with `/`, so grep cannot read it
# as an option bundle and the guard is not load-bearing here. It is written anyway
# because the rule in claude-launcher.sh is "any command handed one of these paths
# needs the guard", and a rule with an unexplained exception in it is a rule that
# gets dropped from the one place it mattered.
topic=$(grep -m1 '"type":"user"' -- "$tr_file" 2>/dev/null | "$CLAUDE_TIMEOUT" 3 jq -r '
    (if (.message.content | type) == "string"
     then .message.content
     else ([.message.content[]? | select(.type == "text") | .text] | join(" "))
     end) // ""
    | gsub("<[^>]*>"; "")
    | gsub("[[:space:]]+"; " ")
    | if test("Caveat: The messages below") then "(local command session)" else . end
    | ltrimstr(" ")' 2>/dev/null)

# A session whose first message is a slash command has no topic worth a tab: the
# launcher shows "(local command session)" because a picker row has space to say so,
# a tab does not. Leave the window named whatever it was.
case "$topic" in
    ''|'(local command session)') exit 0 ;;
esac

# --- the alias --------------------------------------------------------------------
#
# THE ALIAS IS THE WINDOW'S EXISTING NAME, TRUNCATED AT THE FIRST COLON, and taking
# it from there rather than from the cwd buys two things.
#
# It is IDEMPOTENT: relabelling "DevDash: fix the eslint run" yields "DevDash: ..."
# again rather than "DevDash: fix the eslint run: ...", so this can run twice
# without accumulating.
#
# And it PRESERVES THE LAUNCHER'S DISAMBIGUATION. claude-launcher.sh appends `~2` to
# a second window opened on the same repo, so the two are distinguishable in the
# switcher; deriving the alias from the cwd here would collapse them back to the
# same string, which is the one thing the suffix exists to prevent.
read -r wid wname < <(ctmux display -p -t "$TMUX_PANE" '#{window_id} #{window_name}')
[ -n "${wid:-}" ] || exit 0
alias_part="${wname%%:*}"
# Trailing space, for a name that was already "repo: topic" with a space after the
# colon on a previous pass -- ${x%%:*} keeps everything before the colon, which for
# a name like "repo : x" would be "repo ".
alias_part="${alias_part% }"
[ -n "$alias_part" ] || alias_part="${cwd##*/}"
[ -n "$alias_part" ] || alias_part="claude"

# TRUNCATED BY CHARACTER, NOT BY BYTE. claude-lib.sh forces LC_ALL=C.UTF-8, so this
# slice counts characters -- a prompt that opens with an emoji or an accented word
# would otherwise be cut mid-codepoint and reach tmux as a broken byte.
topic="${topic:0:TOPIC_MAX}"
topic="${topic% }"

# EVERY `#` IS DOUBLED, AND THIS IS THE ONE SECURITY-SHAPED THING IN THE FILE.
#
# `rename-window` FORMAT-EXPANDS ITS ARGUMENT. Measured on tmux 3.5a, 2026-09-10:
# renaming a window to `topic #{session_name} #S` stores it as `topic i i`. And the
# stored name is drawn through `#W` in tmux.conf's window-status-format, where a
# `#[fg=red]` in it is applied as STYLE rather than shown as text.
#
# The topic is the first thing the user typed into a Claude session -- arbitrary
# text, and in an agentic session not necessarily text a human typed at all. So a
# prompt beginning `#[fg=red]` restyles the status bar, and one containing
# `#{...}` puts tmux's own state into a tab label. Doubling is tmux's escape:
# `##{session_name}` stores and draws as the literal `#{session_name}`.
#
# `#(shell command)` was the one worth checking hardest, because that is the form
# that would be a real command injection. It is NOT executed here: renaming to
# `topic #(touch /tmp/PWNED)` stored `topic ` and the file was never created, with
# two seconds to appear. Doubling makes it inert as text as well.
#
# AFTER THE TRUNCATION, FOR A DULLER REASON THAN THE FIRST DRAFT CLAIMED. It said
# escaping first could split a `##` pair and leave a dangling escape character. That
# is not a hazard here -- the topic is the last thing in the name, so a trailing `#`
# has nothing after it to act on -- and it is not even observable: `rename-window`
# CONSUMES one level of escaping, so `a##` and `a#` are stored as the same name. The
# check written for it could not be made to fail and was removed; the note is in
# tests/phase5-test.sh where the check used to be.
#
# The real reason is the budget. Escaping last means TOPIC_MAX counts characters the
# USER typed, so a topic with a hash in it is not silently shortened to make room
# for an escape character nobody asked for.
topic="${topic//#/##}"


# --- rename -----------------------------------------------------------------------
#
# THERE IS NO `set -w automatic-rename off` HERE, AND THAT IS A MEASUREMENT.
#
# The obvious worry is that tmux's automatic-rename overwrites this label with `zsh`
# on the next redraw, so the first draft set the option off first. Measured on tmux
# 3.5a, 2026-09-10: `rename-window` ALREADY SETS automatic-rename off for the window
# it renames -- `show -wv automatic-rename` reads `on` before the call and `off`
# after it, with nothing else touching the option. `new-window -n <name>` does the
# same at creation, and tmux/tmux.conf sets it off globally on top of both.
#
# So the call was dead three times over, and the check written for it could not be
# made to fail -- which is how it was found. It cost one tmux round trip on the
# label path and bought nothing. CLAUDE.md's rule earns its keep here: the mutation
# that was supposed to break this is what proved the line was never doing anything.

# `--` BEFORE THE NAME, because the name is user text: a first message beginning
# with a dash would otherwise be read as options by rename-window. The same guard
# tmux.conf's own `bind ,` uses.
ctmux rename-window -t "$wid" -- "$alias_part: $topic" || exit 0

# Only now. See the marker note above.
: > "$marker" 2>/dev/null
exit 0
