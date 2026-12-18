# Decisions

Why the cockpit is the way it is. Code comments, tests and the specs cite these by
number ("decision 30"), so the numbers are stable: they are in the order the
decisions were taken, grouped here by topic. Numbers 16–23 and 27, and half of 28,
belong to the desktop and moved to the mac-desktop-dotfiles repo (see the end).

Measured facts the decisions rest on are in [macos-traps.md](macos-traps.md). Open
work is in [status.md](status.md).

## The repo and how it is worked on

**1. A new repo; the old one kept running until this replaced it.**
`~/projects/terminalSetup`, a smaller status indicator built independently, stayed
installed until the cutover on 2026-09-10. Its wiring was then removed by the
procedure in its own README; the repo itself is untouched. Its `DESIGN.md` has
measured facts about this Mac's Claude Code TUI that the Windows repo does not
([macos-traps.md](macos-traps.md), *Where the handoff was wrong*).

**2. Repos live under `~/projects`.** `CLAUDE_REPO_ROOTS` defaults to `~/projects`
(`;`-separated if you want more), and `<repo>/.claude/worktrees/*/` counts as well,
so a worktree's conversations show under its repo (the first one seen was
`myapp/.claude/worktrees/fix-eslint-and-ci`).

**4. No C#.** The Windows tree's C# support (`nvim/lua/plugins/csharp.lua`,
`after/queries/c_sharp/`, build-and-run from the editor, `:CsSolution`) was not
ported: the .NET SDK is installed but there is no `.sln` or `.csproj` under
`~/projects`. MANUAL-TEST round 7 is skipped for the same reason.

**14. Of the Windows suite tooling, only `tests/mutation-test.sh`.** It keeps every
deliberate breakage runnable, where `tests/BROKEN-ON-PURPOSE.md` keeps it as prose.
It is not part of preflight, because its baselines alone run four suites. The rest
(preflight split into one file per section, `--strict` counting skips,
`docs-check.sh`, an `INDEX.md`) was built on Windows at 2,700 lines of preflight, and
waits until this one is long enough to need it.

**15. Manual rounds interleaved with the port backlog** (2026-09-27): Round 5b with
the hook-stdout fix, Rounds 2, 5a, 5c and 5d after the hook paths settled. The
backlog has since been removed ([status.md](status.md) says what was left in it).

**29. `claude/hooks/` has five folders, each with a `SPEC.md`** (2026-10-25, the
user's grouping): `lib/`, `sessions/`, `pickers/`, `review/` and `editor/`. Each spec
says how its scripts are called, what they read and write, and what must hold.
`claude/hooks/SPEC.md` is the index and sets the one rule for paths: a sibling is
`${BASH_SOURCE[0]%/*}/`, anything in another folder is
`${BASH_SOURCE[0]%/*/*}/<folder>/`. Stripping two components gives the hooks root
without a `..`.

- `~/.claude/hooks` is still the one symlink, so `install.sh` did not change. Every
  caller outside the tree names the folder: `tmux.conf` and `settings.json`.
- The test rigs copy the tree with `cp -R`, not a `hooks/*.sh` glob, which now
  matches nothing.
- Running Claude sessions picked up the new hook paths without a restart. tmux did
  not: its bindings named the old paths until `tmux source-file`.
- Preflight checks that every hook script has a section in its folder's `SPEC.md`
  and every section names a script that exists.

## Keys and pickers

**3. The prefix is Alt Space**, for parity with Windows. It displaced `C-Space`, and
`M-h`/`M-l`, which had been previous/next window, became focus-or-cross: they move
between panes and cross into the next window at the edge.

**5. Alt d's Enter opens the files and closes the picker** ("shape (a)"):
`enter:execute-silent(claude-editor-open.sh <repo> {+2})+abort`, with
`claude-editor-open.sh` moving the keyboard into the editor. Alt d opens a fresh
picker each time. The choice turned out to be forced rather than preferred: a tmux
popup is modal and cannot be hidden, only closed, so a panel that steps aside and
keeps its state is not available.

**11. The pickers are modal, as on Windows.** Each opens in normal mode (`j`/`k`
move, `i` or `/` filters, `Esc` steps back, a second `Esc` closes). The iPad's Magic
Keyboard has a real `Esc`, so the design works from both keyboards the user drives
this Mac with. Two things carried over from Windows rather than rediscovered:
`unbind(esc)` leaves the key inert rather than restoring abort, so a two-meaning
`Esc` needs fzf's `transform` (one process per `Esc`); and `h` at the launcher's top
level is deliberately inert, because `Esc` there can drop to a bare shell.

Related, from 2026-10-11: **Alt s shows NEW rows only**, one per repo. LIVE is Alt a's
job, and the LIVE / RESUME / NEW groups survive only on the startup dashboard. The
menu moved from `Alt ?` to `Alt /` the same day.

**40. Alt /'s rows are tmux.conf's `-N` notes, and Enter presses the key**
(2026-12-13, the user's choice over a hint pane or a cockpit section in the desktop
keys sheet). The menu's own table had already drifted: it named `Alt Space '` for
*back to the previous window*, which is bound on `l`. Now each binding carries
`-N "GROUP: label"`, the menu reads them back with `list-keys -N`, and Enter replays
the key with `send-keys -K`. So the
menu no longer needs to know what any key does. The cost is the one row that had no
key: *mouse mode* is gone from the menu, because a row is now a key.

## Sessions, windows and notifications

**9. Every session boots the system; a second iTerm2 window is a plain shell.** The
iTerm2 profile command is `iterm/cockpit-window.sh`. With no `claude` session it
creates one, opening a window called `main` on the startup dashboard (since
2026-11-06), so a reboot lands on what can be resumed. With a `claude` that nobody is
attached to, it attaches. With a client already attached, it starts a login shell
with no tmux, so a second window does not mirror the first. This originally said a
grouped session; that was never built, and decision 28 chose the plain shell. There
is deliberately no `session-created` hook ([status.md](status.md), *What has no
creator*).

**10. The state record's tag would be the server, `#{pid}.#{start_time}`, not the
session name.** Measured 2026-09-27 on a `-f /dev/null` scratch server: a grouped
session reports the same `#{pid}` and `#{start_time}` as `claude` and a different
`#{session_name}`, so a tag naming the session would make rows written from
`claude-2` look foreign. **Not built**: state files are still `state|epoch|pane|cwd`
with no tag ([status.md](status.md)).

**12. `tab-aliases` stays as built.** The handoff wanted a tab's alias resolved from
an alias file, walking up the cwd. This takes it from the window's own name instead,
which keeps the launcher's `~2` and makes relabelling idempotent. Its one gap, a
session started below a repo root, does not come up: the user does not start Claude
there.

**13. Every permission prompt notifies**, behind the same foreground gate, while the
bar's marker stays once per state. The user is often on the iPad away from the pane,
and a silent second prompt blocks the whole turn. **Not built**: notify markers are
still once per session per state, so a second permission prompt in one turn is
silent ([status.md](status.md)).

**28. A second iTerm2 window is plain zsh** (2026-10-04, the user's choices in an
interview).

- The mirror was the profile command, not tmux: the *Claude Copilot* profile still
  ran `tmux new -A -s claude`, so every window attached the same session. It now
  runs `iterm/cockpit-window.sh` (decision 9). Preflight 1b reads the default
  profile's command out of iTerm2's plist, because this stayed unset for weeks while
  decision 9 described the fix.
- `display-message -t '=claude'` is a trap: it takes a pane target, and printed an
  empty line with exit 0 with `claude` attached. Read as "nobody attached", that
  would have brought the mirror back. `=claude:` prints `1`.
- The app keys and the rest of this decision are the desktop's (see the end).

Notifications themselves: the banner is iTerm2's, an OSC 9 escape written to the most
recently active client's tty. It was `osascript` until 2026-09-27, when Round 5b
found that macOS attributes those banners to Script Editor, which never appears in
this Mac's Notifications settings, so every banner was dropped with nothing to grant.

## The editor

**6. `~/.config/nvim` is left alone.** It is the user's own config, and of the three
options offered on 2026-09-10 the user took the first: leave it, and put only the
keymap and option decisions into `nvim/lua/claude/cockpit.lua`, which is opt-in and
installed by nothing. `install.sh` will not link over that path. The editor's RPC
module is injected with `--cmd package.preload` instead of being installed
([macos-traps.md](macos-traps.md), *Neovim*).

`cockpit.lua` carries the `;` → `:` map, which is preference, and `[e`/`]e` to move a
line, which is not: the usual keys for that, Alt j/k, are tmux root bindings here and
never reach Neovim. It also holds the list of every Alt chord tmux takes, and
`require('claude.cockpit').check()` reports which of your own mappings can never
fire. Preflight checks that list against `tmux.conf` in both directions. To opt in,
with this repo's `nvim/lua` on the runtimepath, end your `init.lua` with:

```lua
pcall(function() require('claude.cockpit').setup() end)
```

**7. `~/.config/nvim` is now LazyVim, still the user's and still not in this repo**
(2026-09-25). The user replaced NvChad with a standalone LazyVim starter. NvChad was
moved aside to `*.nvchad-20260925` under `~/.config`, `~/.local/share`,
`~/.local/state` and `~/.cache`; renaming them back is the rollback. Decision 6
otherwise stands. The config opts in to `claude.cockpit` from its own
`lua/config/keymaps.lua` and turns off flash's `;` so the `;` → `:` map lands; `[e`/`]e`
there replace LazyVim's jump-to-error, and `[d`/`]d` still jump diagnostics.

**30. One Neovim per tmux window, in a pane on the right of the conversation**
(2026-11-08, the user's request: "I would like each session to own its own nvim
editor rather than having one editor serve all sessions"). It replaced decisions
24–26 in a straight cutover, with `git checkout` as the undo. The contract is
`claude/hooks/editor/SPEC.md`.

- **Per window, not per repo.** Two conversations in one repo have two editors.
  `main` and plain shell windows can have one too; Alt e refuses no window.
- **Built lazily, gone with the window.** The first Alt e, or Alt d's Enter, splits
  the editor off the pane it was pressed in; closing the window hangs its nvim up.
  Nothing starts for a window you never edit in, so the per-editor cost (each nvim
  starts its own language servers) was accepted with no cap and no idle reaper. A
  reaper would be a timer, which is a spawn rate.
- **Opens are routed by origin.** `claude-editor-open.sh` uses the editor in the
  origin pane's window and nothing else, and builds one if there is none.
- **Alt e moves the keyboard; both panes stay on screen.** Alt h and Alt l cross
  between them as panes. No Neovim keymaps are needed, because tmux takes every
  root-table Alt key before nvim sees it.
- **The centre line is one stored percentage**, applied with one chained
  `resize-pane` call to every window's editor, each clamped to its own window's
  width. It is applied when an editor is built and when the key is pressed, not on a
  window resize: tmux keeps a split roughly in proportion, and restoring it exactly
  would cost a spawn per resize event.
- **Two editors on one file.** nvim 0.10+ skips the swap prompt when the swapfile's
  owner is a running nvim (measured on 0.12.6, with the user's config loaded); a
  crash's swapfile still prompts, which is when recovery is wanted. Bare nvim does
  not run `checktime` on FocusGained (measured), so the injected module's `setup()`
  runs it on FocusGained, BufEnter and CursorHold. A buffer with unsaved edits is
  never reloaded.
- **The `min()` grid does not come back.** It came from several UIs attached to one
  nvim ([macos-traps.md](macos-traps.md), *One server, many views*). These are
  separate nvims with one UI each. Do not "fix" anything by sharing a server again.
- **The socket is a pane option.** `@claude-edit-sock`, named
  `edit-<tmux server pid>-<pane>.sock`, lives and dies with the pane, as do
  `@claude-role editor` and `@claude-edit-origin` (Alt e's way back). The global
  `edit-sock`, `edit-origin` and `edit-term` files are no longer written.

### Superseded: the editor as its own iTerm2 window (24–26)

From 2026-09-29 to 2026-11-08 the editor was one Neovim for every conversation, with
a headless server in a tmux window called `edit`, one tabpage per repo, and its only
UI an `nvim --remote-ui` in a separate iTerm2 window tiled beside tmux by yabai.

- **24.** The editor is an iTerm2 window, and the views beside each conversation go.
- **25.** It tiles east of the tmux window on that window's space, and follows the
  conversation: a tmux window switch moves it to that repo's tabpage, one RPC per
  switch behind a lock that exits.
- **26.** The keys keep their meaning and change their mechanism: Alt e focuses the
  window through yabai, Alt h at its left edge crosses back, and the divider keys set
  yabai's split ratio.

What was measured for it, with a scratch server and window, 2026-09-29:

- A script can open the window (`osascript` → iTerm2 `create window with default
  profile command "nvim --server <sock> --remote-ui"`). It took 3.5s when it had to
  jump spaces and 278ms when tmux was alone and focused on the space, against 0.14s
  for an `osascript` round trip to iTerm2: the cost is the window, so Alt e had to
  focus a live window and create one only when there was none. No Automation prompt
  appeared.
- The server's `titlestring` reached yabai's window list, which is how the scripts
  found the window. The grid was the window's size, 140x38.
- macOS, not yabai, picks a new window's space, and it picked the wrong one (space 2,
  with tmux on 1 and a full-screen app focused on 3). Placement had to be explicit:
  `yabai -m window <tmux> --insert east`, then `--space <tmux's space>`. Both work
  without the scripting addition (desktop decision 6, old 19).
- A space that is not on screen is not retiled, so a window moved there reports its
  old frame until someone looks. yabai's tree fields could not tell "beside tmux"
  from "nested under the VPN client", which was also tiled on that space.
- yabai's ratio is between siblings only, so a third tile changes what the divider
  resizes. That is why the VPN client floats by rule (now in mac-desktop-dotfiles'
  `yabai/local.yabairc`). With tmux alone on the space the editor landed east of it
  unaided, 1272 + 1272 points; `--ratio abs:0.6` gave tmux 1527 pt (168 columns) and
  the editor 1017 pt (111x77), and nvim resized with it. `yabai -m window --focus`
  took the keyboard back. Confirmed by `screencapture -x`.

Built 2026-09-29; the first real Alt e took 3.9s from nothing to the dashboard. The
user confirmed the Alt keys worked on 2026-09-30. Whether a real tmux window
switch moved the editor was never reported either way. All of it, including
`claude-edit-window.sh`, `-attach`, `-back`, `-follow` and the
`session-window-changed` hook, was deleted by decision 30.

## The artifact viewer

**31. HTML and SVG artifacts open in a native WebKit window, offline** (2026-12-06;
built on `feat/html-artifacts` by another agent, then reviewed and hardened). Alt v
and Alt V. The contract is `claude/hooks/artifacts/SPEC.md`.

- **A window of its own, not a pane or a browser tab.** A terminal pane cannot run a
  page's scripts. `open` hands the file to the default browser, which no script here
  can focus, reload, or step to the next artifact. `webview/claude-webview.swift` is a
  `WKWebView` the scripts drive over a Unix socket, and its Option keys call back into
  the same scripts (Alt e, Alt d, Alt V).
- **Swift, compiled on first use.** The first compiled program in the repo.
  `/usr/bin/swiftc` comes with the Command Line Tools, so there is no package manager
  and no checked-in binary. `claude-webview-build.sh` rebuilds into
  `~/.claude/status/bin` when the source is newer; a warm press starts no process.
  Preflight typechecks the source.
- **One viewer per tmux server**, at `~/.claude/status/view-<server pid>.sock`.
  Nothing polls: it watches the open file's folder with kqueue
  ([macos-traps.md](macos-traps.md), *The artifact viewer*).
- **Pages run offline.** A content rule list blocks every load that is not `file:`,
  `about:`, `data:` or `blob:`. A page may still read its repo through file URLs, so
  relative CSS and images load; with the network blocked, nothing it reads can leave
  the machine. An artifact can come from a conversation, and a conversation can quote
  a web page, so a page is not trusted. Nothing loads until the list has compiled,
  and if it does not compile no artifact is shown.
- **`EVAL` only for tests.** The socket's `EVAL` runs any script it is sent. Only a
  viewer started with `--allow-eval` accepts it, and `claude-artifact-open.sh` passes
  that only when `CLAUDE_WEBVIEW_ALLOW_EVAL` is set, which only
  `tests/artifacts-test.sh` does.

**32. The viewer floats over the terminal window, like a tmux popup** (2026-12-12).
It used to open as an ordinary window on the right 48% of the screen, so whether
yabai tiled it decided the layout: tiled, it squeezed iTerm2; untiled, it sat taller
than iTerm2 and over the editor pane. yabai often did not tile it at all
([macos-traps.md](macos-traps.md), *The artifact viewer*).

- **A popup's float, not a pane.** tmux's `display-popup` holds only a terminal, and
  a popup is modal, so a page there could neither run scripts nor sit beside the
  editor. The viewer stays a native window, borderless and at floating level, framed
  inside iTerm2's frontmost window. iTerm2's frame comes from the window list, which
  gives bounds without a Screen Recording grant.
- **Three places.** Centred at 80% of the terminal window, or docked over its left or
  right half at full height so the other half's pane stays in view. Alt , and Alt .
  (or Alt ← / Alt →) stepped between them, until decision 38 put all three on Alt .
  alone. Alt e from a centred float steps it left, since the editor opens in the
  right-hand pane.
- **It belongs to the terminal.** At floating level it would sit over every app, so it
  hides when another app comes to the front and returns with the terminal. Alt v
  inside it hides it and hands the keys back, like closing a popup; Alt h hands the
  keys back and leaves it where it is, to read beside the editor.
- **yabai is told not to tile it**, by a rule in mac-desktop-dotfiles' `yabairc`, so the
  viewer's own placement is the only one.
- **Not solved, and accepted: tmux's own popups draw under it.** They are drawn
  inside iTerm2, which the float covers. The viewer's Pick and Diff buttons hide it
  first; Alt Space or Alt d pressed in tmux beside a docked float is half covered.
  The user's call (2026-12-12): Alt v hides the float in one press, so no wrapper
  round every popup binding.

**33. Every published artifact is archived in a git repo, by a Stop hook**
(2026-12-12). Pages published with the Artifact tool were written to the session's
scratchpad, which a reboot can clear, and Alt v could not find them: it looks in the
repo and in the transcript's code blocks, and a claude.ai link is neither (nor could
the offline viewer load one, decision 31).

- **Where:** `~/projects/claude-artifacts`, its own repo with a **private** GitHub
  remote (the user's choice: backed up, and pages can hold anything from a
  conversation). One folder per page, `<project>/<page>-<artifact id>/`, with the
  files it published and a `meta.json`; a republish updates the same folder, so the
  folder's `git log` is the page's history. `INDEX.md` lists them all.
- **A Stop hook, not PostToolUse.** A hook on the Artifact tool alone would only run
  on a publish, but tool-use hooks are banned outright here and preflight enforces
  it. The Stop hook gets the same facts from the transcript (path, link, `files`) at
  the end of the reply, reading only what it has not read: one perl per turn when
  there is nothing new, jq and git only when there is. The user chose this over
  reopening the ban.
- **No instruction to write anywhere else.** Pages are still written to the
  scratchpad and published from there, which is where the Artifact tool expects them
  (it refuses files outside the working folder and the scratchpad). The hook copies
  them afterwards.
- **Commits and pushes on its own.** One commit per reply that published something;
  the push is detached under a timeout so a slow network never holds up a reply. This
  repo's code is reviewed commit by commit; the archive's history is a record, not code
  under review.
- **Alt v opens the archived copy.** The hook lists each page in
  `~/.claude/status/artifacts/<session>/.published`, and `claude-artifact-list.sh`
  offers those as `published` rows after the repo's changed files. The viewer still
  runs offline, so a page that loads a library or a font from a CDN shows without it
  (decision 36 fixes that for the archived copy).

**34. The archive pushes at most once every five minutes, one push at a time**
(2026-12-12, from the review of decision 33). Every reply that published something
started its own detached push, so a run of quick replies started a run of pushes,
and nothing stopped two from overlapping on the same repo.

- **Still a commit per reply.** Local commits are cheap and are the page's history;
  only the network call is rationed.
- **A lock, and a debounce.** The push takes the `artifact-push` lock, which exits
  rather than waits (the house rule). It starts only if the last attempt was five
  minutes ago or more (`CLAUDE_ARTIFACT_PUSH_EVERY`), counted from the attempt, not
  the success, so a dead network costs one timed-out push every five minutes rather
  than one a reply. A stamp file holds the attempt's time and the commit last pushed,
  read with the builtin.
- **What it costs:** a commit can sit unpushed until the next reply that publishes
  after the window. A turn that published nothing still starts nothing (the perl
  that reads the transcript is the whole cost), so it does not push either.
  SessionEnd's push (decision 35) is the backstop.

**35. The archive runs again at SessionEnd** (2026-12-12, from the review of decision
33). A Stop hook does not fire when a session is closed, killed or cleared before
its reply ends, and a Stop that finds the lock busy leaves its work to the next
turn, of which the last turn has none. Either way a publish waited until the session
was resumed, if ever.

- **The same script, registered twice.** It reads only what it has not read, so a
  second run after a Stop that did the work costs one perl and archives nothing
  twice. `/clear` ends the session too (SessionEnd with reason `clear`), so it is
  covered.
- **SessionEnd pushes without the debounce** (decision 34), still behind the lock,
  and does so even when it archived nothing, so a commit the debounce held back goes
  up when the session ends rather than sitting until the next session publishes.
- **Inside SessionEnd's budget.** Claude Code gives the whole SessionEnd batch 1.5s
  (see `claude-fleet-bar.sh`). A run with nothing new is one perl; the push is
  detached. **Unconfirmed:** whether a detached push outlives Claude Code exiting,
  as opposed to a `/clear`. MANUAL-TEST Round 3d has the check.
- **Not a sweep at SessionStart.** It would have to find the previous session's
  transcript, which SessionEnd is handed.

**36. Archived pages carry their CDN libraries and a policy that blocks the network**
(2026-12-12, the user's choice over letting the viewer online). Artifacts often load
a library (Chart.js, D3, React, Tailwind) from a CDN, and the viewer runs offline
(decision 31), so those pages showed blank or unstyled. The archive also depended on
the CDN keeping the file.

- **Offline stays.** Opening the viewer to the network, even to a short list of
  CDNs, lets an injected script send what it can read somewhere: a CDN serves
  anyone's files and logs every request. Pages Claude builds are built from what
  Claude read, and what it read can carry instructions (indirect prompt injection).
- **The libraries come to the page instead.** The archive hook fetches each library
  the page names on `cdn.jsdelivr.net`, `cdnjs.cloudflare.com` or `unpkg.com` once,
  keeps it in a cache under `~/.claude/status`, copies it into the page's folder and
  points the page at the copy. The folder then works on its own, in the viewer or a
  browser, and git stores a library that several pages share once. Fetched only when
  a publish is archived, in one `curl`, ten files at most, under a timeout.
- **A policy tag in the archived copy.** `default-src file: data: blob:` plus
  inline code, with no form posts or `<base>`: in a browser, where nothing else stops
  it, the page can load nothing from the network. No policy stops a page navigating
  itself to a URL that carries data; the viewer's content rules do, a browser does
  not. **No `'self'`:** it was in the first version, and Safari matches it to every
  origin on a page opened from `file:`, so in Safari the page reached the network
  (measured 2026-12-15, `docs/macos-traps.md`). `file:` alone loads the page's
  `vendor/` copies, in Safari and in the viewer.
- **The archived copy is no longer byte for byte what was published**: the URLs and
  the tag differ. The claude.ai link in `meta.json` is the published version.
- **Not covered:** a library that loads further files (a stylesheet's fonts, a
  module importing another module by URL), CDNs off the list, and a page opened from
  the scratchpad before its reply ends (it is not archived yet). Those show as they
  do now.

**37. A republished page reloads in the viewer, by the archive renaming it into
place** (2026-12-12). The viewer already reloads a page, keeping its scroll position,
when the page's folder sees a rename (decision 31); it misses a write in place. The
archive hook copied each republish over the archived page with `cp`, which writes in
place, so an archived page open in the viewer stayed on the old version.

- **The hook writes the new copy beside the page and renames it over it.** The
  viewer's existing kqueue watch does the rest. No message to the viewer, no new
  watcher, nothing new running.
- **Rather than a `RELOAD` over the socket**, which would have needed the hook to find
  the viewer's socket and ask what it is showing, for a result the rename gives for
  free.
- **Files published beside the page** (images, stylesheets) are still copied in
  place: they reload with the page, not on their own.

**38. One key moves the float round its three places** (2026-12-12, the user's
choice). Alt , and Alt . stepped left and right and stopped at either end, with
Alt ← / Alt → and two header buttons doing the same: four keys and two buttons for
three places.

- **Alt . alone**, and one ⇄ button: centred, then left, then right, then centred
  again. Left comes first after centred because the editor opens in the right-hand
  pane, so reading beside it is the common move (Alt e already docks left).
- **Alt , and Alt ← / Alt → do nothing in the viewer now.** In tmux, Alt , and Alt .
  still move the editor divider.
- **`PLACE next`** over the socket is the same move, so rig D can drive it.

**41. The archive reads the claude-artifacts MCP server too, and replays its edits
only onto the version they were made to** (2026-12-15). Sessions here stopped having
the built-in Artifact tool after 11 Dec and publish through the `claude-artifacts`
MCP server instead, which the hook never matched: from 12 to 15 Dec nothing was
archived, and Alt v's *published* group stayed empty
(the evidence was in an uncommitted handoff note, `docs/handoff-mcp-archive.md`, removed
once this was built).

- **The Artifact path stays.** Whether that tool comes back is not ours to know, and
  its checks still pass unchanged.
- **The cheap filter gains three substrings**, `claude-artifacts__publish_files"`,
  `…publish_version"` and `…edit_version"`, matched without the `mcp__<server>`
  prefix, which a plugin can change. A read (`get_artifact`, `read_artifact`) does not
  match and starts no jq. A line holding a tool list (a ToolSearch result) does
  match and costs one jq that finds nothing. That is the same cost
  `"name":"Artifact"` already had.
- **A result counts if it is not `is_error` and opens with a JSON object whose `url`
  is a claude.ai artifact link.** The object and its prose have been seen as two text
  blocks and as one with a newline between them, so the hook takes the shortest prefix
  ending in `}` that parses, which also covers no separator at all. A republish keeps
  its URL (checked on 15 Dec), so the artifact id still names the folder.
- **One folder per artifact, found by its id wherever it already is**, otherwise
  `<project>/<title, slugged>-<id>/`. The page is always `index.html`, so a filename
  would name nothing. A retitled republish stays in the folder it has.
- **`publish_files`** copies the `index.html` entry's file, then each other entry at
  its `as` path. `remove` deletes. **`publish_version`** writes the call's `content` out
  as the page, extracted with one jq per call, only on a turn that has one.
- **`edit_version` replays its edits, but only onto the version they were made to.**
  The archived `index.html` has been rewritten for offline use (decision 36), so it
  no longer holds the published text. The page as published is kept outside the
  archive, in `~/.claude/status/artifacts/pristine/<id>/index.html`, together with the
  version it is. An edit whose `base_version` matches that version is replayed (each
  `old_text` exactly once, in order, as the server requires), and the result is
  archived as a new copy. Any other edit (an unknown base, a page published before
  this hook saw it, an edit that does not apply) is not guessed at: the folder keeps
  the older copy, `meta.json`'s `version` moves on while `content_version` stays, and
  `INDEX.md` marks the row *(older copy)*. The next full publish brings it back in step.
  An edit with `path` is replayed onto that file in the folder, which is never
  rewritten, under the same version test.
- **Rather than fetching**, which a hook cannot do through MCP, and which SessionEnd's
  1.5s would not allow anyway. **Rather than recording the version and skipping the
  content**, because in practice an edit almost always follows a publish this session
  just saw, so replaying makes it exact, and the version test means it cannot be
  wrong without saying so.
- **`meta.json` gains `slug`, `version` and `content_version`.** It is now merged
  rather than rewritten, so an edit leaves the page's `source` and `published` alone.
- **Not handled, and accepted:** `publish_files` with `mode: replace` leaves files the
  call did not name in the folder. A republish that has a page replaces it, and stale
  side files are harmless offline.

**42. Alt v lists the whole archive for the repo, in a picker sized to its rows, with
no preview** (2026-12-15, the user's choice). Alt v's *published* group lists only what
the pane's current session published, so a page from another pane, or from before a
`/clear`, was archived but never offered.

- **A fifth group, `archive`, after `published`.** It lists every page under
  `~/projects/claude-artifacts/<project>/` for the repo's project (its basename, by the
  hook's own rule), newest first by `meta.json`'s `published`, skipping any page the
  *published* group already shows, and capped at `CLAUDE_ARTIFACT_ARCHIVE_MAX` (40).
  A page whose `content_version` lags its `version` says *(older copy)*. Only this
  project's pages: other projects' are in `INDEX.md`.
- **Read with builtins, sorted without a spawn.** Alt v runs the list on every press.
  `meta.json` is written by jq one field per line, so a line match reads it, and ISO
  times sort as strings. The list measured 40ms on this repo before and after, and no
  cache was added (CLAUDE.md: measure first).
- **The archive does not count for the one-artifact shortcut.** Almost every repo has
  archived pages, so counting them would send Alt v to the picker every time. Alt v
  still opens a repo's single file at once, and the archive is in the picker.
- **The picker shows one title per row and no preview**, in the user's words *"picker
  can be smaller and does not require a preview - just the title for now"*. A row is a
  short kind marker and a title: `web` and `arch` pages show their title, files their
  path (a `<title>` would cost a read per row on every press), chat blocks as before.
  The header is one short line; the repo's name moved into the prompt. The preview
  script, `claude-artifact-preview.sh`, went with it, and its two rig B checks.
- **The popup is sized to its rows and centred over the conversation pane**, rather
  than laid over all of it, so it reads the list once more before the picker does.
  It stays on the conversation pane because the viewer and the editor sit beside it.
  Sizing it found that **`display-popup -y` is the popup's bottom edge**
  (`docs/macos-traps.md`, *Popups*): the old full-pane popup only landed right because
  the conversation pane starts at row 0.

**43. A published artifact no longer opens in the browser** (2026-12-15, the user's
choice). Claude Code opens the claude.ai page in the default browser on an artifact's
first publish. Nothing in this repo did it. Since decision 41 every page is archived
when the reply ends and Alt v opens it offline, so the browser tab was a second copy,
and an unwelcome window when the Mac is driven from the iPad.

- **`CLAUDE_CODE_ARTIFACT_AUTO_OPEN=0` in `claude/settings.json`'s `env`**, the one
  documented switch (Claude Code's artifacts and env-vars pages). There is no settings
  key and no claude.ai preference for it.
- **Not known: whether it covers the `claude-artifacts` MCP server's publishes.** The
  docs describe the Artifact tool. `MANUAL-TEST.md` has the check. If it does not, the
  open happens outside anything this repo owns, and nothing here closes browser tabs.
- **The live page is a key away:** ctrl-o in the picker, `Cmd O` in the viewer, or
  Claude Code's own ctrl-]. The live page is the one with its CDN libraries and its
  fonts, which the archived copy can lack (decisions 31 and 36).

**44. SessionEnd's bar asks tmux for the pane list** (2026-12-17, found by the Rust
port's golden fixtures). `claude-fleet-bar.sh --session-end` asked tmux nothing, to
stay inside SessionEnd's 1.5s, and was meant to draw from the state files alone. But
its counting loop walks the live-instance list, which it had set empty, so every
SessionEnd drew `· claude idle` until the next hook anywhere.

- **One pane list with a 1s timeout, not the state files alone.** A session that
  dies without SessionEnd leaves its state file, and nothing prunes them: on
  2026-12-17 one from a pane closed months earlier was still there. Drawn from state
  files, it would come back on every SessionEnd. The pane list costs about 6ms, and
  the client check and every scrape are still skipped.
- **The ending pane is left out** by its `$TMUX_PANE`, because SessionEnd's
  `claude-record-state.sh clear` may not have run yet.
- **Fixed in bash before the port, not only in Rust.** Shadow mode compares the two,
  so a fix made only in Rust would be a difference on every SessionEnd. The same
  goes for two bugs in `claude-record-state.sh` and one in
  `claude-live-instances.sh` that the fixtures found the same day: an empty session id
  or window name shifted the later fields (the IFS trap in `CLAUDE.md`), and a session
  id holding `/` was used as a path. The fixtures were recaptured after the fixes.

**45. The archive reads its subagents' transcripts too** (2026-12-17). A page that an
in-process subagent publishes (the Agent tool, and `/code-review`-style jobs) is
recorded only in the subagent's own transcript, at
`<session transcript without .jsonl>/subagents/agent-<id>.jsonl`, so the archive
never saw it. "Cockpit structure review" was missed this way, and the coordinator
archived it by hand (archive repo `12eee31`).

- **Read in the Stop/SessionEnd run that already exists, not on `SubagentStop`.** A
  `SubagentStop` hook would archive sooner, but it is one more spawn per subagent
  (CLAUDE.md, *Bound the spawn rate*). Here the parent's transcript and every
  subagent's go through the one perl that already ran, each from its own offset, so
  a turn costs what it did before plus a glob. A page is archived when the parent's
  turn ends, not when the subagent does. The user chose this.
- **At most 8 subagent transcripts with new lines are read a run.** The rest keep
  their offsets and wait for the next Stop, so SessionEnd's 1.5s (decision 35) stays
  bounded. A session that ends with more than 8 waiting loses the rest until it is
  resumed.
- **The page belongs to the parent session.** `meta.json` records the parent's
  session id, and the page goes in the parent's `.published`, so Alt v lists it with
  the conversation that asked for it. The user chose this.
- **Offsets are kept one per subagent file,** in `<state dir>/subagents/<agent-id>`,
  never in the parent's `.archived-offset`.
- **The layout belongs to Claude Code.** It was checked on two sessions on
  2026-12-17. If it moves, the glob finds nothing and the archive is back to the
  parent's transcript only. Nothing breaks, but nothing says so either.

## The Rust port

The plan is the user's *Cockpit Rust migration plan* (Claude Docs, 2026-12-12). It
moves the hook scripts to one `cockpit` binary, a script at a time, with the bash
version live until each piece has run in shadow mode. The user writes the crate;
`cockpit/LEARNING.md` says which phase it is at.

**39. The live binary is a promoted copy, not a link into the repo** (2026-12-13).
Everything else here is live through a symlink, so an edit is live on the next
keypress. A compiled binary cannot work that way: `cargo build` rewrites
`cockpit/target/` on every attempt, half-finished ones included, and the user uses
the cockpit while learning the language in it.

- **Hooks and tmux name only `~/.claude/bin/cockpit`.** Only `cockpit/promote.sh`
  writes it: `cargo test --release`, a release build, a 5-second `--version` smoke
  run, then a rename over the live file, so a hook firing mid-promote runs the old
  binary or the new one, never half of one.
- **One step back is `promote.sh --rollback`**, which swaps in `cockpit.prev`. A
  whole piece goes back by pointing its hook in `settings.json` at the bash script
  again, which is what the plan means by rollback in one line.
- **`install.sh` does not make `~/.claude/bin`.** A link it made would point at
  `target/`, which is the thing this decision avoids.
- **Preflight 8 runs `cargo test`, in debug, and skips** until `cockpit/Cargo.toml`
  has a `[package]` table. The release build stays `promote.sh`'s job, because
  preflight is already slow.
- **A plain script, not `just`**, which would be a new tool to install for one recipe.

## The status line

Not numbered, because it was settled in the build rather than in an interview.

- **A port, not a redesign.** Layout, fields and bars are those of the status line
  that predates this repo, which is the user's design; the old file is
  `~/.claude/statusline-command.sh.pre-cockpit`. What changed is the cost: eleven
  processes a render down to one, 81ms → 22ms over twenty renders. Six `jq` became
  one `@tsv` row; `whoami`, `hostname` and up to three `bc` became builtins.
- **The branch by builtins, the dirty marker by cached `git`** (Phase 6). The handoff
  asked for builtins only, but the status line it replaced showed a dirty marker,
  and no builtin can see dirtiness. So the branch is read from `.git/HEAD` on every
  render, walking up for `.git` and following a worktree's (absolute) or a
  submodule's (relative) `gitdir:` file, and only dirtiness runs
  `git status --porcelain=v2` behind a 3-second cache per repo. The branch is never
  stale, a `git` that times out no longer takes the branch with it, and a directory
  that is not a repo starts no process at all.

## Porting from Windows

**8. Converge on Windows' behaviour, not its mechanisms** (2026-09-27, after the
Windows tree moved on by 38 commits from the copy this was specified from). A key or
a picker should behave the same on both machines; how it is built stays tmux-native.

Not ported, and why, so nobody ports them by accident:

- **The grid clamp repair and `claude-regrid.sh`**: zellij and conhost resizing one
  Neovim grid to the smallest UI. tmux does not have that problem
  ([macos-traps.md](macos-traps.md), *One server, many views*), and decision 30 has
  one UI per nvim anyway.
- **Alt d as a panel that hides and comes back with its diff intact**: a tmux popup
  can only be closed (decision 5).
- **`Alt ?` floating, `Alt f`, the status bar's per-tab poll**: zellij layouts and
  zjstatus. Every picker here is already a popup, and the bar is one `#()` for the
  whole server.
- **The toast relay, `claude-notify.ps1`, the P/Invoke foreground check, the
  credential scripts, `sync-configs.ps1`**: Windows and two-user specifics. The Mac
  equivalents are `claude-notify.sh` and `claude-terminal-frontmost.sh`.
- **C#**: decision 4.
- **`.pane_command` flicker and orphaned shells after a pane closes**: zellij on
  Windows. Neither has been seen here, nor looked for.

Where this repo departs from the handoff on purpose:

- **Tab label alias** from the window name, topic capped at 24 characters with no
  ellipsis (the handoff: an alias file, 22 with an ellipsis). See decision 12.
- **The label reconcile** runs from `claude-record-state.sh` behind a
  once-per-session marker, not inside `claude-live-instances.sh` on every hook: fewer
  spawns.
- **Notifier markers are per session per state** (`notify-<sid>-<state>`), as the
  handoff specified. An earlier build had one per session, so a permission banner
  swallowed the `done` banner that followed it.

## Moved to mac-desktop-dotfiles

Decisions 16–23 (keyboard layers, mouse modifier, yabai, the scripting addition,
borders, the bar), 27 (the keys sheet) and the desktop half of 28 (the app keys, the
gitignored local files, send-to-space, warping across spaces, the gaps key, the
wallpaper click) are in that repo's `docs/decisions.md`, renumbered; its *Old
numbers* table maps them. Where this repo cites one, it gives both numbers.
