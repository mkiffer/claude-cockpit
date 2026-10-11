#!/opt/homebrew/bin/bash
# OPT-SHIFT-RETURN (skhdrc): a new iTerm2 window with a plain login shell, from any app.
#
#   plain-window.sh        open one
#
# Always plain, even when the cockpit has no window: the profile command
# (iterm/cockpit-window.sh) is replaced for this one window, so the cockpit stays what
# Cmd-N and the Dock give you. Same default profile, so the same colours and font.
#
# If iTerm is not running it is LAUNCHED FIRST, with `open`, and this waits for it to
# answer AppleScript before asking for the window. Without this, the chord did nothing
# with iTerm closed (reported 2026-10-04, not yet measured: the guess is that `tell`
# starts the app and the command arrives before it can take one). Its own first window boots the cockpit as usual; this one opens
# beside it. Opt-Shift-I (skhdrc) is iTerm alone.
#
# skhd runs this under launchd: no tty, no /opt/homebrew/bin on PATH. Creating an
# iTerm window took 3.5s when measured (README, decision 24), and a held chord
# auto-repeats, so the lock EXITS rather than queues: one window per press.

STATE="$HOME/.cache/cockpit-plain-window"
/bin/mkdir -p "${STATE%/*}" || exit 1
/bin/mkdir "$STATE" 2>/dev/null || exit 0
trap '/bin/rmdir "$STATE" 2>/dev/null' EXIT

if ! /usr/bin/pgrep -qx iTerm2; then
    /usr/bin/open -a iTerm || exit 1
    # Bounded: twenty tries, half a second apart, only when iTerm was not running.
    for i in {1..20}; do
        /opt/homebrew/bin/gtimeout 2 /usr/bin/osascript -e 'tell application "iTerm2" to count windows' \
            >/dev/null 2>&1 && break
        /bin/sleep 0.5
    done
fi

/opt/homebrew/bin/gtimeout 10 /usr/bin/osascript \
    -e 'tell application "iTerm2"' \
    -e 'create window with default profile command "/bin/zsh -l"' \
    -e 'activate' \
    -e 'end tell' >/dev/null
