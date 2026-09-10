#!/opt/homebrew/bin/bash
# The review picker's preview: one changed file, delta-rendered.
#
#   . claude-diff-preview.sh <XY> <path>     XY is git's two-letter status
#
# SOURCED into the bash fzf starts for every preview (`--preview ". script {1} {2}"`),
# so it adds no process of its own. A cold preview costs three: that bash, one git,
# one delta.
#
# NO CAPTURE. The status arrives from the list, so the right git command is chosen
# with a `case` rather than by running `git diff HEAD` first and testing whether
# anything came back -- a command substitution on every cursor move.
#
# ---------------------------------------------------------------------------------
# THE DIFF FOLLOWS THE USER'S OWN delta CONFIG, AND THE PALETTE IS STILL OURS.
#
# ~/.gitconfig on this machine sets delta.side-by-side, delta.line-numbers,
# delta.hyperlinks and delta.syntax-theme=Dracula. That is this user's diff tool, in
# this user's cockpit, and the layout choice is theirs -- but the COLOURS are the
# repo's, and a command-line flag beats a config value (measured 2026-09-10: the same
# diff through `--syntax-theme ansi` and through the config hash differently, and the
# config's hash is identical to an explicit `--syntax-theme Dracula`).
#
# `ansi` restricts delta to the terminal's sixteen colours, which iTerm2 defines as
# Tokyo Night Storm here -- so the diff body follows the palette instead of carrying
# its own. `--dark` stops delta guessing.
#
# --max-line-length IS ALWAYS PASSED, AND THAT IS A MEASUREMENT RATHER THAN AN
# OVERSIGHT. It is the wrap fix: in UNIFIED mode delta does not wrap at any width, so
# without it the TERMINAL wraps and the continuation lands at column 0, across the
# line-number gutter. A 400-character line into a 100-column preview, delta 0.19.2:
#
#                              widest row   characters shown
#   unified, flag passed          100             89          truncated to fit
#   unified, flag omitted         410            400          overflows the pane
#
# This machine's gitconfig turns delta's SIDE-BY-SIDE mode on, where delta wraps for
# itself -- so the flag looked like it might do harm there. Measured at the widths
# this panel actually runs at, it does nothing at all:
#
#   82 columns    204 characters shown, flag or no flag -- identical output
#   118 columns   312 characters shown, flag or no flag -- identical output
#   200 columns   378 with the flag, 558 without
#
# delta's own `--wrap-max-lines` truncation reaches the line first at any width the
# popup has (118 at the default centre line; 82 at the narrowest the clamp allows),
# so the two agree exactly. They part company only on a preview wider than about 190
# columns holding a line longer than the flag's value, and there the flag shows less
# of it. That is the whole trade, and it is not worth a `delta --show-config` (26ms)
# on every press to detect a mode that changes nothing here.
#
# The constant 9 is the gutter, measured on the Windows machine at four widths.
#
# THE HUNK-HEADER RULE IGNORES --width, hence --hunk-header-decoration-style=none.

_dp_xy="$1"; _dp_path="$2"
_dp_w="${FZF_PREVIEW_COLUMNS:-100}"

_dp_render() {
    case "$_dp_xy" in
        '??'*) git diff --no-index --color=always /dev/null "$_dp_path" 2>/dev/null ;;
        *)     git diff HEAD --color=always -- "$_dp_path" 2>/dev/null ;;
    esac | delta --paging=never --line-numbers --hunk-header-decoration-style=none \
                 --dark --syntax-theme ansi \
                 --line-numbers-zero-style '#565f89' \
                 --line-numbers-left-style '#414868' --line-numbers-right-style '#414868' \
                 --max-line-length=$((_dp_w - 9)) --width="$_dp_w"
}

# ---------------------------------------------------------------------------------
# A RENDER CACHE FOR THE LIFE OF ONE PICKER. A file's diff only changes when the file
# does, so a render keyed on width, status and path is correct until the file's mtime
# moves -- and `-nt` is a builtin, so a hit costs the bash start and two file reads.
#
# EVERY RENDER WRITES ITS OWN FILE ($cf.<pid>) AND SEALS IT with a sentinel line
# written after the render completed. fzf kills a preview whose row the cursor has
# left, so a half-written file is normal; an unsealed file is simply never read, and
# the next visit renders again. A reader takes the first sealed, fresh file for its
# key.
#
# No cache configured, or its directory is not there to write into: render straight
# through. A failed redirection would otherwise abort the pipeline and put bash's
# complaint in the pane.
if [ -z "${CLAUDE_DIFF_CACHE:-}" ] || [ ! -d "${CLAUDE_DIFF_CACHE%/*}" ]; then
    _dp_render
else
    # The key: width, status (its space made safe), path with every slash replaced. A
    # quoted expansion in pattern position is literal, so no backslash is needed to
    # say "slash".
    _dp_slash='/'
    _dp_key="$_dp_w-${_dp_xy// /_}-${_dp_path//"$_dp_slash"/%2F}"
    _dp_cf="$CLAUDE_DIFF_CACHE$_dp_key"
    _dp_sent='#claude-diff-preview:complete'
    _dp_hit=""
    for _dp_f in "$_dp_cf".*; do
        [ -s "$_dp_f" ] || continue
        # Newer than the file it renders -- or the file is gone, which -nt also
        # reports as true and which is right: a deleted file's diff cannot change.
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
