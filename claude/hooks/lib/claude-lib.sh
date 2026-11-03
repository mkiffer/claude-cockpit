#!/opt/homebrew/bin/bash
# Sourced by every hook and every keypress script. Defines things; starts nothing.
#
#     . "$HOME/.claude/hooks/lib/claude-lib.sh"
#
# Sourcing costs a file read. Running it would cost a process and set nothing in
# the caller.

[ -n "${CLAUDE_LIB_LOADED:-}" ] && return 0
CLAUDE_LIB_LOADED=1

# Location-relative, so the lib works both in the repo (preflight sources it
# directly) and installed through the ~/.claude/hooks symlink.
CLAUDE_HOOKS="${BASH_SOURCE[0]%/*/*}"
. "$CLAUDE_HOOKS/lib/claude-theme.sh"

# THE LOCALE IS FORCED, AND IT IS LOAD-BEARING -- MEASURED, NOT PRECAUTIONARY.
#
# `tmux list-panes -F` SANITISES ITS OWN OUTPUT ACCORDING TO THE LOCALE. With
# LC_ALL=C (or no locale set at all) a TAB in a format string comes back as an
# UNDERSCORE; under any UTF-8 locale the same call returns a real tab. Measured
# 2026-09-10, both directions, same tmux 3.5a, same format, same server:
#
#   LC_ALL=C          -> %0_claude_claude_/Users/mk/projects/x_
#   LC_CTYPE=C.UTF-8  -> %0\tclaude\tclaude\t/Users/mk/projects/x\t
#
# So under C the whole row read as ONE field, discovery matched nothing, and the
# fleet bar drew "claude idle" with a live instance on screen -- no error anywhere.
#
# THIS IS NOT HYPOTHETICAL FOR THIS TREE. A tmux popup and a `#()` status command
# inherit the tmux SERVER'S environment, not an interactive shell's, and nothing
# guarantees that carries a locale. The same applies to the working-marker regex in
# CLAUDE_WORKING_RE, which anchors on a multibyte glyph and needs UTF-8 character
# semantics rather than byte semantics.
#
# C.UTF-8 rather than en_US.UTF-8: UTF-8 encoding with locale-neutral collation, so
# nothing here starts sorting or casing by region. Both exist on this machine.
export LC_ALL=C.UTF-8

# THE SAME TRAP FOR PATH, AND IT BIT FOR REAL. iTerm's profile starts the server as
# `tmux new -A -s claude` straight from launchd, with no login shell in between --
# so brew's `shellenv` never runs and the SERVER'S PATH is /usr/bin:/bin:/usr/sbin:
# /sbin. Every popup inherits that. Alt s drew for ~80ms and closed, because the
# launcher's `fzf` was "command not found" and the empty selection is "Esc".
# Measured 2026-09-26 on the live server; the scratch servers in tests/ never saw
# it, because they are started from a shell that already has brew on PATH.
#
# Prepended, and only when missing: a caller that already has it keeps its order.
case ":$PATH:" in
    *:/opt/homebrew/bin:*) ;;
    *) export PATH="/opt/homebrew/bin:/opt/homebrew/sbin:$PATH" ;;
esac

# AND GHCUP'S, FOR THE SAME REASON ONE LEVEL DOWN. The editor's nvim server is started
# by claude-edit.sh in a pane of that server, so every LSP it spawns gets this PATH.
# ghc and cabal live only in ~/.ghcup/bin, which ~/.zshrc adds by sourcing
# ~/.ghcup/env -- so HLS found neither, fell back to a "Default" cradle and ignored
# the .cabal file. Measured 2026-10-25 in ~/.local/state/nvim/lsp.log ("ghc: Not
# found"). Same order as ~/.ghcup/env (cabal's bin first), same only-when-missing.
for _d in "$HOME/.ghcup/bin" "$HOME/.cabal/bin"; do
    case ":$PATH:" in
        *":$_d:"*) ;;
        *) export PATH="$_d:$PATH" ;;
    esac
done
unset _d

CLAUDE_DIR="$HOME/.claude/status"
CLAUDE_MARKERS="$CLAUDE_DIR/markers"
CLAUDE_HB="$CLAUDE_DIR/hb"
CLAUDE_LOCKS_DIR="$CLAUDE_DIR/locks"
# The editor window's title: claude-edit.sh sets it, and yabai finds the window by it.
CLAUDE_EDIT_TITLE=cockpit-editor

# macOS has NO timeout(1) and no flock(1). gtimeout comes from coreutils; the
# absolute path is deliberate, because a hook does not reliably inherit a PATH.
CLAUDE_TIMEOUT=/opt/homebrew/bin/gtimeout
CLAUDE_TMUX=/opt/homebrew/bin/tmux
# The editor's window (claude-edit-window.sh). Named here so a rig can stub them.
CLAUDE_YABAI=/opt/homebrew/bin/yabai
CLAUDE_OSASCRIPT=/usr/bin/osascript
CLAUDE_JQ=/usr/bin/jq
# Named once, because fzf --with-shell needs it by absolute path in every picker
# (the login shell here is zsh, and the previews source bash scripts with arrays).
CLAUDE_HOOKS_BASH=/opt/homebrew/bin/bash

# Every tmux call, with a timeout on it. Invariant 2: one hung call must never
# become N hung calls.
ctmux() { "$CLAUDE_TIMEOUT" 3 "$CLAUDE_TMUX" "$@" 2>/dev/null; }

# ---------------------------------------------------------------------------------
# WHAT A WORKING CLAUDE PANE LOOKS LIKE -- MEASURED HERE, NOT PORTED.
#
# The hooks cannot fire mid-turn, so "is this instance working right now" can only
# be read off its screen. The Windows tree's pattern was measured against Claude
# Code 2.1.267. This machine runs 2.1.236 and the TUI is materially different, so
# the pattern was re-derived from 115 one-second captures of two real turns
# (2026-09-10). tests/fixtures/marker-rows.txt holds one row per observed phase and
# preflight asserts this pattern against them.
#
# What those captures showed:
#
#   ✻ Ionizing… (5s · thinking)                    working  -- counter form
#   ✢ Ionizing… (10s · ↓ 250 tokens · thought…)    working  -- counter form
#   ✢ Tomfoolering…                                 working  -- BARE, the first second
#                                                            before the counter appears
#   ✻ Cogitated for 17s · 1 shell still running     working  -- a FINISHED-looking row
#                                                            whose suffix is the only
#                                                            thing that says otherwise
#   ✻ Worked for 5s                                 finished -- must NOT match
#   ⎿  Interrupted · What should Claude do instead? interrupted -- must NOT match
#
# `esc to interrupt` appeared in ZERO of 115 frames. It is kept in the pattern only
# because the Windows machine sees it on 2.1.267 in a retry message, so a Claude
# Code upgrade here should not silently lose the signal.
#
# THE PATTERN CANNOT REACH ZERO MISSES, AND THAT IS THE WHOLE REASON THE DETECTOR IS
# SHAPED THE WAY IT IS. During plain text streaming -- no tool running -- the TUI
# shows NO marker at all: the row is simply absent for as long as output streams,
# seven consecutive seconds in the measured turn. Scored across both turns:
#
#   the Windows pattern                       missed 24/57 working, 0 false positives
#   + "· N shells still running"              missed 13/57
#   + the bare spinner row  (this pattern)    missed  8/57, 0 false positives
#
# All eight residual misses are one continuous streaming stretch. So the screen may
# only ever DEMOTE, never promote, and only when the heartbeat agrees -- see
# claude-fleet-update.sh, where the two halves are combined.
#
# MATCHED WITH bash's OWN [[ =~ ]], NOT grep. `grep` on this machine resolves to
# ugrep 7.8.4, while a hook running under tmux's environment could get BSD
# /usr/bin/grep instead -- two dialects for one pattern. Bash's ERE is the same
# engine everywhere here, and it spawns no process at all. Scored identically to
# grep -E on the same 115 frames.
#
# No backslash in the pattern, so nothing depends on how many layers of quoting it
# survives.
CLAUDE_WORKING_RE='… [(][0-9][0-9hm ]*s[ )]|attempt [0-9]+ · esc to interrupt|· [0-9]+ shells? still running|(^|
)[^ ]+ [A-Z][a-z]+…'

# claude_working <screen text>  -> 0 if the screen says this pane is mid-turn.
claude_working() { [[ $1 =~ $CLAUDE_WORKING_RE ]]; }

# ---------------------------------------------------------------------------------
# THE LOCK. mkdir is atomic. It EXITS rather than queues: a queue is a slower
# pile-up, which is what took the Windows machine down twice.
#
# ONE SHARED EXIT TRAP. Bash has exactly one, so a sourced script installing its own
# `trap ... EXIT` silently replaces the caller's and leaks whatever that was holding.
# Everything registers here instead.
#
# THE LOCK'S AGE IS STORED INSIDE IT, not read with stat. BSD stat has no -c, gstat
# is a process, and a process is the thing being rationed -- so mkdir writes the
# epoch into the directory and a reaper reads it with the `read` builtin.
CLAUDE_LOCKS=()
CLAUDE_RMFILES=()

claude_lock() {                      # <dir> [stale_seconds] -> 0 taken, 1 give up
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

# EVERY FILE STARTING WITH THIS PREFIX, for the diff picker's render cache: one file
# per rendered diff, named by width, status and path, and there is no knowing at
# registration time how many there will be. The prefix carries the picker's pid, so a
# second picker's files are never in the sweep.
CLAUDE_RMPREFIXES=()
claude_rm_prefix_on_exit() { CLAUDE_RMPREFIXES+=("$1"); trap claude_cleanup EXIT INT TERM; }

claude_cleanup() {
    local d f
    for d in "${CLAUDE_LOCKS[@]}";   do [ -n "$d" ] && { rm -f "$d/born" 2>/dev/null; rmdir "$d" 2>/dev/null; }; done
    for d in "${CLAUDE_RMFILES[@]}"; do [ -n "$d" ] && rm -f "$d" 2>/dev/null; done
    # The glob is unquoted on purpose and the prefix is quoted: a prefix with a space
    # in it must still be one pattern. A prefix that matches nothing leaves the
    # pattern unexpanded, which `rm -f` on a non-existent path ignores.
    for d in "${CLAUDE_RMPREFIXES[@]}"; do
        [ -n "$d" ] || continue
        for f in "$d"*; do [ -f "$f" ] && rm -f "$f" 2>/dev/null; done
    done
    CLAUDE_LOCKS=(); CLAUDE_RMFILES=(); CLAUDE_RMPREFIXES=()
}

# claude_dirs -- every runtime directory, made once. mkdir -p on a directory that
# exists is still a process, so the test is a builtin.
claude_dirs() {
    [ -d "$CLAUDE_MARKERS" ] && [ -d "$CLAUDE_HB" ] && [ -d "$CLAUDE_LOCKS_DIR" ] && return 0
    mkdir -p "$CLAUDE_MARKERS" "$CLAUDE_HB" "$CLAUDE_LOCKS_DIR" 2>/dev/null
}
