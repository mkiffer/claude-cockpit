#!/opt/homebrew/bin/bash
# Bring a window's editor forward, optionally on given files -- building it first if
# that window has none.
#
#   claude-open.sh [--origin %N] <repo> [file...]
#   . claude-open.sh ; claude_open --origin %3 /path/to/repo   (library form)
#
# THE SINGLE ENTRY TO THE EDITORS. Everything that opens a file comes through here:
# Alt e (claude-edit-toggle.sh) and Alt d's Enter (review/claude-diff.sh).
#
# EVERY WINDOW OWNS ITS OWN EDITOR (README decision 30), and the ORIGIN PANE says
# which window this is about: the editor used is the one in the origin's window,
# never one elsewhere, and if that window has none a pane is split off the origin, on
# its right. With no --origin the attached client's active pane is the origin.
#
# MORE THAN ONE FILE, AND STILL ONE PROCESS. The review picker is --multi, so Enter
# can arrive with fifty paths. They go into ONE --remote-expr as a Vimscript list,
# never a call per file.
#
# ---------------------------------------------------------------------------------
# ORDER MATTERS: LOOK FOR THE PANE FIRST, AND ONLY THEN TOUCH THE SOCKET.
#
# The pane list is THE CREATION GATE -- the only thing that may decide to build an
# editor -- and no exit status from the client can answer that question:
# `--remote-expr` exits 2 both for a dead socket AND for an expression error
# (measured: rc 2 with `E247 ... connection refused` on stderr). If the pane is there
# we focus it and never build a second one; a failed RPC just means the file did not
# open -- nvim is still booting, most likely -- so press the key again.
#
# There is no cache of which pane is whose editor: `list-panes -a` costs ~6ms here,
# so this asks every time and there is nothing to go stale.

[ -n "${CLAUDE_OPEN_LOADED:-}" ] && return 0
CLAUDE_OPEN_LOADED=1
. "${BASH_SOURCE[0]%/*/*}/lib/claude-lib.sh"
. "${BASH_SOURCE[0]%/*}/claude-divider.sh"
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

# Push the files into a running editor, through the socket its pane records.
_open_rpc() {   # <editor pane>
    local sock
    # Alt e on a window that already has an editor sends nothing: there is nothing
    # to open, and the RPC would only be a process.
    [ ${#files[@]} -gt 0 ] || [ -n "$note" ] || return 0
    sock=$(ctmux display -p -t "$1" '#{@claude-edit-sock}')
    [ -n "$sock" ] || return 0
    _open_expr
    # --headless keeps E247 on stderr, where the redirection catches it, instead of
    # drawing it into the pane that runs this.
    "$CLAUDE_TIMEOUT" 5 "$NVIM" --headless --server "$sock" --remote-expr "$OPEN_EXPR" >/dev/null 2>&1
    # Exit status deliberately ignored: 2 means dead socket OR expression error, and
    # the pane is real either way. See the header.
    return 0
}

# claude_open [--origin %N] <repo> [file...]
claude_open() {
    local origin="" origin_win="" ed_pane="" width="" repo note="" f total w p ww role
    local -a files=()

    if [ "${1:-}" = --origin ]; then origin="${2:-}"; shift 2; fi
    case "$origin" in %[0-9]*) ;; *) origin="" ;; esac

    repo="${1:-}"
    [ "$#" -gt 0 ] && shift

    # EVERY remaining argument is a file, in the order it arrived -- fzf hands over
    # marked rows top to bottom, and that order is what the editor puts on screen.
    # The picker hands over REPO-RELATIVE paths, because that is what git printed;
    # they are made absolute HERE, so the editor's own cwd never decides where a file
    # is.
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

    # BUT NOT IF NOBODY IS ATTACHED. Building a pane nobody is looking at is how the
    # Windows machine banked three ghost tabs and an orphaned editor. Both callers
    # are keypresses, so a client is the normal case; this also answers "which pane"
    # when no origin was given.
    [ -n "$(ctmux list-clients -F '#{client_tty}')" ] || return 0
    [ -n "$origin" ] || origin=$(ctmux display -p '#{pane_id}')
    case "$origin" in %[0-9]*) ;; *) return 1 ;; esac

    claude_dirs
    # Two presses in flight at once must not both conclude "this window has no
    # editor" and both split one off. EXITS rather than queues, and therefore no
    # `exec` below either -- exec skips the trap and leaks the lock.
    claude_lock "$CLAUDE_LOCKS_DIR/open" || return 0

    # ONE PASS: the origin's window and width, and every editor pane.
    #
    # ROLE LAST, ALWAYS. TAB is an IFS whitespace character, so bash collapses a run
    # of them: with the role in the middle, an ordinary pane's empty role vanishes and
    # every later field shifts left. That exact mistake threw away both live sessions
    # in claude-live-panes.sh on 2026-09-10.
    local -a eds=()
    while IFS=$'\t' read -r w p ww role; do
        [ -n "$p" ] || continue
        [ "$p" = "$origin" ] && { origin_win="$w"; width="$ww"; }
        [ "$role" = editor ] && eds+=("$w $p")
    done < <(ctmux list-panes -a -F "#{window_id}"$'\t'"#{pane_id}"$'\t'"#{window_width}"$'\t'"#{@claude-role}")
    [ -n "$origin_win" ] || return 1

    # THIS WINDOW'S EDITOR, and only this window's. An editor in another window is a
    # different conversation's, and opening into it is the bug decision 30 removes.
    for f in "${eds[@]}"; do
        [ "${f% *}" = "$origin_win" ] && { ed_pane="${f#* }"; break; }
    done

    if [ -n "$ed_pane" ]; then
        # Where Alt e in the editor sends you back to. A pane option on the editor,
        # so it dies with it -- and never the editor itself, which is what an Alt e
        # pressed IN the editor would otherwise record.
        [ "$origin" != "$ed_pane" ] && ctmux set -p -t "$ed_pane" @claude-edit-origin "$origin"
        _open_rpc "$ed_pane"
        # BOTH CALLS, AND IN THIS ORDER. Measured 2026-09-10: select-pane on a pane in
        # another window exits 0 and sets THAT window's active pane without bringing it
        # forward. Here it is the origin's own window, which is normally the current
        # one -- but Alt d's Enter runs from a popup, and the pair costs nothing.
        ctmux select-window -t "$ed_pane"
        ctmux select-pane -t "$ed_pane"
        return 0
    fi

    # NO EDITOR IN THIS WINDOW: split one off the origin, on its right, with the
    # repo (and the files) already on nvim's own argument list, so the first open
    # needs no RPC against a server that is still booting.
    #
    # printf %q: tmux hands this string to /bin/sh, and %q produces something sh will
    # take back apart exactly as it went in.
    local cmd new
    printf -v cmd '%q %q' "$CLAUDE_OPEN_HOOKS/editor/claude-edit.sh" "$repo"
    for f in "${files[@]}"; do printf -v cmd '%s %q' "$cmd" "$f"; done

    # AT THE STORED CENTRE LINE, so a new editor matches every other one and Alt .
    # has nothing to correct. div_editor_cols is clamped against this window's width.
    div_read
    div_editor_cols "$DIV_PCT" "$width"
    new=""
    [ -n "$DIV_ED_COLS" ] && new=$(ctmux split-window -h -t "$origin" -l "$DIV_ED_COLS" \
                                       -c "${repo:-$HOME}" -P -F '#{pane_id}' "$cmd")
    # The origin may be narrower than the window, when the user has split it: then
    # the stored width does not fit and tmux refuses. Half the pane, rather than none.
    [ -n "$new" ] || new=$(ctmux split-window -h -t "$origin" \
                               -c "${repo:-$HOME}" -P -F '#{pane_id}' "$cmd")
    case "$new" in %[0-9]*) ;; *) return 1 ;; esac
    # THE ROLE IS SET HERE, INSIDE THE LOCK, not left to claude-edit.sh: that runs
    # in the new pane a moment later, and a second press in between would find no
    # editor in this window and split another. claude-edit.sh sets it too, for a
    # pane started any other way. The origin is recorded for Alt e's way back; the
    # new pane already has the keyboard. One tmux call for both.
    ctmux set -p -t "$new" @claude-role editor \; set -p -t "$new" @claude-edit-origin "$origin"
    return 0
}

if [ "${BASH_SOURCE[0]}" = "$0" ]; then
    claude_open "$@"
    exit $?
fi
