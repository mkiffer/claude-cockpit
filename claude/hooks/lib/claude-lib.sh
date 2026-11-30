#!/opt/homebrew/bin/bash
# Shared paths, locale, tools, lock and cleanup for every hook and keypress script.
# Source it; never run it:
#
#     . "$HOME/.claude/hooks/lib/claude-lib.sh"
#
# It defines names and starts nothing, so sourcing costs a file read and no process.

[ -n "${CLAUDE_LIB_LOADED:-}" ] && return 0
CLAUDE_LIB_LOADED=1

# Relative to this file, so the lib works from the repo, through the ~/.claude/hooks
# symlink, and from the test rigs' copies.
CLAUDE_HOOKS="${BASH_SOURCE[0]%/*/*}"
. "$CLAUDE_HOOKS/lib/claude-theme.sh"

# The locale is forced because tmux output depends on it. Under LC_ALL=C (or no
# locale) `tmux list-panes -F` returns a tab as `_`, so every row reads as one field
# and discovery silently finds nothing. Popups and `#()` commands inherit the tmux
# server's environment, which may carry no locale. CLAUDE_WORKING_RE also needs UTF-8
# character semantics. C.UTF-8 keeps collation locale-neutral. docs/macos-traps.md: "The locale trap".
export LC_ALL=C.UTF-8

# The tmux server starts from launchd with the bare system PATH, and every popup
# inherits it, so brew's bin is added when missing. Without it the launcher's `fzf`
# is "command not found" and the popup closes at once.
case ":$PATH:" in
    *:/opt/homebrew/bin:*) ;;
    *) export PATH="/opt/homebrew/bin:/opt/homebrew/sbin:$PATH" ;;
esac

# The same for ghcup: every editor's nvim, and so every LSP it starts, inherits this
# PATH, and haskell-language-server needs ghc and cabal. Same order as ~/.ghcup/env.
for _d in "$HOME/.ghcup/bin" "$HOME/.cabal/bin"; do
    case ":$PATH:" in
        *":$_d:"*) ;;
        *) export PATH="$_d:$PATH" ;;
    esac
done
unset _d

CLAUDE_STATUS_DIR="$HOME/.claude/status"
CLAUDE_MARKERS="$CLAUDE_STATUS_DIR/markers"
CLAUDE_HEARTBEATS="$CLAUDE_STATUS_DIR/hb"
CLAUDE_LOCKS_DIR="$CLAUDE_STATUS_DIR/locks"

# Absolute paths, because a hook does not reliably inherit a PATH. macOS has no
# timeout(1); gtimeout is coreutils'. Keep each on one `NAME=/path` line: the test
# rigs stub a tool by rewriting that line in a copy.
CLAUDE_TIMEOUT=/opt/homebrew/bin/gtimeout
CLAUDE_TMUX=/opt/homebrew/bin/tmux
# fzf --with-shell needs bash by absolute path: the login shell is zsh, and the
# previews source bash scripts that use arrays.
CLAUDE_HOOKS_BASH=/opt/homebrew/bin/bash

# The only way to call tmux: with a timeout, so one hung call cannot become many.
ctmux() { "$CLAUDE_TIMEOUT" 3 "$CLAUDE_TMUX" "$@" 2>/dev/null; }

# ---------------------------------------------------------------------------------
# Is a Claude pane mid-turn? Hooks cannot fire mid-turn, so only the screen can say.
# The pattern was derived from 115 one-second captures of real turns on this
# machine's Claude Code. tests/fixtures/marker-rows.txt holds one row per observed
# phase, and hooks-test.sh checks the pattern against every row.
#
#   ✻ Ionizing… (5s · thinking)                    working  (counter form)
#   ✢ Tomfoolering…                                 working  (bare, before the counter)
#   ✻ Cogitated for 17s · 1 shell still running     working  (only the suffix says so)
#   ✻ Worked for 5s                                 finished: must not match
#   ⎿  Interrupted · What should Claude do instead? interrupted: must not match
#
# While plain text streams the TUI shows no marker at all, so the pattern misses some
# working frames and is never the only witness. The screen may only demote a pane,
# and only when the heartbeat agrees (sessions/claude-fleet-bar.sh).
#
# Matched with bash's [[ =~ ]], never grep: grep here may be ugrep or BSD grep, two
# dialects, and the builtin spawns nothing. The pattern has no backslash, so it
# survives any layer of quoting.
CLAUDE_WORKING_RE='… [(][0-9][0-9hm ]*s[ )]|attempt [0-9]+ · esc to interrupt|· [0-9]+ shells? still running|(^|
)[^ ]+ [A-Z][a-z]+…'

# claude_working SCREEN_TEXT -> 0 when the screen shows a turn in progress.
claude_working() { [[ $1 =~ $CLAUDE_WORKING_RE ]]; }

# ---------------------------------------------------------------------------------
# Session state files are CLAUDE_STATUS_DIR/<session-id>, one line
# `state|epoch|pane|cwd`, written by sessions/claude-record-state.sh. The same
# directory holds caches, breadcrumbs, sockets and the divider, so a file counts as
# state by its shape: field three must be a pane id. Temp files (`*.tmp-*`) have that
# shape while half written, and dotfiles are caches, so both are skipped by name.
# Directories are skipped by `[ -f ]`, which is why caches live in subdirectories.

# claude_parse_state_file FILE -> 0 with PARSED_SID, PARSED_STATE, PARSED_TIME,
# PARSED_PANE and PARSED_CWD set, or 1 when FILE is not a session state file.
claude_parse_state_file() {
    PARSED_SID="${1##*/}" PARSED_STATE="" PARSED_TIME="" PARSED_PANE="" PARSED_CWD=""
    [ -f "$1" ] || return 1
    case "$PARSED_SID" in .*|*.tmp-*) return 1 ;; esac
    IFS='|' read -r PARSED_STATE PARSED_TIME PARSED_PANE PARSED_CWD < "$1" || :
    case "$PARSED_PANE" in %[0-9]*) ;; *) return 1 ;; esac
    case "$PARSED_TIME" in ''|*[!0-9]*) PARSED_TIME=0 ;; esac
    return 0
}

# claude_read_session_states -> four arrays keyed by pane id, each from the newest
# state file naming that pane (a pane outlives the sessions run in it):
#   SESSION_STATE  idle, running, permission or done
#   SESSION_TIME   epoch of the write
#   SESSION_ID     the session id, which is the state file's name
#   SESSION_CWD    the session's own cwd
claude_read_session_states() {
    declare -gA SESSION_STATE=() SESSION_TIME=() SESSION_ID=() SESSION_CWD=()
    local f
    for f in "$CLAUDE_STATUS_DIR"/*; do
        claude_parse_state_file "$f" || continue
        if [ -z "${SESSION_TIME[$PARSED_PANE]+set}" ] || [ "$PARSED_TIME" -gt "${SESSION_TIME[$PARSED_PANE]}" ]; then
            SESSION_STATE[$PARSED_PANE]="$PARSED_STATE"
            SESSION_TIME[$PARSED_PANE]="$PARSED_TIME"
            SESSION_ID[$PARSED_PANE]="$PARSED_SID"
            SESSION_CWD[$PARSED_PANE]="$PARSED_CWD"
        fi
    done
}

# ---------------------------------------------------------------------------------
# The lock is an atomic mkdir. A busy lock makes the caller exit, never queue: a
# queue is only a slower pile-up.
#
# Bash has one EXIT trap, so a sourced script that sets its own replaces the
# caller's. Everything registers its cleanup here instead.
#
# The lock's age is written inside it and read with the `read` builtin, because BSD
# stat has no -c and gstat would cost a process.
CLAUDE_LOCKS=()
CLAUDE_RMFILES=()

claude_lock() {                      # DIR [STALE_SECONDS] -> 0 taken, 1 busy
    local d="$1" stale="${2:-30}" now born
    printf -v now '%(%s)T' -1
    if [ -d "$d" ]; then
        born=0
        [ -r "$d/born" ] && { IFS= read -r born < "$d/born" || :; }
        case "$born" in ''|*[!0-9]*) born=0 ;; esac
        [ "$(( now - born ))" -gt "$stale" ] && { rm -f "$d/born" 2>/dev/null; rmdir "$d" 2>/dev/null; }
    fi
    mkdir "$d" 2>/dev/null || return 1
    printf '%s\n' "$now" > "$d/born" 2>/dev/null
    CLAUDE_LOCKS+=("$d")
    trap claude_cleanup EXIT INT TERM
    return 0
}

claude_rm_on_exit() { CLAUDE_RMFILES+=("$1"); trap claude_cleanup EXIT INT TERM; }

# Every file starting with PREFIX, for caches whose file count is unknown up front
# (the diff picker's renders). The prefix carries the owner's pid, so one picker
# never sweeps another's files.
CLAUDE_RMPREFIXES=()
claude_rm_prefix_on_exit() { CLAUDE_RMPREFIXES+=("$1"); trap claude_cleanup EXIT INT TERM; }

claude_cleanup() {
    local d f
    for d in "${CLAUDE_LOCKS[@]}";   do [ -n "$d" ] && { rm -f "$d/born" 2>/dev/null; rmdir "$d" 2>/dev/null; }; done
    for d in "${CLAUDE_RMFILES[@]}"; do [ -n "$d" ] && rm -f "$d" 2>/dev/null; done
    # The prefix is quoted and the glob is not, so a prefix with a space is still one
    # pattern. An unmatched glob stays literal, which `[ -f ]` rejects.
    for d in "${CLAUDE_RMPREFIXES[@]}"; do
        [ -n "$d" ] || continue
        for f in "$d"*; do [ -f "$f" ] && rm -f "$f" 2>/dev/null; done
    done
    CLAUDE_LOCKS=(); CLAUDE_RMFILES=(); CLAUDE_RMPREFIXES=()
}

# Creates the runtime directories, spawning mkdir only when one is missing.
claude_dirs() {
    [ -d "$CLAUDE_MARKERS" ] && [ -d "$CLAUDE_HEARTBEATS" ] && [ -d "$CLAUDE_LOCKS_DIR" ] && return 0
    mkdir -p "$CLAUDE_MARKERS" "$CLAUDE_HEARTBEATS" "$CLAUDE_LOCKS_DIR" 2>/dev/null
}
