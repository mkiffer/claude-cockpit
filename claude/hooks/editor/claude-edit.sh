#!/opt/homebrew/bin/bash
# THE EDITOR. One long-lived Neovim for the whole tmux session, in its own window
# named `edit`, with ONE NVIM TABPAGE PER REPO.
#
#   claude-edit.sh [repo] [file...]
#
# Only ever run as the `edit` window's pane command, by claude-open.sh, which is the
# one thing that decides an editor is missing. It does NOT work out which repo it is
# in -- it is TOLD, as an argument, and afterwards claude-open.sh pushes repos in
# over RPC (see nvim/lua/claude/init.lua). That is what lets a file land in the right
# tabpage while you are looking at another one.
#
# ---------------------------------------------------------------------------------
# THE PANE SAYS WHAT IT IS: `@claude-role=editor`, a tmux PANE OPTION.
#
# The Windows tree found this pane by matching its command line, and kept a
# marker file per helper besides. tmux gives every pane a namespace of user options
# that live and die with it, are readable in one `list-panes -a -F` (~6ms here), and
# cannot go stale -- there is no cleanup path to get wrong. claude-live-panes.sh
# already excludes any pane carrying a role, so the editor is never counted as a
# Claude instance.
#
# ---------------------------------------------------------------------------------
# A UNIX SOCKET, AND TWO WAYS IT BITES ON macOS. Both measured 2026-09-10.
#
# 1. A STALE SOCKET FILE MAKES --listen FAIL. SIGKILL the server and the file stays
#    behind; the next `--listen` on it exits 1 with `address already in use` on
#    stderr. So a crash would otherwise cost the editor permanently. The file alone
#    does not say which case it is, and the probe does:
#
#       server alive  ->  --remote-expr 1  rc 0, prints 1
#       stale file    ->  --remote-expr 1  rc 2, E247 connection refused on stderr
#
#    Stale is removed. ALIVE IS NOT EVICTED -- sending :qa to a socket we have not
#    verified is a stranger's editor away, and that failure is unrecoverable in a way
#    this one is not. Take a private name instead and RECORD it, so callers reach
#    THIS nvim rather than whatever holds the conventional one.
#
# 2. THE PATH IS TRUNCATED AT 104 BYTES, SILENTLY. sun_path on macOS is 104 bytes and
#    nvim does not check: given a 115-byte path it bound a socket at the first 104
#    characters -- a stray socket named after a TRUNCATED PARENT DIRECTORY -- and
#    said nothing. It still worked, because the client truncates identically, which
#    is what makes it nasty: `ls` of the path you asked for says the socket does not
#    exist while everything behaves. $HOME/.claude/status/edit.sock is 34 bytes here,
#    so this is a guard rather than a live problem -- but a long $HOME would walk
#    straight into it, and the failure would look like anything except a path length.

set -u
. "${BASH_SOURCE[0]%/*/*}/lib/claude-lib.sh"
HOOKS="${BASH_SOURCE[0]%/*/*}"

claude_dirs
SOCK_DEFAULT="$CLAUDE_DIR/edit.sock"
SOCK_RECORD="$CLAUDE_DIR/edit-sock"
NVIM=/opt/homebrew/bin/nvim

repo="${1:-}"
[ "$#" -gt 0 ] && shift

# The pane is spawned with -c <repo> already; a lazily created window passes the
# repo here too. Belt and braces -- nvim's own cwd is what an unclaimed tabpage
# inherits before the first :tcd.
[ -n "$repo" ] && cd "$repo" 2>/dev/null

# EVERY remaining argument is a file, in the order it was marked. Empties are
# dropped: the no-editor path in claude-open.sh may pass none at all.
files=()
for f in "$@"; do
    [ -n "$f" ] && files+=("$f")
done

# ---------------------------------------------------------------------------------
# THE MODULE IS INJECTED, NOT FOUND ON THE RUNTIMEPATH.
#
# The handoff assumes nvim/ is linked to ~/.config/nvim, so `require('claude')`
# resolves by itself. It is not, and the reason is not a missing step: ~/.config/nvim
# is the user's own NvChad config and install.sh refuses to clobber a real directory.
# The editor has to work anyway.
#
# package.preload is the one hook a user config cannot take away -- lazy.nvim's
# rtp reset and vim.loader.enable() both leave package.loaders[1] alone. Verified
# against the real config on this machine: the server answered require('claude')
# with NvChad fully loaded.
#
# THE PATH TRAVELS IN THE ENVIRONMENT so that no repo path has to survive Lua
# quoting inside the --cmd string. CLAUDE_NVIM_LUA can also be set by a caller,
# which is how the tests point at a fixture.
if [ -z "${CLAUDE_NVIM_LUA:-}" ]; then
    # PHYSICAL, because $HOOKS is normally ~/.claude/hooks -- a symlink into the
    # repo -- and "$HOOKS/../.." as a string would name ~/ instead of the repo root.
    repo_root=$(cd -P "$HOOKS" 2>/dev/null && cd -P .. && cd -P .. && pwd -P)
    CLAUDE_NVIM_LUA="$repo_root/nvim/lua/claude/init.lua"
fi
export CLAUDE_NVIM_LUA
PRELOAD="lua package.preload['claude'] = loadfile(vim.env.CLAUDE_NVIM_LUA)"
# Alt e and Alt h inside the editor start this (nvim/lua/claude/init.lua, desktop()).
export CLAUDE_EDIT_BACK="$HOOKS/editor/claude-edit-back.sh"

# ---------------------------------------------------------------------------------
# WHICH PANE THE EDITOR IS IN. One option set, no file to go stale.
[ -n "${TMUX_PANE:-}" ] && ctmux set -p -t "$TMUX_PANE" @claude-role editor

# ---------------------------------------------------------------------------------
sock="$SOCK_DEFAULT"
if [ ${#sock} -gt 103 ]; then
    printf '\n  The editor socket path is %d bytes:\n    %s\n\n' "${#sock}" "$sock"
    printf '  macOS truncates a unix socket path at 104 and says nothing, so this\n'
    printf '  would bind a socket somewhere else entirely. Set CLAUDE_DIR shorter.\n\n'
    exec "$SHELL"
fi

if [ -e "$sock" ]; then
    if "$CLAUDE_TIMEOUT" 5 "$NVIM" --headless --server "$sock" --remote-expr 1 >/dev/null 2>&1; then
        # Someone is behind it. Do not evict; take a private name and say so.
        sock="$CLAUDE_DIR/edit-$$.sock"
    else
        rm -f "$sock" 2>/dev/null
    fi
fi

# Written with printf '%s' and NO TRAILING NEWLINE, like every other body here, so
# its reader must check the VALUE and never `read`'s exit status.
printf '%s' "$sock" > "$SOCK_RECORD" 2>/dev/null

# ---------------------------------------------------------------------------------
# HEADLESS: THIS PANE HOSTS THE EDITOR AND DRAWS NOTHING (README decision 24). The one
# UI is `--remote-ui` in an iTerm2 window of its own, which yabai tiles. A host that
# drew would be a second UI, and the server draws one grid at min() across its UIs.
# So the pane says what it is and then goes blank. Closing the iTerm window costs no
# buffers, because the server lives here.
#
# THE TITLE IS HOW THE WINDOW IS FOUND. The server's 'titlestring' reaches iTerm2
# through the remote UI, and `yabai -m query --windows` reports it (measured
# 2026-09-29). It is set with -c, which runs after the user's config, so a config that
# sets its own title cannot rename the window out from under yabai.
printf '\n  This pane hosts the editor and draws nothing.\n'
printf '  The editor is the iTerm2 window titled %s.\n' "$CLAUDE_EDIT_TITLE"
printf '  Quitting it (:qa) quits the server here too.\n\n'

# NOT exec: the socket has to be cleaned up after nvim returns, which is the whole
# reason trap 1 above is a guard rather than a recurring outage.
"$NVIM" --headless --listen "$sock" --cmd "$PRELOAD" \
    -c "set title titlestring=$CLAUDE_EDIT_TITLE" \
    -c "lua require('claude').desktop()" "${files[@]}"

# THE SOCKET FILE IS OURS TO REMOVE, and removing it is what keeps the stale-socket
# path rare instead of routine. Only if the record still names it: a second editor
# on a private name must not clear the first one's record on its way out.
rm -f "$sock" 2>/dev/null
recorded=""
[ -r "$SOCK_RECORD" ] && IFS= read -r recorded < "$SOCK_RECORD"
[ "$recorded" = "$sock" ] && rm -f "$SOCK_RECORD" 2>/dev/null
exit 0
