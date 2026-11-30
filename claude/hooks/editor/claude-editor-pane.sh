#!/opt/homebrew/bin/bash
# An editor pane's command: this window's own Neovim, in a pane beside the
# conversation (decision 30, docs/decisions.md).
#
#   claude-editor-pane.sh [repo] [file...]
#
# Run only by claude-editor-open.sh, which decides that a window has no editor and is
# told the repo. Files opened later arrive over RPC (nvim/lua/claude/init.lua).
#
# The pane describes itself with two pane options, which die with it, so there is no
# file to go stale:
#   @claude-role       editor (discovery and the review panel skip such panes)
#   @claude-edit-sock  the socket this nvim actually bound

set -u
. "${BASH_SOURCE[0]%/*/*}/lib/claude-lib.sh"
HOOKS="${BASH_SOURCE[0]%/*/*}"

claude_dirs
NVIM=/opt/homebrew/bin/nvim

repo="${1:-}"
[ "$#" -gt 0 ] && shift

# The pane already starts in the repo; this makes sure nvim's cwd is it.
[ -n "$repo" ] && cd "$repo" 2>/dev/null

# Every remaining argument is a file, in the order it was marked.
files=()
for f in "$@"; do
    [ -n "$f" ] && files+=("$f")
done
# No files opens the repo directory: the file explorer of whatever config is loaded.
[ ${#files[@]} -eq 0 ] && files=(.)

# The RPC module is injected with package.preload, never installed, because
# ~/.config/nvim is the user's own (CLAUDE.md). A user config cannot remove
# package.loaders[1]. Its path travels in the environment so no repo path has to
# survive Lua quoting; tests set CLAUDE_NVIM_LUA to a fixture.
if [ -z "${CLAUDE_NVIM_LUA:-}" ]; then
    # Physical, because $HOOKS is normally the ~/.claude/hooks symlink, and
    # "$HOOKS/../.." as a string would name ~ rather than the repo root.
    repo_root=$(cd -P "$HOOKS" 2>/dev/null && cd -P .. && cd -P .. && pwd -P)
    CLAUDE_NVIM_LUA="$repo_root/nvim/lua/claude/init.lua"
fi
export CLAUDE_NVIM_LUA
PRELOAD="lua package.preload['claude'] = loadfile(vim.env.CLAUDE_NVIM_LUA)"
# Run with --cmd, before the argument list is read, so what it sets up covers those
# files too.
SETUP="lua require('claude').setup()"

pane="${TMUX_PANE:-}"
[ -n "$pane" ] && ctmux set -p -t "$pane" @claude-role editor

# The socket is named after the tmux server's pid and the pane number: pane numbers
# restart with every server, and the test rigs run servers beside the user's own.
server_pid=""
[ -n "$pane" ] && server_pid=$(ctmux display -p '#{pid}')
case "$server_pid" in
    ''|*[!0-9]*) sock="$CLAUDE_STATUS_DIR/edit-$$.sock" ;;
    *)           sock="$CLAUDE_STATUS_DIR/edit-$server_pid-${pane#%}.sock" ;;
esac

# macOS truncates a unix socket path at 104 bytes without a word, and nvim binds the
# truncated path, so a long one is refused here with the reason.
if [ ${#sock} -gt 103 ]; then
    printf '\n  The editor socket path is %d bytes:\n    %s\n\n' "${#sock}" "$sock"
    printf '  macOS truncates a unix socket path at 104 and says nothing, so this\n'
    printf '  would bind a socket somewhere else. A shorter $HOME fixes it.\n\n'
    exec "$SHELL"
fi

# A live socket makes --listen fail, and pids are recycled, so an existing file is
# probed. One that answers belongs to someone: never evict it, take a private name.
# One that does not answer is stale and removed.
if [ -e "$sock" ]; then
    if "$CLAUDE_TIMEOUT" 5 "$NVIM" --headless --server "$sock" --remote-expr 1 >/dev/null 2>&1; then
        sock="${sock%.sock}-$$.sock"
    else
        rm -f "$sock" 2>/dev/null
    fi
fi

[ -n "$pane" ] && ctmux set -p -t "$pane" @claude-edit-sock "$sock"

# Not exec, so the socket file is removed after nvim returns. When nvim exits the pane
# closes; when the window closes tmux hangs nvim up.
"$NVIM" --listen "$sock" --cmd "$PRELOAD" --cmd "$SETUP" "${files[@]}"

rm -f "$sock" 2>/dev/null
exit 0
