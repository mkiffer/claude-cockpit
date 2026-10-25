#!/opt/homebrew/bin/bash
# THE EDITOR'S WINDOW: find it, or open it beside the terminal, and focus it.
#
#   claude-edit-window.sh                          CLI: the same, then exit
#   . claude-edit-window.sh; claude_edit_window    library: runs nothing on source
#
# README decision 24: the one Neovim runs headless in tmux's `edit` window, and its
# only UI is `nvim --remote-ui` in an iTerm2 window of its own, which yabai tiles
# east of the tmux window (decision 25). claude-open.sh calls this after pushing the
# repo and files over RPC, so every path into the editor ends here.
#
# ---------------------------------------------------------------------------------
# ONLY FOR THE USER'S OWN TMUX SERVER. The first check is that tmux's socket is the
# default one. The suites drive scratch servers (`tmux -L <name>`) and stubs from
# inside the user's real tmux, and a check that trusted $TMUX would open real iTerm
# windows from a test. A scratch server has no iTerm window to tile beside, so for
# it the tmux path in claude-open.sh stays the right answer. Non-zero here means
# "not the desktop": the caller falls back to focusing a tmux pane.
#
# ---------------------------------------------------------------------------------
# FOUND BY TITLE. claude-edit.sh sets the server's 'titlestring' to
# $CLAUDE_EDIT_TITLE, and iTerm2 hands it to yabai (measured 2026-09-29). A PREFIX
# match: iTerm appends the size ("tmux — 168✕75") while a window is being resized.
#
# OPENED BY iTerm2's AppleScript, which returns the new window's id, and that id is
# the one yabai uses. So nothing waits for a title that only appears once the
# remote UI has connected, which can be a second or two into a cold boot.
#
# PLACED EXPLICITLY. macOS picks the space a new window opens on, and on 2026-09-29
# it picked neither the focused space nor the terminal's. With the terminal's space
# on screen it landed east unaided; from anywhere else it did not. So the terminal
# is told `--insert east` before the window exists, and the window is moved to the
# terminal's space if it opened elsewhere. Neither call needs yabai's scripting
# addition (decision 19); both were measured without it.

[ -n "${CLAUDE_EDIT_WINDOW_LOADED:-}" ] && return 0
CLAUDE_EDIT_WINDOW_LOADED=1
. "${BASH_SOURCE[0]%/*/*}/lib/claude-lib.sh"
# div_read and div_clamp: the stored percentage and its clamp. Sourcing defines, it
# runs nothing, and the LOADED guards make the two files sourcing each other safe.
. "${BASH_SOURCE[0]%/*}/claude-divider.sh"
CLAUDE_EDIT_WINDOW_HOOKS="${BASH_SOURCE[0]%/*/*}"

# One pass over yabai's window list: the editor, and the terminal to tile it beside.
# The terminal is the FOCUSED iTerm2 window that is not the editor (the key was pressed
# in it), else the first one. "-" stands for "none", so no field is ever empty and
# `read` cannot shift a later one left. Widths are whole points (a frame can be
# fractional), and -1 for "none", which ew_num rejects like "-".
EW_JQ='[.[] | select(.app == "iTerm2")] as $w
  | ($w | map(select(.title | startswith($t))) | .[0]) as $e
  | ($w | map(select(.title | startswith($t) | not))) as $o
  | (($o | map(select(."has-focus")) | .[0]) // $o[0]) as $f
  | "\($e.id // "-") \($e.space // "-") \($f.id // "-") \($f.space // "-")"
    + " \(($f.frame.w // -1) | floor) \(($e.frame.w // -1) | floor)"
    + " \(if $f == null then "-" elif $f."split-child" == "second_child" then "second" else "first" end)"'

ew_yabai() { "$CLAUDE_TIMEOUT" 3 "$CLAUDE_YABAI" "$@" 2>/dev/null; }

# ew_num <value> -> the value if it is a whole number, else empty.
ew_num() { case "$1" in ''|*[!0-9]*) EW_N="" ;; *) EW_N="$1" ;; esac; }

# ew_desktop -> 0 when the tmux server in reach is the user's own.
ew_desktop() {
    local p
    p=$(ctmux display -p '#{socket_path}')
    case "$p" in */tmux-"$UID"/default) return 0 ;; esac
    return 1
}

# ew_scan -> EW_ED, EW_ED_SPACE, EW_TERM, EW_TERM_SPACE, EW_TERM_W, EW_ED_W (points),
# and EW_TERM_SIDE ("first" or "second" child of its split); empty for "none".
ew_scan() {
    local out a b c d e f g
    EW_ED=""; EW_ED_SPACE=""; EW_TERM=""; EW_TERM_SPACE=""
    EW_TERM_W=""; EW_ED_W=""; EW_TERM_SIDE=""
    out=$(ew_yabai -m query --windows \
        | "$CLAUDE_TIMEOUT" 3 "$CLAUDE_JQ" -r --arg t "$CLAUDE_EDIT_TITLE" "$EW_JQ" 2>/dev/null)
    read -r a b c d e f g <<< "$out"
    ew_num "$a"; EW_ED="$EW_N"
    ew_num "$b"; EW_ED_SPACE="$EW_N"
    ew_num "$c"; EW_TERM="$EW_N"
    ew_num "$d"; EW_TERM_SPACE="$EW_N"
    ew_num "$e"; EW_TERM_W="$EW_N"
    ew_num "$f"; EW_ED_W="$EW_N"
    case "$g" in first|second) EW_TERM_SIDE="$g" ;; esac
    return 0
}

# ---------------------------------------------------------------------------------
# THE CENTRE LINE ON THE DESKTOP (README decision 26): yabai's split ratio between
# the terminal and the editor, set from the one stored percentage in
# claude-divider.sh, with that file's clamp.
#
# `--ratio abs:R` sets the ratio of the split that holds the window, and R is the
# FIRST child's share. Measured 2026-09-29: abs:0.6 on the terminal, which was the
# first child, gave it 1527 of 2550 points. So a terminal that is the second child
# (the windows swapped with a Ctrl-drag, say) gets 1 - R.
#
# THE CLAMP COUNTS COLUMNS, as the tmux divider did: Claude needs 110 content columns
# for its diff panel. tmux knows the terminal's columns and yabai knows both widths in
# points, so the columns across both windows are  cols * (term + editor) / term.
# With no editor measured yet (the press that opened it), the terminal's own columns
# are the total: it had the space to itself a moment ago.

# ew_total_cols -> EW_TOTAL, from the last ew_scan. Empty when it cannot be known.
ew_total_cols() {
    local cols
    EW_TOTAL=""
    cols=$(ctmux display -p '#{window_width}')
    ew_num "$cols"; cols="$EW_N"
    [ -n "$cols" ] && [ -n "$EW_TERM_W" ] && [ "$EW_TERM_W" -gt 0 ] || return 0
    if [ -n "$EW_ED_W" ]; then
        EW_TOTAL=$(( cols * (EW_TERM_W + EW_ED_W) / EW_TERM_W ))
    else
        EW_TOTAL="$cols"
    fi
    return 0
}

# ew_ratio <pct> [total_cols] -> sets the terminal's share to <pct>%, clamped. EW_PCT
# is what was set. Non-zero when there is no pair on one space to set it between.
ew_ratio() {
    local pct="$1" r
    EW_PCT=""
    [ -n "$EW_TERM" ] && [ -n "$EW_ED" ] || return 1
    [ -n "$EW_ED_SPACE" ] && [ "$EW_ED_SPACE" = "$EW_TERM_SPACE" ] || return 1
    if [ -n "${2:-}" ]; then EW_TOTAL="$2"; else ew_total_cols; fi
    div_clamp "$pct" "$EW_TOTAL"
    EW_PCT="$DIV_PCT_CLAMPED"
    r="$EW_PCT"
    [ "$EW_TERM_SIDE" = second ] && r=$(( 100 - r ))
    # Two digits after the point; the clamp keeps r inside 1..99 for any real width.
    [ "$r" -lt 1 ] && r=1
    [ "$r" -gt 99 ] && r=99
    printf -v r '0.%02d' "$r"
    ew_yabai -m window "$EW_TERM" --ratio "abs:$r"
}

# ew_create -> 0 with EW_ED set to the new window, or 1 having opened nothing usable.
ew_create() {
    local cmd="$CLAUDE_EDIT_WINDOW_HOOKS/editor/claude-edit-attach.sh" id space i
    # iTerm2 splits the command on spaces and this string is inside AppleScript
    # quotes. $HOME here has neither a space nor a quote, so refuse rather than escape.
    case "$cmd" in *[[:space:]\"\\]*) return 1 ;; esac

    # THE COLUMNS ACROSS BOTH, READ NOW: once the window opens, tmux is half as wide.
    local total
    ew_total_cols; total="$EW_TOTAL"
    [ -n "$EW_TERM" ] && ew_yabai -m window "$EW_TERM" --insert east

    # 10 seconds: a window opened from another space took 3.5s (2026-09-29).
    id=$("$CLAUDE_TIMEOUT" 10 "$CLAUDE_OSASCRIPT" \
        -e "tell application \"iTerm2\" to return id of (create window with default profile command \"$cmd\")" 2>/dev/null)
    ew_num "$id"; id="$EW_N"
    [ -n "$id" ] || return 1
    EW_ED="$id"

    # yabai learns of a window a moment after iTerm2 answers. Bounded: ten tries,
    # 0.1s apart, and only on the press that opened the window.
    space=""
    for i in 1 2 3 4 5 6 7 8 9 10; do
        space=$(ew_yabai -m query --windows --window "$id" \
            | "$CLAUDE_TIMEOUT" 3 "$CLAUDE_JQ" -r '.space' 2>/dev/null)
        ew_num "$space"; space="$EW_N"
        [ -n "$space" ] && break
        /bin/sleep 0.1
    done

    if [ -n "$space" ] && [ -n "$EW_TERM_SPACE" ] && [ "$space" != "$EW_TERM_SPACE" ]; then
        # The insert was spent on the space the window did NOT open on; ask again.
        ew_yabai -m window "$EW_TERM" --insert east
        ew_yabai -m window "$id" --space "$EW_TERM_SPACE"
    fi

    # ON THE STORED CENTRE LINE, not yabai's 50/50. The insert made the terminal the
    # first child, and the editor lives on the terminal's space now.
    EW_ED_SPACE="$EW_TERM_SPACE"; EW_TERM_SIDE=first
    div_read
    ew_ratio "$DIV_PCT" "$total"
    return 0
}

# claude_edit_window -> 0 when the desktop path handled it (including "another press
# is already handling it"), non-zero when the caller should use the tmux path.
claude_edit_window() {
    ew_desktop || return 1
    claude_dirs
    # EXITS rather than queues: two presses must not both open a window.
    claude_lock "$CLAUDE_LOCKS_DIR/edit-window" || return 0
    ew_scan
    # WHERE Alt e IN THE EDITOR GOES BACK TO (claude-edit-back.sh): the terminal the
    # press came from. printf '%s' and no newline, like every record here.
    [ -n "$EW_TERM" ] && printf '%s' "$EW_TERM" > "$CLAUDE_DIR/edit-term" 2>/dev/null
    if [ -z "$EW_ED" ]; then
        ew_create || return 2
    fi
    ew_yabai -m window --focus "$EW_ED"
    return 0
}

if [ "${BASH_SOURCE[0]}" = "$0" ]; then
    claude_edit_window
    exit $?
fi
