# Section 05: the Multiplexer trait and its tmux adapter (Phase 3)

Coordinator: "rust coordinator" (the name is in cockpit/COORDINATOR.md, *Now*). Report to it with SendMessage when done.

## Brief

**Goal.** One Rust trait through which the port asks the terminal multiplexer anything,
with a tmux version behind it and a fake one for tests. Zellij becomes the second version
after Phase 4. Nothing live uses it yet.

**This runs beside section 03's shadow run, so two rules hold until section 04's swap:**

- **Do not run `promote.sh` for this work.** The build in `~/.claude/bin` is the one being
  tested. Commit instead, and keep `main` passing its tests, so that a fix to the state hook
  can be promoted at any time.
- **Do not change `state.rs`, `apply.rs` or `log.rs`, or what `hook state` does.** If you find
  a bug there, tell the coordinator.

**Contract.** No single script. These are what it replaces:

- `ctmux` in `claude/hooks/lib/claude-lib.sh`: tmux by absolute path, 3 seconds at most,
  `LC_ALL=C.UTF-8`.
- the pane list in `claude/hooks/sessions/claude-live-instances.sh`.
- the "is the pane on screen" question in `claude/hooks/sessions/claude-notify.sh` (gate 2).

**The user writes** a module in `cockpit/src/` (`multiplexer.rs` is a suggestion):

- **A `PaneId` type** around the string, so a pane id and a window id cannot be swapped.
- **A `Pane` struct:** pane id, window id, window name, command, cwd, role (an `Option`),
  and whether it is on screen (active pane, active window, session attached).
- **The trait, two methods to start:** `current_pane()`, an `Option`, and `list_panes()`, a
  `Result`, because "tmux failed" and "no panes" are different answers. The bash cannot tell
  them apart.
- **`Tmux`,** which implements it. It holds the path to tmux, the pane id it was given and,
  for tests, a private socket name.
- **Parsing as its own pure function,** from tmux's text to `Vec<Pane>`.
- **`cockpit panes`,** a small read-only command that prints the list. It is there to try the
  adapter by hand, and it gives the code a real caller, so clippy does not report it as unused.

**You may write:** test scaffolding the user asks for, such as starting and stopping the
private tmux server.

**Left out on purpose.** The plan says to add a method only when something needs it:

- `set_title` comes with the tab label section. It must double every `#` for tmux, and must
  not for Zellij, so the doubling belongs in the adapter.
- `server_id` comes with the status store (Phase 5).
- `capture` is not coming: the user dropped the screen scrape on 2026-12-27.
- The `cockpit hook <event>` dispatcher, `Notifier`, the four small hooks and the `Error`
  state are later sections.

**Things that are easy to miss:**

- **The locale trap** (`docs/macos-traps.md`). Without a UTF-8 locale tmux turns each tab in
  the output into `_`, and every row reads as one field, with no error. Set `LC_ALL` on the
  command itself. A row with the wrong number of fields should be an error, not a skipped row.
- **Tabs.** Write `\t` in Rust strings, never a real tab. Preflight checks `.rs` files.
- **Empty fields.** A window name can be empty and the role usually is. Keep the role last, as
  the repo's rule says, and split so that empty fields survive.
- **The timeout, with output.** `run_script` in `apply.rs` has a timeout but throws the output
  away. Here the output is needed, and a program that fills its pipe stops until someone reads
  it. So waiting first and reading afterwards can hang on a long list. Work through this one
  with the user. Leave `run_script` alone for now; sharing one helper can wait until after 04.
- **`$TMUX_PANE` can be wrong.** Zellij started from a tmux pane passes it on, so check
  `$ZELLIJ` first (set, whatever its value). Until there is a Zellij version, that case is "no
  supported multiplexer", not tmux.
- **Tests must not change the environment.** `std::env::set_var` is `unsafe` in the 2024
  edition, because tests share one process. Read the environment in `main.rs` and pass the
  values in, as `state::Env` does.
- **Tests never touch the live tmux.** A private server only: `-L <name with the process id>
  -f /dev/null`, with `$TMUX` and `$TMUX_PANE` removed, and killed even when a test fails (`Drop`).

**Help level:** hints in steps. The user knows enums, `match` and error handling from
section 03. Traits are new.

**Concepts:** traits and implementing them (Book ch. 10), generics or `&dyn Multiplexer` (ch. 10
and 18: let the user choose and say why), the newtype pattern (ch. 20), `Drop` (ch. 15), and
threads if the timeout needs one (ch. 16). No new crate is agreed: ask the user first.

**Steps, each its own commit if the user likes:**

1. `PaneId`, `Pane` and the parser, tested on text alone.
2. The trait and a fake, with one small function that takes any multiplexer and is tested with
   the fake. "Which pane am I in, and is it on screen?" is a real one: the notifier needs it.
3. `Tmux`, tested against a private server, the timeout included.
4. `cockpit panes`.

**Gate:**

- `cargo test` covers: an empty window name; a role set and unset; a cwd with a space; output
  spoiled by the locale (an error); no panes against tmux failing; a tmux that hangs, stopped at
  the timeout; output longer than a pipe holds; `$ZELLIJ` set beside `$TMUX_PANE`.
- The private-server test also passes when run with `LC_ALL=C`.
- `target/debug/cockpit panes`, run in the user's tmux, lists the same panes as
  `tmux list-panes -a`.
- `bash tests/preflight.sh --quick` green, `bash tests/mutation-test.sh cargo-test` killed,
  `cargo fmt --check` and `cargo clippy --all-targets` clean.
- New checks have rows in `tests/BROKEN-ON-PURPOSE.md`, each seen to fail.
- `state.rs`, `apply.rs` and `log.rs` are unchanged, and nothing was promoted for this.
- The user has had a review, and has written a line in `cockpit/LEARNING.md`'s log.

**Out of bounds:** `claude/settings.json`; `tmux/tmux.conf`; every script under
`claude/hooks/`; `cockpit/tests/fixtures/`; other sessions' files; any Zellij code.

You are a tutor and reviewer for this section, working with the user directly.
Follow the plan's "Learning Rust with Claude" loop. Read `cockpit/LEARNING.md` first.
When the gate passes (or you are blocked), append the report below, then send
the coordinator the three-line SECTION 05 REPORT message. Do not start another section.

## Report

<!-- the section session appends here: status; gate commands and their output tails;
files changed; one line learned (also in LEARNING.md's log); what is shaky; anything
the coordinator must decide -->
