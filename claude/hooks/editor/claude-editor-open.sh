#!/opt/homebrew/bin/bash
# Brings a window's editor forward, optionally on given files, building it first if
# that window has none. The single entry to the editors: Alt e
# (claude-editor-toggle.sh) and Alt d's Enter (review/claude-diff-picker.sh).
#
#   claude-editor-open.sh [--origin %N] <repo> [file...]
#   . claude-editor-open.sh; claude_open --origin %3 /path/to/repo    (library form)
#
# The origin pane decides: only an editor in the origin's window is used, and if
# there is none one is split off the origin, on its right. With no --origin the
# attached client's active pane is the origin. Many files still cost one RPC.
#
# The pane list, not the socket, decides whether an editor exists: --remote-expr
# exits 2 both for a dead socket and for an expression error. If the pane is there it
# is focused; a failed RPC only means the file did not open (nvim still booting).

[ -n "${CLAUDE_OPEN_LOADED:-}" ] && return 0
CLAUDE_OPEN_LOADED=1
. "${BASH_SOURCE[0]%/*/*}/lib/claude-lib.sh"
. "${BASH_SOURCE[0]%/*}/claude-divider.sh"
CLAUDE_OPEN_HOOKS="${BASH_SOURCE[0]%/*/*}"

NVIM=/opt/homebrew/bin/nvim

# At most this many files per press; the rest are reported in the editor, not dropped
# silently. ctrl-a in the review picker can mark hundreds.
CLAUDE_OPEN_MAX="${CLAUDE_OPEN_MAX:-50}"

SQ="'"

# The files as a Vimscript list literal ['a','b'], in OPEN_VIMLIST. Single-quoted, so
# a quote inside a path is doubled, which is Vimscript's own rule. It assigns rather
# than prints, because $(...) is a fork on a keypress path.
_open_vimlist() {
    local f q
    OPEN_VIMLIST=""
    for f in "$@"; do
        q="${f//$SQ/$SQ$SQ}"
        OPEN_VIMLIST="$OPEN_VIMLIST${OPEN_VIMLIST:+,}$SQ$q$SQ"
    done
    OPEN_VIMLIST="[$OPEN_VIMLIST]"
}

# The whole --remote-expr argument, in OPEN_EXPR, so the dry run can show exactly
# what would be sent.
_open_expr() {
    local rq nq
    rq="${repo//$SQ/$SQ$SQ}"
    nq="${note//$SQ/$SQ$SQ}"
    _open_vimlist "${files[@]}"
    OPEN_EXPR="v:lua.require('claude').open('$rq', $OPEN_VIMLIST, '$nq')"
}

# Pushes the files into a running editor through the socket its pane records.
_open_rpc() {   # EDITOR_PANE
    local sock
    # A plain Alt e has nothing to open, so it spends no process.
    [ ${#files[@]} -gt 0 ] || [ -n "$note" ] || return 0
    sock=$(ctmux display -p -t "$1" '#{@claude-edit-sock}')
    [ -n "$sock" ] || return 0
    _open_expr
    # --headless keeps an error on stderr, where the redirect catches it. The exit
    # status is ignored: 2 means a dead socket or a bad expression alike.
    "$CLAUDE_TIMEOUT" 5 "$NVIM" --headless --server "$sock" --remote-expr "$OPEN_EXPR" >/dev/null 2>&1
    return 0
}

# claude_open [--origin %N] <repo> [file...]
claude_open() {
    local origin="" origin_window="" editor_pane="" width="" repo note="" f total
    local window pane window_width role entry cmd new_pane
    local -a files=() editors=()

    if [ "${1:-}" = --origin ]; then origin="${2:-}"; shift 2; fi
    case "$origin" in %[0-9]*) ;; *) origin="" ;; esac

    repo="${1:-}"
    [ "$#" -gt 0 ] && shift

    # Files in the order they arrived, which is the order the editor shows them. The
    # picker passes repo-relative paths; they are made absolute here so the editor's
    # cwd never decides where a file is.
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

    # CLAUDE_OPEN_DRYRUN=1 prints the RPC expression and stops. It stays above the
    # lock, so a failing test cannot leave the real lock behind.
    if [ -n "${CLAUDE_OPEN_DRYRUN:-}" ]; then
        _open_expr
        printf '%s\n' "$OPEN_EXPR"
        return 0
    fi

    # Nobody attached means nobody is looking: build nothing.
    [ -n "$(ctmux list-clients -F '#{client_tty}')" ] || return 0
    [ -n "$origin" ] || origin=$(ctmux display -p '#{pane_id}')
    case "$origin" in %[0-9]*) ;; *) return 1 ;; esac

    claude_dirs
    # Two presses at once must not both find no editor and both split one off. The
    # lock exits rather than queues, and nothing below may `exec`, which would skip
    # the trap and leak the lock.
    claude_lock "$CLAUDE_LOCKS_DIR/open" || return 0

    # One pass: the origin's window and width, and every editor pane. Role last.
    while IFS=$'\t' read -r window pane window_width role; do
        [ -n "$pane" ] || continue
        [ "$pane" = "$origin" ] && { origin_window="$window"; width="$window_width"; }
        [ "$role" = editor ] && editors+=("$window $pane")
    done < <(ctmux list-panes -a -F "#{window_id}"$'\t'"#{pane_id}"$'\t'"#{window_width}"$'\t'"#{@claude-role}")
    [ -n "$origin_window" ] || return 1

    # This window's editor and no other: another window's belongs to another conversation.
    for entry in "${editors[@]}"; do
        [ "${entry% *}" = "$origin_window" ] && { editor_pane="${entry#* }"; break; }
    done

    if [ -n "$editor_pane" ]; then
        # Where Alt e in the editor goes back to; never the editor itself.
        [ "$origin" != "$editor_pane" ] && ctmux set -p -t "$editor_pane" @claude-edit-origin "$origin"
        _open_rpc "$editor_pane"
        # Both calls: select-pane alone on another window's pane changes that window's
        # active pane without bringing it forward, and Alt d's Enter runs from a popup.
        ctmux select-window -t "$editor_pane"
        ctmux select-pane -t "$editor_pane"
        return 0
    fi

    # No editor here: split one off the origin, with the files already on nvim's
    # argument list, so the first open needs no RPC to a server still booting.
    # %q, because tmux hands this string to /bin/sh.
    printf -v cmd '%q %q' "$CLAUDE_OPEN_HOOKS/editor/claude-editor-pane.sh" "$repo"
    for f in "${files[@]}"; do printf -v cmd '%s %q' "$cmd" "$f"; done

    # At the stored centre line, so a new editor matches the others.
    div_read
    div_editor_cols "$DIV_PCT" "$width"
    new_pane=""
    [ -n "$DIV_ED_COLS" ] && new_pane=$(ctmux split-window -h -t "$origin" -l "$DIV_ED_COLS" \
                                            -c "${repo:-$HOME}" -P -F '#{pane_id}' "$cmd")
    # tmux refuses the width when the origin is narrower than the window (the user
    # split it). Half the pane then, rather than no editor.
    [ -n "$new_pane" ] || new_pane=$(ctmux split-window -h -t "$origin" \
                                         -c "${repo:-$HOME}" -P -F '#{pane_id}' "$cmd")
    case "$new_pane" in %[0-9]*) ;; *) return 1 ;; esac
    # The role is set here, inside the lock, not left to claude-editor-pane.sh, which
    # starts a moment later: a second press in between would split another editor.
    ctmux set -p -t "$new_pane" @claude-role editor \; set -p -t "$new_pane" @claude-edit-origin "$origin"
    return 0
}

if [ "${BASH_SOURCE[0]}" = "$0" ]; then
    claude_open "$@"
    exit $?
fi
