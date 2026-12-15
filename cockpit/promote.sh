#!/opt/homebrew/bin/bash
# Make a tested release build the live cockpit binary (decision 39).
#
#   bash cockpit/promote.sh              test, build, smoke-run, install
#   bash cockpit/promote.sh --rollback   put the previous build back
#
# Hooks and tmux only ever run ~/.claude/bin/cockpit. A `cargo build` writes
# target/, which nothing live reads, so a half-finished edit can never be what a hook
# runs. This script is the only way a build becomes live:
#
#   1. cargo test --release   the tests, on the same profile that ships
#   2. cargo build --release
#   3. the new binary must answer --version within 5s, before it goes anywhere
#   4. the live binary is kept as cockpit.prev, and the new one renamed over it
#
# The rename is atomic, so a hook that fires in the middle runs the old binary or the
# new one, never half of one. --rollback swaps cockpit.prev back in the same way.
# Undoing a whole piece is a different step: point the hook in settings.json back at
# its bash script.
#
# Run by hand, never from a hook. It still keeps this repo's discipline: a lock that
# exits rather than waits, and a timeout on every external call.

set -euo pipefail
cd "$(dirname "$0")"

LIVE_DIR="$HOME/.claude/bin"
LIVE="$LIVE_DIR/cockpit"
PREV="$LIVE_DIR/cockpit.prev"
BUILT="target/release/cockpit"
LOCK="${TMPDIR:-/tmp}/cockpit-promote.lock"
TO=gtimeout
CARGO=$(command -v cargo || echo "$HOME/.cargo/bin/cargo")
BUILD_TIMEOUT=900   # a first release build of clap takes a while; this is a ceiling

die() { printf 'promote: %s\n' "$*" >&2; exit 1; }

command -v "$TO" >/dev/null || die "gtimeout missing (brew install coreutils)"
[ -x "$CARGO" ] || die "cargo not found (rustup: https://rustup.rs)"

# Exit, not queue: a second promote while one runs is a mistake, not a backlog.
mkdir "$LOCK" 2>/dev/null || die "another promote is running (or died: rmdir $LOCK)"
trap 'rmdir "$LOCK" 2>/dev/null' EXIT

install_over() {   # <source> -> renamed over $LIVE, atomically
    cp -p "$1" "$LIVE.tmp-$$"
    mv -f "$LIVE.tmp-$$" "$LIVE"
}

if [ "${1:-}" = --rollback ]; then
    [ -x "$PREV" ] || die "no previous build at $PREV"
    # The two swap places, so a second --rollback undoes the first.
    [ -x "$LIVE" ] && cp -p "$LIVE" "$PREV.tmp-$$"
    install_over "$PREV"
    if [ -e "$PREV.tmp-$$" ]; then mv -f "$PREV.tmp-$$" "$PREV"; fi
    printf 'promote: rolled back to %s\n' "$("$TO" 5 "$LIVE" --version 2>&1 || echo '(no --version)')"
    exit 0
fi
[ $# -eq 0 ] || die "unknown argument: $1 (only --rollback)"

grep -q '^\[package\]' Cargo.toml 2>/dev/null \
    || die "Cargo.toml has no [package] table yet: Phase 1 is still to write"

"$TO" "$BUILD_TIMEOUT" "$CARGO" test --release --quiet || die "tests failed; nothing installed"
"$TO" "$BUILD_TIMEOUT" "$CARGO" build --release --quiet || die "build failed; nothing installed"
[ -x "$BUILT" ] || die "$BUILT not found: is the package named \"cockpit\"?"

version=$("$TO" 5 "$BUILT" --version 2>&1) \
    || die "the new build failed --version, so it was not installed: $version"

mkdir -p "$LIVE_DIR"
[ -x "$LIVE" ] && cp -p "$LIVE" "$PREV"
install_over "$BUILT"
printf 'promote: %s is live at %s\n' "$version" "$LIVE"
[ -x "$PREV" ] && printf 'promote: undo with: bash %s/promote.sh --rollback\n' "$(pwd)"
exit 0
