# claude/hooks

Everything the cockpit runs: Claude Code's hooks, tmux's key bindings, and the
libraries both share. `~/.claude/hooks` is a symlink to this directory, so every
path below is also live at `~/.claude/hooks/<folder>/<script>`.

Each folder's `SPEC.md` says what its scripts are **supposed to do**: how they are
called, what they read and write, and what must stay true. The **why** behind each
rule is in the script's own header, in `docs/decisions.md` and in
`docs/macos-traps.md`, and the specs point there rather than restate it. When a
spec and the code disagree, one of them has a bug. Find out which before you fix
either.

| Folder     | Job                                                              |
|------------|------------------------------------------------------------------|
| `lib/`      | Sourced, never run: paths, locale, palette, state reader, lock, pane resolver |
| `sessions/` | Claude Code's hooks: per-session state, the fleet bar, notifications, tab labels |
| `pickers/` | The fzf popups: Alt a, Alt s, Alt /                              |
| `review/`    | Alt d: the read-only changed-files panel                         |
| `editor/`    | Alt e, Alt . and Alt ,: each window's own Neovim, in a pane      |
| `artifacts/` | Alt v and Alt V: Live-DOM HTML & SVG artifact viewer (`WKWebView`); the Stop hook that archives published artifacts |

## How a script finds the others

Each script lives one folder below this directory, so:

- **Same folder:** `"${BASH_SOURCE[0]%/*}/claude-x.sh"`
- **Another folder:** `"${BASH_SOURCE[0]%/*/*}/<folder>/claude-x.sh"`. Stripping
  two components gives this directory without a `..` in the path, so paths that
  are printed, logged or passed to a popup stay readable.
- **A script that calls into several folders** sets `HOOKS="${BASH_SOURCE[0]%/*/*}"`
  once and writes `"$HOOKS/<folder>/claude-x.sh"`. `claude-lib.sh` sets the same
  root as `CLAUDE_HOOKS`.

Both forms are relative to the script's own location, never to `$HOME`. That is
what lets the test rigs copy this tree into a sandbox and run it there. The two
exceptions are callers outside the tree: `tmux.conf` and `settings.json` name
`~/.claude/hooks/...` absolutely. The desktop (sketchybar, borders) no longer
calls into this tree at all: it lives in the mac-desktop-dotfiles repo, whose
`lib/desk-lib.sh` is its own copy of the palette and the lock (its
`tests/preflight.sh`, 4f).

## Rules every script here keeps

These come from `CLAUDE.md` and are enforced by `tests/preflight.sh`:

- The shebang is `#!/opt/homebrew/bin/bash`, which is bash 5.
- Every external call has a timeout: `ctmux`, or `"$CLAUDE_TIMEOUT" N`.
- Locks are `claude_lock`. A lock that is busy **exits**; it never queues.
- No literal tab anywhere; write `$'\t'`.
- In a `-F` format, `@claude-role` is the **last** field.
- Nothing registers a `PreToolUse` or `PostToolUse` hook.
