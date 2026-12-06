# artifacts: Alt v and Alt V, the Live-DOM HTML & SVG viewer

**Purpose.** Render HTML and SVG artifacts produced in a Claude Code session in a
real interactive WebKit (`WKWebView`) Live-DOM window (`webview/claude-webview.swift`),
discovering both `.html`/`.svg` files in the repo and fenced ```` ```html ```` /
```` ```svg ```` blocks from the session transcript without any `PostToolUse` hook.

The flow:
- `tmux M-v` → `claude-artifact-toggle.sh`:
  - if the Live-DOM viewer is already showing this repo → focus it (`Alt v` or
    `Alt h` inside the viewer focuses iTerm2 right back);
  - if exactly one artifact exists → `claude-artifact-open.sh` straight into Live-DOM;
  - if zero or several exist → `claude-artifact-popup.sh` → `display-popup` →
    `claude-artifact-picker.sh`.
- `tmux M-V` → `claude-artifact-popup.sh` (always opens the picker popup).

---

## claude-artifact-toggle.sh (Alt v in tmux)

**Supposed to:** toggle focus to a running Live-DOM viewer for this conversation's
repo, open the sole artifact directly when there is only one, or open the picker
popup otherwise.

- **Run as:** `claude-artifact-toggle.sh [pane_id]`, from `bind -n M-v run-shell -b`.
- **When pressed in a pane with `@claude-role`:** steps onto the window's first
  pane without a role so the editor reviews its conversation's artifacts.
- **Live viewer check:** queries `STATE` on the server's Unix socket; when `.count > 0`
  and `.repo` matches `RESOLVED_REPO`, sends `FOCUS` and exits.

## claude-artifact-popup.sh (Alt V in tmux)

**Supposed to:** open the artifact picker popup laid over the conversation pane.

- **Run as:** `claude-artifact-popup.sh [pane_id]`, from `bind -n M-V run-shell -b`,
  from `claude-artifact-toggle.sh`, or from `⌥⇧V` inside `claude-webview`.
- **Geometry:** integer pane coordinates clamped to client dimensions, identical
  to `review/claude-diff-popup.sh`.

## claude-artifact-picker.sh

**Supposed to:** be the modal `fzf` chooser inside the popup.

- **Run as:** `claude-artifact-picker.sh [pane_id]`, inside the popup.
- **`CLAUDE_ARTIFACT_DRYRUN=1`:** prints the discovered rows and exits.
- **No artifacts:** `ct_empty_state`, where any key re-checks and Esc or q closes.
- **Keys:**

  | Key | Action |
  |-----|--------|
  | Tab / ctrl-a | mark or toggle all rows |
  | Enter | `claude-artifact-open.sh --origin <pane> <repo> <marked...>`, then close |
  | ctrl-e | `editor/claude-editor-open.sh --origin <pane> <repo> <marked...>`, then close |
  | ctrl-o | `/usr/bin/open <marked...>`, then close |
  | ctrl-r | drop transcript stamp cache and reload |
  | Alt v, Alt V, Esc | close |

## claude-artifact-list.sh

**Supposed to:** list discoverable HTML and SVG artifacts as
`<kind>\t<abs_path>\t<display>`, in priority order:

1. `changed`: modified or untracked `*.html`, `*.htm`, `*.svg` in `<repo>` via
   `git status --porcelain=v1 -uall --no-renames -z` (tracked edits first, then
   untracked; deleted and ignored entries skipped).
2. `transcript`: fenced ```` ```html ```` / ```` ```svg ```` blocks extracted from
   `<transcript>` via `lib/claude-artifacts.jq` into
   `~/.claude/status/artifacts/<sid>/block-<NNN>.<ext>`, newest block first,
   cached against `<mtime>|<size>` in `.stamp`.
3. `repo`: clean `*.html`, `*.htm`, `*.svg` files in `<repo>` (skipping `changed`
   paths and build/vendor folders), sorted newest mtime first, capped at
   `CLAUDE_ARTIFACT_REPO_MAX` (40).

## claude-artifact-preview.sh

**Supposed to:** render syntax-highlighted HTML/SVG source inside fzf's preview
window with `delta`, sourcing `lib/claude-theme.sh` so no literal hexes live here.

- **Sourced** as `. claude-artifact-preview.sh <kind> <abs_path>`.
- Every variable carries an `_ap_` prefix and is unset before returning.

## claude-artifact-open.sh

**Supposed to:** be the **single entry** to `claude-webview`.

- **Run as:** `claude-artifact-open.sh [--origin %N] [--no-focus] <repo> <file...>`,
  or sourced for `claude_artifact_open`.
- **`CLAUDE_ARTIFACT_OPEN_DRYRUN=1`:** prints the exact tab-separated `OPEN` RPC
  line and exits before touching locks or tmux.
- **Socket:** `~/.claude/status/view-<tmux server pid>.sock` (or
  `CLAUDE_WEBVIEW_SOCK`), refused if over 103 bytes (`sun_path` limit on macOS).
- **Live server (`--ping` exits 0):** sends `OPEN` over the socket in one call.
- **No server:** builds `claude-webview` if needed (`claude-webview-build.sh`),
  starts it detached on `--listen <sock>`, and waits up to 2s for `--ping`.
- **`CLAUDE_WEBVIEW_ALLOW_EVAL=1`:** adds `--allow-eval` when it starts a viewer. Only
  `tests/artifacts-test.sh` sets it; a viewer started by Alt v refuses `EVAL`.

## claude-webview-build.sh

**Supposed to:** compile `webview/claude-webview.swift` into
`~/.claude/status/bin/claude-webview` (or `CLAUDE_WEBVIEW_BIN`) on first use or
when the Swift source is newer than the binary.

- **Warm cost:** zero processes (`[ -x "$bin" ] && [ ! "$src" -nt "$bin" ]`).
- **Cold cost:** one `swiftc -O` into `<bin>.tmp-$$` and atomic `mv`, behind
  `claude_lock webview-build`.

## The viewer itself: `webview/claude-webview.swift`

**Supposed to:** show the artifacts it was given in a `WKWebView` window, offline, and
take commands over its socket (decision 31).

- **Run as:** `claude-webview --listen <sock> [--theme <file>] [--hooks <dir>]
  [--origin %N] [--repo <dir>] [--no-activate] [--hidden] [--allow-eval] [file...]`,
  by `claude-artifact-open.sh` only. `--ping <sock>` and `--send <sock> <cmd...>` are
  the client side.
- **Offline:** a content rule list blocks every load that is not `file:`, `about:`,
  `data:` or `blob:`. Nothing loads until the list has compiled; if it fails to
  compile, no artifact is shown.
- **File access:** a page may read its repo through file URLs, so relative CSS and
  images load; with the network blocked, nothing it reads can leave the machine.
- **Socket commands:** `PING`, `STATE` (JSON), `FOCUS`, `OPEN`, `NEXT`, `PREV`,
  `RELOAD`, `CLOSE`, and `EVAL`, which answers `ERR` unless started with
  `--allow-eval`.
- **Reload:** watches the open file's folder with kqueue, so a save by rename reloads
  the page. A save that writes the file in place is missed (`docs/macos-traps.md`,
  *The artifact viewer*).
