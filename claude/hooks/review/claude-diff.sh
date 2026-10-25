#!/opt/homebrew/bin/bash
# Alt d's inner half: read-only diff review for the pane's repo. An fzf list of
# changed files with a delta preview; Tab marks rows, ctrl-a marks the lot, and Enter
# opens every marked file in the editor beside the conversation.
#
#   claude-diff.sh [pane_id]     run INSIDE the popup by claude-diff-popup.sh
#
# ---------------------------------------------------------------------------------
# ENTER OPENS AND CLOSES, which is shape (a) of the two the handoff put to the user.
#
# On the Windows machine Enter opened the marked files and *hid* the float without
# killing it -- a focus move takes the floating layer down there -- so Alt d brought
# the same picker back with its diff intact and the keyboard landed in the editor. A
# tmux popup is MODAL AND CANNOT BE HIDDEN, only closed: with one open, no root
# binding fires at all (measured 2026-09-10 by sending two real Alt-d presses through
# an attached client -- the second went to the popup). So the round trip is not
# available, and the choice was between closing on Enter and staying open over the
# editor you just sent a file to.
#
# Shape (a) it is: execute-silent opens the files and select-pane puts the keyboard
# in the editor, then abort closes the popup on top of it, so the press ends with the
# file on screen and nothing in the way. Alt d re-opens a fresh picker.
#
# THE SECOND PRESS CLOSES IT, and that binding lives INSIDE fzf
# (ct_fzf_close_bind, in claude-theme.sh) for the same modality reason -- there is
# no tmux binding to press while it is up.
#
# IT NEVER OPENS ITSELF. The Stop hook on the Windows machine used to open this panel
# at the end of every turn behind a flag; that is gone (claude-git-refresh.sh leaves
# only the breadcrumb doctor.sh reads). A panel that appears by itself is a panel that
# appears while you are reading something else.

set -u
. "${BASH_SOURCE[0]%/*/*}/lib/claude-resolve.sh"
HOOKS="${BASH_SOURCE[0]%/*/*}"

CHANGED="$HOOKS/review/claude-changed-files.sh"
PREVIEW="$HOOKS/review/claude-diff-preview.sh"
OPEN="$HOOKS/editor/claude-open.sh"

# The repo is the pane's, resolved the same way every other key resolves it. The
# popup passes the pane in as a real id -- claude-diff-popup.sh got it from a
# run-shell binding, which does expand formats -- and the resolver validates it.
claude_resolve "${1:-}" || exit 0
ORIGIN="$CR_PANE"
[ -n "$CR_REPO" ] && cd "$CR_REPO" 2>/dev/null

# THE POSITIONAL PARAMETERS ARE CLEARED, AND THIS LINE IS NOT TIDINESS -- WITHOUT IT
# THE PICKER IS EMPTY IN EVERY REPO.
#
# claude-changed-files.sh is SOURCED, so it sees THIS script's arguments as its own,
# and its first line is "a repo was given, cd to it". Our $1 is a PANE ID: it cd'd to
# `%0`, failed, and `exit 0`-ed out of the command substitution -- so `files` came
# back empty and Alt d drew "No changes" over a dirty tree. Nothing on stderr, because
# the failure is a deliberate `|| exit 0` inside the helper.
#
# Caught 2026-09-10 by tracing the script from inside the popup, which is the only
# place it runs: a popup is not a pane, so there was nothing to capture-pane and the
# only symptom on screen was a correct-looking empty state.
set --

# A repo root has a .git entry -- a directory, or a FILE for a worktree, and at least
# one worktree is live on this machine. The builtin test answers for nothing;
# `git rev-parse` is kept for a launch from a subdirectory, where .git is absent but
# the repo is real.
if [ ! -e .git ] && ! git rev-parse --git-dir >/dev/null 2>&1; then
    # An error, not an empty list: there is nothing a refresh could change, so this
    # one deliberately does not offer one. Styled like the empty states so it still
    # reads as part of the same set.
    printf '%s\n  %sNot a git repository:%s %s\n\n  %sany key closes.%s\n' \
        "${CT_ESC}[H${CT_ESC}[2J" "$CT_SGR_RED" "$CT_RESET" "$PWD" \
        "$CT_SGR_COMMENT" "$CT_RESET"
    read -r -n 1
    exit 0
fi

# SOURCED inside the substitution: the fork is paid either way, and `bash file` on
# top of it would be a second process creation. fzf's reloads source it the same way.
files="$( . "$CHANGED" )"

# DRY RUN: the rows this press would show, and nothing else. Everything above is
# resolution and the list; everything below needs a tty, and this script only ever
# runs inside a popup -- which is not a pane, so there is nothing to capture-pane and
# no way to see it fail. The empty-picker bug above looked exactly like a correct
# empty state on screen. It must stay ABOVE the empty-state loop, which blocks on a
# keypress.
if [ -n "${CLAUDE_DIFF_DRYRUN:-}" ]; then
    printf '%s\n' "$files"
    exit 0
fi

# Same empty-state contract as the launcher and the switcher: any key refreshes, Esc
# or q closes. A real refresh loop rather than "press any key to close", because
# reviewing is exactly when new changes turn up underneath you.
while [ -z "$files" ]; do
    ct_empty_state "No changes in ${PWD##*/}." || exit 0
    files="$( . "$CHANGED" )"
done


# The render cache prefix is EXPORTED so every preview bash sees it, and the picker
# sweeps its own files on exit through the shared trap. The prefix carries this
# picker's pid, so a second picker's files are never in the sweep.
CACHE_DIR="$CLAUDE_DIR/diff-cache"
[ -d "$CACHE_DIR" ] || mkdir -p "$CACHE_DIR" 2>/dev/null
CLAUDE_DIFF_CACHE="$CACHE_DIR/$$-"
export CLAUDE_DIFF_CACHE
claude_rm_prefix_on_exit "$CLAUDE_DIFF_CACHE"

# The repo, for the Enter binding to expand rather than embed -- see the note there.
CLAUDE_DIFF_REPO="$PWD"
export CLAUDE_DIFF_REPO

# ---------------------------------------------------------------------------------
# THE PREVIEW IS THE POINT OF THIS PICKER, so it gets more of the popup than the
# shared 65%. The popup covers Claude's pane exactly, less the two columns its border
# costs -- 118 at the default centre line -- and the rows are `XY<TAB>path`, which
# needs far less width than a diff does.
#
# The `<100(up:75%)` half is a BREAKPOINT, not a position: below its minimum width
# fzf does not shrink the preview, it HIDES it, and the list still renders -- so it
# reads as "the diff is blank" when it was never drawn at all.
DIFF_PREVIEW='right:70%,<100(up:75%),border-left'

# {1} AND {2} ARE BARE ON PURPOSE. fzf substitutes each as a SINGLE-QUOTED string, so
# wrapping one in double quotes as well hands git a path with the quotes still in it
# -- `Could not access ''tests/test_units.py''` -- git finds nothing, delta gets no
# input, and the preview renders BLANK at every width. That looks exactly like a
# too-narrow preview window.
#
# ENTER OPENS EVERY MARKED FILE, and {+2} is the whole of how: fzf expands {+...} to
# the field from every marked row, each already single-quoted, and falls back to the
# row under the cursor when nothing is marked. So the single-file gesture needs no
# branch anywhere, here or in claude-open.sh -- which puts all of them in ONE
# --remote-expr rather than one nvim per file, caps at 50, and says what it dropped.
#
# THE REPO IS PASSED EXPLICITLY rather than left to the editor's cwd: there is one
# Neovim for every repo, so its cwd is whichever repo was touched last.
#
# AND IT TRAVELS AS AN ENVIRONMENT VARIABLE, not as text pasted into the binding.
# fzf's action string is taken apart by fzf and then by a shell, so a repo path
# written into it literally has to survive both: a single quote ends the quoting, and
# a parenthesis is counted by fzf's own scanner looking for the end of execute(...).
# `"$CLAUDE_DIFF_REPO"` puts no path characters in the string at all -- the shell fzf
# spawns expands it, and quotes, spaces and brackets are its problem rather than ours.
# The Windows version pasted the path in and documented the quote case as a known
# break; it did not have to be one.
#
# --multi BELONGS TO THIS PICKER, not to CLAUDE_FZF_OPTS. The switcher, the launcher
# and the menu all act on exactly one row; a marker column and a Tab key that meant
# nothing would be worse than useless there. The shared array already carries
# --marker in the palette's green, which has never rendered anywhere until now.
#
# ctrl-a is toggle-all, not select-all: it marks everything on an unmarked list and
# clears a fully marked one. It costs fzf's default ctrl-a (beginning-of-line), which
# is a fair trade when the query is a filename.
#
# ctrl-r also EMPTIES THE RENDER CACHE: the list is being asked for again because
# something changed -- HEAD, perhaps -- and a file's mtime cannot say so.
printf '%s\n' "$files" | fzf \
    --with-shell "$CLAUDE_HOOKS_BASH -c" \
    "${CLAUDE_FZF_OPTS[@]}" \
    --ansi \
    --multi \
    --delimiter=$'\t' --with-nth=1.. --nth=2 --tabstop=4 \
    --prompt='changes > ' \
    --header="${PWD##*/} - Tab marks, ctrl-a all, Enter opens - Alt d or Esc closes - $CLAUDE_FZF_KEYHINT" \
    --bind "$(ct_fzf_close_bind alt-d)" \
    --bind 'ctrl-a:toggle-all' \
    --bind "ctrl-r:reload(. '$CHANGED')+execute-silent(rm -f '$CLAUDE_DIFF_CACHE'*)+refresh-preview" \
    --bind "enter:execute-silent('$OPEN' --origin '$ORIGIN' \"\$CLAUDE_DIFF_REPO\" {+2})+abort" \
    --preview ". '$PREVIEW' {1} {2}" \
    --preview-window="$DIFF_PREVIEW" >/dev/null

exit 0
