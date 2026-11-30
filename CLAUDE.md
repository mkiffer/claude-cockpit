# Working in this repo

Every line here either prevents damage or says where to look. **Nothing here is a
summary** — this file is loaded into every session, so anything restated becomes a
second place for it to drift. Facts live in one place and this file points at it.

## Start here

```bash
bash tests/preflight.sh
```

It prints its own pass count. **Do not hardcode that number anywhere**, including
here. If it is clean, `docs/status.md` says what is built, what is next, and what is
closed and not to be reopened without asking; `MANUAL-TEST.md` holds the checks that
need a human. Why things are the way they are is `docs/decisions.md` (code cites it
by number, so never renumber it), and what was measured is `docs/macos-traps.md`.
What each script under `claude/hooks/` is **supposed** to do is in its folder's
`SPEC.md`, and
`claude/hooks/SPEC.md` is the map. Change a script's contract and you change its
spec in the same commit.

`docs/history/MAC-HANDOFF.md` is the original specification, and it is **history,
not instructions** — it was written on the Windows machine before any of this existed
and several of its claims are false on this hardware. Where it and the code disagree,
`docs/macos-traps.md` (*Where the handoff was wrong*) says which is right and why.

## The repo IS the machine. Editing it changes the live system.

The inverse of the Windows tree, which was a mirror. Here `~/.config/tmux/tmux.conf`,
`~/.claude/hooks`, `~/.claude/settings.json`, `~/.claude/themes` and
`~/.claude/statusline-command.sh` are **symlinks into this repo** — `install.sh` made
them, and there is no sync script. Edit the repo and it is live on the next keypress.

So: a broken script here is a broken cockpit *now*, and `git checkout` is the undo.
Rollback of the whole cutover is in `MANUAL-TEST.md`. For the same reason `git status`
is expected to be dirty between pieces of work: committing is bookkeeping, not
deployment. History is linear on `main`.

## Things that are not yours to clobber

- **`~/.config/nvim` is the user's own config** — NvChad until 2026-09-25, a
  standalone LazyVim since (decision 7). `install.sh` deliberately does not
  link `nvim/` over it, and the RPC module is injected with `--cmd package.preload`
  rather than installed. **Settled in Phase 5 and not to be reopened without asking:**
  `nvim/lua/claude/cockpit.lua` is opt-in and installed by nothing.
- **`~/.zshrc`, `~/.zprofile` and `~/.p10k.zsh` are theirs.** No carrier here has
  ever owned them and none should. The handoff's shell bullet asked for exactly
  one thing — `zoxide init` **without** `--cmd cd`, because every hook uses plain
  `cd` — and `~/.zshrc` already did it before this repo existed. There is nothing
  left to build here.
- **`~/.gitconfig` is theirs too.** The diff preview overrides the *colours* it needs
  and leaves the *layout* alone.
- `~/projects/terminalSetup` is the system this replaced. Its wiring is removed; the
  repo itself is untouched and stays that way.

## bash 5, by absolute path, in every shebang

macOS ships bash **3.2** — no `declare -A`, no `mapfile`, no `printf -v`, no `${x,,}`.
Every script here is `#!/opt/homebrew/bin/bash`, because a hook or a tmux `#()`
command does not reliably inherit an interactive shell's PATH. `tests/preflight.sh`
is the one exception and must stay 3.2-safe: its job includes telling you brew bash
is missing.

`gtimeout` and `gstat`, not `timeout` and `stat`. BSD `sed -i` needs `''`; the rigs
use `perl -pi -e` instead. `grep` here resolves to ugrep — never depend on which
dialect you got.

## No literal tab in any file

The tooling that maintains this repo turns a real tab in a command string into an
**underscore** — the same transformation tmux applies under `LC_ALL=C`, which is why
every attempt to reproduce that bug was corrupted in the way the bug was. Write
`$'\t'`. Preflight fails on any literal tab.

Related, and load-bearing: `claude-lib.sh` forces `LC_ALL=C.UTF-8`, and **the
`@claude-role` field goes LAST in every `-F` format** because TAB is IFS whitespace
and an empty field in the middle silently shifts every later field left. Both traps
are written up in `docs/macos-traps.md`.

## Bound the spawn rate

Inherited discipline from a machine that crashed twice on process-spawn pile-up: an
atomic `mkdir` lock; a lock that **exits** rather than queues; a timeout on every
external call; hot paths read a cache rather than spawn; and bound the spawn *rate*,
not just the work. A poll loop inside a long-lived pane is a spawn rate. So is a
render hook.

`PreToolUse`/`PostToolUse` hooks are **permanently removed** — they fire once per
tool call. Preflight section 5 is the regression test. Do not weaken it.

The pane list costs ~6ms here against ~500ms on the Windows machine, so most of that
tree's caching is deliberately absent. Measure before reintroducing any of it.

## Four tmux facts, measured here

Measured, not assumed — the details are in `docs/macos-traps.md`.

1. **`display-popup` does not format-expand its shell-command or its size
   arguments.** The `#{pane_id}` a popup binding passes never arrives; the resolver
   validates rather than trusts. Geometry must be integers a script computed.
2. **A popup is modal.** While one is open no root binding fires, so every "press it
   again to close" lives inside fzf as `alt-X:abort`.
3. **A popup belongs to its client and dies with it.** This bites tests hardest: a
   check that acts in one client attachment and asserts in the next cannot see a
   popup at all.
4. **`rename-window` DOES format-expand its argument, and a window name is drawn
   through `#W`.** So user text going into a tmux name is a format string twice
   over: `#{...}` is expanded on the way in, and `#[fg=red]` is applied as *style*
   on the way out. **Double every `#`** — `claude-tab-label.sh` is the one place
   this arises today and it is written up there. `#(shell command)` is *not*
   executed by `rename-window`; that was checked hardest, because it is the form
   that would be a real injection.

## You can attach a client without a keyboard

`tests/attach-client.exp` and `tests/press-keys.exp`. `expect` spawns the pty that
`tmux attach` insists on, and `send -- "\033d"` is a real `Alt-d` through the key
tables — which `tmux send-keys` can never be, because that writes into a pane's tty
and no binding sees it.

**So do not write "this needs a human" without trying.** Four of the six day-one
probes sat unrun on that assumption and all four were answerable.

`MANUAL-TEST.md` is the user's. Add to it only what `expect` cannot drive, and never
tick its boxes: an assistant cannot attest to a check a person performed.

## A check that cannot fail is worse than none

`tests/BROKEN-ON-PURPOSE.md` records every check in this repo being made to fail by
breaking its subject. **Add to it whenever you add a check**, and confirm the
mutation actually landed. Four ways a check turns out to be inert, all of which have
happened here and all of which look identical to a passing check:

- **the mutation did not apply** — an anchor that missed, so nothing changed;
- **it applied and changed nothing** — the subject was already dead code, or the two
  states are indistinguishable where the check looks;
- **the harness destroyed the subject** between the action and the assertion;
- **the check matches prose** — a `grep` for a name that also appears in the
  comments explaining that name. This repo is mostly comments, so this one is easy.

Each of those has cost a real check. Phase 5's write-up names which was which.
