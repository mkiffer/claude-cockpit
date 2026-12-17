# Golden fixtures

What the bash scripts do today, recorded by `cockpit/tests/capture.sh` so that each
Rust port is tested against the bash rather than against anyone's memory of it.
**Do not edit a fixture by hand.** Rerun the capture:

```bash
bash cockpit/tests/capture.sh                 # every group
bash cockpit/tests/capture.sh record-state    # one group (record-state, fleet-bar, picker-rows)
```

A rerun gives byte-identical files. If `git diff cockpit/tests/fixtures/` shows a
change after a rerun, a bash script's behaviour changed (or the capture did): that
diff is the thing to read.

The capture runs every case under `env -i` with a temporary `HOME`, against a copy
of `claude/hooks/` whose lib points at a recording tmux stub, and with
`claude-notify.sh`, `claude-tab-label.sh` and `claude-terminal-frontmost.sh` replaced
by recording stubs. The live `~/.claude/status/` is never touched.

## Layout

```
fixtures/
  record-state/<case>.json    claude/hooks/sessions/claude-record-state.sh   (section 03, Phase 2)
  fleet-bar/<case>.json       claude/hooks/sessions/claude-fleet-bar.sh      (Phase 4: .rendered)
  picker-rows/<case>.json     the row sources in pickers/ and sessions/      (Phase 6)
```

One JSON file per case. Every case has the same shape: the inputs first, exactly as
the capture used them, then `result`, what the bash did.

| Field | What it is |
|-------|------------|
| `name` | The file name without `.json`. |
| `describes` | One line: the behaviour this case pins down. |
| `script` | The script run, relative to `claude/hooks/`. |
| `argv` | Its arguments. |
| `env` | Variables set **in addition to** `HOME={home}` and `PATH=/usr/bin:/bin:/usr/sbin:/sbin`; nothing else is inherited. A key present with `""` is set and empty; a key absent is unset. |
| `stdin` | Exactly what was piped in (`""` is empty stdin, not a closed one). |
| `files` | What existed under `HOME` before the run. A key is a path relative to `HOME`; a value is the file's content, or `null` for a directory (key ends in `/`). Parent directories are implied. |
| `mtimes` | Modification times set on some of `files` (epoch placeholders). Only the launcher cases use it: `ls -t` and the title cache's `-nt` read them. |
| `stubs` | How a stubbed script behaved, by name. Absent means `record`: it exists, is executable, records its call and exits 0. Otherwise `missing`, `not-executable` (records nothing because it is never run) or `exit:N`. |
| `tmux` | What the tmux stub answers. `clients`: `list-clients` lines. `panes`: one object per pane, `{id, cmd, window, path, role?}`, which the stub prints for `list-panes -a` as `id<TAB>cmd<TAB>window<TAB>path<TAB>role` (the format `claude-live-instances.sh` asks for). `focused`: the pane the `#{pane_active}#{window_active}` query reports as `11`; every other pane is `00`. `screens`: what `capture-pane -p -t <pane>` prints. Anything else prints nothing. Every call exits 0. |
| `result.exit` | Exit status. |
| `result.stdout`, `result.stderr` | Everything printed. The hooks' contract is an empty `stdout`. `stderr` is recorded because a few edges write to it; a port need not match it. |
| `result.calls` | Every stub call in order: `{program, argv}`. `program` is `tmux`, `claude-notify.sh`, `claude-tab-label.sh` or `claude-terminal-frontmost.sh`. |
| `result.before`, `result.after` | The whole of `HOME`, snapshotted before and after: path to content, directories as `path/` to `null`. Diff the two to see what the run changed. A symlink would appear as `{"symlink": target}` (none does today). |

Paths in `files`, `env`, `argv` and `tmux` may hold placeholders; the capture
expands them before the run, and a Rust test must do the same.

## Placeholders

Anything that differs between runs is written as a placeholder, in the inputs and in
the results alike.

| Placeholder | Stands for | What a Rust test should do |
|-------------|------------|-------------|
| `{home}` | The temporary `HOME` | Use its own temp dir as `HOME` and substitute it both ways. |
| `{home-encoded}` | `{home}` with every non-alphanumeric character turned into `-`, the way Claude Code names `~/.claude/projects/<dir>` | Encode its own `HOME` the same way. |
| `{tmp}` | The capture's temp root, which holds the copied hooks | Appears only in `stderr`; ignore. |
| `{epoch}` | The second the case ran in | Accept any epoch between the test's start and end seconds. |
| `{epoch-N}`, `{epoch+N}` | That second minus or plus N | In inputs, write `now - N` before running. In results, accept `start - N ..= end - N`. |
| `.tmp-{pid}` | A temp file name carrying `$$` | Appears only in `stderr`; ignore. |

The capture retries a case until its setup, run and clock check all fall inside one
second, so the offsets in the results are exact relative to `{epoch}`: a heartbeat
that was `{epoch-5}` before is still `{epoch-5}` after, and an age printed as `30s ago`
really was 30 seconds.

Any 10-digit number within ten days of the run is treated as an epoch. No other
10-digit number appears in these cases.

## What the stubs leave out

- **tmux is answered, never driven.** The stub records `rename-window`,
  `select-pane` and so on but changes nothing, and it ignores `-F` formats: it
  always answers in the shapes above.
- **The notifier and the tab labeller are not run.** Their own behaviour is not
  captured here; only that they were called, with which arguments.
- **The frontmost check** answers with `stubs["claude-terminal-frontmost.sh"]`'s
  exit code (0, a terminal is in front, when absent).

## Cases

The list below is written by `capture.sh` from each fixture's `describes`, so it
cannot drift from the files.

<!-- cases:begin -->

### fleet-bar

- **`clip-many-names-floor`** (`sessions/claude-fleet-bar.sh` "--refresh"): twelve permission panes: 54/12-3 is 1, raised to NAME_MIN (6)
- **`clip-one-name`** (`sessions/claude-fleet-bar.sh` "--refresh"): two names share the 54 columns, so each gets 54/2-3 = 24 (23 and …); a name already ending in … is not given a second
- **`discovery-rules`** (`sessions/claude-fleet-bar.sh` "--refresh"): node with no state file counts (idle); a pane with @claude-role never counts; zsh with no state file does not; zsh with a state file does (the state file is authoritative)
- **`done-cap-and-clip`** (`sessions/claude-fleet-bar.sh` "--refresh"): six done panes with long names: DONE_CAP (4) names, each clipped to 54/4-3 = 10 columns with …, then ✅+2
- **`done-viewed`** (`sessions/claude-fleet-bar.sh` "--refresh"): done with viewed-<sid>: counted idle, no name
- **`focused-done-already-viewed`** (`sessions/claude-fleet-bar.sh` "--refresh"): focused, done, viewed, no notify marker: the frontmost check is not even asked
- **`focused-done-frontmost-unknown`** (`sessions/claude-fleet-bar.sh` "--refresh"): frontmost check exits 2 (could not tell): treated as not in front
- **`focused-done-frontmost`** (`sessions/claude-fleet-bar.sh` "--refresh"): a client attached, the focused pane done with a notify marker, a terminal in front: writes viewed-<sid>, clears its notify markers, counts it idle
- **`focused-done-not-frontmost`** (`sessions/claude-fleet-bar.sh` "--refresh"): the same with another app in front (frontmost check exits 1): nothing marked, the tick stays
- **`focused-permission-with-marker`** (`sessions/claude-fleet-bar.sh` "--refresh"): focused permission pane with a notify marker, terminal in front: the marker is cleared, no viewed marker, still drawn ✋
- **`force-flag`** (`sessions/claude-fleet-bar.sh` "--force"): --force is --refresh: skips a closed gate
- **`four-states`** (`sessions/claude-fleet-bar.sh` "--refresh"): one pane in each state: running (fresh heartbeat), idle, permission, done
- **`lock-held`** (`sessions/claude-fleet-bar.sh` "--refresh"): the fleet lock is held and fresh: exits after the gate without drawing (but .next-update was already written)
- **`lock-stale`** (`sessions/claude-fleet-bar.sh` "--refresh"): a fleet lock older than LOCK_STALE (60s) is broken and the run proceeds
- **`name-with-hash`** (`sessions/claude-fleet-bar.sh` "--refresh"): a window name holding # is written into the markup unescaped
- **`no-client-no-focus`** (`sessions/claude-fleet-bar.sh` "--refresh"): no client attached: no focus query, nothing marked viewed even with a notify marker
- **`no-instances`** (`sessions/claude-fleet-bar.sh` "--refresh"): no Claude pane: '· claude idle' in CT_COMMENT
- **`not-state-files`** (`sessions/claude-fleet-bar.sh` "--refresh"): files in the status directory that are not state files by shape are ignored: a dotfile, a temp file, a third field that is not a pane id
- **`rate-gate-open`** (`sessions/claude-fleet-bar.sh` ): no flag, .next-update now: the gate is open (now < next is false), so it runs and sets .next-update to now+4
- **`rate-gated`** (`sessions/claude-fleet-bar.sh` ): no flag, .next-update in the future: exits before sourcing anything; nothing changes
- **`running-fresh-heartbeat`** (`sessions/claude-fleet-bar.sh` "--refresh"): running written long ago, heartbeat 3s old: running, and no screen capture
- **`running-heartbeat-at-grace`** (`sessions/claude-fleet-bar.sh` "--refresh"): heartbeat exactly HEARTBEAT_GRACE (10s) old still counts as working
- **`running-heartbeat-garbage`** (`sessions/claude-fleet-bar.sh` "--refresh"): a heartbeat that is not a number counts as 0, so the screen decides
- **`running-no-heartbeat-screen-busy`** (`sessions/claude-fleet-bar.sh` "--refresh"): running with no heartbeat file and a busy screen: running
- **`running-no-heartbeat-screen-silent`** (`sessions/claude-fleet-bar.sh` "--refresh"): running with no heartbeat file and a silent screen: demoted to idle (an Esc-interrupted pane)
- **`running-stale-heartbeat-screen-busy`** (`sessions/claude-fleet-bar.sh` "--refresh"): heartbeat 11s old, screen shows a working spinner: running (the screen confirms)
- **`running-stale-heartbeat-screen-silent`** (`sessions/claude-fleet-bar.sh` "--refresh"): heartbeat 60s old, screen shows a finished turn: demoted to idle
- **`scrape-cap`** (`sessions/claude-fleet-bar.sh` "--refresh"): ten stale running panes, all with silent screens: MAX_SCRAPE (8) are captured and demoted, the last two keep the hooks' word
- **`session-end-no-pane`** (`sessions/claude-fleet-bar.sh` "--session-end"): --session-end without TMUX_PANE: removes no heartbeat
- **`session-end`** (`sessions/claude-fleet-bar.sh` "--session-end"): --session-end: one pane list, removes hb/<TMUX_PANE>, and draws the fleet with the ending pane left out (decision 44)
- **`state-file-for-dead-pane`** (`sessions/claude-fleet-bar.sh` "--refresh"): a state file naming a pane tmux no longer lists is not drawn
- **`two-sessions-one-pane-same-second`** (`sessions/claude-fleet-bar.sh` "--refresh"): two state files naming one pane with the same epoch: the first in glob order is kept (-gt, not -ge)
- **`two-sessions-one-pane`** (`sessions/claude-fleet-bar.sh` "--refresh"): two state files naming one pane: the newer (running, fresh heartbeat) wins over the older done
- **`two-sessions-one-window`** (`sessions/claude-fleet-bar.sh` "--refresh"): two panes of one window, each with its own done session: the window name appears twice
- **`window-name-empty`** (`sessions/claude-fleet-bar.sh` "--refresh"): an empty window name: the tab-separated read in claude-live-instances.sh collapses the empty field, so the path is taken as the window name

### picker-rows

- **`instance-rows-no-scrape`** (`sessions/claude-instance-rows.sh` "--no-scrape"): --no-scrape: the same fleet from state files alone, no capture-pane
- **`instance-rows-none`** (`sessions/claude-instance-rows.sh` ): no instances: prints nothing at all
- **`instance-rows-switcher-no-scrape`** (`sessions/claude-instance-rows.sh` "--switcher" "--no-scrape"): --switcher --no-scrape: the switcher's first draw
- **`instance-rows-switcher`** (`sessions/claude-instance-rows.sh` "--switcher"): --switcher: the padded layout claude-switcher.sh shows
- **`instance-rows`** (`sessions/claude-instance-rows.sh` ): claude-instance-rows.sh, scraping: working beats state for panes not done/idle; ages in s/m/h; viewed done is idle; node without a state file has no age; cwd / gives project -; the session cwd wins over the pane path
- **`launcher-alt-s`** (`pickers/claude-launcher.sh` "--rows"): claude-launcher.sh --rows from Alt s: NEW rows only, repos never worktrees, in glob order; no tmux call
- **`launcher-dashboard-cached-titles`** (`pickers/claude-launcher.sh` "--rows"): a .resume-titles cache is trusted over the files: a cached title wins (alpha); a cached <none> older than its file is re-read (owner); a cached <none> newer than its file stays (my repo drops out)
- **`launcher-dashboard-max-resume`** (`pickers/claude-launcher.sh` "--rows"): CLAUDE_MAX_RESUME=1 and CLAUDE_TITLE_PROBE=1: one family row, read from one file per family
- **`launcher-dashboard`** (`pickers/claude-launcher.sh` "--rows"): the dashboard (CLAUDE_LAUNCHER_STARTUP=1): LIVE (scraped), RESUME one row per family labelled by its newest titled conversation with the family's count, then NEW; writes .resume-titles
- **`launcher-drill-alpha`** (`pickers/claude-launcher.sh` "--rows"): a drill into a family: untitled conversations skipped, tags stripped, whitespace collapsed, titles cut to 58 characters, a local-command session titled as such
- **`launcher-drill-max`** (`pickers/claude-launcher.sh` "--rows"): CLAUDE_DRILL_MAX=2: the two newest conversations are the candidates, and the untitled one of them is dropped rather than replaced
- **`launcher-drill`** (`pickers/claude-launcher.sh` "--rows"): inside a drill (CLAUDE_LAUNCHER_DRILL=<family>): a back row, then that family's titled conversations newest first, repo and worktree told apart; no LIVE, no NEW
- **`launcher-no-repos`** (`pickers/claude-launcher.sh` "--rows"): the dashboard with no repos: LIVE rows still print; RESUME and NEW are empty
- **`live-instances`** (`sessions/claude-live-instances.sh` ): claude-live-instances.sh, the discovery the rows and the bar share: <pane> <window> <cwd>
- **`repos-default-root`** (`pickers/claude-repos.sh` ): claude-repos.sh with no knobs: direct children of ~/projects with a .git (dir or file), worktrees under .claude/worktrees with their owner; not-git dirs, plain files and worktree dirs without .git skipped
- **`repos-none`** (`pickers/claude-repos.sh` ): no ~/projects: prints nothing
- **`repos-roots-and-subdir`** (`pickers/claude-repos.sh` ): CLAUDE_REPO_ROOTS with two roots and a missing one, and CLAUDE_WORKTREE_SUBDIR=wt

### record-state

- **`clear-nothing-there`** (`sessions/claude-record-state.sh` "clear"): clear with nothing to remove: creates the directories, writes nothing, calls nothing
- **`clear-other-pane`** (`sessions/claude-record-state.sh` "clear"): clear takes the heartbeat of $TMUX_PANE, not of the pane the state file names
- **`clear`** (`sessions/claude-record-state.sh` "clear"): clear: removes the state file, notify-<sid> and notify-<sid>-*, viewed-<sid> and hb/<this pane>; keeps label-<sid>, other panes' heartbeats and other sessions
- **`cwd-backslash`** (`sessions/claude-record-state.sh` "idle"): a backslash in the cwd: @tsv doubles it, and read -r keeps both
- **`cwd-newline`** (`sessions/claude-record-state.sh` "running"): a newline in the cwd: @tsv writes backslash-n, so the state file stays one line and holds a literal \n
- **`cwd-pipe-tab-newline`** (`sessions/claude-record-state.sh` "permission"): all three at once
- **`cwd-pipe`** (`sessions/claude-record-state.sh` "done"): a | in the cwd is written as is (readers take everything after the third | as the cwd)
- **`cwd-raw-tab`** (`sessions/claude-record-state.sh` "done"): a raw tab inside a JSON string is not valid JSON (control characters must be escaped), so jq fails and this is as empty stdin
- **`cwd-space-unicode`** (`sessions/claude-record-state.sh` "running"): spaces and non-ASCII in the cwd pass through untouched
- **`cwd-tab`** (`sessions/claude-record-state.sh` "done"): a tab in the cwd: @tsv writes it as backslash-t and read -r keeps both characters, so the state file and the notifier see a two-character \t
- **`done-notifier-missing`** (`sessions/claude-record-state.sh` "done"): done with no claude-notify.sh: not called, still exit 0
- **`done-notifier-not-executable`** (`sessions/claude-record-state.sh` "done"): done with claude-notify.sh present but not executable: not called
- **`done-notifies`** (`sessions/claude-record-state.sh` "done"): done: writes the state, keeps every marker, calls claude-notify.sh done <sid> <cwd>; no labeller even without a label marker
- **`done-overwrites-state`** (`sessions/claude-record-state.sh` "done"): an existing state file for the session is replaced whole, pane and cwd included
- **`empty-session-id`** (`sessions/claude-record-state.sh` "idle"): session_id "" with no cwd: unknown
- **`empty-stdin`** (`sessions/claude-record-state.sh` "running"): empty stdin: session id unknown, cwd empty; running still calls the labeller with them
- **`extra-arguments`** (`sessions/claude-record-state.sh` "idle" "--shadow" "x"): arguments after the state are ignored
- **`idle-clears-markers`** (`sessions/claude-record-state.sh` "idle"): idle removes notify-<sid>, notify-<sid>-* and viewed-<sid>; keeps label-<sid>, the heartbeat and other sessions' markers
- **`idle-first-run`** (`sessions/claude-record-state.sh` "idle"): idle into an empty HOME: creates markers/, hb/ and locks/, writes the state file, calls nothing
- **`invalid-json`** (`sessions/claude-record-state.sh` "idle"): stdin that is not JSON: as empty
- **`json-not-an-object`** (`sessions/claude-record-state.sh` "idle"): valid JSON that is not an object: jq errors, so as empty
- **`missing-cwd`** (`sessions/claude-record-state.sh` "running"): a session id and no cwd: the state line ends in an empty field
- **`missing-session-id-and-cwd`** (`sessions/claude-record-state.sh` "done"): {}: session id unknown, cwd empty
- **`missing-session-id-relative-cwd`** (`sessions/claude-record-state.sh` "idle"): the same with a cwd that is a plain name: the state file is unknown, not named after the cwd
- **`missing-session-id`** (`sessions/claude-record-state.sh` "done"): no session_id but a cwd: the payload row is split by expansion, so nothing shifts; the session id is unknown, the cwd is kept, and done notifies with sid=unknown
- **`no-argument`** (`sessions/claude-record-state.sh` ): no state argument at all: as unknown
- **`no-tmux-pane-clear`** (`sessions/claude-record-state.sh` "clear"): TMUX_PANE unset with clear: nothing is removed
- **`no-tmux-pane`** (`sessions/claude-record-state.sh` "done"): TMUX_PANE unset: no state file, no calls -- but claude_dirs runs first, so the directories are created
- **`null-session-id`** (`sessions/claude-record-state.sh` "idle"): session_id null: as missing (unknown, cwd kept)
- **`numeric-session-id`** (`sessions/claude-record-state.sh` "idle"): a number as session_id is printed by @tsv as its digits
- **`pane-without-percent`** (`sessions/claude-record-state.sh` "clear"): TMUX_PANE is written as given; clear strips a leading % only if there is one
- **`permission-notifies`** (`sessions/claude-record-state.sh` "permission"): permission: writes the state, keeps every marker, calls claude-notify.sh permission <sid> <cwd>
- **`running-already-labelled`** (`sessions/claude-record-state.sh` "running"): running with label-<sid> present: no labeller call
- **`running-labeller-fails`** (`sessions/claude-record-state.sh` "running"): the labeller exiting 1 changes nothing: record-state still exits 0 and prints nothing
- **`running-labeller-missing`** (`sessions/claude-record-state.sh` "running"): running, no label marker, claude-tab-label.sh absent: nothing is called and the write still happens
- **`running-labels`** (`sessions/claude-record-state.sh` "running"): running with no label-<sid> marker: clears notify/viewed markers and calls claude-tab-label.sh <sid> <cwd>
- **`session-id-with-slash`** (`sessions/claude-record-state.sh` "idle"): a session id outside [A-Za-z0-9._-] (here ../escape) is unknown, so nothing is written outside the status directory
- **`state-wrong-case`** (`sessions/claude-record-state.sh` "IDLE"): IDLE is not idle: the match is case-sensitive
- **`tmux-pane-empty`** (`sessions/claude-record-state.sh` "running"): TMUX_PANE set but empty: same as unset
- **`unknown-state`** (`sessions/claude-record-state.sh` "bogus"): an unknown state argument: silent exit 0, nothing written (the directories are still created)

<!-- cases:end -->
