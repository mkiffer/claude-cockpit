#!/opt/homebrew/bin/bash
# Compiles webview/claude-webview.swift on demand into ~/.claude/status/bin/claude-webview.
#
#   . claude-webview-build.sh; claude_webview_ensure      (library form, sets CLAUDE_WEBVIEW_BIN)
#   claude-webview-build.sh [--print-bin]                 (CLI form)
#
# Warm calls cost zero spawns: bash's `-nt` compares mtimes directly. Cold or updated
# source compiles into a temp file beside the target and renames into place under a
# non-queuing lock, so two simultaneous presses never corrupt the binary.

[ -n "${CLAUDE_WEBVIEW_BUILD_LOADED:-}" ] && return 0
CLAUDE_WEBVIEW_BUILD_LOADED=1
. "${BASH_SOURCE[0]%/*/*}/lib/claude-lib.sh"

SWIFTC=/usr/bin/swiftc

claude_webview_ensure() {
    local root src bin bin_dir cache_dir
    if [ -n "${CLAUDE_WEBVIEW_SRC:-}" ]; then
        src="$CLAUDE_WEBVIEW_SRC"
    else
        root=$(cd -P "$CLAUDE_HOOKS/../.." 2>/dev/null && pwd) || return 1
        src="$root/webview/claude-webview.swift"
    fi
    bin="${CLAUDE_WEBVIEW_BIN:-$CLAUDE_STATUS_DIR/bin/claude-webview}"
    CLAUDE_WEBVIEW_BIN="$bin"

    if [ -x "$bin" ] && [ ! "$src" -nt "$bin" ]; then
        return 0
    fi

    [ -r "$src" ] && [ -x "$SWIFTC" ] || return 1
    claude_dirs
    bin_dir="${bin%/*}"
    [ -d "$bin_dir" ] || mkdir -p "$bin_dir" 2>/dev/null || return 1

    if ! claude_lock "$CLAUDE_LOCKS_DIR/webview-build" 120; then
        # Another build is running; if a previous binary exists, let the caller use it.
        [ -x "$bin" ] && return 0
        return 1
    fi

    # Re-check inside the lock in case the holder just finished building it.
    if [ -x "$bin" ] && [ ! "$src" -nt "$bin" ]; then
        return 0
    fi

    cache_dir="${CLAUDE_SWIFT_CACHE:-/tmp/claude-swift-cache-$(id -u)}"
    [ -d "$cache_dir" ] || mkdir -p "$cache_dir" 2>/dev/null

    claude_rm_on_exit "$bin.tmp-$$"
    if "$CLAUDE_TIMEOUT" 90 "$SWIFTC" -module-cache-path "$cache_dir" -O "$src" -o "$bin.tmp-$$" >/dev/null 2>&1; then
        chmod +x "$bin.tmp-$$" 2>/dev/null
        mv -f "$bin.tmp-$$" "$bin" 2>/dev/null && return 0
    fi
    rm -f "$bin.tmp-$$" 2>/dev/null
    return 1
}

if [ "${BASH_SOURCE[0]}" = "$0" ]; then
    claude_webview_ensure || exit 1
    [ "${1:-}" = "--print-bin" ] && printf '%s\n' "$CLAUDE_WEBVIEW_BIN"
    exit 0
fi
