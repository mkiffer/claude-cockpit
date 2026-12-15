# pickers: the fzf popups

**Purpose.** The keyboard ways to get somewhere: jump to an instance (Alt a),
start or resume one (Alt s, and the `main` window at session start), or find any
binding you have forgotten (Alt /).

Each picker runs **inside a tmux `display-popup`**. That shapes all of them:

- **The pane argument is not to be trusted.** `display-popup` doesn't expand
  `#{pane_id}` (tmux fact 1). Anything that needs the pane validates it, or asks
  the client.
- **A popup is modal.** No root binding fires while it is open, so "press the key
  again to close" must be an fzf binding inside the picker:
  `--bind "$(ct_fzf_close_bind alt-X)"`. `pickers-test.sh` section 7 checks the
  `--bind` line, not the comment that explains it.
- **The environment is the tmux server's.** That's why fzf always gets
  `--with-shell "$CLAUDE_HOOKS_BASH -c"`, `CLAUDE_FZF_OPTS`, and the
  absolute-path tools from `lib/`.
- **Choosing a row acts and then exits.** No picker loops after success, except
  the startup dashboard, which *is* the `main` window.

---

## claude-switcher.sh (Alt a)

**Supposed to:** list every live Claude instance with a live preview of its
screen. Enter jumps there.

- **Run as:** `claude-switcher.sh [origin-pane]`, from `tmux.conf` `M-a`, or from
  the Alt / menu.
- **Rows:** `sessions/claude-instance-rows.sh --switcher`. The first draw adds
  `--no-scrape`, so the popup appears without waiting on `capture-pane`;
  `start:reload` then redraws with the scraped status. `ctrl-r` reloads.
- **Preview:** `tmux capture-pane -e -p -t <pane>`, the pane's actual screen.
- **Enter:** `select-window` and `select-pane` on that pane, then exit.
- **Alt a again, or Esc:** close.
- **No instances:** `ct_empty_state`, where any key retries and Esc or q closes.

## claude-launcher.sh (Alt s, and the startup dashboard)

**Supposed to:** start Claude in a repo, **one tmux window per repo**, and at
startup also offer the live instances and past conversations.

- **Run as:**
  - `claude-launcher.sh [origin-pane]`: Alt s. Lists **NEW rows only**, because
    jumping is Alt a's job and resuming is the dashboard's.
  - `CLAUDE_LAUNCHER_STARTUP=1 claude-launcher.sh`: the `main` window's pane
    command, run by `iterm/cockpit-window.sh --dashboard` when that script creates
    the session. Lists LIVE, then RESUME, then NEW. Esc exits, and the script
    then starts a login `$SHELL` in the pane. After acting it loops back to the
    list. It also starts one background `sessions/claude-fleet-bar.sh --refresh`.
  - `claude-launcher.sh --rows`: prints the rows and exits. fzf's `reload` uses
    it.
- **Row kinds** (tab-separated `kind payload display`):

  | Kind | Payload | Shown when | Enter |
  |------|---------|------------|-------|
  | `focus` | pane id | startup | select that pane |
  | `family` | repo path | startup | drill into that repo's conversations |
  | `resume` | `repo\|session-id` | inside a drill | open a window running `claude --resume <sid>` |
  | `back` | repo path | inside a drill | back to the full list |
  | `new` | repo path | always | open a window running `claude` |

- **RESUME** groups conversations by **family**: a repo plus every worktree under
  it. That gives one row per family, newest first, with at most
  `CLAUDE_MAX_RESUME` (10) rows. A drill shows that family's newest
  `CLAUDE_DRILL_MAX` (15) conversations. Worktrees never appear as NEW rows.
- **Titles** are the first user prompt of each `.jsonl` (`prompt_title` in
  `lib/claude-prompt-title.jq`), cut to 58 characters. They're cached in
  `~/.claude/status/.resume-titles`. Only uncached files are read, with one
  `ls -t`, one `grep -m1` over all of them, and one `jq`, each under
  `$CLAUDE_TIMEOUT`, and each given `--` before the paths, which start with a
  dash. Warm, that's a single spawn however many repos exist. A file that had no
  title is cached as `<none>` and re-read once it's newer than the cache.
- **Opening a window:** named after the repo's basename, or `name~2`, `name~3`
  and so on if taken (giving up after 99), with the repo as its cwd. The
  command is sent with `send-keys` one second after the window exists.
- **Knobs:** `CLAUDE_PROJECTS_DIR`, `CLAUDE_MAX_RESUME`, `CLAUDE_DRILL_MAX`,
  `CLAUDE_TITLE_PROBE` (how many files per family to read titles from), and
  `CLAUDE_LAUNCHER_DRILL` (set internally).
- **No repos:** at startup, a message and then `$SHELL`. From Alt s,
  `ct_empty_state`.

## claude-launcher-preview.sh

**Supposed to:** draw the launcher's preview pane for one row.

- **Run as:** `claude-launcher-preview.sh <kind> <payload>`, by fzf's
  `--preview`.
- **What it draws:**
  - `focus`: the pane's screen.
  - `new`: `git status -sb` and the last 8 commits.
  - `resume`: repo, session id and status.
  - `family`: status plus the worktrees under it.
  - `back`: one line.
- **Budget:** fzf already starts one bash per cursor move, so this sources
  nothing and uses at most a couple of git calls per row, each with a 3s timeout
  (absolute `gtimeout`, since it sources no lib).

## claude-repos.sh

**Supposed to:** list every git checkout the launcher can offer:
`<name>\t<path>\t<owner>`.

- **Run or sourced:** the launcher sources it inside a process substitution.
  The tests run it. Because it is sourced it never `exit`s, and its own names
  carry a `_repos_` prefix.
- **Where it looks:** each directory in `CLAUDE_REPO_ROOTS` (`;`-separated,
  default `~/projects`). Each **direct child** with a `.git` is a repo. The test
  is `-e`, because a worktree's `.git` is a file.
- **Worktrees:** each directory under `<repo>/<CLAUDE_WORKTREE_SUBDIR>`
  (default `.claude/worktrees`) is a worktree. Its `owner` is the repo's path;
  a real repo's `owner` is empty.

## claude-menu.sh (Alt /)

**Supposed to:** list every cockpit key with its hint, grouped NAVIGATION,
TOGGLES, WINDOWS and MODES. **Enter presses the key for you**, so the menu stays
useful after you've learnt the keys.

- **Run as:** `claude-menu.sh [origin-pane]`, from `tmux.conf` `M-/`. The origin
  is accepted and unused. `claude-menu.sh --rows` prints the rows and exits.
- **There is no table in the script.** `tmux/tmux.conf` is the one source: each
  binding's `-N "GROUP: label"` note, read back from the running server with one
  `list-keys -N` call for the root and prefix tables. Notes not shaped `GROUP:
  label` are skipped, which leaves out tmux's own default notes. Groups show in
  the order above; a group the script does not name is listed after them.
- **Rows** name the key the way it is pressed: `Alt a`, `Alt Space ;`.
- **Enter** runs `run-shell -b -C "send-keys -K -c <client> <keys>"` and exits.
  `send-keys -K` feeds the key to the client's key tables as if typed, so a row
  does exactly what its key does. It spawns no process. Each key is quoted, so `;` reaches tmux as a key rather than as a
  command separator.
- **`pickers-test.sh` 6 to 6c:** every root-table binding in `tmux.conf` carries
  a note, `--rows` lists exactly the noted keys, and Enter replays a prefix key
  (zoom) and `;` (previous pane) through a real client.
