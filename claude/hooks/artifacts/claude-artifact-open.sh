#!/opt/homebrew/bin/bash
# Single entry to the Live-DOM artifact viewer (claude-webview): opens or updates the
# viewer on the given HTML/SVG files, starting the native WKWebView server if needed.
#
#   claude-artifact-open.sh [--origin %N] [--no-focus] <repo> <file...>
#   . claude-artifact-open.sh; claude_artifact_open --origin %3 /repo a.html

[ -n "${CLAUDE_ARTIFACT_OPEN_LOADED:-}" ] && return 0
CLAUDE_ARTIFACT_OPEN_LOADED=1
. "${BASH_SOURCE[0]%/*/*}/lib/claude-lib.sh"
. "${BASH_SOURCE[0]%/*}/claude-webview-build.sh"

CLAUDE_ARTIFACT_OPEN_MAX="${CLAUDE_ARTIFACT_OPEN_MAX:-50}"

# Socket path for the current tmux server (or CLAUDE_WEBVIEW_SOCK in test rigs).
claude_webview_sock() {
    if [ -n "${CLAUDE_WEBVIEW_SOCK:-}" ]; then
        WEBVIEW_SOCK="$CLAUDE_WEBVIEW_SOCK"
        return 0
    fi
    local spid=""
    spid=$(ctmux display -p '#{pid}')
    case "$spid" in ''|*[!0-9]*) spid="$$" ;; esac
    WEBVIEW_SOCK="$CLAUDE_STATUS_DIR/view-$spid.sock"
}

claude_artifact_open() {
    local origin="" focus="1" repo="" f sock i
    local -a files=() extra_flags=()
    local tab=$'\t'

    while [ "$#" -gt 0 ]; do
        case "$1" in
            --origin)   origin="${2:-}"; shift 2 ;;
            --no-focus) focus="0"; shift ;;
            --)         shift; break ;;
            -*)         shift ;;
            *)          break ;;
        esac
    done
    case "$origin" in %[0-9]*) ;; *) origin="" ;; esac

    repo="${1:-}"
    [ "$#" -gt 0 ] && shift

    for f in "$@"; do
        [ -n "$f" ] || continue
        case "$f" in /*) ;; *) [ -n "$repo" ] && f="$repo/$f" ;; esac
        files+=("$f")
    done

    if [ "${#files[@]}" -gt "$CLAUDE_ARTIFACT_OPEN_MAX" ]; then
        files=("${files[@]:0:CLAUDE_ARTIFACT_OPEN_MAX}")
    fi
    [ "${#files[@]}" -gt 0 ] || return 1

    # Dry-run stays above client/lock checks so tests never touch live state.
    if [ -n "${CLAUDE_ARTIFACT_OPEN_DRYRUN:-}" ]; then
        printf 'OPEN%s%s%s%s%s%s' "$tab" "$focus" "$tab" "$origin" "$tab" "$repo"
        for f in "${files[@]}"; do printf '%s%s' "$tab" "$f"; done
        printf '\n'
        return 0
    fi

    if [ -z "${CLAUDE_WEBVIEW_HEADLESS:-}" ]; then
        [ -n "$(ctmux list-clients -F '#{client_tty}')" ] || return 0
        [ -n "$origin" ] || origin=$(ctmux display -p '#{pane_id}')
    fi

    claude_dirs
    claude_webview_sock
    sock="$WEBVIEW_SOCK"
    if [ "${#sock}" -gt 103 ]; then
        printf 'claude-artifact-open: socket path exceeds 103 bytes: %s\n' "$sock" >&2
        return 1
    fi

    claude_lock "$CLAUDE_LOCKS_DIR/artifact-open" || return 0
    claude_webview_ensure || return 1

    if [ -S "$sock" ] && "$CLAUDE_TIMEOUT" 2 "$CLAUDE_WEBVIEW_BIN" --ping "$sock" >/dev/null 2>&1; then
        "$CLAUDE_TIMEOUT" 5 "$CLAUDE_WEBVIEW_BIN" --send "$sock" \
            OPEN "$focus" "$origin" "$repo" "${files[@]}" >/dev/null 2>&1
        return $?
    fi

    [ "$focus" = "0" ] && extra_flags+=(--no-activate)
    # A hidden viewer is a test rig's: it quits after idling, so a rig killed outright
    # (no EXIT trap) cannot leave one running.
    [ -n "${CLAUDE_WEBVIEW_HEADLESS:-}" ] && extra_flags+=(--hidden --idle-exit "${CLAUDE_WEBVIEW_IDLE_EXIT:-300}")
    # EVAL runs any script sent over the socket; only the test rig turns it on (decision 31).
    [ -n "${CLAUDE_WEBVIEW_ALLOW_EVAL:-}" ] && extra_flags+=(--allow-eval)

    # In a session of its own, through perl because macOS has no setsid(1). Started
    # from the picker popup (Enter), the viewer otherwise shares the popup's terminal,
    # and the SIGHUP that terminal sends when the popup closes kills it a moment after
    # it opened (docs/macos-traps.md). disown alone does not help: the signal comes
    # from the terminal, not from the shell.
    {
        /usr/bin/perl -MPOSIX -e 'POSIX::setsid(); exec { $ARGV[0] } @ARGV or exit 127' -- \
            "$CLAUDE_WEBVIEW_BIN" \
            --listen "$sock" \
            --theme "$CLAUDE_HOOKS/lib/claude-theme.sh" \
            --hooks "$CLAUDE_HOOKS" \
            --origin "$origin" \
            --repo "$repo" \
            "${extra_flags[@]}" \
            -- "${files[@]}" >/dev/null 2>&1 &
    } 2>/dev/null
    disown 2>/dev/null || :

    # Wait briefly for the new listener so immediate callers/tests find a live socket.
    i=0
    while [ "$i" -lt 40 ]; do
        if [ -S "$sock" ] && "$CLAUDE_TIMEOUT" 1 "$CLAUDE_WEBVIEW_BIN" --ping "$sock" >/dev/null 2>&1; then
            return 0
        fi
        sleep 0.05
        i=$((i + 1))
    done
    return 1
}

if [ "${BASH_SOURCE[0]}" = "$0" ]; then
    claude_artifact_open "$@"
    exit $?
fi
