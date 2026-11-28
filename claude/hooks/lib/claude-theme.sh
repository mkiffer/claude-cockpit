#!/opt/homebrew/bin/bash
# The one palette, for everything this repo draws in a terminal.
#
# SOURCE THIS, DO NOT EXECUTE IT:  . "$hooks/lib/claude-theme.sh"
# Sourcing costs no process. Running it as `bash claude-theme.sh` would cost one
# and set nothing in the caller.
#
# On macOS a process creation is ~2ms rather than the ~70ms that took the Windows
# machine down twice, so this is hygiene rather than fear -- but the shape is still
# right, and claude-fleet-update.sh's header says why.
#
# Why a file rather than FZF_DEFAULT_OPTS in a shell rc: the pickers are started by
# tmux `display-popup` and `run-shell`, which inherit the tmux SERVER's environment
# rather than your interactive shell's. Anything exported in .zshrc would never
# arrive.
#
# Outback Dusk, sampled from the desktop wallpaper (2026-09-28), which replaced Tokyo
# Night Storm role for role: every CT_ name below kept its job and changed its hex.
# README's Theme section has the full table and the iTerm2 ANSI-16.
#
# The same hexes are RESTATED in the places that cannot source a bash file -- keep
# them in step, and tests/preflight.sh asserts that they are:
#   * iTerm2 profile     the ANSI-16 table everything else resolves against
#   * tmux               tmux/tmux.conf
#   * fleet bar          claude/hooks/fleet/claude-fleet-update.sh   (sources nothing)
#   * review preview     claude/hooks/review/claude-diff-preview.sh   (delta flags)
#   * Claude Code TUI    claude/themes/outback-dusk.json
# THE DESKTOP KEEPS ITS OWN COPY. sketchybar, borders, btop and the keys sheet live in
# the mac-desktop-dotfiles repo and take their colours from its lib/desk-lib.sh, whose
# CT_ lines are a copy of the ones below, so that the desktop works without the
# cockpit installed. That repo's tests/preflight.sh (4f) compares that copy with the
# INSTALLED version of this file (~/.claude/hooks/lib/claude-theme.sh):
# change a hex here and change it there in the same commit.
#
# TWO ENTRIES CAME OFF THAT LIST IN PHASE 5, for opposite reasons.
#
#   * claude/statusline-command.sh SOURCES THIS FILE. It was listed here as a
#     restating carrier because it "runs per TUI render", on the assumption that
#     sourcing would cost something -- but sourcing costs a file read and no process,
#     which is the same argument the top of this file makes. Preflight now asserts
#     that it still sources, and that it carries no hex of its own; scanning a file
#     with no hexes for stray hexes is a check that cannot fail.
#   * nvim/lua/plugins/colorscheme.lua WILL NEVER EXIST. ~/.config/nvim is the
#     user's own config and Phase 5 leaves it alone (README decision 6). It is out
#     of the carrier list rather than skipped forever.
#     SINCE 2026-09-28 THE USER'S OWN ~/.config/nvim/lua/plugins/colorscheme.lua
#     READS THIS FILE: it parses the CT_NAME='#hex' lines and hands them to
#     tokyonight as a style. So the assignments below must stay one per line in
#     exactly that shape, or nvim falls back to tokyonight storm.

# Sourced more than once per process on the picker paths (claude-lib.sh pulls it
# in, and claude-lib.sh is itself sourced twice on the diff path). Do it once.
[ -n "${CLAUDE_THEME_LOADED:-}" ] && return 0
CLAUDE_THEME_LOADED=1

CT_BG='#211f30'        # terminal background
CT_BG_DARK='#1a1926'   # sidebars, popups
CT_BG_HL='#2c2940'     # current line
CT_SELECTION='#4a3f6e' # visual selection, active tab
CT_FG='#ecdfc8'        # body text
CT_FG_DARK='#c8bba4'   # secondary text
CT_DIM='#948cae'       # READABLE dim -- see the note below
CT_COMMENT='#645e82'   # genuinely inert text
CT_GUTTER='#3a3653'
CT_BORDER='#4a4566'    # unfocused pane frame

CT_BLUE='#6f9ef2'      # focus / primary
CT_CYAN='#76c3db'      # info / prompt
CT_MAGENTA='#bc9ae8'   # pointer / accent
CT_GREEN='#a6c06a'     # success
CT_YELLOW='#f2c94c'
CT_ORANGE='#f5993f'    # attention
CT_RED='#e5634d'       # error
CT_PINK='#ec7f9c'      # cloud edges: nvim keywords, Claude's bash border
CT_TEAL='#5fa89a'      # river shadow: nvim hints, Claude's plan mode

# On dim: the fleet indicator used #808080, which MANUAL-TEST-RUN-2026-09-04.md and
# NEXT-SESSION.md both logged as unreadable against the bar. CT_DIM is the
# replacement and is meant to stay legible; CT_COMMENT is the darker one and is
# only for text nobody needs to read.

# Truecolor SGR from a hex string, ASSIGNED to a named variable:
#     ct_setfg CT_SGR_BLUE "$CT_BLUE"
# printf -v and $(( )) are builtins, so this forks nothing. Do NOT reach for the
# obvious  VAR=$(ct_fg ...)  instead: a command substitution is a subshell, which on
# this machine is a real process, and these run on the statusline path once per
# prompt. Process pressure is what took the machine down twice; see the header of
# claude-fleet-update.sh.
ct_setfg() {
    local h=${2#\#}
    printf -v "$1" '\033[38;2;%d;%d;%dm' \
        "$((16#${h:0:2}))" "$((16#${h:2:2}))" "$((16#${h:4:2}))"
}

# The same thing for a caller that genuinely wants it on stdout.
ct_fg() {
    local h=${1#\#}
    printf '\033[38;2;%d;%d;%dm' "$((16#${h:0:2}))" "$((16#${h:2:2}))" "$((16#${h:4:2}))"
}

printf -v CT_RESET '\033[0m'
printf -v CT_BOLD  '\033[1m'
printf -v CT_ESC   '\033'
ct_setfg CT_SGR_FG      "$CT_FG"
ct_setfg CT_SGR_DIM     "$CT_DIM"
ct_setfg CT_SGR_COMMENT "$CT_COMMENT"
ct_setfg CT_SGR_BLUE    "$CT_BLUE"
ct_setfg CT_SGR_CYAN    "$CT_CYAN"
ct_setfg CT_SGR_MAGENTA "$CT_MAGENTA"
ct_setfg CT_SGR_GREEN   "$CT_GREEN"
ct_setfg CT_SGR_YELLOW  "$CT_YELLOW"
ct_setfg CT_SGR_ORANGE  "$CT_ORANGE"
ct_setfg CT_SGR_RED     "$CT_RED"

# The shared empty-state screen for the pickers.
#
# One contract everywhere:  any key refreshes, Esc or q closes.
# It used to be three different ones -- the switcher refreshed on Esc and closed
# only on q, the diff picker closed on literally any key, and the launcher never
# waited at all -- so the same empty pane taught you three different reflexes.
#
# Returns 0 to refresh, 1 to close.
ct_empty_state() {
    printf '%s\n  %s%s%s\n\n  %sany key refreshes, Esc or q closes.%s\n' \
        "${CT_ESC}[H${CT_ESC}[2J" \
        "$CT_SGR_DIM" "$1" "$CT_RESET" \
        "$CT_SGR_COMMENT" "$CT_RESET"
    local k
    # A bare `read` returns non-zero at EOF but still assigns; here EOF means no
    # terminal, so closing is right. Guard the return value, not the assignment.
    read -r -n 1 k || return 1
    case "$k" in
        q | Q | "$CT_ESC") return 1 ;;
    esac
    return 0
}

# Shared fzf appearance and keys, as an array so it expands without word-splitting:
#     fzf "${CLAUDE_FZF_OPTS[@]}" --prompt='...' ...
#
# BORDERS: the pickers deliberately draw none of their own. Every picker opens inside
# a tmux popup, whose `popup-border-lines rounded` frame is already themed, so an fzf
# border would be a second box inside the first -- and in the diff picker, delta's
# file decoration would make a third. TMUX owns the outer frame (zellij did on the
# Windows machine); fzf only divides its own list from its preview, with a left rule.
#
# bg and gutter are -1 (inherit) rather than a literal hex so the picker always sits
# flat on whatever pane background it was opened in.
CLAUDE_FZF_OPTS=(
    --reverse
    --highlight-line
    --border=none
    --info=inline-right
    --pointer='▌'
    --marker='▐'
    --scrollbar='▏'
    --color="bg:-1,gutter:-1,fg:${CT_FG},hl:${CT_BLUE}"
    --color="bg+:${CT_BG_HL},fg+:${CT_FG},hl+:${CT_BLUE}"
    --color="prompt:${CT_CYAN},pointer:${CT_MAGENTA},marker:${CT_GREEN},spinner:${CT_MAGENTA}"
    --color="header:${CT_BLUE},info:${CT_COMMENT},border:${CT_BORDER},label:${CT_FG},query:${CT_FG}"
    # ctrl-/ is the toggle in most terminals; some send ctrl-_ for the same chord.
    --bind='ctrl-/:toggle-preview'
    --bind='ctrl-_:toggle-preview'
    # Preview paging. This costs fzf's default ctrl-u (clear the query), which is a
    # fair trade here: these queries are a repo name or a filename, and before this
    # there was no way to page a preview in any picker at all.
    --bind='ctrl-d:preview-page-down'
    --bind='ctrl-u:preview-page-up'
)

# VIM MODES. Every picker opens in NORMAL mode: j/k move, g/G jump to the ends, and
# i or / enters INSERT mode, where keys type into the query. Esc in insert mode goes
# back to normal and KEEPS the query, so a filter can be typed and then walked with
# j/k; Esc in normal mode is fzf's own abort, which is what every picker's "Esc
# closes" (or the launcher drill's "Esc goes back") already means.
#
# Every other letter, digit and space is bound to `ignore` in normal mode, because
# an unbound printable key types into the query -- a stray `x` would filter the list
# with nothing on screen saying why. Insert mode unbinds the whole set; Esc rebinds it.
#
# THE MODE LIVES IN THE PROMPT, and that is the only place it lives: normal ends in
# "> ", insert in "/ ". So EVERY PICKER'S --prompt MUST END IN "> ". Esc reads
# $FZF_PROMPT to decide which mode it is in, and i rewrites it, so no picker's name
# -- the drill's is a repo basename -- is ever pasted into an action string. The
# transforms run under --with-shell, which every picker sets to brew bash.
#
# q IS NOT CLOSE, unlike most vim-ish pickers: Esc already is, and pickers-test.sh
# section 8 types text into a just-opened picker to prove it is still open.
CLAUDE_FZF_VIM_KEYS=$(
    for k in {a..z} {A..Z} {0..9} space; do
        case "$k" in j|k|g|G|i) continue ;; esac
        printf '%s,' "$k"
    done
)
CLAUDE_FZF_VIM_KEYS="j,k,g,G,i,/,${CLAUDE_FZF_VIM_KEYS%,}"
CLAUDE_FZF_OPTS+=(
    --bind="${CLAUDE_FZF_VIM_KEYS//,/:ignore,}:ignore"
    --bind='j:down,k:up,g:first,G:last'
    --bind="i:unbind($CLAUDE_FZF_VIM_KEYS)+transform-prompt:echo \"\${FZF_PROMPT%> }/ \""
    --bind="/:unbind($CLAUDE_FZF_VIM_KEYS)+transform-prompt:echo \"\${FZF_PROMPT%> }/ \""
    --bind="esc:transform:[[ \$FZF_PROMPT == *'/ ' ]] && echo \"rebind($CLAUDE_FZF_VIM_KEYS)+change-prompt:\${FZF_PROMPT%/ }> \" || echo abort"
)

# "PRESS IT AGAIN TO CLOSE", as the --bind for a picker's own key. It lives inside fzf
# because a popup is modal (tmux.conf), and it is NOT a bare `KEY:abort`.
#
# A HELD KEY REPEATS, AND THE REPEAT LANDS IN THE PICKER IT JUST OPENED. tmux fires
# the binding on the first ESC-s, the popup is up in ~100ms, and macOS starts
# auto-repeat after ~225-375ms -- so a press held a beat too long delivered a second
# Alt s to fzf, which aborted before it had drawn anything. Found 2026-09-26 while
# chasing "Alt s flashes open but then closes" and reproduced on a scratch server --
# but that report turned out to be a missing PATH (claude-lib.sh). This is a second,
# real way to get the same flash.
#
# So the key is ignored for the first CLAUDE_FZF_CLOSE_GUARD_MS after the picker
# opens. The clock is taken HERE, when the bind is built, which is immediately before
# fzf starts -- call this inline in the fzf command line, never cache it, or a
# looping picker (the launcher's drill) would measure from its first level.
# ${EPOCHREALTIME/./} is microseconds; the transform runs under --with-shell, which
# every picker sets to brew bash, because 3.2 has no EPOCHREALTIME.
ct_fzf_close_bind() {
    local key="$1" guard_us=$(( ${CLAUDE_FZF_CLOSE_GUARD_MS:-600} * 1000 ))
    printf '%s:transform:(( ${EPOCHREALTIME/./} - %s < %s )) || echo abort' \
        "$key" "${EPOCHREALTIME/./}" "$guard_us"
}

# One preview geometry for every picker that has a preview. These were 55% / 60% /
# 70% with two different narrow-terminal breakpoints.
CLAUDE_FZF_PREVIEW='right:65%,<80(up:70%),border-left'

# One header grammar: "<what Enter does> - <what Esc does>[ - extras]".
CLAUDE_FZF_KEYHINT='j/k moves, i filters, ctrl-/ preview, ctrl-r reload'
