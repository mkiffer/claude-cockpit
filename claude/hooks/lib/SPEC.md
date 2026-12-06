# lib: shared definitions

**Purpose.** Everything here is **sourced**, never run. Sourcing costs a file
read; running would cost a process and set nothing in the caller. Each file
defines names and starts nothing. Each one guards itself with a `*_LOADED`
variable, so it is safe to source more than once, which the diff path does.

Every other folder sources `claude-lib.sh`. Nothing in `lib/` sources anything
outside `lib/`.

---

## claude-lib.sh

**Supposed to:** give every hook and keypress script the same paths, locale,
tools, lock and cleanup, so none of them works these out for itself.

- **Sourced by:** every script in `sessions/`, `pickers/`, `review/` and `editor/`
  (except `claude-heartbeat.sh`, `claude-changed-files.sh`,
  `claude-diff-preview.sh`, `claude-launcher-preview.sh` and `claude-repos.sh`,
  which are kept dependency-free on purpose). Also by
  `claude/statusline-command.sh`. Not by the desktop any more: it is the
  mac-desktop-dotfiles repo, whose `lib/desk-lib.sh` copies `claude_lock` and its
  cleanup functions as `desk_*`.
- **Sources:** `claude-theme.sh`.
- **On source it must:**
  - set `CLAUDE_HOOKS` to the hooks root, worked out from its own path;
  - `export LC_ALL=C.UTF-8` *unconditionally*: tmux turns a tab into `_`
    under the C locale (header; `tests/hooks-test.sh` checks the export);
  - prepend `/opt/homebrew/bin` to `PATH` only if it is missing. The tmux server
    starts from launchd with the bare system PATH, and popups inherit it;
  - prepend `~/.ghcup/bin` and `~/.cabal/bin` to `PATH`, each only if missing, in
    `~/.ghcup/env`'s order. Every editor's nvim inherits the same bare PATH,
    and haskell-language-server needs `ghc` and `cabal` on it
    (`tests/hooks-test.sh` sources the lib under a bare PATH and checks all three);
  - define the paths: `CLAUDE_STATUS_DIR=~/.claude/status`, `CLAUDE_MARKERS`,
    `CLAUDE_HEARTBEATS` (`hb/`) and `CLAUDE_LOCKS_DIR`;
  - define the absolute tool paths `CLAUDE_TIMEOUT` (gtimeout), `CLAUDE_TMUX`
    and `CLAUDE_HOOKS_BASH`.
    Each is one line of the form `NAME=/path`, because the test rigs stub a tool
    by rewriting that line in a copy.
- **Defines:**

  | Name | Contract |
  |------|----------|
  | `ctmux ARGS...` | tmux with a 3s timeout and stderr discarded. **The only way to call tmux.** |
  | `CLAUDE_WORKING_RE`, `claude_working TEXT` | 0 when the screen text shows a turn in progress. Matched with bash `[[ =~ ]]`, never grep. Must match every *working* row in `tests/fixtures/marker-rows.txt` and no *finished* or *interrupted* row (`hooks-test.sh` section 4). The one copy: every caller uses `claude_working`. |
  | `claude_parse_state_file FILE` | 0 and sets `PARSED_SID`, `PARSED_STATE`, `PARSED_TIME`, `PARSED_PANE`, `PARSED_CWD` when FILE is a session state file; 1 otherwise. A state file is one whose third `\|` field is a pane id (`%N`); dotfiles and `*.tmp-*` are rejected by name, anything that is not a regular file by `[ -f ]`. **The only place that decides what a state file is.** |
  | `claude_read_session_states` | One pass over `CLAUDE_STATUS_DIR`, keeping the newest state file per pane, into the global arrays `SESSION_STATE`, `SESSION_TIME`, `SESSION_ID` and `SESSION_CWD`, keyed by pane id (`hooks-test.sh` section 13). |
  | `claude_lock DIR [STALE=30]` | Atomic `mkdir` lock. Returns 0 when taken and 1 when busy. A lock older than STALE seconds is reaped, and its age is read from `DIR/born`, never from stat. Registers the shared EXIT trap. |
  | `claude_rm_on_exit FILE`, `claude_rm_prefix_on_exit PREFIX` | Queue cleanup on the **one** shared trap. A sourced script must never install its own `trap ... EXIT`, because that would replace the caller's. |
  | `claude_cleanup` | Releases every lock and removes every queued file and prefix match. |
  | `claude_dirs` | Creates the runtime directories. It spawns `mkdir` only when one is missing. |

---

## claude-theme.sh

**Supposed to:** be the **one** palette and the one set of fzf options for
everything drawn in a terminal.

- **Sourced by:** `claude-lib.sh`. Also *parsed*, not sourced, by the user's own
  `~/.config/nvim/lua/plugins/colorscheme.lua`. The
  desktop's keys sheet, in the mac-desktop-dotfiles repo, parses its own
  `lib/desk-lib.sh` instead, whose `CT_*` lines are a copy of this file's.
- **Defines:**
  - `CT_*` hex colours, **one `CT_NAME='#rrggbb'` per line**. nvim parses that
    exact shape, so don't reformat it;
  - `CT_SGR_*` escape sequences, plus `ct_setfg` and `ct_fg` to build more;
  - `ct_empty_state MESSAGE`: clears the popup and shows MESSAGE. Returns 0
    on any key, meaning retry, and 1 on Esc or q, meaning close;
  - `CLAUDE_FZF_OPTS` (an array): colours, preview keys, and vim-style
    navigation. `j k g G` move; `i` or `/` switch to filtering; Esc leaves
    filtering first, then closes;
  - `ct_fzf_close_bind KEY`: an fzf `--bind` that closes the picker when KEY
    is pressed again. It ignores the press for `CLAUDE_FZF_CLOSE_GUARD_MS`
    (600ms) after opening, so the key repeat of the opening press can't close
    it. This exists because a popup is modal: tmux can't see the second press;
  - `CLAUDE_FZF_PREVIEW` and `CLAUDE_FZF_KEYHINT`, shared by every picker.
- **Must:** stay the source of truth for every hex. The carriers that can't
  source bash (`tmux/tmux.conf`, `review/claude-diff-preview.sh`, the TUI theme)
  restate the hexes, and preflight section 4 checks each one against this file.
  The `CT_` prefix is an interface (the user's nvim and mac-desktop-dotfiles parse
  it), so it is not renamed to match `CLAUDE_`. The desktop's copy, `lib/desk-lib.sh` in the
  mac-desktop-dotfiles repo, is compared with the installed version of this file
  by that repo's `tests/preflight.sh` (4f), so a hex
  changed here is changed there in the same commit.

---

## claude-prompt-title.jq

**Supposed to:** be the one definition of a conversation's title: its first user
message as one line.

- **Used as:** `jq -L <hooks>/lib 'include "claude-prompt-title"; prompt_title'`,
  on one transcript line. By `pickers/claude-launcher.sh` (RESUME rows, cut to 58
  characters) and `sessions/claude-tab-label.sh` (cut to 24).
- **Defines:** `prompt_title`. Content may be a string or an array of parts, of
  which only `text` parts count. Tags (`<...>`) are stripped, whitespace collapsed
  and leading space trimmed. A local-command session (`Caveat: The messages below`)
  reads `(local command session)`. No user message gives `""`.
- **Checked:** preflight section 2 compiles it.

---

## claude-artifacts.jq

**Supposed to:** extract fenced ```` ```html ```` and ```` ```svg ```` code blocks
from assistant messages in a Claude Code `.jsonl` session transcript.

- **Used as:** `jq -j -L <hooks>/lib 'include "claude-artifacts"; artifact_records'`,
  by `artifacts/claude-artifact-list.sh`.
- **Defines:** `artifact_blocks` and `artifact_records` (NUL-terminated
  `<ext>\t<title>\t|<body-text>\0` records, inferring a title from `<title>`,
  `<h1>`, `<h2>` or leading HTML comment).
- **Checked:** preflight section 2 compiles it.

---

## claude-resolve-pane.sh

**Supposed to:** answer "which pane was the key pressed in, and what repo is it?"

- **Sourced by:** `review/claude-diff-picker.sh` and `editor/claude-editor-toggle.sh`.
- **Defines:** `claude_resolve_pane [PANE]`, which sets `RESOLVED_PANE`,
  `RESOLVED_WINDOW`, `RESOLVED_CWD` and `RESOLVED_REPO`.
- **Behaviour:**
  1. PANE is **validated, not trusted**. Anything other than `%N` is dropped,
     because `display-popup` delivers the literal string `#{pane_id}` (tmux fact
     1 in `CLAUDE.md`).
  2. With no valid PANE, ask the attached client for its active pane. **No
     client attached means return 1**: nobody is looking, so callers do nothing.
  3. CWD comes from the newest state file naming that pane
     (`claude_read_session_states`), and falls back to tmux's
     `#{pane_current_path}`.
  4. REPO is `git rev-parse --show-toplevel` of CWD, or CWD itself when that
     isn't a repo.
- **Never:** creates or selects anything; it only reads.
