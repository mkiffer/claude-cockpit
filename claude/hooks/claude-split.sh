#!/opt/homebrew/bin/bash
# ENSURE THIS WINDOW HAS AN EDITOR VIEW, and report which pane it is.
#
#   claude-split.sh [window_id]      CLI: ensure, print the pane id, exit
#   . claude-split.sh; claude_split  library: sets SPLIT_PANE, runs nothing on source
#
# Two callers, and both mean "there should be an editor beside this conversation":
#   * claude-edit-toggle.sh   Alt e in a repo window that has not got one yet
#   * claude-launcher.sh      a repo window it has just created
#
# THE SPLIT IS PERMANENT, WHICH IS THE POINT. Built once per window and then left
# alone, so the Claude TUI reflows ONCE -- at creation -- rather than twice per Alt e.
# That is why this is not a toggle: on the Windows machine a split built and torn
# down on a keypress reflowed the TUI 236 -> 118 -> 236 for a pane that lived
# seconds. Alt e zooms instead; see claude-edit-toggle.sh.
#
# WHAT GOES IN THE PANE is claude-edit-attach.sh -- a `--remote-ui` view onto the ONE
# Neovim, not a second editor -- and it is created straight onto the stored divider
# target rather than at tmux's 50/50, because every view shares one grid at min() and
# a half-width newcomer would drag every other window's editor down with it.
#
# NOT ON `main`, NOT ON `edit`. The launcher window has no conversation to sit beside,
# and the edit window already IS the editor -- a view attached beside it would be a
# second UI of the same grid in the same window, which is just a narrower editor
# twice.
#
# THERE HAS TO BE AN EDITOR TO ATTACH TO, and that refusal is load-bearing rather
# than defensive. A view onto a dead socket retries for twenty seconds and then hands
# over a shell; worse, the caller that has a pane id in hand tells claude_open "the
# editor is THIS pane", which skips the only gate that would have rebuilt the real
# one. On the Windows machine that combination made the editor unrebuildable after a
# `:qa` -- every Alt e built another dead view. SPLIT_NO_EDITOR distinguishes this
# refusal from the two that no rebuild can help, and it is decided BEFORE the lock is
# taken, because the caller's answer is to rebuild the editor and call straight back
# in.

[ -n "${CLAUDE_SPLIT_LOADED:-}" ] && return 0
CLAUDE_SPLIT_LOADED=1
. "${BASH_SOURCE[0]%/*}/claude-lib.sh"
. "${BASH_SOURCE[0]%/*}/claude-divider.sh"
CLAUDE_SPLIT_HOOKS="${BASH_SOURCE[0]%/*}"

# claude_split [window_id] -> 0 with SPLIT_PANE set, or non-zero having built nothing.
claude_split() {
    local want="${1:-}" name conv total have_editor=0 w p pw ww role new cwd
    SPLIT_PANE=""; SPLIT_NO_EDITOR=0

    # THE ARGUMENT IS VALIDATED, NOT TRUSTED -- the same rule as claude-resolve.sh,
    # and for the same reason: whether tmux format-expands a display-popup command is
    # still unverified, so a literal "#{window_id}" must never be taken for a window.
    case "$want" in @[0-9]*) ;; *) want="" ;; esac
    if [ -z "$want" ]; then
        # Without a client there is no "this window" to answer about. Not knowing is
        # not the same as knowing there is nothing.
        [ -n "$(ctmux list-clients -F '#{client_tty}')" ] || return 1
        want=$(ctmux display -p '#{window_id}')
    fi
    [ -n "$want" ] || return 1

    name=$(ctmux display -p -t "$want" '#{window_name}')
    case "$name" in main|edit) return 1 ;; esac

    # ONE PASS over the session's panes answers all three questions: is there an
    # editor anywhere, does THIS window already have a view, and which pane in it is
    # the conversation. ~6ms, so nothing here is cached.
    conv=""; total=""
    while IFS=$'\t' read -r w p pw ww role; do
        [ -n "$p" ] || continue
        case "$role" in
            editor) have_editor=1 ;;
            editor-view)
                [ "$w" = "$want" ] && SPLIT_PANE="$p"
                ;;
            *)
                # The conversation is the first ROLE-LESS pane of this window.
                [ "$w" = "$want" ] && [ -z "$conv" ] && { conv="$p"; total="$ww"; }
                ;;
        esac
    done < <(ctmux list-panes -a -F "#{window_id}"$'\t'"#{pane_id}"$'\t'"#{pane_width}"$'\t'"#{window_width}"$'\t'"#{@claude-role}")

    if [ "$have_editor" -eq 0 ]; then
        SPLIT_NO_EDITOR=1
        return 1
    fi
    # Already there. This is the common case -- the view is built once per window and
    # then left alone -- so it costs one pane list and nothing else.
    [ -n "$SPLIT_PANE" ] && return 0
    [ -n "$conv" ] || return 1

    claude_dirs
    # PER WINDOW, so Alt e in two windows at once does not serialise -- but still
    # atomic, and it still EXITS rather than queues, because two presses in ONE
    # window must not both conclude "there is no view here" and both build one.
    claude_lock "$CLAUDE_LOCKS_DIR/split-${want#@}" || return 1

    # STRAIGHT ONTO THE STORED TARGET, computed from this window's real width.
    div_read
    div_clamp "$DIV_PCT" "$total"
    div_want "$total" "$DIV_PCT_CLAMPED"

    cwd=$(ctmux display -p -t "$conv" '#{pane_current_path}')

    # -d so building the editor does not move the keyboard off the conversation: the
    # launcher has just typed `claude` into that pane, and Alt e focuses the view
    # itself a moment later.
    new=$(ctmux split-window -h -d -t "$conv" -l "$DIV_WANT" -c "$cwd" -P -F '#{pane_id}' \
        "$CLAUDE_SPLIT_HOOKS/claude-edit-attach.sh")
    case "$new" in %[0-9]*) ;; *) return 1 ;; esac

    # TAGGED ON THE VERY NEXT CALL, and the gap is real: the pane exists the moment
    # split-window returns and carries no role for the couple of milliseconds until
    # this line lands. Nothing reads it wrongly in that window -- the divider only
    # touches panes already tagged, and discovery needs `claude` or `node` as the
    # pane command before it will count anything (see claude-live-panes.sh), which a
    # pane running the attach script or nvim never is. The gap is bounded and its
    # blast radius is nil; it is written down rather than defended against.
    ctmux set -p -t "$new" @claude-role editor-view
    SPLIT_PANE="$new"
    return 0
}

if [ "${BASH_SOURCE[0]}" = "$0" ]; then
    claude_split "$@" || exit 1
    printf '%s\n' "$SPLIT_PANE"
    exit 0
fi
