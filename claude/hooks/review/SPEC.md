# review: Alt d, the changed-files panel

**Purpose.** A **read-only** review of what changed in the pane's repo: an fzf
list of changed files with a delta-rendered diff beside it. Enter hands the
marked files to the editor. Nothing here writes to the repo.

The flow:
`tmux M-d` → `claude-diff-popup.sh` (outside the popup: where should it go?) →
`display-popup` → `claude-diff-picker.sh` (inside: the picker) →
`claude-changed-files.sh` (the list) + `claude-diff-preview.sh` (each preview) →
Enter → `editor/claude-editor-open.sh`.

Opening is **only ever** Alt d. The `Stop` hook leaves a breadcrumb
(`sessions/claude-turn-ended.sh`) and opens nothing.

---

## claude-diff-popup.sh

**Supposed to:** open the review panel exactly over the conversation pane it was
asked about.

- **Run as:** `claude-diff-popup.sh [pane_id]`, from `bind -n M-d run-shell -b`.
  `run-shell` *does* expand `#{pane_id}`, but the argument is still validated
  as `%N`. When it isn't valid, ask the attached client. With no client
  attached, exit.
- **When the pane has an `@claude-role`** (it's the editor or a tool pane), use
  the window's first pane **without** a role instead. The panel reviews the
  conversation, not the editor.
- **Geometry:** the pane's left, top, width and height, clamped to the client's
  size. Every value must be an integer that this script worked out, because
  `display-popup` doesn't expand formats in its size arguments (tmux fact 1). If
  it ends up 4 cells or less in either direction, exit.
- **Then:** `display-popup -E -x -y -w -h "<hooks>/review/claude-diff-picker.sh <pane>"`.

## claude-diff-picker.sh

**Supposed to:** be the picker inside the popup.

- **Run as:** `claude-diff-picker.sh [pane_id]`, inside the popup. It finds the repo
  with `lib/claude-resolve-pane.sh` and `cd`s into it.
- **Not a git repo:** says so, and any key closes.
- **No changes:** `ct_empty_state`, where any key re-checks and Esc or q closes.
- **`CLAUDE_DIFF_DRYRUN=1`:** prints the file list and exits. For tests.
- **Keys:**

  | Key | Action |
  |-----|--------|
  | Tab | mark or unmark a file |
  | ctrl-a | toggle every mark |
  | ctrl-r | reload the list and drop the preview cache |
  | Enter | `editor/claude-editor-open.sh --origin <pane> <repo> <marked files...>`, then close |
  | Alt d, Esc | close |

- **Preview cache:** `~/.claude/status/diff-cache/<pid>-*`, exported as
  `CLAUDE_DIFF_CACHE`. It's removed on exit through
  `claude_rm_prefix_on_exit`, so one picker never removes another's files.
- **Process budget:** the list is **sourced** (`. claude-changed-files.sh`), and
  so is every preview (`--preview ". claude-diff-preview.sh {1} {2}"`), so
  neither adds a bash of its own.

## claude-changed-files.sh

**Supposed to:** print one row per changed file, `XY\tpath`: tracked changes
first, then untracked.

- **Run or sourced:** `claude-changed-files.sh [repo]`. It's its own script so
  that fzf's `reload(...)` gets one word rather than a pipeline. fzf scans
  reload's argument for `{}` placeholders.
- **One git call:** `git status --porcelain=v1 -uall --no-renames -z`.
  - `-uall`: list each untracked file, not just its directory.
  - `--no-renames`: a rename shows up as the delete plus the add, which the
    preview can render.
  - `-z`: paths come back **unquoted**. Without it, a path with a space arrives
    wrapped in literal quotes, and every downstream `git diff -- <path>` misses.
- **Skips** ignored (`!!`) entries. Prints nothing outside a repo.

## claude-diff-preview.sh

**Supposed to:** render one file's diff with delta, as fast as a cursor move
needs.

- **Sourced** as `. claude-diff-preview.sh <XY> <path>` into the bash that fzf
  starts for each preview. Uncached, that costs three processes: that bash, one
  git, one delta.
- **Render:**
  - An untracked file (`??`) is `git diff --no-index /dev/null <path>`, so the
    whole file shows as added.
  - Anything else is `git diff HEAD -- <path>`.
  - Both go through `delta` at `FZF_PREVIEW_COLUMNS`.
  - The delta colours are restated hexes, checked against `lib/claude-theme.sh`
    by preflight section 4.
- **Cache:** used only when `CLAUDE_DIFF_CACHE` is set. The key is width, XY and
  path, with `/` encoded.
  - A hit counts only if the cache file is **newer than the file** and its last
    line is the sentinel `#claude-diff-preview:complete`. A render that was
    killed mid-write is never served (`mutation-test.sh` `preview-seal`).
  - A miss writes to `<key>.<pid>`, shows that output, then appends the
    sentinel.
- **Must not** leave variables that collide with the shell it's sourced into.
  Everything it sets is prefixed `_dp_`.
