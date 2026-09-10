# claude-cockpit

iTerm2 → tmux → Claude Code. A port of the Windows cockpit (Windows Terminal →
Zellij → Claude Code) described in `MAC-HANDOFF.md`.

Reference: the Windows repo, read-only, at `~/Source/TerminalSetup-windows/`.

Not to be confused with `~/projects/terminalSetup`, which is a smaller,
independently-built status indicator still installed and running on this
machine. It stays live until this repo replaces it. Its `DESIGN.md` carries
measured facts about *this* Mac's Claude Code TUI that the Windows repo does
not have — see "Conflicts with the handoff" below.

## Day-one measurements (2026-09-10)

The handoff's six verification steps. Later decisions cite these.

| # | Fact | Result |
|---|---|---|
| 1 | Alt reaches tmux as Meta | **not yet run** — needs a keyboard |
| 2 | `$TMUX_PANE` inside a popup | **not yet run** — `display-popup` needs an attached client |
| 3 | Root-table bindings while a popup is open | **not yet run** — needs a keyboard |
| 4 | Popup geometry from formats | **not yet run** — needs an attached client |
| 5 | `tmux list-panes -a -F` (full field set, 2 panes) | **~6ms** (10 runs in 49ms) |
| 6 | Process creation | **~2ms** `/usr/bin/true`, **~2.4ms** `bash -c true` |

Windows comparison: `list-panes --json` ~500ms, process creation ~70ms.

**Consequence of 5 and 6.** The caches that existed only to avoid a 500ms pane
list go: `.pane-tabs`, `.instances`, `.ctrl-bytes`, and the "sourced, not run"
contortions. Kept regardless: `.rendered` (the bar must be a `cat`),
`.resume-titles` (real work on any OS), the `git-refresh-<window>` breadcrumb.

macOS has no `/bin/true`; it is `/usr/bin/true`. The handoff's step 6 one-liner
fails silently-ish under zsh otherwise.

## Environment as measured

| Tool | Here | Handoff expects | |
|---|---|---|---|
| claude | **2.1.236** | 2.1.267 | ⚠ spinner row changed at 2.1.259 |
| bash | **3.2.57 only** | ≥5 from brew | ⚠ brew bash not installed |
| tmux | 3.5a | ≥3.3 | ok |
| nvim | 0.11.4 | ≥0.11 | ok |
| fzf | 0.66.0 | ≥0.44 | ok |
| delta | **0.18.2** | 0.19.2 | ⚠ `--max-line-length` behaviour pinned to 0.19 |
| jq | 1.7.1-apple | current | ok |
| ripgrep | 15.1.0 | — | ok |
| fd | **missing** | — | ⚠ |
| coreutils | present (`gtimeout`, `gstat`) | required | ok |
| CaskaydiaCove NF | **not installed** | required | ⚠ |
| dotnet | 10.0.102, no solutions on disk | — | dropped, see decisions |

## Decisions taken 2026-09-10

Beyond the handoff's own "do not re-litigate" list.

1. **New repo, old one keeps running.** `~/projects/terminalSetup` stays
   installed and functional until this replaces it, then is uninstalled by the
   procedure in its own README.
2. **Repo root: `~/projects`.** `CLAUDE_REPO_ROOTS=~/projects`, plus
   `<repo>/.claude/worktrees/*/`. At least one worktree exists today
   (`DevDash/.claude/worktrees/fix-eslint-and-ci`).
3. **Prefix: `Alt Space`.** Parity with Windows. Displaces the current
   `C-Space`, and `M-h`/`M-l` (today bound to prev/next-window) become the
   pane-focus-or-cross keys.
4. **No C#.** `nvim/lua/plugins/csharp.lua` and `after/queries/c_sharp/` are
   not ported. The SDK is installed but no `.sln`/`.csproj` exists under
   `~/projects`. MANUAL-TEST round 7 is skipped.
5. **`Alt d` Enter: shape (a) — opens and closes.**
   `enter:execute-silent(claude-open.sh <repo> {+2})+abort`, with
   `claude-open.sh` selecting the view so the keyboard lands in the editor.
   `Alt d` re-opens a fresh picker.

## Conflicts with the handoff, found on this machine

Both are TUI facts measured here against claude 2.1.236, and both are recorded
in `~/projects/terminalSetup/DESIGN.md` (see its 2026-09-06 addendum).

1. **`esc to interrupt` never appears.** Absent from every capture, idle and
   working alike, because a custom `statusLine` is configured — which it is, in
   `~/.claude/settings.json`. Half of the handoff's working-marker regex is
   therefore dead here.
2. **The spinner is not present for the whole turn.** It shows while the model
   is thinking and vanishes once output starts streaming. A detector that
   treats "no spinner" as "not working" reports idle through most of a long
   turn.

The existing repo's answer: hooks are authoritative and may only *promote*; the
spinner may only *demote*, and only when the heartbeat is also stale — because
streaming keeps the heartbeat fresh while showing no spinner, and thinking
shows a spinner while going silent. Each condition covers the other's blind
spot. That correction is worth carrying into this port, and the marker regex
must be re-measured against whatever `claude` version is current here.

## macOS / tmux gotchas measured here

Each of these contradicts or corrects something the handoff says. All measured on
this machine, 2026-09-10.

- **`~/.config/tmux/tmux.conf` beats `~/.tmux.conf`.** With both present on tmux
  3.5a the XDG path wins. The handoff says to symlink `~/.tmux.conf`; on a machine
  that already has an XDG config — this one does — that link is a silent no-op.
  `install.sh` targets the XDG path.
- **`pane-border-lines rounded` is not a valid value at any tmux version.** The
  handoff lists it as a reason tmux must be ≥ 3.3. Typed at a prompt it answers
  `unknown value: rounded` and exits 1; inside a config file the option is left at
  `single` and *the parse does not abort*. `rounded` is valid for **popup** borders
  only. Panes and popups match by colour instead, which was the actual goal. This
  is why preflight checks that every `set` reads back as written, rather than only
  that the file loads.
- **`/bin/true` does not exist on macOS.** It is `/usr/bin/true`. The handoff's
  fork-cost one-liner otherwise times 100 failed path lookups.
- **`sed` is aliased to GNU `gsed` in the interactive shell here.** So `sed -i` at
  the prompt behaves the GNU way, while the same line inside a script gets BSD
  `/usr/bin/sed` and needs `-i ''`. Scripts must not rely on the alias; the test
  rig uses `perl -pi -e`, which is the same either way.
- **`display-popup` needs an attached client.** It answers `no current client` and
  exits non-zero without one, and a client cannot be attached from a non-interactive
  agent session — which is why day-one probes 1–4 are still unrun.

## The working marker, measured here

The one fact in the handoff that could not be ported. It was measured against
Claude Code **2.1.267**; this machine runs **2.1.236** and the TUI differs.
Re-derived from 115 one-second captures of two live turns, 2026-09-10.

| Pattern | Missed working | False positives |
|---|---|---|
| the handoff's regex | 24 / 57 | 0 / 56 |
| + `· N shells still running` | 13 / 57 | 0 / 56 |
| + the bare spinner row (**shipped**) | **8 / 57** | 0 / 56 |

Two markers the Windows tree has never seen: the bare first-second spinner
(`✢ Tomfoolering…`, before the counter appears), and **`· N shells still
running`** — the only thing separating `✻ Baked for 13s · 1 shell still running`
(working) from `✻ Worked for 5s` (done). `esc to interrupt` appeared in **zero** of
115 frames; it is kept in the pattern only so a Claude Code upgrade does not
silently lose it.

**The eight residual misses are one continuous stretch, and they are the finding.**
During plain text streaming the TUI shows *no marker at all* — the row is simply
absent. So no pattern can reach zero, and the screen can never be the working
signal on its own:

| | heartbeat | screen | |
|---|---|---|---|
| streaming | fresh | silent | working |
| thinking | stale | loud | working |
| interrupted | stale | silent | **demote** |

Hooks promote; the screen may only demote, and only when the heartbeat agrees.
Each witness covers the other's blind spot. That is what the `MessageDisplay`
heartbeat buys, and it is a knowing exception to rule 5 taken with the number in
hand: **~11ms per bash-5 hook here against ~70ms on the machine the rule came
from**, and nothing at all when nothing is working.

Matched with bash's own `[[ =~ ]]`, not `grep` — `grep` on this machine resolves
to **ugrep 7.8.4**, while a hook under tmux's environment could get BSD
`/usr/bin/grep` instead. Bash's ERE is one engine, spawns no process, and scored
identically on the same 115 frames.

## Two more things the handoff assumes that are not true here

- **Claude Code 2.1.236 sets no terminal title that reaches tmux.** Measured across
  a whole turn: `#{pane_title}` stayed at the shell's own hostname while
  `#{pane_current_command}` did change to `claude`. The settings schema has
  `terminalTitleFromRename`, so the feature exists — it appears to postdate this
  build, and homebrew-cask has no newer one. Discovery does not need it (it keys on
  the state file and the command name, which fixes their finding 11 by
  construction), but **Phase 5's tab labelling has no source** until Claude Code is
  newer.
- **tmux escapes control characters in `-F` output.** A raw US (0x1f) separator
  comes back as the four literal characters `\037`, so a non-printable field
  separator is not available. The useful half: a tab inside a window name or path
  is escaped too, so a real tab can never appear *inside* a field — tab-splitting
  is safe as long as no empty field sits in the middle. Field order in
  `claude-live-panes.sh` is load-bearing for exactly this reason.

## The dash trap

Claude Code encodes a cwd into a project-directory name by replacing every
non-alphanumeric character with a dash. On this machine every cwd starts with `/`,
so **every project directory name starts with a dash**:

```
/Users/mk/projects/DevDash  ->  -Users-mk-projects-DevDash
```

Two commands in the launcher take those names as relative paths, and both read the
first one as an option bundle and failed into `2>/dev/null`:

| | symptom |
|---|---|
| `ls -t "${globs[@]}"` | `all` empty, so the RESUME group silently did not exist |
| `grep -m1 -H ... "${missing[@]}"` | every file cached as having no title — and a *negative* cache entry is remembered, so it stayed broken |

Both take `--` now. On the Windows machine the encoded names began with a drive
letter (`C--Source-Code-...`), so neither could ever fire there. `tests/pickers-test.sh`
builds its fixture with dash-leading directory names for exactly this reason.

## The locale trap

**`tmux list-panes -F` sanitises its output according to the locale.** Measured
2026-09-10, same tmux 3.5a, same format, same server:

```
LC_ALL=C          ->  %0_claude_claude_/Users/mk/projects/x_
LC_CTYPE=C.UTF-8  ->  %0<TAB>claude<TAB>claude<TAB>/Users/mk/projects/x<TAB>
```

Under `C`, a tab in the format comes back as an **underscore** — so the whole row
reads as one field, discovery matches nothing, and the bar draws `· claude idle`
with a live instance on screen. No error anywhere.

This is the production case, not a corner: **a tmux popup and a `#()` status command
inherit the tmux *server's* environment**, and nothing guarantees that carries a
locale. `claude-lib.sh` and `claude-fleet-update.sh` therefore set `LC_ALL=C.UTF-8`
themselves — which the working-marker regex needed anyway, since it anchors on a
multibyte glyph and needs character rather than byte semantics.

`tests/hooks-test.sh` runs discovery under `LC_ALL=C` and `POSIX` and asserts it
still returns rows.

**A related rule for anyone editing this repo, agent or otherwise: no file here may
contain a literal tab.** The tooling that maintains it turns a real tab in a command
string into an underscore — the same transformation, which meant every attempt to
reproduce the tmux bug was corrupted in the same way as the bug. Write `$'\t'`. This
is the local equivalent of the Windows repo's NO-BACKSLASH rule, and for the same
reason: a character that does not survive the boundary it is written through.

## Status

**Cut over on 2026-09-10.** `~/.config/tmux/tmux.conf`, `~/.claude/settings.json`,
`~/.claude/hooks` and `~/.claude/themes` are symlinks into this repo;
`~/projects/terminalSetup`'s wiring is removed and its repo untouched. `~/.config/nvim`
is deliberately **not** linked — the LazyVim tree is not built until Phase 5, and
`install.sh` refuses to clobber a real directory.

Backup: `~/cockpit-cutover-backup-20260910-101625/`, plus `tmux.conf.pre-cockpit` and
`settings.json.pre-cockpit` beside their live paths. Rollback is in `MANUAL-TEST.md`.

**`MANUAL-TEST.md` is the next thing to do**, and it is not optional: every popup is
unverified (`display-popup` needs an attached client) and the two-instance fleet
cycle has never been observed end to end.

**Phase 2 is built and pinned.** `Alt a` switcher, `Alt s` launcher with the
two-level RESUME, `Alt ?` menu, the repo scan and the popup bindings. The launcher
builds its rows in **65ms** warm, against 604ms on the Windows machine, and the
drill reaches a worktree's conversations — the case that read as a lost session
there.

The resolver is ~30 lines against 380, because a tmux popup is not a pane and so
cannot be mistaken for the pane it covers. Every binding passes `#{pane_id}`, and
the resolver **validates** it rather than trusting it, because whether tmux
format-expands a `display-popup` command is verification step 2 and that still
cannot be run without an attached client.

**Not verified: popup geometry, and anything needing a keypress.** `display-popup`
refuses without an attached client, so `tests/pickers-test.sh` drives the real fzf
in a real *pane* instead. The picker logic is covered; the popup wrapper is
MANUAL-TEST material.

**Phase 1 is built and pinned.** Hooks, state files, discovery, the fleet renderer,
the Stop breadcrumb, `settings.json`. `tests/hooks-test.sh` drives a recording tmux
stub, because the claims that matter are about calls that must *not* happen.

**Not yet done: the two-instance acceptance run end to end.** The individual pieces
are each verified — the renderer draws `👀 2` against two real Claude sessions, and
discovery finds both and excludes a plain shell — but a full
`👀 2 → ●1 👀 1 → ✅ label` cycle through this repo's own `settings.json` has not
been observed. Isolating it behind `CLAUDE_CONFIG_DIR` kept failing for unrelated
reasons (lost auth, a turn that ended in 0s), and running it for real means
cutting over from `~/projects/terminalSetup`. **That is the first item after
cutover**, not something to assume.

**Phase 0 is built and pinned.** `tmux/tmux.conf`, `claude/hooks/claude-theme.sh`,
`install.sh`, `tests/preflight.sh`, and `tests/BROKEN-ON-PURPOSE.md` — the record of
every check being made to fail on purpose.

Preflight passes except for four genuinely missing prerequisites:

```bash
brew install bash fd && brew upgrade git-delta && brew install --cask font-caskaydia-cove-nerd-font
```

`install.sh` refuses to do anything until brew bash exists, because every script
here names it by absolute path in its shebang.

Nothing is installed yet, so `~/projects/terminalSetup` is still the live system and
is untouched.

Phase 3 next: the editor — one Neovim run as a server, a `--remote-ui` view per
repo window, `Alt e`, and the global centre line.
