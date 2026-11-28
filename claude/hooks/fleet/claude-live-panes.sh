#!/opt/homebrew/bin/bash
# One line per live Claude Code instance:   <pane_id><TAB><label><TAB><cwd>
#
# ---------------------------------------------------------------------------------
# DISCOVERY IS TWO SIGNALS, AND "THE TITLE CONTAINS CLAUDE" IS NOT ONE OF THEM.
#
# The Windows tree counted any pane whose title contained "claude", and a Git Bash
# shell sitting in the home directory titled itself MINGW64:/c/Users/mk_claude and
# was counted as an instance. That is finding 11 in its NEXT-SESSION.md, still open
# there. It cannot happen here, by construction rather than by a longer pattern:
#
#   1. A HOOK STATE FILE NAMES THE PANE.        Authoritative. Written by
#      claude-status.sh, so it exists for anything that is really a session.
#   2. pane_current_command IS EXACTLY "claude" OR "node".  A shell reports "zsh".
#
# The handoff also offers "the TUI's own title shape" as a signal. MEASURED HERE
# 2026-09-10 AND IT DOES NOT EXIST: a live Claude pane's #{pane_title} stayed at the
# shell's own title, the Mac's own hostname, across a whole turn, before and after a
# prompt, while #{pane_current_command} did change to "claude". Claude Code 2.1.236
# sets no terminal title that reaches tmux -- the setting schema has
# terminalTitleFromRename but the feature appears to postdate this build, and
# homebrew-cask has no newer one. THIS ALSO MEANS THE TAB-LABEL FEATURE HAS NO
# SOURCE ON THIS MACHINE; see claude-tab-label.sh.
#
# "claude" OR "node": Claude Code may be the native binary (claude) or an npm
# install running under node. Command name alone is therefore a weak signal, which
# is why it is only ever a signal and the state file is the authoritative one.
#
# EXCLUDED: any pane carrying @claude-role. The editor's host and any future tool
# pane set that option, and a pane option dies with its pane -- which is the
# whole reason the Windows marker FILES are gone. A marker keyed by pane id had a
# stale-marker failure mode: pane ids restart per zellij session, so a leaked marker
# named somebody else's pane. tmux pane ids are unique for the life of the server,
# and an option cannot outlive its pane at all.
#
# ONE tmux CALL. `tmux list-panes -a -F` with this whole field set measured ~6ms
# here (10 runs in 49ms), against ~500ms for zellij's `list-panes --json`. Half the
# Windows tree's caching exists to avoid that 500ms; none of it is needed, so
# .pane-tabs and .instances are not ported. The pickers ask tmux.
# ---------------------------------------------------------------------------------

set -u
. "${BASH_SOURCE[0]%/*/*}/lib/claude-lib.sh"

# The newest state file per pane. A pane can be reused by more than one session over
# its life, so newest wins. Pure builtins: no sort, no subshell.
declare -A ST_CWD=() ST_TS=() ST_STATE=() ST_SID=()
for f in "$CLAUDE_DIR"/*; do
    [ -f "$f" ] || continue
    base="${f##*/}"
    case "$base" in *.tmp-*|.*|git-refresh-*|edit-*|divider|.rendered|.next-update) continue ;; esac
    IFS='|' read -r st ts pn cw < "$f" || [ -n "${st:-}" ] || continue
    # A pane id is "%12". Anything else in this directory that happens to be
    # pipe-separated is not a state file.
    case "${pn:-}" in %[0-9]*) ;; *) continue ;; esac
    case "${ts:-}" in ''|*[!0-9]*) ts=0 ;; esac
    if [ -z "${ST_TS[$pn]+set}" ] || [ "$ts" -gt "${ST_TS[$pn]}" ]; then
        ST_TS[$pn]=$ts; ST_CWD[$pn]=$cw; ST_STATE[$pn]=$st; ST_SID[$pn]=$base
    fi
done

# FIELD ORDER IS LOAD-BEARING: @claude-role IS LAST BECAUSE IT IS THE ONLY FIELD
# THAT CAN BE EMPTY.
#
# TAB IS AN IFS WHITESPACE CHARACTER, so bash collapses a run of them even when IFS
# is set to a tab alone. With role in the middle, its empty value vanished and every
# later field shifted left: role read as the window name, `[ -n "$role" ]` was true
# for every ordinary pane, and discovery threw away both live Claude sessions while
# the bar drew "claude idle". Found by driving two real sessions, 2026-09-10.
#
# A NON-PRINTABLE SEPARATOR IS NOT AVAILABLE, which was the first fix attempted.
# tmux ESCAPES control characters in format output: a raw US (0x1f) in the -F string
# comes back as the four literal characters \037. Measured the same day. The useful
# half of that fact is the other direction -- a tab inside a window name or a path
# is escaped to \011 too, so a real tab can never appear inside a field and
# tab-splitting is safe as long as no empty field sits in the middle.
# THE SEPARATOR IS BUILT, NOT TYPED. A literal tab in this file is one careless
# edit from becoming something else: the agent tooling that maintains this repo
# turns a real tab in a command string into an UNDERSCORE, which produced a
# format that split into one field and a discovery pass that found nothing --
# and looked exactly like a tmux bug for half an hour. No file here should
# depend on a literal tab surviving; $'\t' is four safe characters.
T=$'\t'
rows=$(ctmux list-panes -a -F "#{pane_id}${T}#{pane_current_command}${T}#{window_name}${T}#{pane_current_path}${T}#{@claude-role}")
[ -n "$rows" ] || exit 0

out=""
while IFS=$'\t' read -r pane cmd wname ppath role; do
    [ -n "$pane" ] || continue
    [ -n "$role" ] && continue                      # an editor or a tool pane, not an instance
    have_state=0
    [ -n "${ST_TS[$pane]+set}" ] && have_state=1
    if [ "$have_state" -eq 0 ]; then
        case "$cmd" in claude|node) ;; *) continue ;; esac
    fi
    # THE STATE FILE'S CWD WINS. A shell's cwd is not always Claude's -- the pane may
    # have been started elsewhere and cd'd, and on tmux #{pane_current_path} does
    # follow the shell live (zellij's .pane_cwd was frozen at spawn), but it follows
    # the SHELL, not the session. The hook payload's cwd is the session's own answer.
    cwd="${ST_CWD[$pane]:-}"
    [ -n "$cwd" ] || cwd="$ppath"
    label="$wname"
    [ -n "$label" ] || label="claude"
    out+="$pane"$'\t'"$label"$'\t'"$cwd"$'\n'
done <<< "$rows"

# An empty result prints NOTHING, not a blank line: preflight counts rows.
[ -n "$out" ] && printf '%s' "$out"
exit 0
