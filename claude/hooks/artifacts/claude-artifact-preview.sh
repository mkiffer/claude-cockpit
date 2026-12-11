#!/opt/homebrew/bin/bash
# Renders one artifact's syntax-highlighted source preview inside fzf.
# Sourced by claude-artifact-picker.sh's `--preview`:
#
#   . claude-artifact-preview.sh <kind> <abs_path>
#
# Every variable is prefixed `_ap_` so sourcing leaves the caller's shell clean, and
# every colour comes from `lib/claude-theme.sh` so zero hex literals live here.

. "${BASH_SOURCE[0]%/*/*}/lib/claude-lib.sh"

_ap_kind="${1:-}"
_ap_file="${2:-}"
_ap_cols="${FZF_PREVIEW_COLUMNS:-100}"
case "$_ap_cols" in ''|*[!0-9]*) _ap_cols=100 ;; esac
[ "$_ap_cols" -lt 20 ] && _ap_cols=20

if [ -z "$_ap_file" ] || [ ! -r "$_ap_file" ]; then
    printf '  %sFile no longer readable:%s %s\n' "$CT_SGR_RED" "$CT_RESET" "$_ap_file"
else
    _ap_badge="repo file"
    _ap_color="$CT_SGR_DIM"
    case "$_ap_kind" in
        changed)    _ap_badge="working tree";     _ap_color="$CT_SGR_ORANGE" ;;
        transcript) _ap_badge="transcript block"; _ap_color="$CT_SGR_CYAN" ;;
        published)  _ap_badge="published artifact"; _ap_color="$CT_SGR_MAGENTA" ;;
    esac
    _ap_sz=$("$CLAUDE_TIMEOUT" 2 /opt/homebrew/bin/gstat -c '%s' -- "$_ap_file" 2>/dev/null || printf '?')
    printf ' %s[%s]%s %s%s%s %s(%s bytes)%s\n\n' \
        "$_ap_color" "$_ap_badge" "$CT_RESET" \
        "$CT_BOLD$CT_SGR_FG" "${_ap_file##*/}" "$CT_RESET" \
        "$CT_SGR_COMMENT" "$_ap_sz" "$CT_RESET"

    "$CLAUDE_TIMEOUT" 3 git diff --no-index -- /dev/null "$_ap_file" 2>/dev/null \
        | "$CLAUDE_TIMEOUT" 3 /opt/homebrew/bin/delta \
            --paging=never \
            --syntax-theme=ansi \
            --width="$_ap_cols" \
            --max-line-length="$(( _ap_cols > 12 ? _ap_cols - 10 : _ap_cols ))" \
            --file-style=omit \
            --hunk-header-style=omit \
            --plus-style="syntax ${CT_BG}" \
            --plus-emph-style="syntax ${CT_BG_HL}" \
            --line-numbers \
            --line-numbers-plus-style="${CT_COMMENT}" \
            --line-numbers-right-format='{np:>4} │ ' 2>/dev/null
fi

unset _ap_kind _ap_file _ap_cols _ap_badge _ap_color _ap_sz
