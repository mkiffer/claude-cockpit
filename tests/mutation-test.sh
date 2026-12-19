#!/opt/homebrew/bin/bash
# Every mutation in tests/BROKEN-ON-PURPOSE.md that can be kept, kept as one that RUNS.
# That file is the prose record and stays the reasoning; this is the part that can be
# re-run after a change moves the code a check was written against.
#
#   bash tests/mutation-test.sh            every mutation below
#   bash tests/mutation-test.sh NAME...    just those
#   bash tests/mutation-test.sh --list     names, suites, what each expects
#
# Nothing here touches the live system. The repo is the machine -- ~/.claude/hooks is a
# symlink into it -- so a mutation made in place would be a broken cockpit for as long
# as the suite ran. Each mutation is made in a SCRATCH COPY of the working tree and the
# suite is run from inside that copy; every suite finds its subject through its own
# `cd "$(dirname "$0")/.."`, so a copy tests itself.
#
# A mutation scores only when all four hold, one per way a check turns out inert
# (CLAUDE.md, "A check that cannot fail is worse than none"):
#
#   the anchor is found exactly once   otherwise INERT: the mutation did not apply
#   the file differs afterwards        otherwise INERT: it applied and changed nothing
#   the suite passes UNMUTATED first   otherwise BASELINE: a red suite kills everything
#   the expected text is on a FAIL line  otherwise WRONG: it failed, but not for this.
#                                        The text alone is not enough: a check's ok
#                                        message can carry the same words.
#
# Adding one: `mut <name> <suite> <file> <old> <new> <expected>`. <old> must occur once
# in <file>; to delete a line, include its newline in <old> with $'...\n'. Add the row
# to BROKEN-ON-PURPOSE.md too, and run it once against the fix to see it killed.

set -u
cd "$(dirname "$0")/.." || exit 1
REPO=$(pwd)
BASH5=/opt/homebrew/bin/bash
PY=/usr/bin/python3
TO=gtimeout
SUITE_TIMEOUT=900

M_NAME=(); M_SUITE=(); M_FILE=(); M_OLD=(); M_NEW=(); M_WANT=()
mut() { M_NAME+=("$1"); M_SUITE+=("$2"); M_FILE+=("$3"); M_OLD+=("$4"); M_NEW+=("$5"); M_WANT+=("$6"); }

# --- the mutations -----------------------------------------------------------------
# claude_lock has no check yet; its mutation belongs here when it gets one.

# The broken form is spelled with the ellipsis as bytes: written out literally it IS
# the defect, and preflight's glyph lint flags this file -- correctly -- for holding it.
mut fleet-clip hooks-test.sh claude/hooks/sessions/claude-fleet-bar.sh \
    'CLIPPED="${CLIPPED}…"' 'CLIPPED="$CLIPPED'$'\xe2\x80\xa6''"' \
    'two long names: renderer exited'
mut hook-stdout hooks-test.sh claude/hooks/sessions/claude-fleet-bar.sh \
    $'mv -f "$bar_file.tmp-$$" "$bar_file"\n' $'mv -f "$bar_file.tmp-$$" "$bar_file"\nprintf \'%s\' "$markup"\n' \
    "a hook's stdout goes into the conversation"
# The check's own guard: a jq path that finds nothing must not read as "silent".
mut hook-stdout-ran hooks-test.sh tests/hooks-test.sh \
    "'.hooks[\$e][]?.hooks[]?.command'" "'.hook[\$e][]?.hooks[]?.command'" \
    'the check below is inert'
mut fleet-retract statusline-notify-label-test.sh claude/hooks/sessions/claude-fleet-bar.sh \
    '"$CLAUDE_MARKERS/notify-$sid"-* 2>/dev/null' '2>/dev/null' \
    'retraction failed'
mut status-sweep statusline-notify-label-test.sh claude/hooks/sessions/claude-record-state.sh \
    'idle|running) rm -f "$notify" "$notify"-* "$viewed"' 'idle|running) rm -f "$notify" "$viewed"' \
    'markers survived a running state'
mut panes-role hooks-test.sh claude/hooks/sessions/claude-live-instances.sh \
    $'    [ -n "$role" ] && continue' $'    :' \
    'an editor view was counted as an instance'
mut panes-shell hooks-test.sh claude/hooks/sessions/claude-live-instances.sh \
    'case "$cmd" in claude|node) ;;' 'case "$cmd" in claude|node|zsh) ;;' \
    'a shell was counted as an instance'
# 2026-11-06: the profile command opens a new session on the dashboard.
mut window-dashboard pickers-test.sh iterm/cockpit-window.sh \
    '-n main "${BASH_SOURCE[0]}" --dashboard' '-n main' \
    'did not open on the dashboard'
mut window-leak pickers-test.sh iterm/cockpit-window.sh \
    'exec "$TMUX_BIN" new -A -s claude -n main' 'exec "$TMUX_BIN" new -A -s claude -e CLAUDE_LAUNCHER_STARTUP=1 -n main' \
    "the dashboard's mode leaked"
mut window-login pickers-test.sh iterm/cockpit-window.sh \
    $'claude-launcher.sh"\n    exec -l ' $'claude-launcher.sh"\n    exec ' \
    'did not leave a login shell'
mut window-attach pickers-test.sh iterm/cockpit-window.sh \
    'exec "$TMUX_BIN" new -A -s claude -n main' 'exec "$TMUX_BIN" new -s claude -n main' \
    'reopening did not attach'
mut window-catch pickers-test.sh iterm/cockpit-window.sh \
    $'claude-launcher.sh"\n    exec -l "${SHELL:-/bin/zsh}"' $'claude-launcher.sh"\n    exit 1' \
    'took the session with it'
mut launcher-exit pickers-test.sh claude/hooks/pickers/claude-launcher.sh \
    $'        exit 0\n    fi\n\n    kind="${sel%%' \
    $'        [ "$dashboard" = "1" ] && exec -l "$SHELL"\n        exit 0\n    fi\n\n    kind="${sel%%' \
    'typing exit at the'
mut launcher-owner pickers-test.sh claude/hooks/pickers/claude-launcher.sh \
    $'        [ -z "$owner" ] || continue\n' '' \
    'a worktree offered a NEW row'
mut launcher-close pickers-test.sh claude/hooks/pickers/claude-launcher.sh \
    $'        --bind "$(ct_fzf_close_bind alt-s)" \\\n' '' \
    'has no alt-s close binding'
mut switcher-reload pickers-test.sh claude/hooks/pickers/claude-switcher.sh \
    $'        --bind "start:reload($rows_cmd --switcher)" \\\n' '' \
    "the switcher's two-phase draw is broken"
mut menu-note-missing pickers-test.sh tmux/tmux.conf \
    'bind -N "NAVIGATION: focus the pane above" -n M-k' 'bind -n M-k' \
    'a root-table binding has no GROUP: note'
mut menu-prefix-table pickers-test.sh claude/hooks/pickers/claude-menu.sh \
    "list-keys -N -P 'P: ' -T prefix" "list-keys -N -P 'Q: ' -T prefix" \
    'tmux.conf notes'
mut menu-replay pickers-test.sh claude/hooks/pickers/claude-menu.sh \
    "send-keys -K -c '\$client'" "send-keys -t '\$client'" \
    "did not zoom the window"
mut menu-quote pickers-test.sh claude/hooks/pickers/claude-menu.sh \
    $'        *)     printf "\'%s\'" "$1" ;;' $'        *)     printf \'%s\' "$1" ;;' \
    'left focus on'
mut preview-seal review-test.sh claude/hooks/review/claude-diff-preview.sh \
    $'        [ "${_dp_lines[-1]}" = "$_dp_sent" ] || continue\n' '' \
    'an unsealed file was served as a complete render'

# The desktop's rows live in the mac-desktop-dotfiles repo's own mutation-test.sh.

# The tracked settings.json carries no autoMode key (preflight 7). The copy has no
# .git, so fresh_copy puts HEAD's settings.json in it and the check reads that file:
# this row is a commit that brought the key in.
mut settings-automode preflight.sh claude/settings.json \
    $'  "autoUpdatesChannel": "latest",\n' $'  "autoUpdatesChannel": "latest",\n  "autoMode": { "environment": [] },\n' \
    'has an autoMode key'

# Preflight 7's hook-command rule (2026-12-18): brew bash, or the promoted cockpit
# binary. The first row is the old check's job; the other two break the rule itself,
# which its own cases see before settings.json carries a cockpit entry.
mut hook-bare-bash preflight.sh claude/settings.json \
    '"/opt/homebrew/bin/bash ~/.claude/hooks/sessions/claude-heartbeat.sh"' '"bash ~/.claude/hooks/sessions/claude-heartbeat.sh"' \
    'start with neither'
mut hook-rule-cockpit preflight.sh tests/preflight.sh \
    $'            "~/.claude/bin/cockpit "*) return 0 ;;\n' '' \
    'does not accept the promoted cockpit binary'
mut hook-rule-target preflight.sh tests/preflight.sh \
    '"~/.claude/bin/cockpit "*) return 0 ;;' '*"/cockpit "*) return 0 ;;' \
    "accepts '~/projects/claude-cockpit/cockpit/target"

# The notifier's banner, since it became iTerm2's OSC 9 (2026-09-27).
mut notify-sanitize statusline-notify-label-test.sh claude/hooks/sessions/claude-notify.sh \
    $'text="${text//[![:print:]]/?}"\n' '' \
    'a control character in the repo name reached the tty'
mut notify-client statusline-notify-label-test.sh claude/hooks/sessions/claude-notify.sh \
    '[ "$act" -gt "$best" ] &&' '[ -z "$tty" ] &&' \
    'the banner went to the wrong client'
mut notify-sound statusline-notify-label-test.sh claude/hooks/sessions/claude-notify.sh \
    'sound=/System/Library/Sounds/Ping.aiff ;;' 'sound="" ;;' \
    'no sound on permission'
mut notify-silent statusline-notify-label-test.sh claude/hooks/sessions/claude-notify.sh \
    'finished";         sound="" ;;' 'finished";         sound=/System/Library/Sounds/Ping.aiff ;;' \
    'a finished turn should not make a sound'

# The editors, one per window (decision 30, docs/decisions.md). Every row reads the stub's argv
# log or a live nvim, never a script's text.
mut route-window editor-test.sh claude/hooks/editor/claude-editor-open.sh \
    '[ "${entry% *}" = "$origin_window" ] && { editor_pane="${entry#* }"; break; }' '{ editor_pane="${entry#* }"; break; }' \
    'the open went to another window'
mut route-review review-test.sh claude/hooks/editor/claude-editor-open.sh \
    '[ "${entry% *}" = "$origin_window" ] && { editor_pane="${entry#* }"; break; }' '{ editor_pane="${entry#* }"; break; }' \
    "the nasty repo's Enter did not build its own editor"
mut open-role editor-test.sh claude/hooks/editor/claude-editor-open.sh \
    'ctmux set -p -t "$new_pane" @claude-role editor \; set -p -t "$new_pane" @claude-edit-origin "$origin"' ':' \
    'the new pane was not tagged by claude-open'
mut open-width editor-test.sh claude/hooks/editor/claude-editor-open.sh \
    '-t "$origin" -l "$DIV_ED_COLS"' '-t "$origin"' \
    'no editor was split off the origin at 79 columns'
mut open-fallback editor-test.sh claude/hooks/editor/claude-editor-open.sh \
    $'    [ -n "$new_pane" ] || new_pane=$(ctmux split-window -h -t "$origin" \\\n' $'    [ -n "$new_pane" ] || new_pane=$(: \\\n' \
    'a refused width left the window with no editor'
mut open-bare editor-test.sh claude/hooks/editor/claude-editor-open.sh \
    $'    [ ${#files[@]} -gt 0 ] || [ -n "$note" ] || return 0\n' '' \
    'a bare focus spent a process'
mut open-self editor-test.sh claude/hooks/editor/claude-editor-open.sh \
    '[ "$origin" != "$editor_pane" ] && ctmux set -p' 'ctmux set -p' \
    'the editor was recorded as its own way back'
mut open-client editor-test.sh claude/hooks/editor/claude-editor-open.sh \
    $'    [ -n "$(ctmux list-clients -F \'#{client_tty}\')" ] || return 0\n' '' \
    'an editor was built or focused with no client attached'
mut toggle-window editor-test.sh claude/hooks/editor/claude-editor-toggle.sh \
    'if [ -n "$origin" ] && [ "$(ctmux display -p -t "$origin" '"'"'#{window_id}'"'"')" = "$RESOLVED_WINDOW" ]; then' 'if [ -n "$origin" ]; then' \
    'Alt e followed an origin into another window'
mut toggle-fallback editor-test.sh claude/hooks/editor/claude-editor-toggle.sh \
    '[ -n "$p" ] && [ -z "$r" ] && { ctmux select-pane -t "$p"; exit 0; }' ':' \
    'a vanished origin left the keyboard in the editor'
mut div-perwindow editor-test.sh claude/hooks/editor/claude-divider.sh \
    'div_editor_cols "$pct" "${entry#* }"' 'div_editor_cols "$pct" "$width"' \
    'the editors were not resized as one call to 69 and 65'
mut div-onecall editor-test.sh claude/hooks/editor/claude-divider.sh \
    $'        [ ${#cmds[@]} -gt 0 ] && cmds+=(\';\')\n' '' \
    'the editors were not resized as one call to 69 and 65'
mut div-noeditor editor-test.sh claude/hooks/editor/claude-divider.sh \
    $'    [ ${#editors[@]} -gt 0 ] || return 0\n' '' \
    'with no editor to show it'
mut div-narrow editor-test.sh claude/hooks/editor/claude-divider.sh \
    'min_left="$CLAUDE_DIV_MIN_LEFT_NARROW"' 'min_left="$CLAUDE_DIV_MIN_LEFT"' \
    'the keys are pinned'
mut div-limit-msg editor-test.sh claude/hooks/editor/claude-divider.sh \
    'ctmux display-message "centre line at its limit' ': "centre line at its limit' \
    'a press at the limit was silent'
mut edit-headless editor-test.sh claude/hooks/editor/claude-editor-pane.sh \
    '"$NVIM" --listen "$sock"' '"$NVIM" --headless --listen "$sock"' \
    'the editor was not started as --listen'
mut edit-setup editor-test.sh claude/hooks/editor/claude-editor-pane.sh \
    '--cmd "$PRELOAD" --cmd "$SETUP"' '--cmd "$PRELOAD"' \
    'setup() is not called with --cmd'
mut edit-dir editor-test.sh claude/hooks/editor/claude-editor-pane.sh \
    $'[ ${#files[@]} -eq 0 ] && files=(.)\n' '' \
    'with no files the editor was not pointed at'
mut edit-sockopt editor-test.sh claude/hooks/editor/claude-editor-pane.sh \
    $'[ -n "$pane" ] && ctmux set -p -t "$pane" @claude-edit-sock "$sock"\n' '' \
    '@claude-edit-sock was not set'
mut edit-sockname editor-test.sh claude/hooks/editor/claude-editor-pane.sh \
    'sock="$CLAUDE_STATUS_DIR/edit-$server_pid-${pane#%}.sock"' 'sock="$CLAUDE_STATUS_DIR/edit-${pane#%}.sock"' \
    'the editor did not bind edit-777-4.sock'
mut edit-stale editor-test.sh claude/hooks/editor/claude-editor-pane.sh \
    $'        rm -f "$sock" 2>/dev/null\n' '' \
    'with the corpse cleared'
mut edit-live editor-test.sh claude/hooks/editor/claude-editor-pane.sh \
    'sock="${sock%.sock}-$$.sock"' ':' \
    'the live socket was not stepped around'
mut lua-autoread editor-test.sh nvim/lua/claude/init.lua \
    'pcall(vim.cmd.checktime)' 'local _ = 0' \
    'after FocusGained'
mut no-switch-hook preflight.sh tmux/tmux.conf \
    $'bind -N "TOGGLES: centre line left (the editor gains, Claude gives)" -n \'M-,\' run-shell -b "~/.claude/hooks/editor/claude-divider.sh left \'#{window_width}\'"\n' \
    $'bind -N "TOGGLES: centre line left (the editor gains, Claude gives)" -n \'M-,\' run-shell -b "~/.claude/hooks/editor/claude-divider.sh left \'#{window_width}\'"\nset-hook -g session-window-changed "run-shell -b true"\n' \
    'a window switch runs something'
# The fleet bar sources its palette instead of copying it (preflight 4), and the one
# jq module compiles (preflight 2).
mut fleet-hex preflight.sh claude/hooks/sessions/claude-fleet-bar.sh \
    $'bar_file="$CLAUDE_STATUS_DIR/.rendered"\n' $'bar_file="$CLAUDE_STATUS_DIR/.rendered"\nC_RUN=\'#6f9ef2\'\n' \
    'literal hexes; use the CT_ names'
# The TUI theme's palette keys are palette hexes (preflight 4). bashBorder was skipped
# as a wallpaper colour until the Catppuccin switch (2026-12-15) made it CT_PINK.
mut tui-hex preflight.sh claude/themes/catppuccin-mocha.json \
    '"bashBorder": "#F5C2E7"' '"bashBorder": "#EC7F9C"' \
    'TUI key bashBorder = #EC7F9C is not in claude-theme.sh'
mut jq-compile preflight.sh claude/hooks/lib/claude-prompt-title.jq \
    'def prompt_title:' 'def prompt_title' \
    'does not compile'
# The one session-state reader (2026-11-29, replacing five copies of the loop).
mut state-skip hooks-test.sh claude/hooks/lib/claude-lib.sh \
    $'    case "$PARSED_SID" in .*|*.tmp-*) return 1 ;; esac\n' '' \
    'the state reader returned'
mut state-newest hooks-test.sh claude/hooks/lib/claude-lib.sh \
    '[ "$PARSED_TIME" -gt "${SESSION_TIME[$PARSED_PANE]}" ]' '[ "$PARSED_TIME" -lt "${SESSION_TIME[$PARSED_PANE]}" ]' \
    'the state reader returned'
mut lib-ghcup-path hooks-test.sh claude/hooks/lib/claude-lib.sh \
    'for _d in "$HOME/.ghcup/bin" "$HOME/.cabal/bin"; do' 'for _d in; do' \
    'left a bare PATH without'
# Decision 44 and the bugs the golden fixtures found (2026-12-17).
mut se-asks-nothing hooks-test.sh claude/hooks/sessions/claude-fleet-bar.sh \
    $'    live_instances=$("$CLAUDE_TIMEOUT" 1 ' $'    live_instances=""; : $("$CLAUDE_TIMEOUT" 1 ' \
    'drew the bar without the other sessions'
mut se-ending-pane hooks-test.sh claude/hooks/sessions/claude-fleet-bar.sh \
    $'[ "${l%%$\'\\t\'*}" != "$TMUX_PANE" ] && ' '' \
    'drew the pane whose session is ending'
mut rs-sid-shift hooks-test.sh claude/hooks/sessions/claude-record-state.sh \
    $'*$\'\\t\'*) sid="${row%%$\'\\t\'*}"; cwd="${row#*$\'\\t\'}" ;;' $'*$\'\\t\'*) IFS=$\'\\t\' read -r sid cwd <<< "$row" ;;' \
    'the cwd moved into the session id'
mut rs-sid-path hooks-test.sh claude/hooks/sessions/claude-record-state.sh \
    $'\'\'|.|..|*[!A-Za-z0-9._-]*) sid="unknown" ;;' $'\'\') sid="unknown" ;;' \
    'was used as a path'
mut li-empty-name hooks-test.sh claude/hooks/sessions/claude-live-instances.sh \
    $'    line+="$TAB"     # a closing TAB' $'    IFS=$\'\\t\' read -r pane cmd wname ppath role <<< "$line"; line="$pane$TAB$cmd$TAB$wname$TAB$ppath$TAB$role$TAB"     # a closing TAB' \
    'shifted the instance list' 
# Live-DOM HTML & SVG artifacts (Alt v / Alt V).
mut artifact-tab-guard artifacts-test.sh claude/hooks/artifacts/claude-artifact-list.sh \
    $'                body="${body#|}"\n' '' \
    'leading tab was stripped from extracted block'
mut artifact-user-turn artifacts-test.sh claude/hooks/lib/claude-artifacts.jq \
    'select(.type == "assistant")' 'select(.type != "none")' \
    'transcript rows wrong'
mut artifact-stamp-cache artifacts-test.sh claude/hooks/artifacts/claude-artifact-list.sh \
    '[ "$stamp" != "$want_stamp" ]' 'true' \
    'transcript cache missed'
mut artifact-sunpath artifacts-test.sh claude/hooks/artifacts/claude-artifact-open.sh \
    'if [ "${#sock}" -gt 103 ]; then' 'if [ "${#sock}" -gt 250 ]; then' \
    'overlong socket path (>103 bytes) was accepted'
mut artifact-role-step artifacts-test.sh claude/hooks/artifacts/claude-artifact-list.sh \
    'if [ -n "$role" ] && [ -n "$RESOLVED_WINDOW" ]; then' 'if false; then' \
    'popup did not step off the editor pane onto %3'
mut artifact-single-open artifacts-test.sh claude/hooks/artifacts/claude-artifact-toggle.sh \
    'if [ "${#own[@]}" -eq 1 ]; then' 'if [ "${#own[@]}" -eq 999 ]; then' \
    'single-artifact toggle did not go straight to open'
# Alt v's archive group and the picker sized to its rows (decision 42).
mut archive-group-source artifacts-test.sh claude/hooks/artifacts/claude-artifact-list.sh \
    '[ -d "$archive_dir" ] && _al_archive_rows "$archive_dir"' '[ -d "$archive_dir" ]' \
    'archive rows wrong'
mut archive-group-order artifacts-test.sh claude/hooks/artifacts/claude-artifact-list.sh \
    '[[ ${item%%$tab*} > ${sorted[i-1]%%$tab*} ]] || break' 'break' \
    'archive rows wrong'
mut archive-group-older artifacts-test.sh claude/hooks/artifacts/claude-artifact-list.sh \
    'title="$title (older copy)"' 'title="$title"' \
    'archive rows wrong'
mut archive-group-dedupe artifacts-test.sh claude/hooks/artifacts/claude-artifact-list.sh \
    $'        [ -f "$path" ] || continue\n        [ -n "${seen[$path]+set}" ] && continue\n' \
    $'        [ -f "$path" ] || continue\n' \
    "this session's page is missing, untitled or listed twice"
mut archive-group-cap artifacts-test.sh claude/hooks/artifacts/claude-artifact-list.sh \
    '[ "$n" -lt "$CLAUDE_ARTIFACT_ARCHIVE_MAX" ] || break' ':' \
    'the archive cap did not hold'
mut archive-toggle-count artifacts-test.sh claude/hooks/artifacts/claude-artifact-toggle.sh \
    "[[ \$row == archive\$'\\t'* ]] || own+=(\"\$row\")" 'own+=("$row")' \
    'archived pages sent Alt v to the picker'
mut artifact-popup-height artifacts-test.sh claude/hooks/artifacts/claude-artifact-popup.sh \
    'h=$(( count + 5 ))' 'h=$(( count + 4 ))' \
    'popup geometry wrong'
mut artifact-popup-bottom artifacts-test.sh claude/hooks/artifacts/claude-artifact-popup.sh \
    'y=$(( top + h ))' 'y=$top' \
    'popup geometry wrong'
mut artifact-popup-width artifacts-test.sh claude/hooks/artifacts/claude-artifact-popup.sh \
    'w=$(( widest + 7 ))' 'w=$pw' \
    'popup geometry wrong'
# The viewer runs offline and refuses EVAL unless started for a test (decision 31).
mut artifact-offline-rules artifacts-test.sh webview/claude-webview.swift \
    'self.webView.configuration.userContentController.add(list)' '_ = list' \
    'page reached the network past the offline rules'
mut artifact-offline-file artifacts-test.sh webview/claude-webview.swift \
    $'     {"trigger":{"url-filter":"^file:"},"action":{"type":"ignore-previous-rules"}},\n' '' \
    'a relative file: asset did not load under the offline rules'
mut artifact-eval-gate artifacts-test.sh webview/claude-webview.swift \
    'guard config.allowEval else {' 'guard true else {' \
    'EVAL ran on a viewer started without --allow-eval'
# The float sits over the terminal window, docked to a half or centred (decision 32).
mut artifact-place-left artifacts-test.sh webview/claude-webview.swift \
    'return NSRect(x: anchor.minX, y: anchor.minY,' 'return NSRect(x: anchor.minX + 40, y: anchor.minY,' \
    'PLACE left did not dock over the left half'
mut artifact-place-right artifacts-test.sh webview/claude-webview.swift \
    'return NSRect(x: anchor.maxX - w, y: anchor.minY,' 'return NSRect(x: anchor.minX, y: anchor.minY,' \
    'PLACE right did not dock over the right half'
mut artifact-place-centre artifacts-test.sh webview/claude-webview.swift \
    'let w = floor(anchor.width * 0.8), h = floor(anchor.height * 0.8)' 'let w = anchor.width, h = anchor.height' \
    'PLACE centre did not float inside the terminal window'
mut artifact-place-refuse artifacts-test.sh webview/claude-webview.swift \
    'let p = Placement(rawValue: parts[1]) else {' 'let p = Placement(rawValue: parts[1]) ?? Optional(Placement.centre) else {' \
    "PLACE accepted 'middle'"
mut artifact-place-next artifacts-test.sh webview/claude-webview.swift \
    '        case .right:  return .centre' '        case .right:  return .right' \
    'PLACE next did not go round centred, left, right'
mut artifact-idle-exit artifacts-test.sh webview/claude-webview.swift \
    'if Date().timeIntervalSince(self.lastCommand) > limit {' 'if Date().timeIntervalSince(self.lastCommand) > limit * 1000 {' \
    'a hidden viewer was still running 6s after its 2s idle exit'
# Every published page is archived, committed and pushed by the Stop hook (decision 33).
mut archive-result-gate artifacts-test.sh claude/hooks/artifacts/claude-artifact-archive.sh \
    '    | select($m != null)' '    | select(true)' \
    'a publish the tool refused was archived'
mut archive-files-map artifacts-test.sh claude/hooks/artifacts/claude-artifact-archive.sh \
    '["F", $m.aid, .key, $src]' '["X", $m.aid, .key, $src]' \
    'the published page or its file was not archived'
mut archive-push artifacts-test.sh claude/hooks/artifacts/claude-artifact-archive.sh \
    'push -q origin HEAD' 'push -q --dry-run origin HEAD' \
    'the archive commit never reached the remote'
mut archive-offset artifacts-test.sh claude/hooks/artifacts/claude-artifact-archive.sh \
    'seek($f, $off, 0);' 'seek($f, 0, 0);' \
    'the archive re-read a transcript it had already read'
mut archive-list-source artifacts-test.sh claude/hooks/artifacts/claude-artifact-list.sh \
    'done < "$CLAUDE_STATUS_DIR/artifacts/$psid/.published"' 'done < /dev/null' \
    "the archived page is not in Alt v's list"
mut archive-same-folder artifacts-test.sh claude/hooks/artifacts/claude-artifact-archive.sh \
    'dest="$ARCHIVE/$project/$name-$aid"' 'dest="$ARCHIVE/$project/$name-$aid-$RANDOM"' \
    'a republish did not update the archived page in place'
# The push is locked and debounced (decision 34).
mut archive-push-debounce artifacts-test.sh claude/hooks/artifacts/claude-artifact-archive.sh \
    '[ "$(( now - tried ))" -ge "$PUSH_EVERY" ]' 'true' \
    'a second push went up inside the debounce window'
mut archive-push-lock artifacts-test.sh claude/hooks/artifacts/claude-artifact-archive.sh \
    'claude_lock "$CLAUDE_LOCKS_DIR/artifact-push" 90 || exit 0' ': || exit 0' \
    'a push started while another held the push lock'
# The archive runs again at SessionEnd and pushes without the debounce (decision 35).
mut archive-session-end-registered artifacts-test.sh claude/settings.json \
    $'--session-end"\n          },\n          {\n            "type": "command",\n            "command": "/opt/homebrew/bin/bash ~/.claude/hooks/artifacts/claude-artifact-archive.sh"' '--session-end"' \
    'the archive is not registered on SessionEnd'
mut archive-session-end-push artifacts-test.sh claude/hooks/artifacts/claude-artifact-archive.sh \
    'if [ "$event" = SessionEnd ]; then archive_push now; else' 'if [ "$event" = SessionEnd ]; then archive_push; else' \
    "SessionEnd's push waited for the debounce"
mut archive-session-end-idle artifacts-test.sh claude/hooks/artifacts/claude-artifact-archive.sh \
    'session_push() { [ "$event" = SessionEnd ] && archive_push now; exit 0; }' 'session_push() { exit 0; }' \
    'SessionEnd with nothing new left a held-back commit unpushed'
# Archived pages carry their CDN libraries and a policy that blocks the network (36).
mut archive-vendor-rewrite artifacts-test.sh claude/hooks/artifacts/claude-artifact-archive.sh \
    '$d =~ s{(?<=["\x27])$q(?=["\x27])}{./vendor/$to{$u}}g;' '1;' \
    'the CDN library was not stored beside the page, or the page still names the CDN'
mut archive-vendor-hosts artifacts-test.sh claude/hooks/artifacts/claude-artifact-archive.sh \
    "export CLAUDE_CDN_HOSTS='cdn\.jsdelivr\.net|cdnjs\.cloudflare\.com|unpkg\.com'" "export CLAUDE_CDN_HOSTS='cdn\.jsdelivr\.net|cdnjs\.cloudflare\.com|unpkg\.com|example\.com'" \
    'a URL off the CDN list was fetched or rewritten'
mut archive-vendor-exitcode artifacts-test.sh claude/hooks/artifacts/claude-artifact-archive.sh \
    '[ "$code" = 0 ] && [ -s "$file" ]' '[ -s "$file" ]' \
    'a failed download changed the page or left a file behind'
mut archive-vendor-cache artifacts-test.sh claude/hooks/artifacts/claude-artifact-archive.sh \
    $'            [ -s "$VENDOR/$rel" ] && continue\n' '' \
    'a stored library was fetched again'
mut archive-csp-tag artifacts-test.sh claude/hooks/artifacts/claude-artifact-archive.sh \
    '$d =~ s{(<head\b[^>]*>)}{$1$tag}i or' '0 and' \
    'the archived page carries no policy blocking outside requests'
mut archive-csp-network artifacts-test.sh claude/hooks/artifacts/claude-artifact-archive.sh \
    "file: data: blob: 'unsafe-inline' 'unsafe-eval'; form-action" "file: data: blob: https: 'unsafe-inline' 'unsafe-eval'; form-action" \
    "the archived page's policy allows a network source"
mut archive-csp-self artifacts-test.sh claude/hooks/artifacts/claude-artifact-archive.sh \
    "CSP=\"default-src file: data:" "CSP=\"default-src 'self' file: data:" \
    "the archived page's policy names 'self'"
mut archive-published-untouched artifacts-test.sh claude/hooks/artifacts/claude-artifact-archive.sh \
    '    [[ $base == *.htm* ]] && archive_offline "$dest/.$base.tmp-$$"' '    [[ $base == *.htm* ]] && archive_offline "$src"' \
    'the archive changed the published file'
# A republish replaces the archived page by rename, which the viewer reloads on (37).
mut archive-rename artifacts-test.sh claude/hooks/artifacts/claude-artifact-archive.sh \
    '    mv -f "$dest/.$base.tmp-$$" "$dest/$base" 2>/dev/null || return 1' '    cat "$dest/.$base.tmp-$$" > "$dest/$base" 2>/dev/null || return 1' \
    'a republish wrote the archived page in place, which the viewer misses'
# Pages a subagent published, read from its own transcript in the same run (45).
mut archive-subagent-read artifacts-test.sh claude/hooks/artifacts/claude-artifact-archive.sh \
    '"$transcript" "$offset" "${sub_files[@]}")' '"$transcript" "$offset")' \
    'a page a subagent published was not archived'
mut archive-subagent-offset artifacts-test.sh claude/hooks/artifacts/claude-artifact-archive.sh \
    $'        printf \'%s\\n\' "$o" > "$sub_state/${sub_names[k]}"' $'        :' \
    'the archive re-read a subagent transcript it had already read'
mut archive-subagent-cap artifacts-test.sh claude/hooks/artifacts/claude-artifact-archive.sh \
    '|| $subs_read >= $max)' '|| 0)' \
    'the subagent cap did not hold'
# Pages published through the claude-artifacts MCP server are archived too (41).
mut archive-mcp-filter artifacts-test.sh claude/hooks/artifacts/claude-artifact-archive.sh \
    'q(claude-artifacts__publish_files"),' 'q(claude-artifacts__nothing"),' \
    'a publish_files page was not archived as published'
mut archive-mcp-filter-loose artifacts-test.sh claude/hooks/artifacts/claude-artifact-archive.sh \
    'q(claude-artifacts__publish_files"),' 'q(claude-artifacts__),' \
    'a turn with no MCP publish ran jq'
mut archive-mcp-leading-object artifacts-test.sh claude/hooks/artifacts/claude-artifact-archive.sh \
    'first(range(1; $parts | length)' 'first(range(1; 1)' \
    'a publish_version page was not archived'
mut archive-mcp-error-gate artifacts-test.sh claude/hooks/artifacts/claude-artifact-archive.sh \
    '      | select($r.failed | not)' '      | select(true)' \
    'an MCP publish marked is_error was archived'
mut archive-mcp-files artifacts-test.sh claude/hooks/artifacts/claude-artifact-archive.sh \
    '["F", $m.aid, .as, .path]' '["X", $m.aid, .as, .path]' \
    'a publish_files page was not archived as published'
mut archive-mcp-same-folder artifacts-test.sh claude/hooks/artifacts/claude-artifact-archive.sh \
    'for found in "$ARCHIVE"/*/*-"$aid"; do [ -d "$found" ] && dest="$found"; done' ':' \
    "an MCP republish did not land in the artifact's folder"
mut archive-mcp-content artifacts-test.sh claude/hooks/artifacts/claude-artifact-archive.sh \
    'call_content "$tid" "$keep/.page-$$" && new_page=' 'false && new_page=' \
    'a publish_version page was not archived'
mut archive-mcp-replay artifacts-test.sh claude/hooks/artifacts/claude-artifact-archive.sh \
    'join($e.new_text | if' 'join($e.old_text | if' \
    'an edit_version on the archived version was not replayed'
mut archive-mcp-pristine artifacts-test.sh claude/hooks/artifacts/claude-artifact-archive.sh \
    'mv -f "$new_page" "$keep/index.html" 2>/dev/null' 'rm -f "$new_page" 2>/dev/null' \
    'an edit_version on the archived version was not replayed'
mut archive-mcp-version-gate artifacts-test.sh claude/hooks/artifacts/claude-artifact-archive.sh \
    'if [ -z "$known" ] || [ "$known" != "$based_on" ]; then' 'if [ -z "$known" ]; then' \
    'an edit_version on an unseen version was replayed, or not recorded'
mut archive-mcp-older-label artifacts-test.sh claude/hooks/artifacts/claude-artifact-archive.sh \
    'then " (older copy)" else' 'then "" else' \
    'an edit_version on an unseen version was replayed, or not recorded'
# A viewer started from the picker popup outlives the popup (2026-12-15).
mut artifact-popup-setsid artifacts-test.sh claude/hooks/artifacts/claude-artifact-open.sh \
    $'        /usr/bin/perl -MPOSIX -e \'POSIX::setsid(); exec { $ARGV[0] } @ARGV or exit 127\' -- \\\n' '' \
    'the viewer started from a popup died when the popup closed'
# The crate's tests (decision 39). The first test is clap's debug_assert, so the
# mutation is a clap mistake that compiles: a second -h, beside the auto-generated
# help flag. The anchor is the top-level field, the least likely part of cockpit's CLI
# to be renamed. cargo-test runs cockpit-test.sh alone, in seconds; cargo-test-
# preflight is the same mutation seen through preflight 8, which reruns all of
# preflight (minutes), so run it only when preflight 8 itself changes.
mut cargo-test cockpit-test.sh cockpit/src/main.rs \
    $'    cmd: Cmd,\n' $'    cmd: Cmd,\n    #[arg(short = \'h\')]\n    clash: bool,\n' \
    'cargo test failed in cockpit/'
mut cargo-test-preflight preflight.sh cockpit/src/main.rs \
    $'    cmd: Cmd,\n' $'    cmd: Cmd,\n    #[arg(short = \'h\')]\n    clash: bool,\n' \
    'cockpit-test.sh failed'

# --- which to run ------------------------------------------------------------------
if [ "${1:-}" = "--list" ]; then
    for i in "${!M_NAME[@]}"; do
        printf '%-16s %-16s %s\n' "${M_NAME[$i]}" "${M_SUITE[$i]}" "${M_WANT[$i]}"
    done
    exit 0
fi
PICK=()
if [ $# -eq 0 ]; then
    PICK=("${!M_NAME[@]}")
else
    for want in "$@"; do
        hit=""
        for i in "${!M_NAME[@]}"; do [ "${M_NAME[$i]}" = "$want" ] && { PICK+=("$i"); hit=1; }; done
        [ -n "$hit" ] || { printf 'no mutation named %s (--list)\n' "$want" >&2; exit 2; }
    done
fi

TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT

# One cargo target for every copy, so preflight 8 builds clap once per run rather
# than once per copy (cockpit/target itself is not copied: see fresh_copy).
export CARGO_TARGET_DIR="$TMP/cargo-target"

SETTINGS_HEAD=""   # set BEFORE the test below, never after it: fresh_copy reads it
if git cat-file -e HEAD:claude/settings.json 2>/dev/null; then
    SETTINGS_HEAD="$TMP/settings.head.json"
    git show HEAD:claude/settings.json > "$SETTINGS_HEAD" || exit 1
    cmp -s "$SETTINGS_HEAD" claude/settings.json \
        || echo "note: claude/settings.json differs from HEAD; every copy gets HEAD's (see fresh_copy)"
fi

# A copy of the WORKING TREE, uncommitted edits included -- the thing under test is
# what is live, and what is live is the working tree. .git stays behind: no suite
# reads the repo's history, and it is most of the bytes.
#
# ONE FILE IS HEAD'S, NOT THE WORKING TREE'S: claude/settings.json. Claude Code
# rewrites the live one in place (it is ~/.claude/settings.json through the symlink),
# so its working copy is Claude Code's and is left uncommitted on purpose, autoMode
# block and all. Preflight 7 reads HEAD's for that reason, and a copy without .git has
# no HEAD, so here the file has to BE HEAD's: copied as it is, every preflight row
# would be BASELINE in the live checkout. Written once into $SETTINGS_HEAD above.
fresh_copy() {   # <dir>
    rm -rf "$1"; mkdir -p "$1"
    rsync -a --exclude .git --exclude /cockpit/target "$REPO/" "$1/"
    if [ -n "$SETTINGS_HEAD" ]; then
        cp "$SETTINGS_HEAD" "$1/claude/settings.json" \
            || { echo "fresh_copy: could not put HEAD's settings.json into $1" >&2; exit 1; }
    fi
}

# Colour is stripped before matching, so the check is on the words a person reads.
run_suite() {   # <copy> <suite> -> $OUT, $RC
    OUT=$("$TO" "$SUITE_TIMEOUT" "$BASH5" "$1/tests/$2" 2>&1 | perl -pe 's/\e\[[0-9;]*m//g')
    # The exit status is lost through the pipe, so ask the output: every suite ends
    # with "N passed, M failed", and one that died or timed out before it failed.
    local tail; tail=$(printf '%s\n' "$OUT" | perl -ne 'print if /^\d+ passed, \d+ failed/' | tail -1)
    if [[ "$tail" =~ ^[0-9]+\ passed,\ 0\ failed ]]; then RC=0; else RC=1; fi
}

fail_lines() { printf '%s\n' "$OUT" | perl -ne 'print if /\bFAIL\b/'; }

# --- baseline: every suite involved passes on the unmutated copy -------------------
declare -A BASE_OK=()
fresh_copy "$TMP/base"
for i in "${PICK[@]}"; do
    s="${M_SUITE[$i]}"
    [ -n "${BASE_OK[$s]+set}" ] && continue
    printf 'baseline %s ... ' "$s"
    run_suite "$TMP/base" "$s"
    if [ "$RC" -eq 0 ]; then BASE_OK[$s]=1; echo ok
    else BASE_OK[$s]=0; echo FAILED; fail_lines | sed -n '1,10p'; fi
done
echo

# --- each mutation -----------------------------------------------------------------
killed=0; other=0
for i in "${PICK[@]}"; do
    name="${M_NAME[$i]}"; s="${M_SUITE[$i]}"; f="${M_FILE[$i]}"; want="${M_WANT[$i]}"
    if [ "${BASE_OK[$s]}" != 1 ]; then
        printf '  BASELINE %-16s %s fails unmutated, so nothing it says counts\n' "$name" "$s"
        other=$((other+1)); continue
    fi
    w="$TMP/m-$name"; fresh_copy "$w"
    if ! msg=$(OLD="${M_OLD[$i]}" NEW="${M_NEW[$i]}" "$PY" - "$w/$f" <<'PY'
import os, sys
p = sys.argv[1]
s = open(p, encoding="utf-8").read()
old, new = os.environ["OLD"], os.environ["NEW"]
n = s.count(old)
if n != 1:
    print(f"anchor found {n} times")
    sys.exit(3)
open(p, "w", encoding="utf-8").write(s.replace(old, new))
PY
    ); then
        printf '  INERT    %-16s %s: %s\n' "$name" "$f" "$msg"; other=$((other+1)); rm -rf "$w"; continue
    fi
    # Compared with what the copy held BEFORE the mutation, which for settings.json is
    # HEAD's (fresh_copy), not the working file.
    before="$REPO/$f"
    [ "$f" = claude/settings.json ] && [ -n "$SETTINGS_HEAD" ] && before="$SETTINGS_HEAD"
    if cmp -s "$before" "$w/$f"; then
        printf '  INERT    %-16s %s is byte-identical after the mutation\n' "$name" "$f"
        other=$((other+1)); rm -rf "$w"; continue
    fi
    run_suite "$w" "$s"
    if [ "$RC" -eq 0 ]; then
        printf '  SURVIVED %-16s %s still passes -- the check cannot see this\n' "$name" "$s"
        other=$((other+1))
    elif fail_lines | W="$want" perl -ne 'BEGIN{$w=$ENV{W}} $h=1 if index($_,$w)>=0; END{exit !$h}'; then
        printf '  killed   %-16s %s: %s\n' "$name" "$s" "$want"
        killed=$((killed+1))
    else
        printf '  WRONG    %-16s %s failed, but not with "%s":\n' "$name" "$s" "$want"
        fail_lines | sed 's/^/             /'
        other=$((other+1))
    fi
    rm -rf "$w"
done

printf '\n%d killed, %d not\n' "$killed" "$other"
[ "$other" -eq 0 ]
