# artifacts: Alt v and Alt V, the Live-DOM HTML & SVG viewer

**Purpose.** Render HTML and SVG artifacts produced in a Claude Code session in a
real interactive WebKit (`WKWebView`) Live-DOM window (`webview/claude-webview.swift`),
discovering `.html`/`.svg` files in the repo, pages the session published with the
Artifact tool or the MCP server (archived by a Stop hook, decisions 33 and 41), every
other page archived for the repo's project (decision 42), and fenced ```` ```html ```` /
```` ```svg ```` blocks from the session transcript, without any `PostToolUse` hook.

The flow:
- `tmux M-v` → `claude-artifact-toggle.sh`:
  - if the Live-DOM viewer is already showing this repo → focus it (`Alt v` or
    `Alt h` inside the viewer focuses iTerm2 right back);
  - if exactly one artifact exists, not counting the archive's rows →
    `claude-artifact-open.sh` straight into Live-DOM;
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
  and `.repo` matches the conversation's repo, sends `FOCUS` and exits.
- **The one-artifact shortcut** counts every row but the `archive` group's
  (decision 42). With exactly one, it opens that row; otherwise the popup.

## claude-artifact-popup.sh (Alt V in tmux)

**Supposed to:** open the artifact picker popup sized to its rows and centred over the
conversation pane (decision 42).

- **Run as:** `claude-artifact-popup.sh [pane_id]`, from `bind -n M-V run-shell -b`,
  from `claude-artifact-toggle.sh`, or from `⌥⇧V` inside `claude-webview`.
- **When pressed in a pane with `@claude-role`:** anchors on the window's first pane
  without one (`claude_artifact_context`).
- **Size:** reads the list itself, before the picker does. Width is the widest
  `<display>` plus 7 (fzf's pointer and marker, its scrollbar, slack, the border), at
  least the header plus 4 and the repo's name plus 20, and for an empty list at least
  42; height is the row count plus 5 (prompt, fzf's separator, header, border), at
  least 7. Both are capped at the pane's size, which is clamped to the client's.
- **Position:** centred over the pane. `-y` is passed as the popup's **bottom** edge,
  `top + h`, because that is how tmux reads it (`docs/macos-traps.md`, *Popups*).

## claude-artifact-picker.sh

**Supposed to:** be the modal `fzf` chooser inside the popup: one row per artifact,
showing field 3 (a kind marker and a title), with no preview (decision 42).

- **Run as:** `claude-artifact-picker.sh [pane_id]`, inside the popup.
- **Prompt and header:** the repo's name is the prompt; the header is
  `CLAUDE_ARTIFACT_HEADER` from `claude-artifact-list.sh`, kept short because the
  popup's width has to fit it.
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
`<kind>\t<abs_path>\t<display>`, where `<display>` is a short kind marker and a title,
in priority order:

1. `changed`: modified or untracked `*.html`, `*.htm`, `*.svg` in `<repo>` via
   `git status --porcelain=v1 -uall --no-renames -z` (tracked edits first, then
   untracked; deleted and ignored entries skipped).
2. `published`: the rows `claude-artifact-archive.sh` wrote to
   `~/.claude/status/artifacts/<sid>/.published`, newest first, skipping any whose
   archived file is gone. Read with builtins. Shown as `web     <title>` (the row's
   `claude.ai  ` prefix is dropped).
3. `archive` (decision 42): every folder under
   `${CLAUDE_ARTIFACT_ARCHIVE:-~/projects/claude-artifacts}/<project>/`, where
   `<project>` is `<repo>`'s basename with anything outside `[a-zA-Z0-9._-]` made `_`,
   the archive hook's rule. Each folder's `meta.json` gives `title`, `published`,
   `page` (default `index.html`), `version` and `content_version`, read with builtins
   (a line match; a title's `\"` and `\\` are undone). Shown as `arch    <title>`, with
   ` (older copy)` when `content_version` is set and differs from `version`. Newest
   `published` first, by an insertion sort with no spawn; skips a page whose file is
   gone, a `page` that climbs out of its folder, and any path an earlier group
   listed; capped at `CLAUDE_ARTIFACT_ARCHIVE_MAX` (40). No `<repo>`, no group.
4. `transcript`: fenced ```` ```html ```` / ```` ```svg ```` blocks extracted from
   `<transcript>` via `lib/claude-artifacts.jq` into
   `~/.claude/status/artifacts/<sid>/block-<NNN>.<ext>`, newest block first,
   cached against `<mtime>|<size>` in `.stamp`.
5. `repo`: clean `*.html`, `*.htm`, `*.svg` files in `<repo>` (skipping `changed`
   paths and build/vendor folders), sorted newest mtime first, capped at
   `CLAUDE_ARTIFACT_REPO_MAX` (40).

Also defines `claude_artifact_context [pane]` for the toggle, the popup and the
picker (callers source `lib/claude-resolve-pane.sh` first): resolves the pane, steps
off a pane with `@claude-role` onto the window's first pane without one, and sets
`ART_PANE`, `ART_REPO`, `ART_SID` and `ART_TRANSCRIPT`.

## claude-artifact-archive.sh (the Stop hook)

**Supposed to:** keep every page published with the Artifact tool or the
`claude-artifacts` MCP server in the artifacts repo, commit it, push it, and list it
for Alt v (decisions 33 and 41).

- **Run as:** a `Stop` hook and a `SessionEnd` hook in `settings.json` (decision
  35), with the hook payload on stdin (`session_id`, `transcript_path`, `cwd`,
  `hook_event_name`, read with bash regexes, not jq).
- **At SessionEnd** (a `/clear` included): the same catch-up, then a push that skips
  the debounce but not the lock, whether or not the run archived anything.
- **Archive:** `$CLAUDE_ARTIFACT_ARCHIVE` (default `~/projects/claude-artifacts`).
  Without a `.git` there it exits at once.
- **Reads only what is new:** a byte offset per session in
  `~/.claude/status/artifacts/<sid>/.archived-offset`; perl reads the complete lines
  after it and writes them out only if they contain `"name":"Artifact"` or one of
  `claude-artifacts__publish_files"`, `claude-artifacts__publish_version"` and
  `claude-artifacts__edit_version"` (plain substring tests; no jq otherwise). A transcript
  shorter than the offset is read again from the start.
- **Subagents' pages** (decision 45): each
  `<transcript_path without .jsonl>/subagents/agent-<id>.jsonl` is read in the same
  run and by the same perl, from its own offset in
  `~/.claude/status/artifacts/<sid>/subagents/agent-<id>`. That offset is written only
  when it moves, and never shares the parent's `.archived-offset`. A subagent file with
  no new bytes costs a stat. At most 8 with new lines are read a run; the rest keep
  their offsets for the next run. Their lines join the parent's in one chunk, and
  everything below treats them alike. **A subagent's page belongs to the parent
  session:** `meta.json`'s `session` is the parent's id, its row goes in the parent's
  `.published`, and its project and relative paths resolve against the parent's
  `cwd`. No `SubagentStop` hook is registered.
- **What counts:** an Artifact `publish` with a `.html`, `.htm` or `.md`
  `file_path`, no `asset` and no `type_url`, whose result says
  `Published … at https://claude.ai/…artifact/<id>`. Anything else, a refused publish
  included, is skipped, as is a publish whose file no longer exists.
- **What counts, from the MCP server** (decision 41): a `tool_use` whose name ends
  `claude-artifacts__publish_files`, `__publish_version` or `__edit_version`, whose
  result is not `is_error` and opens with a JSON object (the shortest prefix ending
  in `}` that parses) whose `url` is `https://claude.ai/…artifact/<id>`. `slug`,
  `version` and `title` come from that object, `title` falling back to the call's.
  - **Folder:** the existing `<archive>/*/*-<id>` if there is one, else
    `<archive>/<project>/<title lowercased, non-alphanumerics as ->-<id>/`; the page is
    always `index.html`.
  - **`publish_files`:** the `files[]` entry with `as` `index.html` is the page (its
    `path` relative to `cwd` if not absolute); every other entry is copied to its
    `as` path, and each `remove[]` path is deleted. With no `index.html` entry, only
    the files change.
  - **`publish_version`:** `input.content` is written out as the page.
  - **`edit_version`:** the page as last published is kept in
    `~/.claude/status/artifacts/pristine/<id>/index.html` with its version in
    `version` beside it. When `base_version` equals that version, the `edits` are
    applied in order to it (or, with `path`, to that file in the folder), each
    `old_text` required to occur exactly once, and the result is archived. Otherwise,
    or if any edit does not apply, the archived files are left as they are and only
    `meta.json`'s `url`, `slug` and `version` change.
  - **In step:** after a full page, or files or an edit applied to the kept version,
    `pristine/<id>/version` holds the new version. After anything else it is
    deleted, so no later edit is replayed onto a page that is behind.
- **Writes:** `<archive>/<project>/<page name>-<id>/<page>`, made as
  `.<page>.tmp-<pid>` beside it and renamed over it, never written in place, so a
  viewer showing the page reloads it (decision 37); each `files` entry
  whose source is a path (relative ones against `root`, else the session's `cwd`;
  `null` removes it; no path may climb out of the folder), and `meta.json` (`title`
  from the page's `<title>`, `url`, `page`, `published`, `project`, `session`,
  `source`; from the MCP server also `slug`, `version` and `content_version`, the
  version the archived files are). `meta.json` is merged, not rewritten: fields not
  given are kept, and an empty one is removed. `<project>` is the basename of `cwd`'s
  git top level. Then rebuilds `INDEX.md` from every `meta.json` in one jq, marking a
  row *(older copy)* when `version` and `content_version` differ.
- **Makes an HTML page work offline, and stay offline** (decision 36), in the
  archived copy only; the published file is not touched:
  - each quoted `https://` URL on `cdn.jsdelivr.net`, `cdnjs.cloudflare.com` or
    `unpkg.com` (a tag's `src`/`href` or a module `import` alike) is stored once in
    `~/.claude/status/artifacts/vendor/<host>/<path>` (`?` written `_q_`; a path
    that climbs or ends in `/` is skipped), copied to the page's folder as
    `vendor/<host>/<path>`, and the URL rewritten to `./vendor/<host>/<path>`;
  - what the cache lacks is fetched in one `curl -K` (`$CLAUDE_CURL`), at most 10
    files a run, https only, 15s and 5 MB a file, under a 20s timeout overall, and
    never at SessionEnd. A file is kept only if its transfer exited 0. A URL whose
    file is not stored keeps its link, and the next archive of the page tries again;
  - a `<meta http-equiv="Content-Security-Policy">` that allows no network source
    goes first in `<head>` (a `<head>` is made inside `<html>` if there is none, and
    the tag goes first in the file if there is neither). Other hosts are left as
    they are, and the policy blocks them.
- **Lists for Alt v:** `published<TAB><archived page><TAB>claude.ai  <title>` at the
  top of `.published`, replacing the page's older row. HTML pages only.
- **Commits** the folders it changed and `INDEX.md` once, each page's title named
  once in the message.
- **Pushes** (decision 34), if `origin` exists, detached under a 60s timeout: behind
  the `artifact-push` lock, which exits rather than waits, and only when the last
  attempt was `$CLAUDE_ARTIFACT_PUSH_EVERY` seconds ago or more (300 if unset). The
  stamp, `~/.claude/status/artifacts/.push-stamp`, holds that attempt's time and the
  commit last pushed; a HEAD already pushed starts nothing. A push held back or
  failed goes up with a later one. A turn that published nothing does not push,
  except at SessionEnd.
- **Lock:** `artifact-archive`, which exits rather than waits, and leaves the offsets
  where they were, so the next turn redoes the work.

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
  starts it detached on `--listen <sock>`, in a session of its own (`setsid` through
  perl), so a viewer started from the picker popup outlives the popup
  (`docs/macos-traps.md`, *Popups*), and waits up to 2s for `--ping`.
- **`CLAUDE_WEBVIEW_ALLOW_EVAL=1`:** adds `--allow-eval` when it starts a viewer. Only
  `tests/artifacts-test.sh` sets it; a viewer started by Alt v refuses `EVAL`.
- **`CLAUDE_WEBVIEW_HEADLESS=1`:** starts the viewer `--hidden` with `--idle-exit`
  `CLAUDE_WEBVIEW_IDLE_EXIT` seconds (300 if unset), so a test rig killed outright
  leaves no viewer running.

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
  [--origin %N] [--repo <dir>] [--no-activate] [--hidden] [--allow-eval]
  [--idle-exit <seconds>] [file...]`,
  by `claude-artifact-open.sh` only. `--ping <sock>` and `--send <sock> <cmd...>` are
  the client side.
- **Offline:** a content rule list blocks every load that is not `file:`, `about:`,
  `data:` or `blob:`. Nothing loads until the list has compiled; if it fails to
  compile, no artifact is shown.
- **File access:** a page may read its repo through file URLs, so relative CSS and
  images load; with the network blocked, nothing it reads can leave the machine.
- **Socket commands:** `PING`, `STATE` (JSON), `FOCUS`, `OPEN`, `NEXT`, `PREV`,
  `RELOAD`, `CLOSE`, `PLACE <left|centre|right|next>` (`next` is Alt .; anything else
  is `ERR`), and `EVAL`,
  which answers `ERR` unless started with `--allow-eval`. `STATE` carries `place`,
  `anchor` (the terminal window's frame) and `target` (the frame the placement gives
  inside it), each `[x, y, w, h]` in Cocoa coordinates.
- **The float (decision 32):** borderless, at floating level, framed inside the
  terminal's frontmost on-screen window: centred at 80%, or docked over its left or
  right half at full height. With no terminal window on screen, the screen is the
  frame. Alt . (or the ⇄ button) moves it round: centred, left, right, centred
  (decision 38); Alt e from centred docks left. It hides when another app comes to the front and returns with the
  terminal.
- **Keys:** Alt v hides it and activates the terminal; Alt h activates the terminal
  and leaves it showing; Alt V and Alt d hide it, then open their popups; Alt e opens
  the editor; Alt [ / Alt ] step artifacts; Cmd R, Cmd O, Cmd W (and Alt x), Cmd +/-/0.
- **Idle exit:** with `--idle-exit N`, quits N seconds after the last socket command.
- **Reload:** watches the open file's folder with kqueue, so a save by rename reloads
  the page. A save that writes the file in place is missed (`docs/macos-traps.md`,
  *The artifact viewer*). The archive replaces a page by rename, so a republish
  reloads an archived page the viewer is showing, at its scroll position (decision
  37).
