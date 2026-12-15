# Status

**Built and live since the cutover on 2026-09-10.** Phases 0–6 of the handoff are
built and committed ([history/phases.md](history/phases.md)), and the editor has been
one Neovim per window since 2026-11-08 (decision 30). The five links `install.sh`
makes are in place, `~/projects/terminalSetup`'s wiring is removed and its repo is
untouched, and `~/.config/nvim` is deliberately not linked (decision 6). The desktop
links are made by the mac-desktop-dotfiles repo's own `install.sh` since 2026-11-29.

Cutover backup: `~/cockpit-cutover-backup-20260910-101625/`, plus
`tmux.conf.pre-cockpit`, `settings.json.pre-cockpit` and
`statusline-command.sh.pre-cockpit` beside their live paths. Rollback is in
`MANUAL-TEST.md`.

What is left is mostly verification by a person. Those debts are older than any
feature idea and more likely to find something: Round 2 has found a live bug the
whole suite could not reach.

## Do these, in this order

1. **`bash tests/preflight.sh`.** It runs its own checks plus the five suites, which
   takes several minutes because two of them drive a real keyboard. It prints its own
   pass count; nothing else should restate it.

2. **Finish the two-instance acceptance run, MANUAL-TEST.md Round 2.** The oldest
   debt, outstanding since Phase 1. Each piece is verified (the renderer draws `👀 2`
   against two real sessions; discovery finds both and excludes a plain shell), but
   the full `👀 2 → ●1 👀 1 → ✅ label` cycle through this repo's own `settings.json`
   has never been signed off. It also exercises the tab labeller: the `✅ <window>`
   breadcrumb names a window called `<repo>: <topic>`. Isolating it behind
   `CLAUDE_CONFIG_DIR` kept failing for unrelated reasons (lost auth, a turn that
   ended in 0s), so it has to be run for real.

   A hand-run on 2026-09-12 found the unbraced `$CLIP…` defect
   ([macos-traps.md](macos-traps.md), *Inert code*). Rounds 0 and 1 are ticked and
   Round 2 is not, on purpose: only the user ticks boxes. Empty boxes mean "not
   signed off", not "never run".

3. **Rounds 5a–5d of MANUAL-TEST.md are unrun.** 5b (notifications) is the one most
   likely to need something granted rather than fixed; its first run, 2026-09-27,
   moved the banner from `osascript` to iTerm2's OSC 9, and the rest of it is still
   to tick. 5c asks whether 24 characters of tab topic is the right width; 5a whether
   the status line reads well in truecolor.

4. **The editors (decision 30).**
   - Round 3b was rewritten for the panes on 2026-11-08 and Round 3c's lines that
     named the window were adjusted. No box was ticked.
   - Swap and reload between two editors on one file are checked against a real nvim
     (`editor-test.sh` C 20 and 22), but one editor at a time. Two real editors with
     Claude writing between them is Round 3b, and `:qa` then Alt e (the rebuild) is
     the step worth doing first: it was unrecoverable on Windows.
   - Stale files from the old design may sit in `~/.claude/status` (`edit-origin`,
     `edit-term`). Nothing reads them, and the resolver skips `edit-*`.

5. **Round 3c: how the review panel reads.** 118 columns of side-by-side delta is a
   judgement for the eye.

6. **The artifact viewer (decisions 31 to 33)**, merged 2026-12-12.
   - Round 3d of MANUAL-TEST.md is unrun. The Option keys go to a Cocoa window, which
     `expect` cannot reach, so nothing else has pressed them.
   - The viewer misses a save that writes the file in place
     ([macos-traps.md](macos-traps.md), *The artifact viewer*). Not fixed.
   - Two follow-ups from the review are not built: read the transcript path from the
     hook's `transcript_path` rather than rebuilding it from the pane's folder, and
     move the Swift module cache from `/tmp` to `~/.claude/status`.
   - The float (decision 32) covers tmux's own popups when they are pressed in tmux
     beside it. Its placement lines in Round 3d are unrun.
   - The archive (decision 33) lives in `~/projects/claude-artifacts`, with a private
     GitHub remote. Only pages published after it was set up are in it, plus this
     conversation's, archived when the hook was first run; earlier transcripts were
     not scanned.
   - Since decision 41 (2026-12-15) it also archives pages published through the
     `claude-artifacts` MCP server. Pages published that way from 12 to 15 Dec were
     not archived, the Rust port roadmap among them, and only a republish brings one
     in.
   - Since decision 42 (2026-12-15) Alt v lists every page archived for the repo's
     project, from any session, in a smaller picker with no preview. Its Round 3d
     line is unrun. The preview script it used, `claude-artifact-preview.sh`, was
     deleted at the user's word with its two rig B checks.
   - Decision 43 (2026-12-15) stops Claude Code opening a new artifact in the
     browser. Whether that covers the `claude-artifacts` MCP server is unknown until
     its Round 3d line is run.

7. **Commit the 2026-11 clarity pass** (the renames in
   [history/renames.md](history/renames.md)). Until it is committed,
   `tests/mutation-test.sh` run from the working tree fails at baseline, because
   each scratch copy gets HEAD's `settings.json`, which still names the old paths;
   `tests/BROKEN-ON-PURPOSE.md` has the detail. The live links point at the main
   checkout, so the live system keeps the old paths until the pass lands there, and
   tmux needs `Alt Space r` afterwards to pick up the new binding paths.

8. **The Rust port, Phase 1 (decision 39).** The user is writing
   `cockpit/Cargo.toml` and `cockpit/src/main.rs` by hand, from the guide comments
   in each file. Leave those two files to the user; `cockpit/LEARNING.md` says where
   the work is. Nothing live runs the binary yet. Preflight 8 skips until the crate
   exists.

## Not built, and needing the user's word

The port backlog of 2026-09-27 was removed from the README on 2026-11-08 (e39f975)
with these items still unbuilt. `git show e39f975~1:README.md`, *Catching up with
Windows*, has each in full. Ask before starting any of them.

- **Decision 13, every permission prompt notifies.** Markers are still per session
  per state, so a second permission prompt in one turn posts no banner.
- **Decision 10, the server tag on state files.** State files are still
  `state|epoch|pane|cwd`. tmux pane ids restart at `%0` with every server, so a
  killed server's leftover row can lend a live pane its state or cwd; Windows added
  the tag as a fifth field and prunes rows untouched for seven days. Deploy readers
  before the writer: an old reader folds a fifth field into the cwd.
- **Bound every preview call.** The switcher's `--preview` runs `capture-pane` and
  `claude-diff-preview.sh` runs `git`, both without a timeout, which `CLAUDE.md`
  requires. fzf's kill misses a preview's children. Windows also refuses to cache a
  diff render cut short by the timeout (status 124).
- **The stale-lock reap races.** `claude_lock` checks a lock's age and removes it in
  two steps, so two reapers can remove each other's fresh lock. Windows fixed it with
  a reaper lock (`<lock>.reap`) that asks the age again inside it; reaping by rename
  does not close the race. `claude_lock` has no check yet, so this brings one.
- **Measure the per-prompt hook cost**, then decide on one process per hook event.
  On Windows that took a prompt from 1943ms to 357ms. Here one `--refresh` cost
  ~76ms (2026-09-26), and each event starts two or three bash processes.
- **Ideas from Windows, not started:** a ref jumper (scrape `path:line` from the
  Claude pane, pick one, open the editor on that line); and from Claude Code's own
  `/diff` panel, a filter for tests and generated files, and diff bases cycled with
  `ctrl-b` (uncommitted, branch via `git merge-base`, session).

## What has no creator

**No editor is built at session start, by design.** `iterm/cockpit-window.sh`
creates `claude` with `tmux new -A` and makes window 1 `main`, on the launcher's
dashboard. Each window builds its own editor on its first Alt e.

**A reboot is not restored.** Claude processes die with the tmux server and nothing
saves the layout. The dashboard is the way back: Enter on a RESUME row runs
`claude --resume <id>` in a new window. `openClaude` in `~/.zshrc` also creates
`claude` and is not this repo's to change, so a session it creates starts on a plain
shell.

**A `session-created` hook was rejected.** `tmux -L <sock> new-session` in
`tests/pickers-test.sh` and `tests/editor-test.sh` loads the user's own config, so
the hook would fire on every scratch server and spawn editors inside the test rigs.
The session layout belongs with the iTerm2 profile command (MANUAL-TEST.md Round 0).

## Closed: do not reopen without asking

Knowing why something is closed is what stops it being redone.

- **The status line's branch.** Built in Phase 6: branch by builtins on every
  render, dirty marker behind the 3s cache ([decisions.md](decisions.md), *The
  status line*).
- **The dead `automatic-rename off`** in `claude-launcher.sh` is gone, re-measured
  first (`tests/BROKEN-ON-PURPOSE.md`). Measure on a `-f /dev/null` server, or you
  read this repo's own setting back.
- **The shell.** The handoff asked for exactly one thing: `zoxide init` without
  `--cmd cd`, because every hook uses plain `cd`. `~/.zshrc:22` already did that
  (checked 2026-09-11). `~/.zshrc` stays the user's.
- **`~/.config/nvim`** stays the user's and unlinked (decisions 6 and 7).
- **`tokyonightstorm.itermcolors`** was deleted on the user's instruction; do not
  re-add it ([theme.md](theme.md)).
