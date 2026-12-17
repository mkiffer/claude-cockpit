#!/opt/homebrew/bin/bash
# The cockpit crate's own tests (decision 39), as a suite like the others, so that
# preflight 8 calls it and a mutation of the Rust code costs one `cargo test` rather
# than a whole preflight (about four minutes against a few seconds).
#
# `cargo test` only, in debug: it builds the crate, and the release build is
# promote.sh's job. CARGO_TARGET_DIR is cargo's own variable and is honoured if set:
# tests/mutation-test.sh points its scratch copies at one shared target, so each copy
# does not rebuild clap.
#
# Until cockpit/Cargo.toml has a real [package] table this suite has nothing to test.
# It says so and exits 0; preflight 8 checks for the table first and reports a skip.

set -u
cd "$(dirname "$0")/.." || exit 1
REPO=$(pwd)
PASS=0; FAIL=0
ok()  { PASS=$((PASS+1)); printf '  \033[32mok\033[0m   %s\n' "$1"; }
bad() { FAIL=$((FAIL+1)); printf '  \033[31mFAIL\033[0m %s\n' "$1"; [ $# -gt 1 ] && printf '       %s\n' "$2"; }

CRATE="$REPO/cockpit"
CARGO_BIN=$(command -v cargo || echo "$HOME/.cargo/bin/cargo")

if ! grep -q '^\[package\]' "$CRATE/Cargo.toml" 2>/dev/null; then
    printf '  cockpit/Cargo.toml has no [package] yet: nothing to test\n'
elif [ ! -x "$CARGO_BIN" ]; then
    bad "cockpit/Cargo.toml is a crate but cargo is missing" "install rustup: https://rustup.rs"
elif ! command -v gtimeout >/dev/null; then
    bad "cannot run cargo test without gtimeout" "brew install coreutils"
elif out=$(cd "$CRATE" && gtimeout 600 "$CARGO_BIN" test --quiet 2>&1); then
    ok "cargo test: $(printf '%s\n' "$out" | grep '^test result:' | tail -1)"
else
    bad "cargo test failed in cockpit/" "$(printf '%s\n' "$out" | grep -E '^error|FAILED|panicked' | head -5)"
fi

printf '\n%d passed, %d failed\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
