# macOS traps and measured facts

Things on this Mac that behave in a way you would not guess, each measured rather
than assumed. They are facts about macOS and the tools, not choices; the choices are
in [decisions.md](decisions.md). Unless a section says otherwise, the measurements
are from 2026-09-10 on tmux 3.5a, Claude Code 2.1.236 and nvim 0.11.4. `CLAUDE.md`
keeps a short list of the rules that follow from them.

## Day one: the handoff's six probes

| # | Fact | Result |
|---|---|---|
| 1 | Alt reaches tmux as Meta | yes: `Esc a` from a client fires `bind -n M-a`. iTerm2's Option → `Esc+` setting is the human half |
| 2 | `$TMUX_PANE` inside a popup | **empty**. `tmux display -p '#{pane_id}'` there answers the pane the popup covers |
| 3 | Root-table bindings while a popup is open | **they do not fire**: two `M-a` presses, one popup; the second key went to the popup |
| 4 | Popup geometry from formats | **rejected**: `-w '#{pane_width}'` gives `height invalid`, exit 1. Numbers only, and the border costs 2 |
| 5 | `tmux list-panes -a -F` (full field set, 2 panes) | ~6ms (10 runs in 49ms) |
| 6 | Process creation | ~2ms `/usr/bin/true`, ~2.4ms `bash -c true` |

On the Windows machine `list-panes --json` took ~500ms and creating a process ~70ms.
So the caches that existed only to avoid the pane list were not ported: `.pane-tabs`,
`.instances`, `.ctrl-bytes`, and scripts sourced rather than run. Kept regardless:
`.rendered` (the bar must be a `cat`), `.resume-titles` (real work on any OS) and the
`turn-ended-<window>` breadcrumb.

Probes 1–4 sat unrun for most of the build on the belief that a popup needs a
keyboard. It needs an attached client, and a client does not need a keyboard (*A
client without a keyboard*, below).

## The environment at the start

| Tool | Here | The handoff expected | |
|---|---|---|---|
| claude | 2.1.236 | 2.1.267 | the spinner row changed at 2.1.259 |
| bash | 5.3.15 (brew) | ≥ 5 from brew | |
| tmux | 3.5a | ≥ 3.3 | |
| nvim | 0.11.4 (0.12.6 by 2026-11) | ≥ 0.11 | |
| nvim config | the user's own: NvChad, LazyVim since 2026-09-25 | the ported LazyVim tree | decisions 6 and 7 |
| fzf | 0.66.0 | ≥ 0.44 | |
| delta | 0.19.2 | 0.19.2 | |
| jq | 1.7.1-apple | current | |
| ripgrep, fd | 15.1.0, 10.5.0 | | |
| coreutils | `gtimeout`, `gstat` | required | macOS has no `timeout`, and BSD `stat` has no `-c` |
| CaskaydiaCove Nerd Font | installed | required | |
| dotnet | 10.0.102, no solutions on disk | | decision 4 |

## Where the handoff was wrong

`docs/history/MAC-HANDOFF.md` was written on the Windows machine before any of this
existed, and was unreadable from this Mac until after Phase 5. These are the places
where measurement here overruled it; each is detailed further down.

- It says to symlink `~/.tmux.conf`. The XDG path wins (*tmux*).
- It gives `pane-border-lines rounded` as a reason to need tmux ≥ 3.3. That value is
  not valid for panes at any version (*tmux*).
- Its fork-cost one-liner uses `/bin/true`, which macOS does not have (*The shell*).
- Its Alt d recipe sizes a popup with `#{pane_width}`. Popups take numbers only
  (*Popups*).
- It takes a tab's topic from Claude Code's terminal title. No title reaches tmux on
  2.1.236 (*Claude Code*).
- Its working-marker regex was measured on 2.1.267. Here half of it never matches,
  and the spinner is absent for most of a turn (*The working marker*). Both facts are
  also in `~/projects/terminalSetup/DESIGN.md`, its 2026-09-06 addendum.

Three times it was right and the build was not, all found when it finally arrived
after Phase 5: the notifier deduped per session rather than per session per state;
`claude-terminal-frontmost.sh` had never been written (*Inert code*, below); and it
asked for the status line's branch by builtins (now built, [decisions.md](decisions.md),
*The status line*).

## The shell

- **`/bin/true` does not exist on macOS**; it is `/usr/bin/true`. The handoff's
  fork-cost one-liner otherwise times 100 failed lookups.
- **`sed` is aliased to GNU `gsed` in the interactive shell here**, so `sed -i` at
  the prompt behaves the GNU way while the same line in a script gets BSD
  `/usr/bin/sed` and needs `-i ''`. The test rigs use `perl -pi -e`, which is the same
  either way.
- **`grep` is ugrep 7.8.4** at the prompt, while a hook under tmux's environment may
  get BSD `/usr/bin/grep`. Anything load-bearing uses bash's own `[[ =~ ]]`: one
  engine, no process.
- **Redirections apply left to right.** `read -r x < "$f" 2>/dev/null` prints the
  open failure before `2>` has moved stderr, so `2>/dev/null` goes first. Found by a
  new status line check on its first run; Claude Code shows hook stderr.
- **A sourced file sees its caller's arguments.** `claude-changed-files.sh` is
  sourced and starts with "if a repo was given, `cd` to it". `claude-diff-picker.sh`'s
  `$1` is a pane id, so it `cd`-ed to `%0`, failed, and its deliberate `|| exit 0`
  emptied the list: the picker drew "No changes" over a dirty tree with nothing on
  stderr. It only runs inside a popup, which cannot be `capture-pane`d, so it was
  found by tracing. The picker now clears its arguments with `set --` before sourcing,
  and `CLAUDE_DIFF_DRYRUN` prints the rows it would show.
- **Invoking a script as `bash script.sh` ignores its shebang**, and `bash` without
  brew first on the PATH is 3.2. `statusLine.command` ran that way through Phases
  0–4 because preflight's shebang check only walked `.hooks`. Both are fixed.
- **iTerm2's PATH has no `/opt/homebrew/bin`**, and neither does the tmux server's,
  so scripts name tools absolutely, and the dashboard's fallback shell is a login
  shell.

## tmux

- **`~/.config/tmux/tmux.conf` beats `~/.tmux.conf`.** With both present the XDG path
  wins, so a `~/.tmux.conf` link on a machine that has an XDG config is a silent
  no-op. `install.sh` targets the XDG path.
- **`pane-border-lines rounded` is invalid for panes** at any version. Typed at a
  prompt it answers `unknown value: rounded`; in a config file the option stays
  `single` and the parse carries on. `rounded` is valid for popup borders only, so
  panes and popups match by colour instead. This is why preflight checks that every
  `set` reads back as written, not only that the file loads.
- **`-F` output escapes control characters.** A US (0x1f) separator comes back as the
  four characters `\037`, so no non-printable separator is available. A tab inside a
  window name or path is escaped too, so a real tab never appears inside a field and
  splitting on tab is safe, as long as no empty field sits in the middle: TAB is IFS
  whitespace, so an empty field shifts every later one left. That is why
  `@claude-role`, usually empty, is the last field in every format.
- **`select-pane` on a pane in another window** exits 0 and does not bring that window
  forward. The pair is `select-window` then `select-pane`; `select-window` takes a
  pane id, so no window lookup is needed. **`select-pane` lifts a zoom**
  (`window_zoomed_flag` 1 → 0).
- **`resize-pane -x N` is absolute**, and works on a window the client is not looking
  at, in a session with no client attached.
- **`rename-window` format-expands its argument**: renaming to `topic #{session_name}`
  stores the session's name. The name is then drawn through `#W`, where `#[fg=red]` is
  applied as style. A tab topic is the first thing typed into a session, so a prompt
  could put tmux state into a tab or restyle the bar. `#(shell command)` is not
  executed: `topic #(touch /tmp/PWNED)` stored `topic ` and no file appeared.
  `claude-tab-label.sh` doubles every `#`, and a test asserts it against a real
  server.
- **`rename-window` turns `automatic-rename` off** for that window (`show -wv` reads
  `on` before, `off` after), as does `new-window -n`. `tmux.conf` also sets it off
  globally. A scratch server started without `-f /dev/null` loads this repo's own
  `tmux.conf`, so it reports this repo's `off` as if it were tmux's default.
- **`display-message -t '=claude'` takes a pane target** and prints an empty line,
  exit 0; `=claude:` names the session (decision 28).

## The locale trap

`tmux list-panes -F` sanitises its output by locale:

```
LC_ALL=C          ->  %0_claude_claude_/Users/mk/projects/x_
LC_CTYPE=C.UTF-8  ->  %0<TAB>claude<TAB>claude<TAB>/Users/mk/projects/x<TAB>
```

Under `C` every tab in the format comes back as an underscore, the row reads as one
field, discovery matches nothing, and the bar draws `· claude idle` with Claude on
screen. No error anywhere. This is the ordinary case, not a corner: a popup and a
`#()` status command inherit the tmux **server's** environment, which may carry no
locale. So `claude-lib.sh`, which every script that calls tmux sources, sets
`LC_ALL=C.UTF-8` itself. The working-marker regex needs it anyway, because it anchors
on a multibyte glyph. `tests/hooks-test.sh` runs discovery under `LC_ALL=C` and
`POSIX`.

The same transformation is why no file here may hold a literal tab (`CLAUDE.md`): the
tooling that maintains the repo turns a real tab in a command string into an
underscore, so every attempt to reproduce the bug was corrupted the same way as the
bug. Write `$'\t'`. It is the local equivalent of the Windows repo's no-backslash
rule, for the same reason: a character that does not survive the boundary it is
written through.

## Popups

- **`display-popup` needs an attached client.** Without one it answers `no current
  client` and exits non-zero.
- **It does not format-expand its shell-command.** From a real key press,
  `display-popup -E "... '#{pane_id}' ..."` delivered the literal `#{pane_id}`. So
  the pane id every picker binding passes never arrives, and
  `claude-resolve-pane.sh` validates it and falls back to asking the client, which
  answers with the pane the popup covers. The bindings keep the argument: it costs
  nothing, and would start working if tmux ever expands it.
- **`$TMUX_PANE` is not set inside a popup**: empty, not wrong.
- **A popup is modal.** With one open, a second root-table key goes to the popup. So
  "press again to close" is `alt-a:abort` (and `alt-d`, `alt-s`) inside fzf, and Alt
  d's Enter has to close the picker (decision 5).
- **Geometry is numbers only**, and it does not format-expand its size arguments
  either: `-w '#{pane_width}' -h '#{pane_height}'` exits 1 with `height invalid`.
  Fixed numbers and `100%` work. **The border costs two rows and two columns**:
  `-w 80 -h 49` gives a 78x47 terminal, and `-w 100% -h 100%` on a 200x50 client gives
  198x48. A popup taller than the client is refused (`height too large`), so pane
  height + 2 is not available for a full-height pane.
- **`-y` is the popup's bottom edge, not its top; `-x` is its left.** Measured
  2026-12-15 on a scratch server, a client attached by `expect` and its output
  logged: `-x 5 -y 12 -w 20 -h 5` drew the frame on rows 7 to 11 (0-based), from
  column 5. tmux takes `-y` minus the height, and 0 when that is negative. So a popup
  laid over a pane at its `pane_top` lands right only while the pane starts at row 0,
  which is why the old full-pane artifact popup never showed it. Pass `top + h`
  (`claude-artifact-popup.sh`, decision 42). `review/claude-diff-popup.sh` still
  passes `pane_top`, correct for a conversation pane at the top of the window.
- **What a popup starts dies with it, unless it leaves the popup's terminal.**
  Measured 2026-12-15 on a scratch server with a client attached by `expect`: a child
  started in the background from a popup's command, `disown`ed, receives **SIGHUP**
  (then TERM) when the popup closes, because it still has the popup's pty as its
  controlling terminal. `disown` only stops the *shell* from passing on a hangup; this
  one comes from the terminal. A child that has called `setsid()` has no controlling
  terminal and receives nothing. macOS has no `setsid(1)`, so it is
  `/usr/bin/perl -MPOSIX -e 'POSIX::setsid(); exec ...'`. This is what made the
  picker's Enter open the viewer for a moment and lose it, leaving its socket behind:
  a viewer killed by a signal never removes it, while every clean exit does.
  `claude-artifact-open.sh` starts the viewer that way now. A binding run with
  `run-shell -b` (Alt v with one artifact) was never affected.

**Alt d follows the centre line for free.** `claude-diff-popup.sh` reads the
conversation pane's geometry with one `display -p` and passes integers; Alt d is
bound to `run-shell -b`, which does expand `#{pane_id}`. On Windows the float knew
nothing about panes, so its width was computed from the stored divider percentage and
kept in step with the binding's own numbers. Here the conversation pane is Claude's
side of the window, because `claude-divider.sh` set it, so nothing stores the
panel's width and nothing can drift.

## A client without a keyboard

`tmux attach` needs a real terminal on stdin; a pipe or a file will not do.
`script -q /dev/null tmux attach` fails with `tcgetattr/ioctl: Operation not
supported on socket`, because `script` itself wants a tty to copy from.

`expect` works, and ships with macOS. `spawn` allocates a pty and becomes the
terminal; `stty_init` sets the size before the spawn, so the client attaches at the
size asked for rather than 80x24. `tests/attach-client.exp` is nine lines. And
`send -- "\033a"` is a real Alt-a from a client, through the key tables, which
`tmux send-keys` never is: that writes into a pane's tty, and no binding sees it.
`tests/press-keys.exp` drives key sequences the same way.

A probe that cannot pass looks the same as a key that never came. The prefix is one:
tmux matches `M-Space` as the prefix before it looks in the root table, so
`bind -n M-Space display-message` never fires however the key arrives. Measured
2026-09-12 through `press-keys.exp`: `\033 ` left the root binding silent, and the
following `c` created a window (MANUAL-TEST.md Round 1).

## Claude Code

- **No terminal title reaches tmux** on 2.1.236. Across a whole turn `#{pane_title}`
  stayed the shell's hostname while `#{pane_current_command}` became `claude`. The
  settings schema has `terminalTitleFromRename`, which appears to postdate this
  build. Discovery does not need it: it keys on the state file and the command name.
  Tab topics come from the transcript instead,
  `~/.claude/projects/<encoded cwd>/<session>.jsonl`, whose first user message is
  fixed for the life of the conversation, which is what a label needs.
  `claude-record-state.sh` names its state file by session id, so a hook can find
  the transcript.
- **A `SessionStart` or `UserPromptSubmit` hook's stdout is added to the
  conversation.** Found on Windows in the Claude Code binary. The fleet bar printed
  its markup, so every prompt carried tmux colour codes into the model's context.
  Every hook here prints nothing, and `hooks-test.sh` runs each `settings.json`
  command and fails on any output.
- **Esc fires no `Stop` hook**, so an interrupted session's state file says `running`
  forever. The heartbeat exists for this.
- **Approving a permission prompt fires no `UserPromptSubmit`**, so nothing clears a
  notify marker between a permission prompt and the `done` that follows.
- **Running sessions pick up changed hook paths without a restart** (decision 29).
- **Every project directory name starts with a dash.** Claude Code encodes a cwd by
  replacing each non-alphanumeric with `-`, and every cwd starts with `/`:
  `/Users/mk/projects/myapp` → `-Users-mk-projects-myapp`. Two commands in the
  launcher took those names as relative paths and read them as option bundles, both
  failing into `2>/dev/null`: `ls -t "${globs[@]}"` came back empty, so the RESUME
  group did not exist, and `grep -m1 -H ... "${missing[@]}"` cached every file as
  having no title, a negative cache entry that kept it broken. Both take `--` now.
  On Windows the names began with a drive letter (`C--Source-...`), so neither could
  fire there. `tests/pickers-test.sh` builds its fixture with dash-leading names.

## The working marker

The handoff's marker regex was measured on Claude Code 2.1.267; this Mac ran 2.1.236.
Re-derived from 115 one-second captures of two live turns:

| Pattern | Missed working | False positives |
|---|---|---|
| the handoff's regex | 24 / 57 | 0 / 56 |
| + `· N shells still running` | 13 / 57 | 0 / 56 |
| + the bare spinner row (shipped) | **8 / 57** | 0 / 56 |

Two markers the Windows tree never saw: the bare first-second spinner
(`✢ Tomfoolering…`, before the counter appears), and `· N shells still running`, the
only thing separating `✻ Baked for 13s · 1 shell still running` (working) from
`✻ Worked for 5s` (done). `esc to interrupt` appeared in none of the 115 frames,
because a custom `statusLine` is configured; it stays in the pattern so an upgrade
cannot silently lose it. The rows are in `tests/fixtures/marker-rows.txt`.

The eight residual misses are one stretch: during plain text streaming the TUI shows
no marker at all. So no pattern reaches zero, and the screen cannot be the working
signal on its own:

| | heartbeat | screen | |
|---|---|---|---|
| streaming | fresh | silent | working |
| thinking | stale | spinner | working |
| interrupted | stale | silent | **demote** |

Hooks promote; the screen may only demote, and only when the heartbeat is also
stale. Each covers the other's blind spot. The heartbeat is the `MessageDisplay`
hook, which fires more than once a turn, a knowing exception to bounding the spawn
rate: about 11ms per bash-5 hook here against ~70ms on the machine the rule came
from, and nothing when nothing is working. The pattern is matched with bash's
`[[ =~ ]]`, which scored identically to `grep` on the same 115 frames.

## Neovim

### One server, many views

How the editor worked before decision 30, and why decision 30 uses separate nvims.
One `nvim --listen` with a `--remote-ui` view of it in a second pane, on a scratch
server (the test that measured this was removed with the shared server):

| | `&columns` on the server |
|---|---|
| the host alone, in a 200-column pane | 200 |
| plus a view in a 60-column pane | **60**, and the host pane drew 60 of its 200 |
| the view's pane resized to 100 | 100 |
| the view's pane killed | **200 again** |

The TUI has no multigrid, so the server draws one grid at the `min()` of every
attached UI: a narrow view drags every other window's editor down. On Windows the
shrink was sticky, and an apparatus existed to reap orphaned 80x24 UIs and nudge the
host back up. tmux resizes every pane it owns, so killing the narrow view restored
the grid unaided.

### The socket

- **A live socket makes `--listen` fail** with `address already in use`. A socket file
  alone cannot say whether its server is alive; `--remote-expr 1` exits 0 against a
  live server and 2 (`E247 ... connection refused`) against a dead one. A live socket
  is never evicted, since sending `:qa` to an unverified socket could close someone
  else's editor, so `claude-editor-pane.sh` takes a private name, records it, and
  removes its own socket on exit. On 0.11.4 a **stale** file also failed; nvim 0.12.6
  binds over it (re-measured 2026-11-08, `editor-test.sh` C 23 checks both).
- **The path is truncated at 104 bytes, silently.** `sun_path` is 104 on macOS and
  nvim does not check: given a 115-byte path it bound a socket at the first 104
  characters and said nothing. It still worked, because the client truncates the
  same way, while `ls` of the requested path showed nothing. Paths here are 34 bytes,
  so this is a guard; a long `$HOME` would hit it.
- **The RPC module cannot be found on the runtimepath**, because the live config is
  the user's own and is not linked from here. So `claude-editor-pane.sh` injects it
  before any config runs:

  ```
  nvim --cmd "lua package.preload['claude'] = loadfile(vim.env.CLAUDE_NVIM_LUA)"
  ```

  `package.preload` is `package.loaders[1]`, which neither thing a config does to the
  module system touches: lazy.nvim's `performance.rtp.reset` rewrites the
  runtimepath, and `vim.loader.enable()` replaces loaders 2 and 3. Verified with the
  user's config fully loaded. The path travels in the environment, so no repo path
  has to survive Lua quoting.

### Paths are resolved

`:tcd` stores the resolved path: a repo at `/var/folders/.../one` comes back from
`getcwd()` as `/private/var/folders/.../one`. The module's tabpage lookup could not
match the tabpage it had just set, so every open made another. `mktemp -d` and
anything under `/tmp` produce such paths. `norm()` resolves before comparing, which
still matters for comparing a repo with the editor's cwd now that tabpages are gone.

## The artifact viewer

### The folder watch

Measured 2026-12-06 with a throwaway Swift program: one file, `a.html`, a kqueue
watch (`DispatchSource.makeFileSystemObjectSource`) on the file and another on its
folder, three saves 0.3s apart.

| save | file watch | folder watch |
|---|---|---|
| first save by rename (write `a.html.tmp`, `rename` over `a.html`) | 1 event | 2 events |
| second save by rename | **0** | 2 |
| write in place | 0 | **0** |

A file watch holds the inode. After the first save by rename it watches a file that no
longer has a name, and it stays quiet for good. A folder watch sees every rename and
no write in place: the folder changes when an entry does, not when a file's contents
do. The viewer watches only the folder (`watchFile`), so it reloads on a save by
rename and **misses a save that writes in place**. Watching the file as well, and
re-arming that watch after each reload, should cover both; that is not built or
measured yet (status.md).

### Content rule lists

- **The `url-filter` regex has no alternation.** `^(file|about):` fails to compile
  with `WKErrorDomain` error 6; `^file:` compiles (measured 2026-12-06, Darwin 24.6).
  The viewer has one rule per scheme. Before that was found, the failed compile left
  the viewer on its failure page, and `artifacts-test.sh` D failed four checks at once.
- **Compiling is asynchronous.** A page loaded before the list is in place runs without
  it, so `loadArtifact` waits on `offlineReady`.

### yabai and the viewer's window

Measured 2026-12-12 against the viewer of decision 31, yabai v7 with bsp: launched
from a background process, the viewer's window was in `yabai -m query --windows` with
an empty `role` and `subrole`, `is-visible: false` and `can-resize: false`, and stayed
that way after the viewer brought itself to the front. yabai left it where it was
drawn (`y 0, h 1012`, against iTerm2 tiled at `y 38, h 964`). Other launches were
tiled, which squeezed iTerm2. The cause is not confirmed; the guess is that yabai
reads the window before the app has finished launching. Decision 32 takes the
question away: the viewer places itself and a `manage=off` rule keeps yabai out.

### Placing a float over another app's window

- **`CGWindowListCopyWindowInfo` gives any window's bounds with no grant.** Only
  `kCGWindowName` needs Screen Recording. The list runs front to back, so the first
  layer-0 window owned by the terminal's pid is the one in front.
- **`.optionOnScreenOnly` means the current Space.** With iTerm2 on another Space
  there is no match, and the viewer falls back to the screen (seen 2026-12-12 while
  the user was on another Space).
- **CG counts y down from the top of the primary screen; Cocoa counts up.** Cocoa's
  y is the primary screen's height minus CG's y minus the height.
- **A borderless window refuses key status** unless `canBecomeKey` is overridden, and
  then no key reaches the key monitor. **`performClose` on it only beeps**, because
  it has no close button to press; `close()` does it.

### Safari matches `'self'` to every origin on a `file:` page

Measured 2026-12-15, macOS 27.2.1, Safari and the viewer's WKWebView, with a page
opened from disk whose meta policy was the archive's (decision 36), a local copy of
Chart.js under `vendor/`, a `fetch` to `https://example.com` and a script from
jsDelivr. One probe page per policy:

| `default-src` | Safari: fetch and CDN script |
|---|---|
| `'self' file: data: blob: 'unsafe-inline' 'unsafe-eval'` (the first version) | **both went through** |
| `'self' 'unsafe-inline'` | **both went through** |
| `file: 'unsafe-inline'` | both blocked |
| `data: blob: 'unsafe-inline'` | both blocked |
| `'unsafe-inline'` | both blocked |
| `'none'` | the inline script and inline styles blocked too |

So the meta policy is enforced on a `file:` page, and `'self'` is what opens it: on
such a page Safari lets it match any origin. Without it, `file:` alone still loads
the `vendor/` copy and the chart draws, in Safari and in the viewer. In the viewer
the network lines passed either way, because its content rules block the network
before the policy is consulted; **only a browser shows whether the policy works.**

### The socket

The 104-byte `sun_path` limit in *Neovim, The socket* applies here too. nvim truncates
silently; the viewer refuses instead, in `claude-artifact-open.sh` (over 103 bytes,
`artifacts-test.sh` B) and again in `makeUnixAddr`. The path here is about 40 bytes.

## delta

- The preview passes `--syntax-theme ansi` over this machine's
  `delta.syntax-theme = Dracula`: a flag beats a config value (the same diff hashes
  identically through the config and an explicit `--syntax-theme Dracula`, and
  differently through `ansi`). The layout is left alone; side-by-side is the user's
  own setting.
- `--max-line-length` is the wrap fix, and turned out not to need to depend on the
  layout. A 400-character line, delta 0.19.2:

  | | widest row | characters shown |
  |---|---|---|
  | unified, flag passed | 100 | 89, truncated to fit |
  | unified, flag omitted | **410** | 400, overflowing a 100-column pane |
  | side-by-side, 82 columns | 82 | 204 either way |
  | side-by-side, 118 columns | 118 | 312 either way |
  | side-by-side, 200 columns | 200 | 378 with, 558 without |

  delta's own `--wrap-max-lines` reaches the line first at every width this panel
  has, so the flag is inert in side-by-side and essential in unified. Detecting the
  mode (`delta --show-config`, 26ms per press) was built, measured and deleted. The
  two differ only on a preview wider than about 190 columns holding a line longer
  than the flag's value.
- **delta reads `~/.gitconfig` through `$HOME`**, not `GIT_CONFIG_GLOBAL`, which is
  how `tests/review-test.sh` pins the mode.

## What the fast pane list made unnecessary

The editor scripts came to 362 lines against 674 on Windows for the same six
scripts (as of Phase 3), and none of the difference is cleverness:

| Windows | here |
|---|---|
| `list-panes --json` ~500ms, so the editor pane id, a per-tab view id and a session tag were cached, each with a stale-record fallback | ~6ms, so it asks every time; nothing to invalidate |
| the editor found by matching its command line, plus a marker file per helper | `@claude-role`, a pane option: lives and dies with the pane, read in one `list-panes -a` |
| resize had only increase/decrease, so the divider stepped toward a target and reconciled the drift | `resize-pane -x N` is absolute: one call, landing on the number |
| a clamped UI never re-raised itself | it does (*One server, many views*) |
| Alt e ran in a floating pane the resolver had to step past | `run-shell -b` runs no pane at all |

## Inert code

Two defects that no check could see, both since covered (`tests/BROKEN-ON-PURPOSE.md`):

- **An unbraced variable before a glyph.** Bash reads an identifier byte by byte, so
  in `CLIP="$CLIP…"` the ellipsis's first byte joined the name, and `set -u` aborted
  the Stop hook on the unset variable and stopped the bar updating. No locale
  prevents it; `${CLIP}` does. Only two named instances reach that
  line, and every rig rendered one; a hand-run of Round 2 on 2026-09-12 found it. It
  is braced now, with a two-instance rig and a repo-wide lint.
- **A seam whose missing helper made it true.** The handoff defines a done pane as
  viewed only if it is the active pane **and** the terminal is frontmost. The fleet
  bar called the helper as `[ ! -x "$fg" ] || "$fg"`, and the helper did not exist,
  so a focused pane counted as viewed with the terminal behind a browser. Now built
  as `claude-terminal-frontmost.sh` with three exit codes (yes, no, cannot tell),
  because its callers fail in opposite directions: the notifier notifies when it
  cannot tell, and the fleet bar declines to mark viewed.

## Zellij

Measured for the spike in `docs/handoff-zellij-spike.md`, on Zellij 0.46.1
(`~/.local/bin/zellij`), in throwaway `spike-` sessions with their own `--config`.
The live tmux session and `~/.config/zellij/config.kdl` were not touched. That config
sets no keybindings, so what it runs today is Zellij's `default` preset.

### Summary

As of 2026-12-20. Nothing measured blocks the switch. The keys from the iPad are still
unmeasured, and a bar drawn by a plugin (zjstatus or our own) was skipped by choice.

| `Multiplexer` method | Works | How | Cost |
|---|---|---|---|
| `current_pane` | yes | `$ZELLIJ_PANE_ID`, a bare number | none |
| `list_panes` | yes, but nothing like `@claude-role` | `zellij action list-panes --json` | 26ms (tmux 7ms) |
| `capture` | yes, hidden tabs too | `dump-screen --pane-id` | 25ms (tmux 7ms) |
| `set_title` | yes, hidden tabs too | `rename-tab --tab-id`, after a pane list to find the tab | 25ms, plus the list |
| `server_id` | yes | `$ZELLIJ_SESSION_ID`, not the session name | none |

| UI piece | Works | How |
|---|---|---|
| Keys | yes on this Mac | bind in `locked`; `Ctrl g` is the one key lost |
| Popups | yes, with a different design | floating panes; the script closes its own |
| Bar | yes | the built-in tab bar already shows each Claude's state |

What the adapter has to handle:

- Pane ids start again at 0 in every session and tab ids are reused, so saved state needs
  `$ZELLIJ_SESSION_ID` beside the pane id.
- A wrong pane, tab or session can exit 0. Check the output, not the exit code.
- A Zellij started inside a tmux pane passes `$TMUX_PANE` on, so test `$ZELLIJ` first.

### Keys

Measured 2026-12-19. `expect` spawned `zellij --config <scratch file> -s spike-... -n
<layout>` and sent raw key bytes; the one pane ran a Python reader that put its tty in
raw mode and logged every read. A bound key was given `WriteChars "<BOUND a>"`, so the
log shows whether Zellij took the key or passed it on.

- **Every chord the cockpit uses arrives and can be bound**: `Alt` with
  `a s d e v V / . , h j k l` and `Space`. All 14 fired their binding from the `Esc a`
  form iTerm2 sends with `Esc+`, and from the kitty form (`ESC [ 97 ; 3 u`). Both forms
  matter: Zellij switches the kitty protocol on at startup (`ESC [ > 1 u`) without
  asking first, so which one arrives is the terminal's choice.
- **iTerm2 is set correctly already.** Its two profiles both have `Option Key Sends` =
  2 (`Esc+`) and `Right Option Key Sends` = 0 (`defaults read
  com.googlecode.iterm2`), so left Option works and right Option types characters,
  as under tmux. `expect` stood in for iTerm2 here; no physical key was pressed.
- **In the default preset only `h j k l` are already taken**, and they do what the
  cockpit's do: `Alt h` / `Alt l` are `MoveFocusOrTab`, focus and then the next tab at
  the edge. The other ten are free. A binding of ours in `shared_except "locked"`
  replaces the default.
- **The default preset takes keys that belong to the application.** One session per
  key, these never reached the pane: `Ctrl` with `b g h n o p q s t`, and `Alt Up`,
  `Alt Down`, `Alt f i n o p`. So `Ctrl s` does not save in Neovim, `Ctrl n` / `Ctrl p`
  do not move in a picker, `Ctrl o` and `Alt Up` / `Alt Down` never reach Claude Code,
  and `Ctrl q` is bound to `Quit`.
- **`default_mode "locked"` gives back all but one.** In locked mode every `Ctrl`
  letter reached the pane except `Ctrl g`, the unlock key, as did `Alt Up`, `Alt Down`
  and `Alt p`. Bindings written in the `locked { }` block still fire. That is the
  nearest thing to this repo's rule that nothing on Ctrl reaches the multiplexer;
  freeing `Ctrl g` as well means unbinding it, which was not tried.
- **`Alt Space` works as a prefix.** `bind "Alt Space" { SwitchToMode "Tmux"; }` in the
  base mode, then `c` bound in `tmux { }` with a switch back: the first `c` fired the
  binding, the second reached the pane. It worked from both `normal` and `locked`.
  This is a mode, not a tmux prefix, so each binding has to switch back itself.
- **`Shift Enter` reaches a program that asks for the kitty protocol** (`ESC [ 13 ; 2
  u`, in both modes); one that does not ask gets a plain Enter. Claude Code asks, and
  its prompt adds a newline (*Hooks and Claude Code*, below).
- **A bare `Esc` is held for about 56ms** (56 to 59ms in four runs) while Zellij waits
  to see whether it starts a chord. Every other key took 0 to 1ms. This is tmux's
  `escape-time`, which `tmux.conf` lowers from 500ms for the same reason. No option for
  it appears in the `setup --dump-config` file.

**Not measured:** the same chords through Jump Desktop from the iPad, which needs the
user (`MANUAL-TEST.md`, Round 4a).

### Floating panes against tmux popups

Measured 2026-12-20, with real key presses from a client on a pty (140x40) and
`zellij action list-panes --json` read after each one. The tmux facts they are set
against are in *Popups* and *tmux*, above. The short version: a floating pane is an
ordinary pane drawn on top, not a popup, and three of the four tmux facts do not hold.

| | tmux popup | Zellij floating pane |
|---|---|---|
| Modal | yes: no root binding fires | **no**: every binding fires |
| Expands its command or size | no | no |
| Dies with its client | yes | **no**: it and its process stay, and are there on reattach |
| Needs an attached client | yes | **no** |
| `#` in a tab name | expanded, then applied as style | **stored as typed** |

- **fzf runs in one and closes it.** `Run "<script>" { floating true; close_on_exit
  true; }` opens fzf with the keyboard in it. Enter returned the picked row to the
  script (rc 0), and `alt-x:abort` closed the pane (rc 130). Focus went back to the
  pane underneath each time.
- **`alt-a:abort` inside fzf never fires when Zellij binds `Alt a`.** Not being modal
  cuts the other way: Zellij takes the key first, and a second `Alt a` opened a second
  picker over the first. Closing on the same key is the script's job. One that looked
  for another floating pane with its own name in its tab, closed it with `close-pane
  --pane-id` and exited, left no float and the right pane focused. Two `list-panes`
  calls, each piped to `jq`, took about 60ms in all.
- **Any other binding fires over an open picker too.** `WriteChars` on `Alt d` typed
  into fzf's query. `ToggleFloatingPanes` hid the picker with fzf still running, and
  typing then went to the pane below.
- **The picker can tell which pane it covers.** `$ZELLIJ_PANE_ID` inside it is its own
  id, where tmux's `$TMUX_PANE` is empty. The tiled pane underneath still reads
  `is_focused: true`, so the covered pane is the one that is focused, not floating, not
  a plugin, and in the same `tab_id`. With the right of two panes focused, that gave
  the right one. The trap is the same fact: with a picker open **two panes are
  focused**, so never take the first `is_focused` row.
- **Nothing is expanded.** `Run` passed `#{pane_id}`, `$HOME` and `{pane_id}` through
  as those characters.
- **Sizes are integers or percentages, and a bad one is ignored silently.** In
  `config.kdl` they must be **quoted**: `width "60"` gave 60 columns, while `width 60`
  gave the default, half the screen and centred, with no error. On the command line,
  `--width '#{pane_width}'` also gave the default and exit 0, where tmux refuses.
- **`-x` and `-y` are the top left corner**, so the `top + h` sum that tmux's `-y`
  needs goes away. The border costs two rows and two columns, as in tmux
  (`--borderless true` gives them back). Too big is clamped to the screen rather than
  refused: 200x99 gave 140x40.
- **Closing one sends SIGHUP to what it started**, as with a popup. A `disown`ed child
  got it; one that had called `setsid()` got nothing.
- **A tab name is plain text.** `rename-tab` stored `topic #{session_name}`,
  `x #[fg=red]y` and `#(touch ...)` unchanged, and no file appeared. Control characters
  are dropped: ESC, tab and newline all vanished, leaving `a[31mred`. So doubling `#`
  would be wrong here, showing two. `rename-pane` behaves the same. A name starting
  with a dash is refused (exit 2) unless it follows `--`. The built-in bar draws it as
  typed too (*The status bar*, below).
- **Every client on the session sees the float.** With two attached, it was drawn on
  both. A tmux popup belongs to one client.

### The status bar

Measured 2026-12-20. Clients were drawn inside a private tmux server (`tmux -L spike`) at
140x30, so `capture-pane` could read the real bar. CPU is the Zellij server's, from `ps`,
over 20 idle seconds.

| Route | Text we choose | Update to drawn | Idle CPU in 20s |
|---|---|---|---|
| No bar | | | 0.04s |
| Built-in tab bar, fed by OSC 7501 | no: a symbol per tab, and counts | 21 to 23ms | 0.04s |
| One-row pane running a program | yes, with colour | 14 to 22ms | 0.03s |
| zjstatus, or a plugin of our own | not measured | | |

- **The built-in tab bar is already a fleet line.** Zellij 0.46 takes a status from any
  program that prints `ESC ] 7501 ; state=<s> ESC \`, with `<s>` one of `working`,
  `blocked`, `done`, `error`, `idle`, `clear`. The tab gets `◐`, `●`, `✓` or `✗`, and the
  right end shows a count such as `● 1 need you`. `kind=permission` and a base64 `msg=`
  can be added. The format is in https://zellij.dev/documentation/inbox.html.
- **It does not show names or the message.** Today's `.rendered` names the instances that
  finished. Here the name is the tab's own, with the symbol beside it. The message is in
  `list-panes --json`, under `attention.text` and `program_status`.
- **`N running` in that corner counts sessions**, not Claudes. It read `2 running` with the
  spike's session and the user's alive.
- **A status stays until it is replaced.** Focusing the tab, leaving it, and starting
  another command in the pane all left `blocked` standing.
- **Tab names are drawn as typed**: `#{session_name}`, `#[fg=red]` and `{name}` appeared as
  those characters, and `日本語 👀` kept its width. A 60-character name was drawn in full.
- **A one-row pane can show `.rendered`.** The program was a Python stand-in waiting in
  `kqueue` on the file's folder, so nothing polls or spawns. Its costs are one process per
  tab (14MB each in Python), a `bar` row per tab in `list-panes`, and focus: `move-focus
  down` goes into it, where the plugin bars are skipped.
- **Plugins were skipped, by the user's choice (2026-12-20)**: the built-in bar covers most
  of the need, and a plugin of our own needs a Rust wasm target that is not installed.
- **zjstatus, from its own pages and not tested here**, is the one to try if the bar must
  show names. It is a third-party `.wasm` download (https://github.com/dj95/zjstatus). Text
  is pushed with `zellij pipe "zjstatus::pipe::pipe_<name>::<text>"`, so nothing polls; its
  command widget runs on an interval instead, which is a spawn rate. `#[fg=...]` in pushed
  text is applied only in its `dynamic` render mode, so user text would need care there, as
  in tmux. It asks for permissions, answered with `y` in its pane, again after each update.
  0.25.0 needs Zellij 0.45 or later; its pages do not mention 0.46.

### The CLI as an adapter

Measured 2026-12-20: 40 timed runs of each after one warm-up, from Python, in a session with
three tabs and four panes. Starting `/usr/bin/true` the same way took 2.8ms, which is in
every figure. tmux was read on the live server.

| Call | Median | p90 |
|---|---|---|
| `zellij --version` (startup alone) | 15.0ms | 15.4ms |
| `list-panes --json` | 25.9ms | 26.6ms |
| `list-tabs --json` | 25.0ms | 25.6ms |
| `dump-screen --pane-id`, hidden tab | 24.9ms | 25.5ms |
| `rename-tab --tab-id` | 25.1ms | 25.5ms |
| `rename-tab-by-id` | 25.1ms | 25.7ms |
| tmux `list-panes -a -F` | 7.1ms | 7.7ms |
| tmux `capture-pane -p` | 7.0ms | 7.5ms |

- **More than half of each call is the binary starting.** With 15 tabs `list-panes` took
  28.5ms; with no client attached, 28.2ms; from inside a pane, 26ms. Twenty at once
  finished in 112ms, all good.
- **`pane_cwd` and `pane_command` are current** 0.3s after a `cd` and after a new program
  starts. They describe what the shell ran: `bash -c 'cd /etc; python3 ...'` still read as
  `bash -c ...` in the old folder.
- **There is no field for a role.** `rename-pane` is the nearest thing: the name
  `role:editor` held when the program in the pane set its own title. It is also what the
  user sees on the frame. A pane opened with a command keeps it in `terminal_command`.
- **`is_focused` is per tab**, so every tab has at least one. The pane being looked at is
  also in the tab `list-tabs` calls `active`, and a float adds a second (see *Floating
  panes*).
- **`current-tab-info` never worked**: exit 2, `No active tab found for current client`,
  from outside and from inside a pane. Find the tab through the pane list.
- **Failures can look like success.** `dump-screen` on a missing pane printed an empty line
  and exited 0. `rename-tab` on a missing tab printed nothing and exited 0. With several
  sessions alive, `-s <a name that has gone>`, or no name from outside Zellij, printed the
  list of sessions and exited 0.
- **Ids.** A closed pane's id was not reused in its session; a closed tab's was (3, then 3
  again). `tab_id` survives `move-tab`. A second session, or a new one under an old name,
  starts its panes at 0 again.
- **`$ZELLIJ_SESSION_ID` is the server identity.** It names the server's socket, survives
  `rename-session`, and changed when a session was ended and made again under the same
  name. After a rename `$ZELLIJ_SESSION_NAME` is stale inside the panes: a bare `zellij
  action` there still worked, `-s "$ZELLIJ_SESSION_NAME"` did not. So call it bare.
- **`zellij events` could replace polling.** It prints one JSON line per change (tabs, panes,
  focus, cwd, command), starting with the whole state. A rename's event was there by the
  time the rename returned. It used no measurable CPU in 10 idle seconds and 20MB, and
  exited by itself when the session ended. It is one long-lived process per session.
- **`zellij subscribe` does not cover hidden tabs.** For a visible pane it sent 45 updates
  for 40 lines of output; for a pane in a hidden tab, none. `dump-screen` does read those.

### Newer commands

Checked 2026-12-30 on 0.46.1 (`--help`, and a throwaway background session with no client
attached). 0.46.2, from 2026-12-23, is the newest release: nearly all fixes, not installed here.

- **Creating prints an id.** `new-pane` printed `terminal_1` and `new-tab` printed `1`. But
  `list-panes --json` gives that pane as `"id": 1` with `"is_plugin": false`, and
  `$ZELLIJ_PANE_ID` is the bare number too, so pick one form and convert at the edge. A
  plugin pane can carry the same number: check `is_plugin`. `--pane-id` accepts both forms.
- **`--no-focus`** on `new-pane`, `new-tab` and `edit` leaves the focus where it is (0.45.0).
- **`send-keys`, `write-chars` and `paste` take `--pane-id`.** `send-keys` to a missing pane
  exited 0 and said nothing.
- **`show-` and `hide-floating-panes`:** the help says 0 changed, 2 already so, 1 tab not
  found. A missing tab printed `Tab not found` and exited **2**, so the code alone cannot tell
  those two apart.
- **`list-panes --json` also has** `tab_id`, `tab_name`, `exited`, `exit_status`,
  `pane_command` and `pane_cwd`. `terminal_command` is null for a plain shell; `pane_command`
  is not.
- **`new-pane --block-until-exit`** waits for the command. With `/usr/bin/false` it exited 1 and
  printed no id.
- **`events` takes `--type`, `--pane-id` and `--tab-id`.** The command itself is new in 0.46.1,
  so anything built on it needs that version.
- The changelog's `focus-pane-with-id` is `focus-pane-id` in 0.46.1.

### Hooks and Claude Code

Measured 2026-12-20 with Claude Code 2.1.353 on Haiku, started by the pane's own shell in a
tab that was not focused, with `--settings <scratch file>`. `CLAUDE*` and `TMUX*` were
removed from the environment first, because a session started from Claude Code's desktop app
carries `CLAUDE_CODE_DISABLE_TERMINAL_TITLE=1`, which Zellij's docs give as the off switch
for the reports below.

- **A hook knows its pane.** It saw `ZELLIJ_PANE_ID=1`, `ZELLIJ_SESSION_NAME`,
  `ZELLIJ_SESSION_ID` and `ZELLIJ=0`. Test that `$ZELLIJ` is set, not that it is true.
- **PATH held `~/.local/bin`**, so `zellij` was found. That came from the shell's startup
  files: Zellij itself had been started without it. The absolute path is still safer.
- **A hook can rename its own tab while another is focused.** Pane list, `jq`, then
  `rename-tab --tab-id`: right tab every time, focus unmoved, 81 to 86ms for the whole bash
  hook (188ms for the first).
- **A hook has no terminal.** `/dev/tty` gave `Device not configured`, so a hook cannot
  print OSC 7501 that way.
- **It does not need to: Claude Code reports its own state.** With no setup, `list-panes
  --json` showed `app: claude-code` going `Idle`, `Working`, `Done`, and at a permission
  prompt `Blocked`, `Permission`, `approve Bash: touch ...`. That was there at the first
  check, 2s in; the Notification hook came between 6 and 8s.
- **Esc is reported, which no hook does.** Esc in the middle of a turn fired no hook, as
  under tmux, but the status read `Idle` at the first check, 0.5s later. Esc at a permission
  prompt did the same. The fleet bar's heartbeat and screen check exist for this case.
- **The live hooks load as well.** `--settings` adds to `~/.claude/settings.json`: the debug
  log of one start and exit showed `claude-record-state.sh`, `claude-fleet-bar.sh` and the
  archive hook running. With no `$TMUX_PANE` the state writer exits, and no state file
  appeared or went. So a Claude in Zellij is missing from today's bar.
- **`$TMUX_PANE` leaks.** Zellij started from a tmux pane passed `TMUX` and `TMUX_PANE` to
  its own panes. A Claude there would be recorded as that tmux pane.
- **`Shift Enter` adds a newline** in Claude Code's prompt, from the kitty form.
