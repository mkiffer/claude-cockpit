#!/opt/homebrew/bin/bash
# The review picker's preview: one changed file, rendered by delta.
#
#   . claude-diff-preview.sh <XY> <path>     XY is git's two-letter status
#
# Sourced into the bash fzf starts per preview, so it adds no process of its own: a
# cold preview costs that bash, one git and one delta. Everything it sets is prefixed
# _dp_ so it cannot collide with the shell it is sourced into.
#
# Layout follows the user's own delta config (~/.gitconfig: side-by-side, line
# numbers); colours are the palette's, because a command-line flag beats a config
# value. `--syntax-theme ansi` uses the terminal's sixteen colours, which iTerm2
# defines as the palette. The hexes are checked against claude-theme.sh by
# preflight section 4.
#
# --max-line-length is always passed: in unified mode delta does not wrap, so the
# terminal would wrap long lines into the line-number gutter. In side-by-side mode it
# changes nothing at the widths this popup has. The 9 is the gutter's width.
# The hunk-header rule ignores --width, hence --hunk-header-decoration-style=none.

_dp_xy="$1"; _dp_path="$2"
_dp_w="${FZF_PREVIEW_COLUMNS:-100}"

_dp_render() {
    case "$_dp_xy" in
        '??'*) git diff --no-index --color=always /dev/null "$_dp_path" 2>/dev/null ;;
        *)     git diff HEAD --color=always -- "$_dp_path" 2>/dev/null ;;
    esac | delta --paging=never --line-numbers --hunk-header-decoration-style=none \
                 --dark --syntax-theme ansi \
                 --line-numbers-zero-style '#645e82' \
                 --line-numbers-left-style '#4a4566' --line-numbers-right-style '#4a4566' \
                 --max-line-length=$((_dp_w - 9)) --width="$_dp_w"
}

# A render cache for the life of one picker. A diff changes only when its file does,
# so a render keyed on width, status and path is good until the file's mtime moves,
# and `-nt` is a builtin.
#
# Each render writes its own file and seals it with a sentinel line once complete.
# fzf kills a preview the cursor has left, so half-written files are normal; an
# unsealed file is never served, and the next visit renders again.
#
# With no cache configured, or no directory to write into, render straight through:
# a failed redirection would abort the pipeline and print bash's complaint.
if [ -z "${CLAUDE_DIFF_CACHE:-}" ] || [ ! -d "${CLAUDE_DIFF_CACHE%/*}" ]; then
    _dp_render
else
    # Key: width, status (space made safe), path with every slash encoded. A quoted
    # expansion in pattern position is literal, so no backslash is needed.
    _dp_slash='/'
    _dp_key="$_dp_w-${_dp_xy// /_}-${_dp_path//"$_dp_slash"/%2F}"
    _dp_cf="$CLAUDE_DIFF_CACHE$_dp_key"
    _dp_sent='#claude-diff-preview:complete'
    _dp_hit=""
    for _dp_f in "$_dp_cf".*; do
        [ -s "$_dp_f" ] || continue
        # Newer than the file, or the file is gone (-nt says true, and a deleted
        # file's diff cannot change).
        [ "$_dp_f" -nt "$_dp_path" ] || continue
        mapfile -t _dp_lines < "$_dp_f"
        [ "${#_dp_lines[@]}" -gt 0 ] || continue
        [ "${_dp_lines[-1]}" = "$_dp_sent" ] || continue
        unset '_dp_lines[-1]'
        [ "${#_dp_lines[@]}" -gt 0 ] && printf '%s\n' "${_dp_lines[@]}"
        _dp_hit=1
        break
    done
    if [ -z "$_dp_hit" ]; then
        _dp_out="$_dp_cf.$$"
        _dp_render > "$_dp_out" 2>/dev/null
        mapfile -t _dp_lines < "$_dp_out"
        [ "${#_dp_lines[@]}" -gt 0 ] && printf '%s\n' "${_dp_lines[@]}"
        printf '%s\n' "$_dp_sent" >> "$_dp_out"
    fi
fi
