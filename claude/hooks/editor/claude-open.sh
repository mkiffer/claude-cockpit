#!/opt/homebrew/bin/bash
# Bring the editor to the front, in a given repo, optionally on given files.
#
#   claude-open.sh [--origin %N] <repo> [file...]
#   . claude-open.sh ; claude_open --origin %3 /path/to/repo   (library form)
#
# THE SINGLE ENTRY TO THE EDITOR. Everything that opens a file comes through here:
# Alt e, the launcher's new window, and Alt d's Enter when Phase 4 lands.
#
# MORE THAN ONE FILE, AND STILL ONE PROCESS. The review picker will be --multi, so
# Enter can arrive with fifty paths. They go into ONE --remote-expr as a Vimscript
# list, never a call per file. The expression grows with the list; the process count
# does not.
#
# --origin is recorded in ~/.claude/status/edit-origin so Alt e pressed inside the
# editor knows where to send you back to.
#
# ---------------------------------------------------------------------------------
# ORDER MATTERS: LOOK FOR THE PANE FIRST, AND ONLY THEN TOUCH THE SOCKET.
#
# The pane list is THE CREATION GATE -- the only thing that may decide to build a
# second editor -- and no exit status from the client can answer that question:
# `--remote-expr` exits 2 both for a dead socket AND for an expression error
# (measured here: rc 2 with `E247 ... connection refused` on stderr). If the pane is
# there we focus it and never create a second one; a failed RPC just means the file
# did not open -- nvim is still booting, most likely -- so press the key again.
#
# ---------------------------------------------------------------------------------
# WHAT IS NOT HERE, AND WHY. The Windows version is 501 lines, most of them a cache
# and its failure modes: a recorded editor pane id, a recorded per-tab view id, a
# session tag on each so ids from a dead session could not be mistaken for live ones,
# and a fall-back to the pane list whenever one of them turned out to be stale. All
# of it existed because `list-panes --json` cost ~500ms there. It costs ~6ms here, so
# this file asks every time and there is nothing to go stale, nothing to invalidate,
# and no way for the fast path and the slow path to disagree about where Enter lands.

[ -n "${CLAUDE_OPEN_LOADED:-}" ] && return 0
CLAUDE_OPEN_LOADED=1
. "${BASH_SOURCE[0]%/*/*}/lib/claude-lib.sh"
. "${BASH_SOURCE[0]%/*}/claude-edit-window.sh"
CLAUDE_OPEN_HOOKS="${BASH_SOURCE[0]%/*/*}"

NVIM=/opt/homebrew/bin/nvim

# HOW MANY FILES ONE PRESS MAY OPEN. ctrl-a in the review picker marks every changed
# row, and a mass reformat makes that a big number. What is dropped is REPORTED
# rather than swallowed -- `note` rides the same RPC and the Lua side notifies it in
# the editor you are focused into a moment later.
CLAUDE_OPEN_MAX="${CLAUDE_OPEN_MAX:-50}"

SQ="'"

# The file list as a Vimscript list literal: ['a','b']. Single-quoted strings, so a
# quote inside a path is DOUBLED rather than backslash-escaped -- vimscript's own
# rule, and the only one that survives being written through a tool boundary.
#
# IT ASSIGNS, IT DOES NOT PRINT: `x="$(f)"` is a fork, and this runs on a keypress.
_open_vimlist() {
    local f q
    OPEN_VIMLIST=""
    for f in "$@"; do
        q="${f//$SQ/$SQ$SQ}"
        OPEN_VIMLIST="$OPEN_VIMLIST${OPEN_VIMLIST:+,}$SQ$q$SQ"
    done
    OPEN_VIMLIST="[$OPEN_VIMLIST]"
}

# The whole --remote-expr argument, in OPEN_EXPR. Split out so the dry run can assert
# on exactly what would be sent without sending it.
_open_expr() {
    local rq nq
    rq="${repo//$SQ/$SQ$SQ}"
    nq="${note//$SQ/$SQ$SQ}"
    _open_vimlist "${files[@]}"
    OPEN_EXPR="v:lua.require('claude').open('$rq', $OPEN_VIMLIST, '$nq')"
}

# Push the repo and files into the running editor.
_open_rpc() {
    local sock=""
    [ -n "$repo" ] || return 0
    # The socket nvim ACTUALLY bound: claude-edit.sh takes a private name when the
    # conventional one is held, and records what it took.
    [ -r "$CLAUDE_DIR/edit-sock" ] && IFS= read -r sock < "$CLAUDE_DIR/edit-sock"
    [ -n "$sock" ] || sock="$CLAUDE_DIR/edit.sock"
    _open_expr
    # --headless is kept for the STREAM, not for speed. On the Windows machine it was
    # the single biggest saving on this path (1217ms -> 129ms) because the client
    # booted a whole TUI first. Measured here, three ways over three calls each:
    # headless 28ms, headless -u NONE 27ms, no flag at all 27ms -- the saving does not
    # exist on this machine. What --headless still buys is that E247 goes to stderr,
    # where the redirection below catches it instead of drawing it into the pane.
    "$CLAUDE_TIMEOUT" 5 "$NVIM" --headless --server "$sock" --remote-expr "$OPEN_EXPR" >/dev/null 2>&1
    # Exit status deliberately ignored: 2 means dead socket OR expression error, and
    # the pane is real either way. See the header.
    return 0
}

# claude_open [--origin %N] <repo> [file...]
claude_open() {
    local origin="" ed_pane="" origin_win="" repo note="" f total w p role name
    local main_win=""
    local -a files=()

    if [ "${1:-}" = --origin ]; then origin="${2:-}"; shift 2; fi
    case "$origin" in %[0-9]*) ;; *) origin="" ;; esac

    repo="${1:-}"
    [ "$#" -gt 0 ] && shift

    # EVERY remaining argument is a file, in the order it arrived -- fzf hands over
    # marked rows top to bottom, and that order is what the editor puts on screen.
    # The picker hands over REPO-RELATIVE paths, because that is what git printed;
    # they are made absolute HERE rather than left to the server's cwd, which with one
    # editor and many repos is whichever repo was touched last.
    for f in "$@"; do
        [ -n "$f" ] || continue
        case "$f" in /*) ;; *) f="$repo/$f" ;; esac
        files+=("$f")
    done

    total=${#files[@]}
    if [ "$total" -gt "$CLAUDE_OPEN_MAX" ]; then
        note="claude: opened the first $CLAUDE_OPEN_MAX of $total changed files"
        files=("${files[@]:0:CLAUDE_OPEN_MAX}")
    fi

    # DRY RUN. Everything above this line is pure argument handling, so a test can
    # assert on the whole argv -> expression path -- the cap included -- with no
    # editor, no tmux and no lock. It must stay ABOVE the lock: a test that took the
    # real one would leave it behind on a failure.
    if [ -n "${CLAUDE_OPEN_DRYRUN:-}" ]; then
        _open_expr
        printf '%s\n' "$OPEN_EXPR"
        return 0
    fi

    claude_dirs
    # Two presses in flight at once must not both conclude "there is no editor" and
    # both create a window. EXITS rather than queues, and therefore no `exec` below
    # either -- exec skips the trap and leaks the lock.
    claude_lock "$CLAUDE_LOCKS_DIR/open" || return 0

    # ONE PASS for everything: the editor's host pane, the origin's window, and where
    # `main` is for the placement below.
    #
    # ROLE LAST, ALWAYS. TAB is an IFS whitespace character, so bash collapses a run
    # of them: with the role in the middle, an ordinary pane's empty role vanishes and
    # every later field shifts left. That exact mistake threw away both live sessions
    # in claude-live-panes.sh on 2026-09-10, and the rule is now the same everywhere --
    # the only field that can be empty is the last one.
    while IFS=$'\t' read -r w p name role; do
        [ -n "$p" ] || continue
        [ "$p" = "$origin" ] && origin_win="$w"
        [ "$name" = main ] && [ -z "$main_win" ] && main_win="$w"
        [ "$role" = editor ] && [ -z "$ed_pane" ] && ed_pane="$p"
    done < <(ctmux list-panes -a -F "#{window_id}"$'\t'"#{pane_id}"$'\t'"#{window_name}"$'\t'"#{@claude-role}")

    # Where Alt e sends you back to, written BEFORE the jump. No session tag: tmux
    # pane ids are unique for the life of the server and are never reissued, so an id
    # that no longer resolves is simply gone -- which is the only staleness there is.
    [ -n "$origin" ] && printf '%s|%s' "$origin" "$origin_win" > "$CLAUDE_DIR/edit-origin" 2>/dev/null

    if [ -n "$ed_pane" ]; then
        _open_rpc
        # ON THE USER'S OWN SERVER THE EDITOR IS A WINDOW (README decision 24), and
        # the keyboard goes there instead of into a pane. Everything below is the tmux
        # path, for scratch servers: the `edit` window's pane is the editor there.
        claude_edit_window && return 0
        # BOTH CALLS, AND IN THIS ORDER. Measured 2026-09-10: select-pane on a pane in
        # another window exits 0 and sets THAT window's active pane without bringing it
        # forward, so select-pane alone silently does half the job; select-window takes
        # a PANE id and resolves it to its window, so the pair needs no window lookup.
        ctmux select-window -t "$ed_pane"
        ctmux select-pane -t "$ed_pane"
        return 0
    fi

    # NO EDITOR AT ALL: create the window with the repo (and the files) already on
    # nvim's own argument list, so the first open needs no RPC against a server that
    # is still booting.
    #
    # BUT NOT IF NOBODY IS ATTACHED. Building a window nobody is looking at is how the
    # Windows machine banked three ghost tabs and an orphaned editor holding the pipe.
    [ -n "$(ctmux list-clients -F '#{client_tty}')" ] || return 0

    # printf %q, not the naive '%s' the Windows file used and documented as broken for
    # a path containing a quote: tmux hands this string to /bin/sh, and %q produces
    # something sh will take back apart exactly as it went in.
    local cmd
    printf -v cmd '%q %q' "$CLAUDE_OPEN_HOOKS/editor/claude-edit.sh" "$repo"
    for f in "${files[@]}"; do printf -v cmd '%s %q' "$cmd" "$f"; done

    # The new window takes focus by itself, which IS "bring the editor forward" -- on
    # the tmux path. On the desktop the pane draws nothing (it hosts a headless
    # server), so it is built with -d, the conversation keeps the screen, and the
    # editor's own window takes the keyboard below.
    local new desk=""
    ew_desktop && desk=-d
    new=$(ctmux new-window $desk -n edit -c "${repo:-$HOME}" -P -F '#{window_id}' "$cmd")
    case "$new" in @[0-9]*) ;; *) return 1 ;; esac

    # THE EDITOR HAS ONE PLACE: immediately after `main`. new-window appends, so a
    # window rebuilt after a `:qa` would otherwise land at the end of the row and every
    # repo window opened afterwards would move it. ONE call -- `move-window -a` inserts
    # after the target and renumbers the rest (measured: main/alpha/beta/edit became
    # main/edit/alpha/beta). The Windows version walked it left one round trip at a
    # time. With no `main` window there is nothing to sit after, and appending is
    # already right.
    [ -n "$main_win" ] && ctmux move-window -a -s "$new" -t "$main_win"
    # The window's remote UI retries while the server boots (claude-edit-attach.sh),
    # so it can be opened at once.
    [ -n "$desk" ] && claude_edit_window
    return 0
}

if [ "${BASH_SOURCE[0]}" = "$0" ]; then
    claude_open "$@"
    exit $?
fi
