# How it was built

A short record of the build. Git history has the detail; `tests/BROKEN-ON-PURPOSE.md`
has every check and how it was made to fail. Assertion counts are as of each phase
and have grown since.

## Sources

- The Windows repo, read-only, at `~/Source/TerminalSetup-windows/`: commit
  `ed9a36d` (2026-09-10), the tree [MAC-HANDOFF.md](MAC-HANDOFF.md) describes.
- Its later state, `51202a9` (2026-09-24), arrived on 2026-09-26 at
  `~/Source/TerminalSetup-windows-current/TerminalSetup/`. The 38 commits between
  the two became a port backlog, ordered by decisions 8–15 on 2026-09-27 and removed
  on 2026-11-08; [../status.md](../status.md) lists what was left unbuilt in it.
- `~/projects/terminalSetup`, the smaller status indicator this replaced (decision 1).

## Phases

**Phase 0, the base.** `tmux/tmux.conf`, the palette, `install.sh`,
`tests/preflight.sh` and `tests/BROKEN-ON-PURPOSE.md`, plus the Claude Code TUI
theme. Preflight's missing prerequisites were installed with
`brew install bash fd && brew upgrade git-delta && brew install --cask font-caskaydia-cove-nerd-font`.
Cut over on 2026-09-10. A planned `nvim/lua/plugins/colorscheme.lua` carrier was
dropped from preflight's list rather than skipped forever, since `~/.config/nvim` is
the user's (decision 6).

**Phase 1, hooks and the fleet bar.** The hooks, state files, discovery, the
renderer, the Stop breadcrumb and `settings.json`. `tests/hooks-test.sh` drives a
recording tmux stub, because the claims that matter are about calls that must not
happen. The two-instance acceptance run is still open (status.md).

**Phase 2, the pickers.** Alt a, Alt s with a two-level RESUME, the menu (then
`Alt ?`), the repo scan and the popup bindings. The launcher builds its rows in 65ms
warm against 604ms on Windows, and the drill reaches a worktree's conversations, the
case that read as a lost session there. The pane resolver is ~30 lines against 380,
because a popup is not a pane and cannot be mistaken for the one it covers.
Attaching a client through `expect` later showed the popups had always been taking
the resolver's fallback, and that it was right.

**Phase 3, the editor.** Then one shared Neovim with a view beside each
conversation, 63 assertions over four rigs, including a real attached client. The
design has been replaced twice (decisions 24–26, then 30); the measurements that
shaped it are in [../macos-traps.md](../macos-traps.md), *Neovim*.

**Phase 4, the review panel.** `claude-diff-popup.sh`, `claude-diff-picker.sh`,
`claude-diff-preview.sh`, `claude-changed-files.sh` and Alt d. `tests/review-test.sh`
(29 assertions then) drives the whole gesture at a real keyboard: Alt d draws the
picker (read off the client's pty, since a popup cannot be `capture-pane`d), Alt d
closes it, `Tab Tab Tab Enter` puts three files in the editor in the order marked,
and the next key proves the popup is gone. A repo path holding both a single quote
and parentheses opens correctly, a known break on Windows.

**Phase 5, labels, notifications and the status line.**
`claude/statusline-command.sh`, `claude-notify.sh`, `claude-tab-label.sh`,
`claude-terminal-frontmost.sh`, the seam in `claude-record-state.sh` that reaches
the notifier and labeller, and `nvim/lua/claude/cockpit.lua`.
`tests/statusline-notify-label-test.sh` (then `phase5-test.sh`, 61 assertions over
five rigs). Found while building: the status line had been running under 3.2 bash,
`rename-window` format-expands its argument, and `rename-window` already turns
`automatic-rename` off ([../macos-traps.md](../macos-traps.md)). The last was found
by a mutation that could not make its check fail. The handoff, arriving after this
phase, found three more ([../macos-traps.md](../macos-traps.md), *Where the handoff
was wrong*).

**Phase 6, the status line's branch.** Branch by builtins, dirty marker by cached
`git` ([../decisions.md](../decisions.md), *The status line*). The rig changed shape
with it: section A had handed the script a path that did not exist and let a stubbed
`git` answer both halves, so the fixtures became real directories with hand-written
`.git` files, in the shapes `git worktree add` (absolute `gitdir:`) and
`git submodule add` (relative) produce. 68 assertions, 14 of which fail against the
previous implementation. Three findings, all in `tests/BROKEN-ON-PURPOSE.md`: the
redirection-order defect; a relative-`gitdir:` check that was inert because it ran
from the directory holding the `.git` file, where the right and wrong answers are the
same string; and a stale-cache check that aborted the script when its file was
missing, so a mutation aimed at a later check never ran.

## Since the phases

- 2026-09-27: the port backlog; `tests/mutation-test.sh`; hooks print nothing; the
  OSC 9 banner.
- 2026-09-29: the editor becomes its own iTerm2 window (decisions 24–26).
- 2026-10-04: the iTerm2 profile command and the plain second window (decision 28).
- 2026-10-11: Alt s shows NEW only; the menu moves to Alt /.
- 2026-10-25: the hooks are sorted into folders with specs (decision 29).
- 2026-11-06: a new session opens on the startup dashboard.
- 2026-11-08: one Neovim per window (decision 30).
- 2026-11-29: the desktop moves to mac-desktop-dotfiles; the clarity pass renames
  scripts and folders ([renames.md](renames.md)).
