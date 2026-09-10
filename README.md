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
| 1 | Alt reaches tmux as Meta | **yes** — `Esc a` from a client fires `bind -n M-a`. iTerm2's Option→`Esc+` setting is still the human half |
| 2 | `$TMUX_PANE` inside a popup | **EMPTY.** `tmux display -p '#{pane_id}'` there answers `%0`, the pane the popup covers |
| 3 | Root-table bindings while a popup is open | **they do not fire.** Two `M-a` presses, one popup; the second went to the popup |
| 4 | Popup geometry from formats | **`-w '#{pane_width}'` is rejected** — `height invalid`, exit 1. Numbers only, and the border costs 2 |
| 5 | `tmux list-panes -a -F` (full field set, 2 panes) | **~6ms** (10 runs in 49ms) |
| 6 | Process creation | **~2ms** `/usr/bin/true`, **~2.4ms** `bash -c true` |

Probes 1–4 were marked unrunnable for most of this build, on the reasoning that
`display-popup` needs an attached client and a client needs a keyboard. **That was
wrong**, and it is worth knowing exactly how — see "A client without a keyboard".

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
| bash | 5.3.15 (brew) | ≥5 from brew | ok — installed 2026-09-10 |
| tmux | 3.5a | ≥3.3 | ok |
| nvim | 0.11.4 | ≥0.11 | ok |
| nvim config | **NvChad, the user's own** | the ported LazyVim tree | ⚠ see "the module cannot be found" |
| fzf | 0.66.0 | ≥0.44 | ok |
| delta | 0.19.2 | 0.19.2 | ok — upgraded 2026-09-10 |
| jq | 1.7.1-apple | current | ok |
| ripgrep | 15.1.0 | — | ok |
| fd | 10.5.0 | — | ok — installed 2026-09-10 |
| coreutils | present (`gtimeout`, `gstat`) | required | ok |
| CaskaydiaCove NF | installed | required | ok — 2026-09-10 |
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
   `Alt d` re-opens a fresh picker. **Built in Phase 4** — and the choice turned
   out to be forced rather than preferred: a tmux popup is modal and cannot be
   hidden, only closed.

### Still open — needed before Phase 5

6. **What to do about `~/.config/nvim`.** It is the user's own **NvChad**, and the
   handoff assumes a ported LazyVim tree lives there. Nothing is blocked today: the
   editor works with whatever config is live, because `claude-edit.sh` injects the
   RPC module through `package.preload` instead of installing it. Three ways to go,
   in order of preference:

   1. **Leave NvChad alone.** Phase 5's nvim bullet becomes a no-op; port only the
      keymap and option *decisions* it lists (`;` → `:`, `[e`/`]e` for move-line
      because `Alt j/k` belong to the multiplexer) into a file that can be sourced
      or ignored.
   2. **Port LazyVim under `NVIM_APPNAME=cockpit`**, so both configs coexist and
      `nvim` at the prompt stays NvChad.
   3. **Replace NvChad with the ported tree** — closest to the Windows machine, and
      the only option that touches a config the user already owns.

   Ask before assuming. `install.sh` refuses to clobber a real `~/.config/nvim`, and
   that refusal is deliberate, not an unfinished step.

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
  exits non-zero without one. A client *can* be attached from a non-interactive
  session after all — see below — which is what unblocked day-one probes 1–4.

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

## A client without a keyboard

`tmux attach` needs a real terminal on its stdin, and neither a pipe nor a file will
do — which is why four of the six day-one probes sat unrun and every popup was left
to a human. `script -q /dev/null tmux attach` looks like the answer and is not: it
fails with `tcgetattr/ioctl: Operation not supported on socket`, because `script`
itself wants a tty to copy *from*.

**`expect` is the answer, and it ships with macOS.** `spawn` allocates a pty and
becomes that terminal; `stty_init` sets the size before the spawn, so the client
attaches at the size asked for rather than 80x24. `tests/attach-client.exp` is nine
lines. And `send -- "\033a"` puts a real `Alt-a` in front of tmux **as a key press
from a client**, so it goes through the key tables — which `tmux send-keys` never
does, because that writes into a pane's tty and no binding ever sees it.

Four things fell out of it immediately, all measured 2026-09-10 against tmux 3.5a:

- **`display-popup` does not format-expand its shell-command.** From a real key
  press, `display-popup -E "... '#{pane_id}' ..."` delivered the literal four
  characters `#{pane_id}`. So the pane id every picker binding passes **never
  arrives**, and `claude-resolve.sh` was right to validate rather than trust it: the
  argument is discarded and the client is asked instead, which answers with the pane
  the popup covers. The bindings keep the argument — it costs nothing and would start
  working if tmux ever expands it — but it is inert today, and the fallback is the
  only live path.
- **`$TMUX_PANE` is not set inside a popup at all.** Empty, not wrong — so anything
  that read it would have got the empty string rather than a misleading answer.
- **A popup is modal, confirmed.** With one open, a second `M-a` did not fire the
  binding; the key went to the popup. That is what the `alt-a:abort` toggles inside
  fzf are for, and they are load-bearing rather than belt-and-braces.
- **Popup geometry is numbers, not formats**, and this is a correction to the
  handoff's Phase 4 recipe rather than a detail. `-w '#{pane_width}' -h
  '#{pane_height}'` exits 1 with `height invalid`. Fixed numbers work; `100%` works;
  and **the border costs two rows and two columns** — `-w 80 -h 49` gave the command
  inside a 78x47 terminal, and `-w 100% -h 100%` on a 200x50 client gave 198x48. A
  height larger than the client is refused outright (`height too large`), so
  `pane_height + 2` is not available for a full-height pane. Phase 4 has to read the
  geometry with `display -p` and pass integers.

## The editor is one Neovim, and the centre line is global

One `nvim --listen` in a window called `edit`, one tabpage per repo, and a
`--remote-ui` **view** of it beside every conversation. Measured here 2026-09-10 on a
scratch tmux server, two real panes:

| | `&columns` on the server |
|---|---|
| the host alone, in a 200-column pane | 200 |
| plus a view in a 60-column pane | **60** — and the host pane drew 60 of its 200 |
| the view's pane resized to 100 | 100 |
| the view's pane killed | **200 again** |

The TUI has no multigrid, so the server draws ONE grid at `min()` across every
attached UI. That is why the centre line is global: a narrow view drags every other
window's editor down with it, so there is one stored percentage and a press moves
every view.

**The last row is where this parts company with the Windows tree.** There the shrink
was *sticky* — closing a narrow UI re-raised nothing, and a whole apparatus existed to
reap orphaned 80x24 UIs and nudge the host back up through a temporary sibling pane.
tmux resizes every pane it owns, so a UI that never learns its size does not arise
here, and killing the narrow view restored the grid unaided. No reaper, no nudge, no
`_split_settle`.

## Three things about a Neovim socket on macOS

All measured 2026-09-10.

1. **A stale socket file makes `--listen` fail.** SIGKILL the server and the file
   stays; the next `--listen` exits 1 with `address already in use` on stderr. The
   file alone cannot say which case it is, and the probe can:
   `--remote-expr 1` exits **0** against a live server and **2** with
   `E247 ... connection refused` against a corpse. Stale is removed; **live is never
   evicted** — sending `:qa` to a socket nobody has verified is a stranger's editor
   away. `claude-edit.sh` takes a private name instead, records it, and removes its
   own socket on the way out so the stale path stays rare.

2. **The path is truncated at 104 bytes, silently.** `sun_path` is 104 on macOS and
   nvim does not check: given a 115-byte path it bound a socket at the first 104
   characters — a stray socket named after a *truncated parent directory* — and said
   nothing. It still worked, because the client truncates identically, so `ls` of the
   path you asked for reports nothing there while everything behaves. 34 bytes here,
   so it is a guard rather than a live problem; a long `$HOME` walks into it.

3. **`require('claude')` cannot be found on the runtimepath**, because the tree the
   handoff assumes is not the config that is live. `~/.config/nvim` is the user's own
   **NvChad**, `install.sh` refuses to clobber a real directory, and the editor still
   has to work. So `claude-edit.sh` injects the module before any config runs:

   ```
   nvim --cmd "lua package.preload['claude'] = loadfile(vim.env.CLAUDE_NVIM_LUA)"
   ```

   `package.preload` is `package.loaders[1]`, and neither thing a user config does to
   the module system touches it — lazy.nvim's `performance.rtp.reset` rewrites the
   runtimepath, and `vim.loader.enable()` replaces loaders 2 and 3. Verified against
   the real config: the server answered `require('claude').ping()` with NvChad fully
   loaded. The path travels in the **environment**, so no repo path has to survive a
   layer of Lua quoting.

## The symlink trap, found by its own test

`:tcd` stores the **resolved** path. A repo named `/var/folders/.../one` comes back
from `getcwd()` as `/private/var/folders/.../one`, so the module's own tabpage lookup
could not match the tabpage it had just set, and every open on that repo made another
one. `mktemp -d` produces exactly such a path — and so does anything under `/tmp`.
`norm()` resolves before comparing now, and `tests/editor-test.sh` asserts that a
second open of the same repo does **not** add a tabpage.

## What Phase 3 does not need, and the numbers that are why

**362 lines of code against 674** for the same six scripts, and none of the
difference is cleverness:

| Windows | here |
|---|---|
| `list-panes --json` ~500ms, so `claude-open.sh` cached the editor pane id, a per-tab view id, and a session tag on each, with a stale-record fallback for every one | ~6ms, so it asks every time. Nothing to invalidate, and the fast and slow paths cannot disagree about where Enter lands |
| the editor found by matching its command line, plus a marker file per helper | `@claude-role`, a tmux **pane option** — lives and dies with the pane, readable in one `list-panes -a`, no cleanup path to get wrong |
| `resize` only had increase/decrease, so the divider stepped toward a target, capped the steps, and reconciled the drift | `resize-pane -x N` is absolute. One call per view per press, landing on the number — and it works on a window the client is not looking at, in a session with **no client attached at all** |
| a clamped UI never re-raised itself | it does. See the table above |
| `Alt e` ran in a floating **pane**, so the resolver had to be taught to step past it | `run-shell -b` runs no pane at all |

Two tmux facts the shape rests on, both measured: `select-pane` on a pane in another
window exits 0 and does **not** bring that window forward — so the pair is
`select-window` then `select-pane`, and `select-window` takes a pane id, which is why
there is no window lookup. And `select-pane` **lifts a zoom** on the way in
(`window_zoomed_flag` 1 → 0), which is what lets `Alt e` put the editor away with a
zoom instead of a close.

## The review panel is the pane, which is how it follows the centre line

`Alt d` puts a popup over Claude's pane and stops there, so the editor stays readable
beside it. The handoff's recipe for that is

```
display-popup -E -x P -y 0 -w '#{pane_width}' -h '#{pane_height}'
```

and it does not work — **display-popup does not format-expand its size arguments**.
Driven from a real key press: `height invalid`, exit 1. So `claude-diff-popup.sh`
reads the geometry with one `display -p` and passes integers, and `Alt d` is bound to
`run-shell -b`, which *does* expand `#{pane_id}`.

**That accident is a simplification.** On the Windows machine the float knew nothing
about panes, so the panel's width was computed from the stored divider percentage and
the keybind's own literal percentages had to be kept in step with it — a pair preflight
had to pin. Here the conversation pane *is* Claude's side of the window, because
`claude-divider.sh` set it, so asking the pane is asking the centre line. Nothing
stores the panel's width and nothing can drift.

Two numbers to know. **The border costs two rows and two columns**: `-w 120 -h 49`
over a 120x49 pane gives the picker a 118x47 terminal. Asking for pane+2 to compensate
is not available — a popup taller than the client is refused outright (`height too
large`), and a full-height pane is already the client minus the status bar. And **a
popup is modal**: with one open no root binding fires, measured by sending two real
`Alt-d` presses through an attached client. That is why the second press has to be
`alt-d:abort` *inside* fzf, and why Enter is shape (a) — it opens the files, moves the
keyboard into the editor, and closes, because there is no third option where the
picker steps aside and stays alive.

## delta, and the flag that turned out not to need a decision

The preview passes `--syntax-theme ansi` over the top of this machine's
`delta.syntax-theme = Dracula`, because a command-line flag beats a config value
(measured: the same diff hashes identically through the config and through an explicit
`--syntax-theme Dracula`, and differently through `ansi`). The *layout* is left alone —
side-by-side is this user's own setting in this user's own diff tool.

`--max-line-length` is the wrap fix, and it looked as though it would have to be
conditional on that layout. A 400-character line, delta 0.19.2:

| | widest row | characters shown |
|---|---|---|
| unified, flag passed | 100 | 89 — truncated to fit |
| unified, flag omitted | **410** | 400 — overflows a 100-column pane |
| side-by-side, 82 columns | 82 | 204 either way — **identical** |
| side-by-side, 118 columns | 118 | 312 either way — **identical** |
| side-by-side, 200 columns | 200 | 378 with, 558 without |

delta's own `--wrap-max-lines` truncation reaches the line first at every width this
panel actually has, so the flag is inert in side-by-side and essential in unified. The
mode detection it would have needed — `delta --show-config`, 26ms on every press — was
built, measured, and then deleted. The two only part company on a preview wider than
about 190 columns holding a line longer than the flag's value.

**delta reads `~/.gitconfig` through `$HOME`**, not through `GIT_CONFIG_GLOBAL` — which
is how `tests/review-test.sh` pins the mode for its own assertions, and worth knowing
before writing a test whose result depends on whose machine it runs on.

## The trap that only a popup could hide

`claude-changed-files.sh` is **sourced**, so it sees the calling script's arguments as
its own — and its first line is "a repo was given, `cd` to it". `claude-diff.sh`'s `$1`
is a **pane id**: it `cd`-ed to `%0`, failed, and `exit 0`-ed out of the command
substitution. `files` came back empty, and the picker drew *"No changes"* over a dirty
tree, with nothing on stderr, because the failure is a deliberate `|| exit 0` inside
the helper.

On screen that is indistinguishable from a correct empty state. And this script only
ever runs inside a popup, which is not a pane — so there was nothing to `capture-pane`
and no output to read. It was found by tracing the script from inside the popup, and
it is why `claude-diff.sh` now clears its own positional parameters with `set --`
before sourcing anything, and why the picker has a `CLAUDE_DIFF_DRYRUN` that prints
the rows it would show.

## What still has no creator

**Nothing builds `main` or `edit` at session start.** iTerm2 runs `tmux new -A -s
claude` and window 1 is a plain shell; the launcher's `CLAUDE_LAUNCHER_STARTUP=1`
dashboard and the `edit` window both exist but nothing invokes them. Every path
through the editor creates the `edit` window on demand and places it after `main`, so
this costs one extra `Alt e` on a fresh session rather than a missing feature.

A `session-created` hook was the obvious fix and was **rejected**: `tmux -L <sock>
new-session` in `tests/pickers-test.sh` and `tests/editor-test.sh` loads the user's
own config, so the hook would fire on every scratch server and spawn editors inside
the test rigs. The session layout belongs with the iTerm2 profile command, which is
Round 0 of `MANUAL-TEST.md`.

## Status

**Cut over on 2026-09-10.** `~/.config/tmux/tmux.conf`, `~/.claude/settings.json`,
`~/.claude/hooks` and `~/.claude/themes` are symlinks into this repo;
`~/projects/terminalSetup`'s wiring is removed and its repo untouched. `~/.config/nvim`
is deliberately **not** linked — it is the user's own NvChad, `install.sh` refuses to
clobber a real directory, and the editor does not need it linked (decision 6 above).

Backup: `~/cockpit-cutover-backup-20260910-101625/`, plus `tmux.conf.pre-cockpit` and
`settings.json.pre-cockpit` beside their live paths. Rollback is in `MANUAL-TEST.md`.

### Where a new session picks up

1. **`bash tests/preflight.sh`.** It runs every rig — 38 checks plus the four suites,
   about four minutes, because two of those suites drive a real keyboard.
2. **The one open decision** is #6 above: what to do about `~/.config/nvim`. Ask.
3. **Phase 5** — labels, notifications, the Claude Code TUI theme, the status line,
   the shell, and nvim. `MAC-HANDOFF.md` in the Windows repo has the shopping list.
4. **`MANUAL-TEST.md`** is the user's, not yours, and it has shrunk to what genuinely
   needs a finger: the iTerm2 `Option` setting, the two-instance fleet cycle, and
   whether the widths and colours read well. Do not add to it anything
   `tests/attach-client.exp` could drive.

`tokyonightstorm.itermcolors` sits untracked in the repo root — the iTerm2 colour
scheme Round 0 asks you to import. `git add` it if it should be kept here.

**Phase 4 is built and pinned.** `claude-diff-popup.sh` (the geometry),
`claude-diff.sh` (the picker), `claude-diff-preview.sh` (delta, cached),
`claude-changed-files.sh`, and `Alt d`. `tests/review-test.sh` is 29 assertions over
four rigs, and the last one drives the whole gesture **at a real keyboard**: `Alt d`
draws the picker (read off the client's own pty, because a popup cannot be
capture-paned), `Alt d` again closes it, `Tab Tab Tab Enter` puts three files in the
editor in the order they were marked with the first on screen, and the next key
proves the popup is gone. A repo path containing both a single quote and parentheses
opens correctly, which the Windows version documented as a known break. All fifteen
checks have been broken on purpose — two of them turned out to be inert first, and
`tests/BROKEN-ON-PURPOSE.md` says why.

**Not verified: how it reads.** 118 columns of side-by-side delta is a judgement for
your eyes — Round 3c of `MANUAL-TEST.md`.

**Phase 3 is built and pinned.** `claude-edit.sh`, `claude-edit-attach.sh`,
`claude-open.sh`, `claude-split.sh`, `claude-edit-toggle.sh`, `claude-divider.sh`,
`nvim/lua/claude/init.lua`, and `Alt e` / `Alt .` / `Alt ,`. `tests/editor-test.sh`
runs four rigs, 63 assertions: the argv-to-expression path with no tmux at all; a
recording tmux stub for the calls that must **not** happen; a live nvim for the
module and the socket; and the whole flow on a real server with a **real attached
client** — no editor, `Alt e`, the window lands after `main`, the file is on screen,
the view attaches as a second UI at 79 of 200 columns, and `Alt e` again zooms it
away without closing it. Every check has been broken on purpose and watched to fail;
`tests/BROKEN-ON-PURPOSE.md` records all fourteen.

**Not verified: the keys themselves, and how it feels.** The scripts are driven
directly and the bindings are asserted to be in the root table, but `Alt e` has not
been pressed by a finger. That is Round 3b of `MANUAL-TEST.md`, and the
`:qa`-then-`Alt e` rebuild is the step worth doing first — it is the case that was
unrecoverable on the Windows machine.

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

**The popup wrapper is now measured too, and it changed two things.**
`tests/pickers-test.sh` still drives the real fzf in a real *pane*, because that is
where the picker logic lives — but with a client attachable (see "A client without a
keyboard") the popup itself was finally exercised, and it says the `#{pane_id}` those
bindings pass **never arrives**: `display-popup` does not expand formats in its
shell-command. The resolver validates rather than trusts, so the pickers have always
been taking the fallback and the fallback is right. Popup *geometry* is numbers only,
which is a correction Phase 4 has to build around rather than a detail.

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

**Preflight is clean** — 36 passed, 0 failed, 3 skipped, the three skips being
carriers that Phase 5 has not built yet. The four prerequisites it used to fail on
are installed:

```bash
brew install bash fd && brew upgrade git-delta && brew install --cask font-caskaydia-cove-nerd-font
```

`install.sh` refuses to do anything until brew bash exists, because every script
here names it by absolute path in its shebang.

Phase 5 next: labels, notifications, the Claude Code TUI theme, the status line, and
the shell — plus the LazyVim tree, which is the first thing here that has to decide
what to do about a config the user already owns.
