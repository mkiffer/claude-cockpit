# Manual acceptance run

Everything that needs a keyboard, or an attached tmux client. `bash tests/preflight.sh`
covers the rest; run it first and only come here if it is clean.

Two things genuinely cannot be checked without you:

- **`display-popup` needs an attached client.** It answers `no current client` and
  exits non-zero otherwise, so every popup in this setup — `Alt a`, `Alt s`,
  `Alt ?` — is unverified. `tests/pickers-test.sh` drives the same pickers in a
  real *pane*, so the picker logic is covered and the popup wrapper is not.
- **The two-instance fleet cycle** has never been observed end to end through this
  repo's own `settings.json`.

Tick these in order. Where a step fails, `bash tests/doctor.sh` first — its job is
to tell "this is broken" from "this state is stale".

---

## Round 0 — iTerm2, once

- [ ] **Profiles → Keys → General → Left Option key: `Esc+`.** Nothing here works
      without it: `Option-a` types `å` instead of reaching tmux.
- [ ] **Profiles → Keys → Key Mappings:** remove the default `⌥←` / `⌥→` mappings if
      you ever want Alt-arrows. (This config deliberately binds none — Claude Code
      uses `Alt Up`/`Alt Down` itself.)
- [ ] **Profiles → Text → Font: CaskaydiaCove Nerd Font**, ~12–13pt on Retina.
- [ ] **Profiles → General → Command:** `/opt/homebrew/bin/tmux new -A -s claude`
- [ ] **General → Selection → "Applications in terminal may access clipboard"** on.
- [ ] Colours: Tokyo Night Storm. The ANSI-16 table is in `README.md` — it matters
      more than it looks, because delta runs `--syntax-theme ansi` and git's colours
      are ANSI.
- [ ] **Do NOT enable tmux integration (`tmux -CC`).** It renders tmux windows as
      native tabs: no status bar, no popups, none of this works.

## Round 1 — the day-one probes the agent could not run

In a tmux pane, with the new config loaded.

- [ ] `tmux bind -n M-a display-message 'M-a arrived'` then press **Option-a** →
      the message appears. (This temporarily shadows the switcher; reload with
      `Alt Space r` after.)
- [ ] `tmux bind -n M-Space display-message 'M-Space arrived'` then **Option-space**.
- [ ] `tmux display-popup -E 'echo "TMUX_PANE=$TMUX_PANE"; tmux display -p "active=#{pane_id}"; read'`
      → **record both values.** This is verification step 2. The bindings pass
      `#{pane_id}` explicitly so nothing depends on the answer, but it should be
      written down.
- [ ] With that popup open, press **Option-a**. Expected: the popup does *not*
      close, because a popup is modal and root bindings do not fire. If it *does*
      close, the `alt-a:abort` toggles inside fzf are redundant.
- [ ] `tmux display-popup -E -x P -y 0 -w '#{pane_width}' -h '#{pane_height}' 'tput cols; tput lines; read'`
      → the popup should cover the current pane exactly. This is the geometry
      `Alt d` will use in Phase 4.

Record the answers at the top of `README.md`.

## Round 2 — the fleet bar

- [ ] Open two windows on two different repos and run `claude` in each.
- [ ] `bash tests/doctor.sh` → both panes listed under **instances discovered**,
      both with a **hook state** line whose age is small.
- [ ] The status bar reads **`👀 2`**.
- [ ] Prompt one of them. Within a turn the bar reads **`●1 👀 1`**.
- [ ] Let it finish. The bar reads **`✅ <window> 👀 1`**.
- [ ] Look at that window. The bar collapses to **`👀 2`**.
- [ ] **Interrupt test.** Prompt one, wait for it to start, press **Esc**. `Stop`
      fires no hook, so its state file still says `running` — the `●` must clear
      within ~10s anyway, off the heartbeat. `doctor.sh` shows the heartbeat age.
- [ ] Quit one with `/exit`. The bar drops to `👀 1` **immediately** — the
      `SessionEnd` path has 1500ms and asks tmux nothing.

## Round 3 — the pickers

- [ ] **`Alt a`** → popup, both instances listed, each with a live preview of its
      screen. A working instance shows `●` a beat *after* the list draws.
- [ ] Enter → jumps to that pane and the popup closes.
- [ ] `Alt a` again, then **`Alt a` a second time** → it closes. (This is
      `alt-a:abort` inside fzf, not a tmux binding.)
- [ ] With no instances running, `Alt a` → "No Claude instances." Any key refreshes,
      **Esc or q** closes. It must not poll.
- [ ] **`Alt s`** → LIVE rows at the top, then RESUME (one row per repo, with a
      count and the newest title), then NEW.
- [ ] Enter on a **RESUME** row → drills into that repo's conversations. **Esc there
      goes back up**, it does not close.
- [ ] The drill for `DevDash` lists the conversation from
      `.claude/worktrees/fix-eslint-and-ci`, labelled with the worktree's name.
      *This is the case that read as a lost session on the Windows machine.*
- [ ] Enter on one → a new window, `claude --resume <id>` running.
- [ ] Enter on a **NEW** row for a repo that already has a window → a *second*
      window appears, named `<repo>~2`. It must not navigate to the existing one.
- [ ] **`Alt ?`** → the menu. Enter on `next window` actually switches window.

## Round 4 — keys

- [ ] `Alt h` / `Alt l` move between panes, and **cross to the previous/next window**
      once there is no pane left in that direction.
- [ ] `Alt j` / `Alt k` move between panes and do *not* cross.
- [ ] `Alt Space` is the prefix: `c` new window, `x` kill pane (with confirm),
      `z` zoom, `,` rename, `Tab`/`]`/`[` window switching, `s` copy mode,
      `d` detach, `n` the resize table, `r` reload.
- [ ] **Nothing on Ctrl reaches tmux.** Inside Claude Code, `Ctrl b`, `Ctrl s`,
      `Ctrl o`, `Ctrl h` all behave as the application expects.
- [ ] `Ctrl n` / `Ctrl p` move the cursor inside every picker.

## Round 5 — theme

- [ ] tmux status bar, pane borders, popup borders and all three pickers are Tokyo
      Night Storm and match each other.
- [ ] Claude Code's own TUI is on `custom:tokyonight-storm` (`/theme` shows it).
- [ ] Nothing renders as a `?` box — that means the Nerd Font is not applied.

---

## Rolling back

The cutover backup is `~/cockpit-cutover-backup-<timestamp>/`, and the displaced
files are beside their live paths:

```bash
rm ~/.config/tmux/tmux.conf ~/.claude/settings.json ~/.claude/hooks ~/.claude/themes
mv ~/.config/tmux/tmux.conf.pre-cockpit ~/.config/tmux/tmux.conf
mv ~/.claude/settings.json.pre-cockpit  ~/.claude/settings.json
ln -sfn ~/projects/terminalSetup/hooks ~/.claude/hooks-terminalSetup
ln -sfn ~/projects/terminalSetup/tmux/claude-indicator.conf ~/.config/tmux/claude-indicator.conf
tmux kill-server
```

`~/projects/terminalSetup` was never modified, so that is all it takes.
