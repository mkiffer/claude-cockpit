#!/opt/homebrew/bin/bash
# The Live-DOM artifact viewer (Alt v / Alt V). Four rigs:
#
#   A. NO TMUX            artifact discovery, transcript extraction and stamp cache
#   B. NO TMUX            delta source preview, dry-run RPC and 103-byte socket guard
#   C. A RECORDING STUB   popup geometry, @claude-role step-off and 1-vs-many toggle
#   D. LIVE WKWEBVIEW     real WebKit DOM, JS click state, fallback CSS, live-reload,
#                         offline rules and the EVAL gate (decision 31)

set -u
cd "$(dirname "$0")/.." || exit 1
REPO=$(pwd)
BASH5=/opt/homebrew/bin/bash
PASS=0; FAIL=0
ok()  { PASS=$((PASS+1)); printf '  \033[32mok\033[0m   %s\n' "$1"; }
bad() { FAIL=$((FAIL+1)); printf '  \033[31mFAIL\033[0m %s\n' "$1"; [ $# -gt 1 ] && printf '       %s\n' "$2"; }
T=$'\t'

TMP=$(mktemp -d)
SOCK_LIVE="/tmp/cwv-test-$$.sock"
SOCK_NOEVAL="/tmp/cwv-noeval-$$.sock"
cleanup() {
    if [ -x "$TMP/status/bin/claude-webview" ] && [ -S "$SOCK_LIVE" ]; then
        "$TMP/status/bin/claude-webview" --send "$SOCK_LIVE" CLOSE >/dev/null 2>&1 || :
    fi
    pkill -f "claude-webview --listen $SOCK_LIVE" 2>/dev/null || :
    [ -S "$SOCK_NOEVAL" ] && "$TMP/status/bin/claude-webview" --send "$SOCK_NOEVAL" CLOSE >/dev/null 2>&1
    pkill -f "claude-webview --listen $SOCK_NOEVAL" 2>/dev/null || :
    [ -n "${NC_PID:-}" ] && kill "$NC_PID" 2>/dev/null
    i=0
    while [ "$i" -lt 10 ] && pgrep -f "claude-webview --listen $SOCK_LIVE" >/dev/null 2>&1; do
        sleep 0.2
        i=$((i + 1))
    done
    rm -f "$SOCK_LIVE" "$SOCK_NOEVAL"
    rm -rf "$TMP" 2>/dev/null
}
trap cleanup EXIT

# Copy hooks + webview into $TMP/tree so CLAUDE_STATUS_DIR can be isolated cleanly.
mkdir -p "$TMP/tree/claude" "$TMP/tree/webview" "$TMP/status"
cp -R "$REPO/claude/hooks" "$TMP/tree/claude/hooks"
cp "$REPO/webview/claude-webview.swift" "$TMP/tree/webview/claude-webview.swift"
perl -pi -e "s|^CLAUDE_STATUS_DIR=.*|CLAUDE_STATUS_DIR=\"$TMP/status\"|" \
    "$TMP/tree/claude/hooks/lib/claude-lib.sh"

HOOKS="$TMP/tree/claude/hooks"

# --- Rig A: discovery & transcript extraction --------------------------------------
printf '\n\033[1mA. artifact discovery and transcript extraction\033[0m\n'

FIX="$TMP/repo"; mkdir -p "$FIX/node_modules" "$FIX/sub"
(
    cd "$FIX" && git init -q . \
    && printf '<!doctype html><title>Clean</title><h1>Clean</h1>\n' > clean.html \
    && printf '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 10 10"></svg>\n' > diagram.svg \
    && printf '<!doctype html><h1>Modified v1</h1>\n' > modified.html \
    && printf '<!doctype html><h1>Doomed</h1>\n' > deleted.html \
    && git add . && git commit -q -m init
) >/dev/null 2>&1

printf '<!doctype html><h1>Modified v2</h1>\n' > "$FIX/modified.html"
rm -f "$FIX/deleted.html"
printf '<!doctype html><h1>Spaced</h1>\n' > "$FIX/spaced card.html"
printf '<!doctype html><h1>Nested</h1>\n' > "$FIX/sub/proto.html"
printf '<!doctype html><h1>Ignored</h1>\n' > "$FIX/node_modules/ignored.html"

TX="$TMP/sid-1.jsonl"
cat > "$TX" <<'JSONL'
{"type":"user","message":{"content":"```html\n<h1>User prompt block must not count</h1>\n```"}}
{"type":"assistant","message":{"content":[{"type":"text","text":"First draft:\n```html\n\t<title>Pricing Slider</title>\n\t<div id=\"p\">v1</div>\n```"}]}}
{"type":"assistant","message":{"content":"Diagram:\n```svg\n<!-- System Topology -->\n<svg viewBox=\"0 0 20 20\"><circle cx=\"10\" cy=\"10\" r=\"8\"/></svg>\n```"}}
JSONL

rows=$("$BASH5" "$HOOKS/artifacts/claude-artifact-list.sh" "$FIX" "$TX" "sid-1")

n=$(printf '%s\n' "$rows" | awk -F"$T" 'NF==3' | wc -l | tr -d ' ')
tot=$(printf '%s\n' "$rows" | wc -l | tr -d ' ')
[ "$n" -eq "$tot" ] && [ "$tot" -ge 6 ] \
    && ok "every row is <kind><TAB><path><TAB><display> ($tot rows)" \
    || bad "malformed or missing rows ($n of $tot valid)" "$rows"

# Group order: changed -> transcript -> repo
kinds=$(printf '%s\n' "$rows" | awk -F"$T" '{print $1}' | uniq | tr '\n' ' ')
[ "$kinds" = "changed transcript repo " ] \
    && ok "priority order holds: changed, then transcript, then repo" \
    || bad "unexpected group order: [$kinds]" "$rows"

# Tracked modification precedes untracked additions inside changed
m_line=$(printf '%s\n' "$rows" | grep -n 'modified.html' | head -1 | cut -d: -f1)
u_line=$(printf '%s\n' "$rows" | grep -n 'spaced card.html' | head -1 | cut -d: -f1)
[ "${m_line:-99}" -lt "${u_line:-0}" ] \
    && ok "tracked HTML edits precede untracked HTML files" \
    || bad "tracked and untracked changed files out of order" "$rows"

# -z keeps spaces unquoted
spaced_path=$(printf '%s\n' "$rows" | awk -F"$T" '$2 ~ /spaced/ {print $2}')
[ "$spaced_path" = "$FIX/spaced card.html" ] \
    && ok "a path with a space comes back unquoted (-z guard)" \
    || bad "spaced path mangled: [$spaced_path]"

# Deleted and node_modules files excluded; modified.html not duplicated under repo
! printf '%s\n' "$rows" | grep -q 'deleted.html' \
    && ! printf '%s\n' "$rows" | grep -q 'node_modules' \
    && [ "$(printf '%s\n' "$rows" | grep -c '/modified.html')" -eq 1 ] \
    && ok "deleted and vendor files excluded, and changed files are not listed twice" \
    || bad "exclusion or deduplication failed" "$rows"

# Transcript: user blocks ignored, newest assistant block first, leading tab preserved
tx_count=$(printf '%s\n' "$rows" | awk -F"$T" '$1=="transcript"' | wc -l | tr -d ' ')
tx_first=$(printf '%s\n' "$rows" | awk -F"$T" '$1=="transcript" {print $3; exit}')
[ "$tx_count" -eq 2 ] && [[ "$tx_first" == *"System Topology (.svg)"* ]] \
    && ok "transcript extracts assistant blocks only, newest first, with inferred titles" \
    || bad "transcript rows wrong (count=$tx_count, first=[$tx_first])" "$rows"

block1="$TMP/status/artifacts/sid-1/block-001.html"
first_char=$(head -n 1 "$block1" 2>/dev/null | cut -c1)
[ "$first_char" = "$T" ] \
    && ok "leading tabs inside extracted HTML blocks survive intact" \
    || bad "leading tab was stripped from extracted block" "$(cat "$block1" 2>/dev/null)"

# Transcript cache: second call with unchanged mtime+size does not spawn jq
mkdir -p "$TMP/jqstub"
JQ_COUNT="$TMP/jq.count"
: > "$JQ_COUNT"
REAL_JQ=/usr/bin/jq
[ -x /opt/homebrew/bin/jq ] && REAL_JQ=/opt/homebrew/bin/jq
cat > "$TMP/jqstub/jq" <<EOF
#!/opt/homebrew/bin/bash
printf '1\n' >> "$JQ_COUNT"
exec "$REAL_JQ" "\$@"
EOF
chmod +x "$TMP/jqstub/jq"
rm -rf "$TMP/status/artifacts/sid-cache"
CLAUDE_JQ="$TMP/jqstub/jq" "$BASH5" "$HOOKS/artifacts/claude-artifact-list.sh" "$FIX" "$TX" "sid-cache" >/dev/null
c1=$(wc -l < "$JQ_COUNT" | tr -d ' ')
CLAUDE_JQ="$TMP/jqstub/jq" "$BASH5" "$HOOKS/artifacts/claude-artifact-list.sh" "$FIX" "$TX" "sid-cache" >/dev/null
c2=$(wc -l < "$JQ_COUNT" | tr -d ' ')
[ "$c1" -eq 1 ] && [ "$c2" -eq 1 ] \
    && ok "transcript stamp cache hits on warm run (jq spawns: $c1 cold, $c2 warm)" \
    || bad "transcript cache missed or stub bypassed (cold=$c1, warm=$c2)"

# --- Rig B: preview, dry-run RPC and socket length guard ---------------------------
printf '\n\033[1mB. preview, dry-run RPC and socket guard\033[0m\n'

hex_in_preview=$(grep -c -E '#[0-9a-fA-F]{6}' "$REPO/claude/hooks/artifacts/claude-artifact-preview.sh" || :)
[ "${hex_in_preview:-0}" -eq 0 ] \
    && ok "claude-artifact-preview.sh carries zero literal hexes (sources claude-theme.sh)" \
    || bad "claude-artifact-preview.sh has $hex_in_preview literal hexes"

pv_out=$(FZF_PREVIEW_COLUMNS=90 "$BASH5" -c ". '$HOOKS/artifacts/claude-artifact-preview.sh' changed '$FIX/modified.html'")
printf '%s' "$pv_out" | perl -pe 's/\e\[[0-9;]*m//g' | grep -q 'Modified v2' \
    && ok "preview renders HTML content through delta" \
    || bad "preview output missing expected HTML text" "$pv_out"

dry=$(CLAUDE_ARTIFACT_OPEN_DRYRUN=1 "$BASH5" "$HOOKS/artifacts/claude-artifact-open.sh" \
    --origin %3 "$FIX" modified.html "spaced card.html")
want_dry="OPEN${T}1${T}%3${T}${FIX}${T}${FIX}/modified.html${T}${FIX}/spaced card.html"
[ "$dry" = "$want_dry" ] \
    && ok "dry-run builds tab-separated OPEN RPC with repo-relative paths resolved" \
    || bad "unexpected dry-run RPC" "got:  [$dry] want: [$want_dry]"

long_sock="$TMP/$(python3 -c "print('s'*110)").sock"
sock_err=$(CLAUDE_WEBVIEW_HEADLESS=1 CLAUDE_WEBVIEW_SOCK="$long_sock" \
    "$BASH5" "$HOOKS/artifacts/claude-artifact-open.sh" "$FIX" modified.html 2>&1)
sock_rc=$?
if [ "$sock_rc" -ne 0 ] && [[ "$sock_err" == *"claude-artifact-open: socket path exceeds 103 bytes"* ]]; then
    ok "socket path over 103 bytes is refused before sun_path can truncate it"
else
    bad "overlong socket path (>103 bytes) was accepted" "rc=$sock_rc err=[$sock_err]"
fi

# --- Rig C: recording stub for popup & toggle routing ------------------------------
printf '\n\033[1mC. popup and toggle routing against a recording stub\033[0m\n'

mkdir -p "$TMP/stubbin"
TMUX_LOG="$TMP/tmux.log"
cat > "$TMP/stubbin/tmux" <<'STUB'
#!/opt/homebrew/bin/bash
printf '%s\n' "$*" >> "$TMUX_CALL_LOG"
T=$'\t'
tgt=""; prev=""
for a in "$@"; do [ "$prev" = "-t" ] && { tgt="$a"; break; }; prev="$a"; done
case "$1" in
  list-clients) printf '/dev/ttys001\n'; exit 0 ;;
  display|display-message)
    fmt="${*: -1}"
    case "$fmt" in
      '#{window_id}') printf '@3\n' ;;
      '#{@claude-role}') [ "$tgt" = "%4" ] && printf 'editor\n' || printf '\n' ;;
      '#{pane_current_path}') printf '%s\n' "$STUB_REPO" ;;
      '#{pid}') printf '99991\n' ;;
      *'#{pane_left}'*) printf '0 0 120 45 200 48\n' ;;
      *) printf '%%3\n' ;;
    esac
    exit 0 ;;
  list-panes)
    printf '%s\n' "%3${T}" "%4${T}editor"
    exit 0 ;;
  display-popup)
    exit 0 ;;
esac
exit 0
STUB
chmod +x "$TMP/stubbin/tmux"

cp -R "$HOOKS" "$TMP/stubhooks"
perl -pi -e "s|^CLAUDE_TMUX=.*|CLAUDE_TMUX=\"$TMP/stubbin/tmux\"|" "$TMP/stubhooks/lib/claude-lib.sh"

: > "$TMUX_LOG"
TMUX_CALL_LOG="$TMUX_LOG" STUB_REPO="$FIX" \
    "$BASH5" "$TMP/stubhooks/artifacts/claude-artifact-popup.sh" %4
[ -s "$TMUX_LOG" ] \
    && ok "the tmux stub is active and recording" \
    || bad "the tmux stub logged nothing; checks below would be inert"

grep -q 'display-popup .*claude-artifact-picker.sh %3' "$TMUX_LOG" \
    && ok "pressed in an editor pane (%4), the popup anchors on the conversation pane (%3)" \
    || bad "popup did not step off the editor pane onto %3" "$(cat "$TMUX_LOG")"

# 1-artifact repo: Alt v opens directly without display-popup
ONE="$TMP/one"; mkdir -p "$ONE"
( cd "$ONE" && git init -q . && printf '<h1>Sole</h1>\n' > sole.html ) >/dev/null 2>&1
OPEN_LOG="$TMP/open.log"
cat > "$TMP/stubhooks/artifacts/claude-artifact-open.sh" <<EOF
#!/opt/homebrew/bin/bash
claude_webview_sock() { WEBVIEW_SOCK="$TMP/none.sock"; }
claude_artifact_open() { printf '%s\n' "\$*" >> "$OPEN_LOG"; }
if [ "\${BASH_SOURCE[0]}" = "\$0" ]; then claude_artifact_open "\$@"; fi
EOF
chmod +x "$TMP/stubhooks/artifacts/claude-artifact-open.sh"

: > "$TMUX_LOG"; : > "$OPEN_LOG"
TMUX_CALL_LOG="$TMUX_LOG" STUB_REPO="$ONE" \
    "$BASH5" "$TMP/stubhooks/artifacts/claude-artifact-toggle.sh" %3 </dev/null >/dev/null 2>&1
[ -s "$OPEN_LOG" ] && ! grep -q 'display-popup' "$TMUX_LOG" \
    && ok "with a single artifact, Alt v opens Live-DOM directly with no intermediate popup" \
    || bad "single-artifact toggle did not go straight to open" "open=[$(cat "$OPEN_LOG")] tmux=[$(cat "$TMUX_LOG")]"

: > "$TMUX_LOG"; : > "$OPEN_LOG"
TMUX_CALL_LOG="$TMUX_LOG" STUB_REPO="$FIX" \
    "$BASH5" "$TMP/stubhooks/artifacts/claude-artifact-toggle.sh" %3 </dev/null >/dev/null 2>&1
[ ! -s "$OPEN_LOG" ] && grep -q 'display-popup' "$TMUX_LOG" \
    && ok "with multiple artifacts, Alt v opens the chooser popup" \
    || bad "multi-artifact toggle did not open the chooser popup" "open=[$(cat "$OPEN_LOG")] tmux=[$(cat "$TMUX_LOG")]"

# --- Rig D: live WKWebView DOM, JS clicks, fallback CSS and atomic live-reload -----
printf '\n\033[1mD. live WKWebView DOM, JS interaction and live auto-reload\033[0m\n'

BIN=$("$BASH5" "$HOOKS/artifacts/claude-webview-build.sh" --print-bin)
[ -x "${BIN:-}" ] \
    && ok "claude-webview compiles cleanly ($BIN)" \
    || { bad "claude-webview failed to compile"; printf '\n%d passed, %d failed\n' "$PASS" "$FAIL"; exit 1; }

# Warm build check: stubbing swiftc to exit 99 proves mtime gate spawns nothing when up to date
cp "$HOOKS/artifacts/claude-webview-build.sh" "$HOOKS/artifacts/build-warm.sh"
perl -pi -e 's|^SWIFTC=.*|SWIFTC=/usr/bin/false|' "$HOOKS/artifacts/build-warm.sh"
CLAUDE_WEBVIEW_SRC="$TMP/tree/webview/claude-webview.swift" \
CLAUDE_WEBVIEW_BIN="$BIN" \
    "$BASH5" "$HOOKS/artifacts/build-warm.sh" \
    && ok "warm claude-webview-build.sh exits 0 without invoking swiftc" \
    || bad "warm claude-webview-build.sh tried to recompile an up-to-date binary"
rm -f "$HOOKS/artifacts/build-warm.sh"

DOM_DIR="$TMP/dom"; mkdir -p "$DOM_DIR"
cat > "$DOM_DIR/interactive.html" <<'HTML'
<!doctype html>
<html>
<head><title>Counter v1</title></head>
<body>
  <button id="btn" onclick="window.__c=(window.__c||0)+1; document.getElementById('val').textContent='clicks:'+window.__c">Tap</button>
  <span id="val">clicks:0</span>
</body>
</html>
HTML

cat > "$DOM_DIR/styled.html" <<'HTML'
<!doctype html>
<html>
<head><title>Styled Light</title></head>
<body style="background: rgb(255, 255, 255); color: rgb(17, 17, 17);">
  <h1>Explicitly White</h1>
</body>
</html>
HTML

if CLAUDE_WEBVIEW_HEADLESS=1 CLAUDE_WEBVIEW_ALLOW_EVAL=1 CLAUDE_WEBVIEW_SOCK="$SOCK_LIVE" CLAUDE_WEBVIEW_BIN="$BIN" \
    "$BASH5" "$HOOKS/artifacts/claude-artifact-open.sh" --no-focus --origin %3 \
    "$DOM_DIR" interactive.html styled.html; then
    ok "hidden WKWebView server started and bound $SOCK_LIVE"

    click_res=$("$BIN" --send "$SOCK_LIVE" EVAL "document.getElementById('btn').click(); document.getElementById('btn').click(); document.getElementById('val').textContent")
    [ "$click_res" = "OK${T}clicks:2" ] \
        && ok "live DOM executes JS click handlers and mutates state ($click_res)" \
        || bad "live DOM click evaluation failed" "$click_res"

    fb_bare=$("$BIN" --send "$SOCK_LIVE" EVAL "Boolean(document.getElementById('__claude_cockpit_fallback'))")
    [ "$fb_bare" = "OK${T}1" ] || [ "$fb_bare" = "OK${T}true" ] \
        && ok "unstyled HTML receives the Outback Dusk fallback stylesheet" \
        || bad "unstyled HTML did not receive Outback Dusk fallback" "$fb_bare"

    "$BIN" --send "$SOCK_LIVE" NEXT >/dev/null
    fb_styled=$("$BIN" --send "$SOCK_LIVE" EVAL "Boolean(document.getElementById('__claude_cockpit_fallback'))")
    [ "$fb_styled" = "OK${T}0" ] || [ "$fb_styled" = "OK${T}false" ] \
        && ok "NEXT switches artifacts and preserves pages that style their own background" \
        || bad "styled HTML was overridden by fallback stylesheet" "$fb_styled"

    "$BIN" --send "$SOCK_LIVE" PREV >/dev/null

    # Atomic save-by-rename (how nvim and Claude's Write tool save files)
    cat > "$DOM_DIR/interactive.html.tmp" <<'HTML'
<!doctype html>
<html><head><title>Counter v2 Live</title></head><body><h1 id="live">reloaded</h1></body></html>
HTML
    mv -f "$DOM_DIR/interactive.html.tmp" "$DOM_DIR/interactive.html"

    reloaded=0
    for _ in 1 2 3 4 5 6 7 8 9 10; do
        sleep 0.15
        t_res=$("$BIN" --send "$SOCK_LIVE" EVAL "document.title" 2>/dev/null || :)
        if [ "$t_res" = "OK${T}Counter v2 Live" ]; then
            reloaded=1
            break
        fi
    done
    [ "$reloaded" -eq 1 ] \
        && ok "atomic rename over the HTML file auto-reloads the live DOM without RPC" \
        || bad "live auto-reload did not pick up atomic file replacement (last title: $t_res)"

    # Offline rules (decision 31). A one-shot nc listener on loopback that answers 200:
    # the page fetches it and records whether the fetch got an answer, then curl tries
    # it as a control. The listener takes ONE connection, so curl getting the answer
    # proves the page never connected AND the listener was alive while it tried.
    NC_PORT=$((40000 + $$ % 20000))
    NC_OUT="$TMP/nc.out"
    { printf 'HTTP/1.0 200 OK\r\nContent-Length: 2\r\n\r\nhi'; sleep 3; } \
        | nc -l 127.0.0.1 "$NC_PORT" > "$NC_OUT" 2>/dev/null &
    NC_PID=$!
    printf '<svg xmlns="http://www.w3.org/2000/svg" width="4" height="4"><rect width="4" height="4"/></svg>\n' \
        > "$DOM_DIR/dot.svg"
    cat > "$DOM_DIR/net.html" <<HTML
<!doctype html>
<html><head><title>Offline</title></head><body>
<img id="local" src="dot.svg">
<script>
window.__net = 'pending';
fetch('http://127.0.0.1:$NC_PORT/from-page', {mode: 'no-cors'})
  .then(function () { window.__net = 'reached'; }, function () { window.__net = 'blocked'; });
</script>
</body></html>
HTML
    "$BIN" --send "$SOCK_LIVE" OPEN 0 %3 "$DOM_DIR" "$DOM_DIR/net.html" >/dev/null
    local_ok=""
    for _ in 1 2 3 4 5 6 7 8 9 10; do
        sleep 0.15
        local_ok=$("$BIN" --send "$SOCK_LIVE" EVAL "document.title + ':' + document.getElementById('local').naturalWidth" 2>/dev/null || :)
        [ "$local_ok" = "OK${T}Offline:4" ] && break
    done
    [ "$local_ok" = "OK${T}Offline:4" ] \
        && ok "offline rules still let a page load a file beside it (relative assets)" \
        || bad "a relative file: asset did not load under the offline rules" "$local_ok"

    net=""
    for _ in 1 2 3 4 5 6 7 8 9 10; do
        sleep 0.15
        net=$("$BIN" --send "$SOCK_LIVE" EVAL "window.__net" 2>/dev/null || :)
        [ "$net" = "OK${T}pending" ] || break
    done
    answer=$(/opt/homebrew/bin/gtimeout 3 curl -s -m 2 "http://127.0.0.1:$NC_PORT/from-curl" 2>/dev/null)
    if [ "$net" = "OK${T}reached" ] || grep -q 'from-page' "$NC_OUT" 2>/dev/null; then
        bad "page reached the network past the offline rules" "$net"
    elif [ "$net" = "OK${T}blocked" ] && [ "$answer" = "hi" ]; then
        ok "offline rules block a page's fetch (the listener answered curl afterwards)"
    else
        bad "the loopback listener never answered, so the offline check proves nothing" "page: $net, curl: $answer"
    fi
    kill "$NC_PID" 2>/dev/null; NC_PID=""

    # The float (decision 32): docked left is the terminal window's left half, docked
    # right its right half, and anything else is refused. A hidden viewer does not move,
    # so STATE reports the frame a placement would give inside the terminal's frame.
    "$BIN" --send "$SOCK_LIVE" PLACE left >/dev/null
    geo=$("$BIN" --send "$SOCK_LIVE" STATE | "$REAL_JQ" -r '[.place, (.target[0] == .anchor[0] and .target[2] == (.anchor[2] / 2 | floor) and .target[3] == .anchor[3])] | @tsv')
    [ "$geo" = "left${T}true" ] \
        && ok "PLACE left docks the float over the terminal window's left half" \
        || bad "PLACE left did not dock over the left half" "$geo"
    "$BIN" --send "$SOCK_LIVE" PLACE right >/dev/null
    geo=$("$BIN" --send "$SOCK_LIVE" STATE | "$REAL_JQ" -r '[.place, (.target[0] + .target[2] == .anchor[0] + .anchor[2] and .target[2] == (.anchor[2] / 2 | floor))] | @tsv')
    [ "$geo" = "right${T}true" ] \
        && ok "PLACE right docks the float over the right half" \
        || bad "PLACE right did not dock over the right half" "$geo"
    "$BIN" --send "$SOCK_LIVE" PLACE centre >/dev/null
    geo=$("$BIN" --send "$SOCK_LIVE" STATE | "$REAL_JQ" -r '[.place, (.target[2] < .anchor[2] and .target[0] > .anchor[0] and .target[1] > .anchor[1])] | @tsv')
    [ "$geo" = "centre${T}true" ] \
        && ok "PLACE centre floats inside the terminal window on every side" \
        || bad "PLACE centre did not float inside the terminal window" "$geo"
    case "$("$BIN" --send "$SOCK_LIVE" PLACE middle)" in
        ERR*) ok "PLACE refuses a placement it does not know" ;;
        *)    bad "PLACE accepted 'middle'" ;;
    esac
    # Decision 38: PLACE next is Alt . and the ⇄ button, one key round all three.
    "$BIN" --send "$SOCK_LIVE" PLACE centre >/dev/null
    round=""
    for _ in 1 2 3; do
        "$BIN" --send "$SOCK_LIVE" PLACE next >/dev/null
        round="$round $("$BIN" --send "$SOCK_LIVE" STATE | "$REAL_JQ" -r .place)"
    done
    [ "$round" = " left right centre" ] \
        && ok "one key moves the float round: centred, left, right, centred" \
        || bad "PLACE next did not go round centred, left, right" "$round"

    "$BIN" --send "$SOCK_LIVE" CLOSE >/dev/null 2>&1 || :
    sleep 0.2
    [ ! -S "$SOCK_LIVE" ] \
        && ok "CLOSE unlinks the Unix socket and exits cleanly" \
        || bad "socket $SOCK_LIVE survived CLOSE"
else
    bad "could not bind Unix socket $SOCK_LIVE (sandbox or display restriction)"
fi

# The EVAL gate (decision 31): a viewer started the way Alt v starts it, without
# CLAUDE_WEBVIEW_ALLOW_EVAL, refuses EVAL but still answers PING.
# It is also given a 2s idle exit and never sent CLOSE: a hidden viewer must quit on
# its own, or a rig killed outright leaves it running (one did, 2026-12-12).
if CLAUDE_WEBVIEW_HEADLESS=1 CLAUDE_WEBVIEW_IDLE_EXIT=2 CLAUDE_WEBVIEW_SOCK="$SOCK_NOEVAL" \
    CLAUDE_WEBVIEW_BIN="$BIN" \
    "$BASH5" "$HOOKS/artifacts/claude-artifact-open.sh" --no-focus --origin %3 \
    "$DOM_DIR" styled.html; then
    ev=$("$BIN" --send "$SOCK_NOEVAL" EVAL "6 * 7" 2>/dev/null || :)
    case "$ev" in
        ERR*) ok "a viewer started without --allow-eval refuses EVAL" ;;
        *)    bad "EVAL ran on a viewer started without --allow-eval" "$ev" ;;
    esac
    i=0
    while [ "$i" -lt 30 ] && pgrep -f "claude-webview --listen $SOCK_NOEVAL" >/dev/null 2>&1; do
        sleep 0.2
        i=$((i + 1))
    done
    pgrep -f "claude-webview --listen $SOCK_NOEVAL" >/dev/null 2>&1 \
        && bad "a hidden viewer was still running 6s after its 2s idle exit" \
        || ok "a hidden viewer quits by itself once idle"
else
    bad "could not start the no-EVAL viewer on $SOCK_NOEVAL"
fi

# --- Rig E: the archive (decision 33) -----------------------------------------------
printf '\n\033[1mE. the published-artifact archive\033[0m\n'
ARC="$TMP/archive" SCR="$TMP/scratch" ARC_LOG="$TMP/jq-calls"
mkdir -p "$ARC" "$SCR/img"
git -C "$ARC" init -q -b main
git -C "$ARC" config user.email test@example.invalid
git -C "$ARC" config user.name test
git init -q --bare "$TMP/remote.git"
git -C "$ARC" remote add origin "$TMP/remote.git"
printf '<html><head><title>Test Page</title></head><body><img src="img/dot.svg"></body></html>\n' > "$SCR/page.html"
printf '<svg xmlns="http://www.w3.org/2000/svg" width="4" height="4"/>\n' > "$SCR/img/dot.svg"
printf '<title>Refused</title>\n' > "$SCR/fail.html"
TXA="$TMP/archive-tx.jsonl"
# One publish that worked, with a file beside it, and one the tool refused.
{
    # No `root`: the file beside it resolves against the session's folder, as it does
    # for a real publish, and the empty field must not shift the ones after it.
    "$REAL_JQ" -cn --arg p "$SCR/page.html" '{type:"assistant", timestamp:"2026-12-12T09:00:00Z",
        message:{content:[{type:"tool_use", id:"tu1", name:"Artifact",
        input:{file_path:$p, files:{"img/dot.svg":"img/dot.svg"}}}]}}'
    "$REAL_JQ" -cn --arg p "$SCR/page.html" '{type:"user", message:{content:[{type:"tool_result", tool_use_id:"tu1",
        content:("Published " + $p + " at https://claude.ai/artifact/AbC123 (Version 1, version id 1)")}]}}'
    "$REAL_JQ" -cn --arg p "$SCR/fail.html" '{type:"assistant", timestamp:"2026-12-12T09:01:00Z",
        message:{content:[{type:"tool_use", id:"tu2", name:"Artifact", input:{file_path:$p}}]}}'
    "$REAL_JQ" -cn '{type:"user", message:{content:[{type:"tool_result", tool_use_id:"tu2",
        content:"Publishing refused: the file is outside the working folder"}]}}'
} > "$TXA"
ARC_PAYLOAD=$("$REAL_JQ" -cn --arg t "$TXA" --arg c "$SCR" '{session_id:"sid-arc", transcript_path:$t, cwd:$c}')
mkdir -p "$TMP/jqcount"
printf '#!/bin/sh\necho call >> "%s"\nexec %s "$@"\n' "$ARC_LOG" "$REAL_JQ" > "$TMP/jqcount/jq"
chmod +x "$TMP/jqcount/jq"
# ARC_PUSH_EVERY stands in for the push debounce; unset, it is the hook's own 300s.
# ARC_SEND replaces the Stop payload, for the SessionEnd run.
run_archive() {
    printf '%s' "${ARC_SEND:-$ARC_PAYLOAD}" | CLAUDE_ARTIFACT_ARCHIVE="$ARC" CLAUDE_JQ="$TMP/jqcount/jq" \
        CLAUDE_ARTIFACT_PUSH_EVERY="${ARC_PUSH_EVERY:-300}" CLAUDE_CURL="$TMP/curlstub" \
        "$BASH5" "$HOOKS/artifacts/claude-artifact-archive.sh"
}
# The push is detached, so a check on the remote waits for it: up to 5s for one that
# should arrive, a flat 2s for one that should not.
remote_head() { git -C "$TMP/remote.git" rev-parse -q --verify main 2>/dev/null; }
remote_settles() {   # <expected sha>
    local i=0
    while [ "$i" -lt 25 ] && [ "$(remote_head)" != "$1" ]; do sleep 0.2; i=$((i + 1)); done
    [ "$(remote_head)" = "$1" ]
}
# Appends one successful publish to the transcript: page.html as AbC123 by default.
publish_turn() {   # <tool_use id> <version> [page] [artifact id]
    local page="${3:-$SCR/page.html}" aid="${4:-AbC123}"
    "$REAL_JQ" -cn --arg p "$page" --arg id "$1" '{type:"assistant", timestamp:"2026-12-12T09:10:00Z",
        message:{content:[{type:"tool_use", id:$id, name:"Artifact", input:{file_path:$p}}]}}' >> "$TXA"
    "$REAL_JQ" -cn --arg p "$page" --arg id "$1" --arg v "$2" --arg a "$aid" '{type:"user", message:{content:[{type:"tool_result", tool_use_id:$id,
        content:("Published " + $p + " at https://claude.ai/artifact/" + $a + " (Version " + $v + ", version id " + $v + ")")}]}}' >> "$TXA"
}
# Stands in for curl: reads the -K config the hook writes, logs each URL, writes a
# body for each, and answers per transfer as -w does. Any unpkg.com URL fails as a
# timeout does: part of a body written, exit code 28.
CURL_LOG="$TMP/curl-calls"
cat > "$TMP/curlstub" <<'STUB'
#!/bin/sh
cfg=""
while [ $# -gt 0 ]; do [ "$1" = -K ] && { cfg="$2"; shift; }; shift; done
url=""
while IFS= read -r line; do
    case "$line" in
    url\ =\ *)    url=$(printf '%s' "$line" | sed 's/^url = "//; s/"$//') ;;
    output\ =\ *) out=$(printf '%s' "$line" | sed 's/^output = "//; s/"$//')
                  echo "$url" >> "$CURL_LOG"
                  case "$url" in
                  *unpkg.com*) printf 'partial' > "$out"; echo "28 $out" ;;
                  *) printf '/* %s */\n' "$url" > "$out"; echo "0 $out" ;;
                  esac ;;
    esac
done < "$cfg"
STUB
chmod +x "$TMP/curlstub"
export CURL_LOG
run_archive
ADIR="$ARC/scratch/page-AbC123"
[ -f "$ADIR/page.html" ] && [ -f "$ADIR/img/dot.svg" ] \
    && ok "a published page is archived with the files it published beside it" \
    || bad "the published page or its file was not archived" "$(cd "$ARC" && find . -path ./.git -prune -o -type f -print | tr '\n' ' ')"
meta=$("$REAL_JQ" -r '[.title, .url] | @tsv' "$ADIR/meta.json" 2>/dev/null)
[ "$meta" = "Test Page${T}https://claude.ai/artifact/AbC123" ] \
    && ok "meta.json records the page's title and its claude.ai link" \
    || bad "meta.json is wrong" "$meta"
ls -d "$ARC"/scratch/fail-* >/dev/null 2>&1 \
    && bad "a publish the tool refused was archived" \
    || ok "a publish the tool refused is not archived"
[ "$(git -C "$ARC" rev-list --count HEAD 2>/dev/null)" = 1 ] && grep -q 'Test Page' "$ARC/INDEX.md" 2>/dev/null \
    && ok "the archive is committed once, with the page in INDEX.md" \
    || bad "the archive was not committed with an index"
i=0
while [ "$i" -lt 25 ] && [ "$(git -C "$TMP/remote.git" rev-parse -q --verify main 2>/dev/null)" != "$(git -C "$ARC" rev-parse HEAD)" ]; do
    sleep 0.2; i=$((i + 1))
done
[ "$(git -C "$TMP/remote.git" rev-parse -q --verify main 2>/dev/null)" = "$(git -C "$ARC" rev-parse HEAD)" ] \
    && ok "the commit is pushed to the remote" \
    || bad "the archive commit never reached the remote"
listed=$("$BASH5" "$HOOKS/artifacts/claude-artifact-list.sh" "" "" "sid-arc")
[ "$listed" = "published${T}$ADIR/page.html${T}claude.ai  Test Page" ] \
    && ok "Alt v's list offers the archived page as this session's published artifact" \
    || bad "the archived page is not in Alt v's list" "$listed"
rm -f "$ARC_LOG"
run_archive
[ ! -e "$ARC_LOG" ] && [ "$(git -C "$ARC" rev-list --count HEAD)" = 1 ] \
    && ok "a turn with nothing new starts no jq and makes no commit" \
    || bad "the archive re-read a transcript it had already read" "jq calls: $(wc -l < "$ARC_LOG" 2>/dev/null)"
# A republish of the same page lands in the same folder, as a second commit.
printf '<html><head><title>Test Page v2</title></head></html>\n' > "$SCR/page.html"
{
    "$REAL_JQ" -cn --arg p "$SCR/page.html" '{type:"assistant", timestamp:"2026-12-12T09:05:00Z",
        message:{content:[{type:"tool_use", id:"tu3", name:"Artifact", input:{file_path:$p}}]}}'
    "$REAL_JQ" -cn --arg p "$SCR/page.html" '{type:"user", message:{content:[{type:"tool_result", tool_use_id:"tu3",
        content:("Published " + $p + " at https://claude.ai/artifact/AbC123 (Version 2, version id 2)")}]}}'
} >> "$TXA"
run_archive
grep -q 'Test Page v2' "$ADIR/page.html" && [ "$(git -C "$ARC" rev-list --count HEAD)" = 2 ] \
    && [ "$(ls -d "$ARC"/scratch/page-* | wc -l | tr -d ' ')" = 1 ] \
    && ok "a republish updates the same folder as a new commit" \
    || bad "a republish did not update the archived page in place"
# The push debounce (decision 34): that republish came seconds after the first push,
# so its commit waits for a later one.
PUSHED_FIRST=$(git -C "$ARC" rev-parse HEAD~1)
sleep 2
[ "$(remote_head)" = "$PUSHED_FIRST" ] \
    && ok "a second push inside the debounce window is held back" \
    || bad "a second push went up inside the debounce window" "remote: $(remote_head)"
# The push lock: with the debounce out of the way, a push already running (its lock
# fresh) is not joined by a second one.
mkdir -p "$TMP/status/locks/artifact-push"
printf '%(%s)T\n' -1 > "$TMP/status/locks/artifact-push/born"
printf '<html><head><title>Test Page v3</title></head></html>\n' > "$SCR/page.html"
publish_turn tu4 3
ARC_PUSH_EVERY=0 run_archive
sleep 2
[ "$(git -C "$ARC" rev-list --count HEAD)" = 3 ] && [ "$(remote_head)" = "$PUSHED_FIRST" ] \
    && ok "a push is not started while another holds the push lock" \
    || bad "a push started while another held the push lock" "commits: $(git -C "$ARC" rev-list --count HEAD), remote: $(remote_head)"
rm -rf "$TMP/status/locks/artifact-push"
printf '<html><head><title>Test Page v4</title></head></html>\n' > "$SCR/page.html"
publish_turn tu5 4
ARC_PUSH_EVERY=0 run_archive
remote_settles "$(git -C "$ARC" rev-parse HEAD)" \
    && ok "once the window has passed, the next push carries every commit held back" \
    || bad "a push after the window did not carry the commits held back" "remote: $(remote_head)"
# SessionEnd (decision 35): the same script, registered a second time. A publish no
# Stop saw (the session was closed before its reply ended) is archived, and pushed at
# once though the last push was seconds ago.
"$REAL_JQ" -e '[.hooks.SessionEnd[]?.hooks[]?.command] | any(test("artifacts/claude-artifact-archive\\.sh"))' \
    "$REPO/claude/settings.json" >/dev/null 2>&1 \
    && ok "settings.json runs the archive at SessionEnd as well as at Stop" \
    || bad "the archive is not registered on SessionEnd"
ARC_END=$("$REAL_JQ" -cn --arg t "$TXA" --arg c "$SCR" '{session_id:"sid-arc", transcript_path:$t, cwd:$c, hook_event_name:"SessionEnd", reason:"clear"}')
printf '<html><head><title>Test Page v5</title></head></html>\n' > "$SCR/page.html"
publish_turn tu6 5
ARC_SEND="$ARC_END" run_archive
grep -q 'Test Page v5' "$ADIR/page.html" && [ "$(git -C "$ARC" rev-list --count HEAD)" = 5 ] \
    && ok "SessionEnd archives a publish that no Stop saw" \
    || bad "SessionEnd did not archive the publish the last Stop missed" "commits: $(git -C "$ARC" rev-list --count HEAD)"
remote_settles "$(git -C "$ARC" rev-parse HEAD)" \
    && ok "SessionEnd pushes without waiting out the debounce" \
    || bad "SessionEnd's push waited for the debounce" "remote: $(remote_head)"
# A commit the debounce held back goes up at SessionEnd though nothing new was
# published since.
printf '<html><head><title>Test Page v6</title></head></html>\n' > "$SCR/page.html"
publish_turn tu7 6
run_archive
sleep 2
held=$(git -C "$ARC" rev-parse HEAD)
if [ "$(remote_head)" != "$held" ]; then
    ARC_SEND="$ARC_END" run_archive
    remote_settles "$held" \
        && ok "SessionEnd pushes a commit held back, with nothing new to archive" \
        || bad "SessionEnd with nothing new left a held-back commit unpushed" "remote: $(remote_head)"
else
    bad "the debounce did not hold back the commit this check needs" "remote: $(remote_head)"
fi
# Offline pages (decision 36). A page loads one library from a CDN on the list (once
# by tag, once by module import), one from a CDN whose download fails, and one from
# a host that is not a CDN.
JSD='https://cdn.jsdelivr.net/npm/fake@1/fake.min.js'
UPK='https://unpkg.com/thing@2/thing.css?v=1'
cat > "$SCR/cdn.html" <<HTML
<!doctype html>
<html lang="en"><head><title>CDN Page</title>
<script src="$JSD"></script>
<link rel="stylesheet" href="$UPK">
<script src="https://example.com/track.js"></script>
<script type="module">import x from "$JSD";</script>
</head><body></body></html>
HTML
cp "$SCR/cdn.html" "$TMP/cdn.published"
publish_turn tu8 1 "$SCR/cdn.html" XyZ789
rm -f "$CURL_LOG"
run_archive
CDIR="$ARC/scratch/cdn-XyZ789"
[ "$(grep -c '"./vendor/cdn.jsdelivr.net/npm/fake@1/fake.min.js"' "$CDIR/cdn.html" 2>/dev/null)" = 2 ] \
    && ! grep -qF "$JSD" "$CDIR/cdn.html" \
    && grep -qF "/* $JSD */" "$CDIR/vendor/cdn.jsdelivr.net/npm/fake@1/fake.min.js" 2>/dev/null \
    && ok "a CDN library the page loads is stored beside it, and the page points at the copy" \
    || bad "the CDN library was not stored beside the page, or the page still names the CDN" "$(grep -o 'src="[^"]*"' "$CDIR/cdn.html" 2>/dev/null | tr '\n' ' ')"
grep -qF 'src="https://example.com/track.js"' "$CDIR/cdn.html" && ! grep -q example.com "$CURL_LOG" 2>/dev/null \
    && ok "a URL off the CDN list is left alone and never fetched" \
    || bad "a URL off the CDN list was fetched or rewritten" "$(cat "$CURL_LOG" 2>/dev/null | tr '\n' ' ')"
grep -qF "href=\"$UPK\"" "$CDIR/cdn.html" && [ ! -e "$CDIR/vendor/unpkg.com" ] \
    && ok "a library that fails to download leaves the page's link as it was" \
    || bad "a failed download changed the page or left a file behind"
# The policy's content only: the tag's own name, http-equiv, says "http".
csp=$(perl -0ne 'print $1 if m{<head><meta http-equiv="Content-Security-Policy" content="([^"]*)">}' "$CDIR/cdn.html")
case "$csp" in
    # First: with 'self' in it the next pattern misses too, and this is the real fault.
    *"'self'"*) bad "the archived page's policy names 'self', which Safari matches to every origin on a file: page" "$csp" ;;
    *"default-src file: data: blob:"*"form-action 'none'"*)
        case "$csp" in *http*) bad "the archived page's policy allows a network source" "$csp" ;;
                       *) ok "the archived page opens its <head> with a policy that allows no network source" ;; esac ;;
    *) bad "the archived page carries no policy blocking outside requests" "$(head -c 300 "$CDIR/cdn.html")" ;;
esac
cmp -s "$SCR/cdn.html" "$TMP/cdn.published" \
    && ok "the published file itself is left as it was" \
    || bad "the archive changed the published file"
# A republish fetches only what is not stored yet: the library that failed, again.
ino() { perl -e 'print((stat shift)[1])' "$1"; }
ino_before=$(ino "$CDIR/cdn.html")
publish_turn tu9 2 "$SCR/cdn.html" XyZ789
rm -f "$CURL_LOG"
run_archive
# Decision 37: the viewer reloads an open page when its folder sees a rename, and
# misses a write in place, so the republished copy must be a new file renamed over
# the old one.
[ -n "$ino_before" ] && [ "$(ino "$CDIR/cdn.html")" != "$ino_before" ] && grep -q 'CDN Page' "$CDIR/cdn.html" \
    && ! ls -a "$CDIR" | grep -q '\.tmp-' \
    && ok "a republished page replaces the archived copy by rename, which the viewer reloads on" \
    || bad "a republish wrote the archived page in place, which the viewer misses" "inode $ino_before -> $(ino "$CDIR/cdn.html")"
[ "$(grep -c . "$CURL_LOG" 2>/dev/null)" = 1 ] && grep -qF "$UPK" "$CURL_LOG" \
    && ok "a library already stored is not fetched again" \
    || bad "a stored library was fetched again" "$(cat "$CURL_LOG" 2>/dev/null | tr '\n' ' ')"

printf '\n----------------------------------------\n'
printf '%d passed, %d failed\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
