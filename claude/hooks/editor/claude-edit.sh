#!/opt/homebrew/bin/bash
# AN EDITOR. One Neovim per tmux window, in a pane on the right of the conversation
# (README decision 30), drawn in that pane like any other program.
#
#   claude-edit.sh [repo] [file...]
#
# Only ever run as the editor pane's command, by claude-open.sh, which is the one
# thing that decides a window has no editor. It does NOT work out which repo it is in
# -- it is TOLD, as an argument. Afterwards claude-open.sh pushes files in over RPC
# (nvim/lua/claude/init.lua), to this pane's own socket.
#
# ---------------------------------------------------------------------------------
# THE PANE SAYS WHAT IT IS, AND WHERE ITS SOCKET IS: two tmux PANE OPTIONS.
#
#   @claude-role       editor
#   @claude-edit-sock  the socket this nvim actually bound
#
# Pane options live and die with the pane, so a window's editor and the way to reach
# it cannot outlive each other or go stale -- there is no file to clean up. A single
# `~/.claude/status/edit-sock` was right when there was one editor; with one per
# window, a file would be a table keyed by pane, and the pane already is one.
# claude-live-panes.sh excludes any pane carrying a role, so the editor is never
# counted as a Claude instance.
#
# ---------------------------------------------------------------------------------
# THE SOCKET IS NAMED AFTER THE TMUX SERVER'S PID AND THE PANE: edit-<pid>-<N>.sock.
# Pane ids are unique for the life of ONE server and are reissued by the next, and
# the test rigs run scratch servers beside the user's own -- so the pane number alone
# would collide across servers. The server's pid does not, while both are alive.
#
# TWO WAYS A UNIX SOCKET BITES ON macOS.
#
# 1. A LIVE SOCKET MAKES --listen FAIL: `address already in use`, exit 1, and the
#    editor does not start. A STALE file, left by a SIGKILLed nvim, used to fail the
#    same way (measured 2026-09-10); nvim 0.12.6 binds over it (re-measured
#    2026-11-08). With pids recycled, a later server can reach the same name, so the
#    file is probed:
#
#       server alive  ->  --remote-expr 1  rc 0, prints 1
#       stale file    ->  --remote-expr 1  rc 2, E247 connection refused on stderr
#
#    Stale is removed, which an older nvim needs and 0.12 does not mind. ALIVE IS NOT
#    EVICTED -- sending :qa to a socket we have not verified is a stranger's editor
#    away. Take a private name instead; the pane option records whichever was taken.
#
# 2. THE PATH IS TRUNCATED AT 104 BYTES, SILENTLY. nvim does not check: given a
#    115-byte path it bound a socket at the first 104 characters and said nothing,
#    and it still worked, because the client truncates identically. So a long $HOME
#    fails as anything except a path length. Refused here, with the reason.

set -u
. "${BASH_SOURCE[0]%/*/*}/lib/claude-lib.sh"
HOOKS="${BASH_SOURCE[0]%/*/*}"

claude_dirs
NVIM=/opt/homebrew/bin/nvim

repo="${1:-}"
[ "$#" -gt 0 ] && shift

# The pane is spawned with -c <repo> already. Belt and braces: nvim's cwd is the
# editor's repo, and every relative path the user types resolves against it.
[ -n "$repo" ] && cd "$repo" 2>/dev/null

# EVERY remaining argument is a file, in the order it was marked. Empties dropped.
files=()
for f in "$@"; do
    [ -n "$f" ] && files+=("$f")
done
# NO FILES OPENS THE REPO ITSELF, which is a directory buffer -- the file explorer
# of whatever config is loaded (netrw bare, the explorer LazyVim hijacks it with).
[ ${#files[@]} -eq 0 ] && files=(.)

# ---------------------------------------------------------------------------------
# THE MODULE IS INJECTED, NOT FOUND ON THE RUNTIMEPATH.
#
# ~/.config/nvim is the user's own config and install.sh refuses to clobber it
# (CLAUDE.md). package.preload is the one hook a user config cannot take away --
# lazy.nvim's rtp reset and vim.loader.enable() both leave package.loaders[1] alone.
# Verified against the real config on this machine.
#
# THE PATH TRAVELS IN THE ENVIRONMENT so no repo path has to survive Lua quoting
# inside the --cmd string. CLAUDE_NVIM_LUA can be set by a caller, which is how the
# tests point at a fixture.
if [ -z "${CLAUDE_NVIM_LUA:-}" ]; then
    # PHYSICAL, because $HOOKS is normally ~/.claude/hooks -- a symlink into the
    # repo -- and "$HOOKS/../.." as a string would name ~/ instead of the repo root.
    repo_root=$(cd -P "$HOOKS" 2>/dev/null && cd -P .. && cd -P .. && pwd -P)
    CLAUDE_NVIM_LUA="$repo_root/nvim/lua/claude/init.lua"
fi
export CLAUDE_NVIM_LUA
PRELOAD="lua package.preload['claude'] = loadfile(vim.env.CLAUDE_NVIM_LUA)"
# setup() runs with --cmd, BEFORE the files on the argument list are read, so what it
# arranges covers them too. See init.lua for what it arranges.
SETUP="lua require('claude').setup()"

# ---------------------------------------------------------------------------------
pane="${TMUX_PANE:-}"
[ -n "$pane" ] && ctmux set -p -t "$pane" @claude-role editor

spid=""
[ -n "$pane" ] && spid=$(ctmux display -p '#{pid}')
case "$spid" in
    ''|*[!0-9]*) sock="$CLAUDE_DIR/edit-$$.sock" ;;
    *)           sock="$CLAUDE_DIR/edit-$spid-${pane#%}.sock" ;;
esac

if [ ${#sock} -gt 103 ]; then
    printf '\n  The editor socket path is %d bytes:\n    %s\n\n' "${#sock}" "$sock"
    printf '  macOS truncates a unix socket path at 104 and says nothing, so this\n'
    printf '  would bind a socket somewhere else entirely. Set CLAUDE_DIR shorter.\n\n'
    exec "$SHELL"
fi

if [ -e "$sock" ]; then
    if "$CLAUDE_TIMEOUT" 5 "$NVIM" --headless --server "$sock" --remote-expr 1 >/dev/null 2>&1; then
        # Someone is behind it. Do not evict; take a private name.
        sock="${sock%.sock}-$$.sock"
    else
        rm -f "$sock" 2>/dev/null
    fi
fi

[ -n "$pane" ] && ctmux set -p -t "$pane" @claude-edit-sock "$sock"

# ---------------------------------------------------------------------------------
# NOT exec: the socket file is removed after nvim returns, which is what keeps the
# stale-socket path rare instead of routine. When nvim exits the pane closes, and
# when the WINDOW closes tmux hangs nvim up -- the editor lives exactly as long as
# the window it belongs to.
"$NVIM" --listen "$sock" --cmd "$PRELOAD" --cmd "$SETUP" "${files[@]}"

rm -f "$sock" 2>/dev/null
exit 0
