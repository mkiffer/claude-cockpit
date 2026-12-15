#!/opt/homebrew/bin/bash
# The one palette, and the shared fzf options, for everything drawn in a terminal.
# Source it (claude-lib.sh does); running it would set nothing in the caller.
#
# A file rather than FZF_DEFAULT_OPTS in a shell rc, because the pickers run from
# tmux popups, which inherit the tmux server's environment, not your shell's.
#
# Catppuccin Mocha, mapped role for role onto the CT_ names. docs/theme.md has the
# full table and the iTerm2 ANSI-16.
#
# The CT_ prefix and the one-`CT_NAME='#rrggbb'`-per-line shape are an interface:
# the user's ~/.config/nvim/lua/plugins/colorscheme.lua parses these lines, and the
# mac-desktop-dotfiles repo's lib/desk-lib.sh copies them (its preflight 4f compares
# the copy with the installed version of this file). Don't rename or reformat them.
#
# Carriers that cannot source bash restate the hexes, and preflight section 4 checks
# each against this file: tmux/tmux.conf, review/claude-diff-preview.sh (delta's
# flags) and claude/themes/catppuccin-mocha.json. A hex changed here is changed there,
# and in mac-desktop-dotfiles, in the same commit.

# Sourced more than once on some paths; define everything once.
[ -n "${CLAUDE_THEME_LOADED:-}" ] && return 0
CLAUDE_THEME_LOADED=1

CT_BG='#1e1e2e'        # terminal background (base)
CT_BG_DARK='#181825'   # sidebars, popups (mantle)
CT_BG_HL='#313244'     # current line (surface0)
CT_SELECTION='#585b70' # visual selection, active tab (surface2)
CT_FG='#cdd6f4'        # body text (text)
CT_FG_DARK='#bac2de'   # secondary text (subtext1)
CT_DIM='#9399b2'       # dim but readable: the bar's secondary text (overlay2)
CT_COMMENT='#7f849c'   # comments, inactive text; 4.4:1, still readable (overlay1)
CT_GUTTER='#45475a'    # line numbers (surface1)
CT_BORDER='#6c7086'    # unfocused pane frame (overlay0)

CT_BLUE='#89b4fa'      # focus / primary (blue)
CT_CYAN='#89dceb'      # info / prompt (sky)
CT_MAGENTA='#cba6f7'   # pointer / accent, nvim keywords (mauve)
CT_GREEN='#a6e3a1'     # success (green)
CT_YELLOW='#f9e2af'    # (yellow)
CT_ORANGE='#fab387'    # attention (peach)
CT_RED='#f38ba8'       # error (red)
CT_PINK='#f5c2e7'      # Claude's bash border (pink)
CT_TEAL='#94e2d5'      # nvim hints, Claude's plan mode (teal)

# Truecolor SGR from a hex string, assigned to a named variable:
#     ct_setfg CT_SGR_BLUE "$CT_BLUE"
# Prefer this to VAR=$(ct_fg ...): a command substitution is a subshell, which is a
# process, and the status line runs this on every render.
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

# The pickers' shared empty state: any key refreshes, Esc or q closes.
# ct_empty_state MESSAGE -> 0 to refresh, 1 to close.
ct_empty_state() {
    printf '%s\n  %s%s%s\n\n  %sany key refreshes, Esc or q closes.%s\n' \
        "${CT_ESC}[H${CT_ESC}[2J" \
        "$CT_SGR_DIM" "$1" "$CT_RESET" \
        "$CT_SGR_COMMENT" "$CT_RESET"
    local k
    # EOF means there is no terminal, so close.
    read -r -n 1 k || return 1
    case "$k" in
        q | Q | "$CT_ESC") return 1 ;;
    esac
    return 0
}

# Shared fzf appearance and keys, as an array:  fzf "${CLAUDE_FZF_OPTS[@]}" ...
#
# No fzf border: every picker is inside a tmux popup, whose frame is already themed.
# fzf only rules off its preview. bg and gutter inherit (-1), so the picker sits flat
# on whatever background it opened over.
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
    # Preview paging, at the cost of fzf's default ctrl-u (clear the query).
    --bind='ctrl-d:preview-page-down'
    --bind='ctrl-u:preview-page-up'
)

# Vim modes. Every picker opens in normal mode: j/k move, g/G jump to the ends, and
# i or / enters insert mode, where keys type into the query. Esc in insert mode
# returns to normal and keeps the query; Esc in normal mode is fzf's abort.
#
# In normal mode every other letter, digit and space is bound to `ignore`, so a stray
# key cannot silently filter the list. Insert mode unbinds the set; Esc rebinds it.
#
# The mode lives only in the prompt: normal ends in "> ", insert in "/ ". So every
# picker's --prompt must end in "> ". The transforms read $FZF_PROMPT rather than
# pasting a picker's name into an action string, and run under --with-shell (brew
# bash). q is deliberately not close: pickers-test.sh section 8 types into a
# just-opened picker to prove it is still open.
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

# "Press it again to close", as the --bind for a picker's own key. It lives in fzf
# because a popup is modal (tmux fact 2).
#
# Not a bare KEY:abort: a held key auto-repeats into the picker it just opened, which
# would close it before it drew. So the key is ignored for CLAUDE_FZF_CLOSE_GUARD_MS
# after opening. The clock is read when the bind is built, so call this inline in the
# fzf command line and never cache it (the launcher's drill loops). EPOCHREALTIME
# needs bash 5, which --with-shell provides.
ct_fzf_close_bind() {
    local key="$1" guard_us=$(( ${CLAUDE_FZF_CLOSE_GUARD_MS:-600} * 1000 ))
    printf '%s:transform:(( ${EPOCHREALTIME/./} - %s < %s )) || echo abort' \
        "$key" "${EPOCHREALTIME/./}" "$guard_us"
}

# One preview geometry for every picker that has a preview.
CLAUDE_FZF_PREVIEW='right:65%,<80(up:70%),border-left'

# One header grammar: "<what Enter does> - <what Esc does>[ - extras]".
CLAUDE_FZF_KEYHINT='j/k moves, i filters, ctrl-/ preview, ctrl-r reload'
