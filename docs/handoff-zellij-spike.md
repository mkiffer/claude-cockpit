# Handoff: a Zellij spike on this Mac

Written by the Rust-port coordinator ("rust coordinator") on 2026-12-18. This is a
brief for one session, and it is tooling and measurement only, not part of the
tutoring. When every chunk is answered and committed, delete this file in the same
commit, then message the coordinator.

## Why

The user wants the cockpit to work with any multiplexer, and their work machine runs
Zellij (on Windows, in PowerShell). The plan (ledger, 2026-12-18) is: bring the
`Multiplexer` trait forward to Phase 3, bring the Zellij adapter forward to just after
Phase 4, and switch this Mac to Zellij at the end, as a config change once the Rust
drives the bar and the pickers. Whether the switch happens, and what the adapter must
do, depends on facts about Zellij **on this Mac**. This spike measures them. It
changes nothing live.

Treat everything known from the Windows setup as a hypothesis. This repo has been
wrong that way before: `docs/history/MAC-HANDOFF.md`, and *Where the handoff was wrong*
in `docs/macos-traps.md`.

## Ground rules

- **Nothing live changes.** Do not touch the `claude:` tmux session, `tmux.conf`,
  `claude/settings.json`, or any hook. Run Zellij in its own named sessions
  (`zellij -s spike-…`), and kill only the sessions you started.
- **`~/.config/zellij/config.kdl` is the user's** (16 KB, dated 2026-12-13). Read it, but
  never edit it. Use `--config <file in your scratchpad>` or `--config-dir` for any
  setting you need.
- Zellij 0.46.1 is installed at `~/.local/bin/zellij`, which a hook's PATH may not
  include. Record that as a finding, and use the absolute path in anything you write.
- **No work code.** The user's work setup (a private fork) is reference only for them.
  Do not ask for it, read it, or copy from it.
- **A timeout on every external call** (`gtimeout`), and no poll loops left running.
- **Try `expect` before writing "needs a human".** `tests/attach-client.exp` and
  `tests/press-keys.exp` show how to attach a client and send real keys. Only the iPad
  path (chunk 1b) genuinely needs the user. Put that check in `MANUAL-TEST.md` as an
  unticked box, and never tick it.
- One chunk at a time. Each ends with its findings written up, and the user told in two
  or three lines. The user reviews and says when to commit. Several sessions share the
  tree, so stage only your own hunks, never a whole mixed file.

## The chunks

Each answer goes into a new `## Zellij` section of `docs/macos-traps.md`, written as
that file is: measured, with the command that measured it and the date. Where tmux
behaves differently, say how, citing the tmux section already there.

1. **Keys.**
   - (a) Through iTerm2: do Alt-letter chords reach Zellij, and can they be bound
     without colliding with its default modes? Drive this with `expect`.
   - (b) Through Jump Desktop from the iPad: the same question. This one is the user's,
     in `MANUAL-TEST.md` (memory: the iPad client has key oddities of its own).
2. **Floating panes against tmux popups.** The four tmux facts in CLAUDE.md: are they
   modal; do they format-expand their command or size; do they die with the client;
   what happens to text going into a pane or tab name (tmux's `#` problem). Can fzf run
   in one, and close itself on a key?
3. **The status bar.** What drawing a fleet line takes: the built-in bar, a WASM plugin,
   or zjstatus. How often it can refresh, what it costs, and whether it can read a file
   such as `.rendered` or `fleet.json` without a poll loop that spawns.
4. **The CLI as an adapter.** Time `zellij action` for each method the `Multiplexer`
   trait sketches (plan doc, *The multiplexer interface*): listing panes with id, tab,
   cwd and command; capturing a pane's screen (`dump-screen`); renaming a tab; the
   current pane; a server or session identity. Use `hyperfine` if the user agrees to
   install it, or else a timed loop. tmux's pane list costs about 6ms here, so give
   both numbers.
5. **Hooks.** What a Claude Code hook running inside a Zellij pane sees:
   `$ZELLIJ_PANE_ID`, `$ZELLIJ_SESSION_NAME`, PATH. Find out with a throwaway settings
   file passed to a `claude` started in the spike session, never the live
   `settings.json`. Then: can a hook tell which pane it is in, and rename that pane's
   tab?

## The report

At the end, a short summary at the top of the new `## Zellij` section: for each `Multiplexer`
method and each UI piece (popups, bar, keys), whether it works on this Mac, how, and
at what cost, plus what would block the switch. Then message the coordinator
("rust coordinator") with SendMessage:

```
ZELLIJ SPIKE REPORT — <done | blocked | paused>
chunks: <which are answered>
file: docs/macos-traps.md (## Zellij)
```
