# Manual acceptance run

Everything that needs a keyboard, or an attached tmux client. `bash tests/preflight.sh`
covers the rest; run it first and only come here if it is clean.

What genuinely needs you has shrunk, and it is worth saying what changed. A tmux
client **can** be attached without a keyboard — `expect` spawns a pty and becomes the
terminal `tmux attach` insists on (`tests/attach-client.exp`), and `send -- "\033a"`
puts a real `Alt-a` through the key tables. So the day-one probes 1–4 are answered in
`README.md`, popups have been opened and measured, and `tests/editor-test.sh` drives
the whole editor flow against a real client.

What is left for you:

- **iTerm2's `Option` key.** tmux receiving `Esc a` as `M-a` is measured; iTerm2
  actually *sending* `Esc+` when you press Option is a setting on your machine and
  nothing here can press a physical key.
- **Whether it feels right.** Widths, colours, whether the centre line lands where
  your eye wants it, whether `Alt e` goes where your hand expects.
- **The two-instance fleet cycle**, which has never been observed end to end through
  this repo's own `settings.json`.
- **Whether the diff is readable at the width the panel gets.** The picker is driven
  end to end by real key presses in `tests/review-test.sh`, but 118 columns of
  side-by-side delta is a judgement only your eyes can make.
- **Whether a notification banner actually appears** (Round 5b). Every gate deciding
  *when* to notify is driven against stubs in `tests/phase5-test.sh`; that macOS
  then draws the thing is a permission on your machine, not a branch in a script.
- **Whether 24 characters of tab topic is the right width** (Round 5c), which is the
  same kind of judgement as the diff width.

Tick these in order. Where a step fails, `bash tests/doctor.sh` first — its job is
to tell "this is broken" from "this state is stale".

---

## Round 0 — iTerm2, once

- [x] **Profiles → Keys → General → Left Option key: `Esc+`.** Nothing here works
      without it: `Option-a` types `å` instead of reaching tmux.
- [ ] **Profiles → Keys → Key Mappings:** remove the default `⌥←` / `⌥→` mappings if
      you ever want Alt-arrows. (This config deliberately binds none — Claude Code
      uses `Alt Up`/`Alt Down` itself.)
- [x] **Profiles → Text → Font: CaskaydiaCove Nerd Font**, ~12–13pt on Retina.
- [ ] **Profiles → General → Command:** pick *Command* and enter
      `/Users/mk/projects/claude-cockpit/iterm/cockpit-window.sh` (was
      `/opt/homebrew/bin/tmux new -A -s claude` until 2026-10-04; that attached
      every window to the same session, so a second window mirrored the first).
      Preflight 1b reads it back. Then, with the cockpit open, **Cmd-N** gives a
      plain `zsh` window, and after closing the cockpit's window **Cmd-N**
      reattaches it.
- [ ] **Restart the Mac**, then open iTerm → a `main` window on the startup dashboard,
      listing the repos you were working in. Enter on a RESUME row, then on a
      conversation, resumes it in a new window. Esc on the dashboard gives a `zsh`
      with brew on its PATH.
- [ ] **Ctrl-Opt-B / C / S** bring Chrome, Claude and System Settings forward, and
      **Ctrl-Opt-V / W** the VPN client and the remote-desktop app named in
      `skhd/local.skhdrc` (gitignored; README decision 28), launching any that are not
      running. All five are on the keys sheet, Ctrl-Opt-/, in its *apps* section.
      **Ctrl-Opt-Return** opens a plain terminal from any app.
      **Ctrl-Opt-G** flips the window gaps between large and small, and back.
- [x] **General → Selection → "Applications in terminal may access clipboard"** on.
- [ ] Colours: Outback Dusk (was Tokyo Night Storm until 2026-09-28): **Profiles →
      Colors → Color Presets → Outback Dusk**. The ANSI-16 table is in `README.md` — it matters
      more than it looks, because delta runs `--syntax-theme ansi` and git's colours
      are ANSI.
- [x] **Do NOT enable tmux integration (`tmux -CC`).** It renders tmux windows as
      native tabs: no status bar, no popups, none of this works.

## Round 1 — the one probe that still needs a finger

Probes 2, 3 and 4 are **done** — see the day-one table in `README.md` and "A client
without a keyboard". Only the physical keyboard is left.

- [x] `tmux bind -n M-a display-message 'M-a arrived'` then press **Option-a** →
      the message appears. (This temporarily shadows the switcher; reload with
      `Alt Space r` after.) If nothing happens, iTerm2 is sending `å` and Round 0's
      **Left Option key: `Esc+`** is not set.
- [x] **`Option-space` then `c`** -- a new window appears, and that is the whole
      probe. It CANNOT be done the way the bullet above does it. `M-Space` is the
      **prefix**, and tmux matches the prefix before it ever looks in the root
      table, so `bind -n M-Space display-message` never fires however the key
      arrives. Measured 2026-09-12, tmux 3.5a, through `tests/press-keys.exp`
      against a throwaway client: `\033 ` left the root binding silent and the
      following `c` created a window -- the key was fine and the CHECK was the
      broken thing. Recorded because a probe that cannot pass and a key that never
      came look the same from the keyboard, and this one cost a real diagnosis.

## Round 2 — the fleet bar

- [ ] Open two windows on two different repos and run `claude` in each.
- [ ] `bash tests/doctor.sh` → both panes listed under **instances discovered**,
      both with a **hook state** line whose age is small.
- [ ] The status bar reads **`👀 2`**.
- [ ] Prompt one of them. Within a turn the bar reads **`●1 👀 1`**.
- [ ] Let it finish. The bar reads **`✅ <window> 👀 1`**. Since Phase 5 that window
      is named `<repo>: <topic>`, so the breadcrumb is longer than it used to be —
      that is the tab labeller working, not the bar misreading.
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
- [ ] **`Alt s`** → NEW rows only, one per repo; no LIVE and no RESUME (since
      2026-10-11). LIVE is `Alt a`'s job.
- [ ] Every picker (`Alt a`, `Alt s`, `Alt /`, `Alt d`) opens in **normal mode**:
      `j`/`k` move, other letters do nothing, `i` or `/` turns the prompt's `>` into
      `/` and typing filters. `Esc` goes back to `>` and keeps the filter; a second
      `Esc` closes.
- [ ] *The next three are the startup dashboard (`CLAUDE_LAUNCHER_STARTUP=1`), which
      a newly created session opens on. Alt s no longer reaches them.*
      Enter on a **RESUME** row → drills into that repo's conversations. **Esc there
      goes back up**, it does not close.
- [ ] The drill for `DevDash` lists the conversation from
      `.claude/worktrees/fix-eslint-and-ci`, labelled with the worktree's name.
      *This is the case that read as a lost session on the Windows machine.*
- [ ] Enter on one → a new window, `claude --resume <id>` running.
- [ ] Enter on a **NEW** row for a repo that already has a window → a *second*
      window appears, named `<repo>~2`. It must not navigate to the existing one.
- [ ] **`Alt /`** → the menu. Enter on `next window` actually switches window.

## Round 3b — the editor

Since 2026-11-08 every tmux window owns its own editor: a Neovim in a pane on the
right of the conversation, built by the first `Alt e` in that window and closed
with it (README decision 30). It replaced the single iTerm2 `cockpit-editor`
window. `tests/editor-test.sh` section D drives two windows' editors on a real
server; what is left here is what needs your eye and hand.

- [ ] In a repo window, **`Alt e`** → a pane opens **on the right of Claude** at
      the stored split (60/40 by default), showing the repo's file explorer, with
      the keyboard in it. No new tmux window and no iTerm2 window appears.
- [ ] **`Alt e`** in the editor → back to Claude. **`Alt e`** again → back to the
      same editor. No second pane.
- [ ] **`Alt h`** in the editor → Claude. **`Alt l`** in Claude → the editor.
- [ ] Switch to **another conversation's window** → it has no editor until you
      press `Alt e` there, and that one opens in *its* repo. Switching back finds
      the first editor exactly as you left it.
- [ ] **Two conversations in the same repo**, a file open in both editors: let
      Claude change it, then focus each editor → both show the new text. Neither
      shows a swap-file `ATTENTION` prompt when the file is opened.
- [ ] **`Alt ,`** twice, in either pane → the line moves left **in every window
      that has an editor**. `Alt .` walks it back.
- [ ] Keep pressing `Alt .`: it stops with Claude at 110 content columns. Keep
      pressing `Alt ,`: it stops with the editor at 60.
- [ ] **`Alt e`** in `main`, or in a plain shell window → it gets an editor of its
      own as well.
- [ ] **`:qa` in an editor** → only that pane closes. `Alt e` builds a new one.
- [ ] **Close a conversation's window** → its editor goes with it.
      `pgrep -fl 'nvim --listen'` lists one nvim per window that still has an
      editor.
- [ ] `bash tests/doctor.sh` → under **the editors**, one line per editor pane,
      each `answering`, and the centre percentage matches what you set.

## Round 3c — the review panel

- [ ] In a dirty repo, **`Alt d`** → a popup covering **Claude's pane exactly**; the
      window's editor pane stays readable beside it.
- [ ] The list shows tracked changes first, then untracked, and the preview renders a
      delta diff of whichever row the cursor is on.
- [ ] Move the cursor onto an **untracked** file → its whole contents render as an
      added diff. (`git diff HEAD` cannot see an untracked file at all; if this pane
      is blank, the status is not reaching the preview.)
- [ ] **`Alt ,` twice, then `Alt d`** → the panel is narrower, because it is the pane,
      and the centre line sets the pane's width. Nothing in this repo stores the
      panel's width.
- [ ] **`Alt d` again** closes it. So does **Esc**.
- [ ] **Tab** three rows, **Enter** → the popup closes, the three files are in
      **this window's** editor (built if it had none) in the order you marked them,
      the first one on screen, and the keyboard is in the editor pane. Another
      window's editor is untouched.
- [ ] **`Alt e`** in the editor → back to the conversation you started from.
- [ ] **`ctrl-a`** marks the lot; **`ctrl-r`** re-reads the list after you change a
      file in another window.
- [ ] In a **clean** repo: "No changes in <repo>", and any key re-checks rather than
      closing. Outside a repo entirely: "Not a git repository", and any key closes.
- [ ] Watch for a **second box inside the popup border** — if fzf has drawn one, the
      `--border=none` in the shared options has been lost.

## Round 4 — keys

- [ ] `Alt h` / `Alt l` move between panes, and **cross to the previous/next window**
      once there is no pane left in that direction.
- [ ] `Alt j` / `Alt k` move between panes and do *not* cross.
- [ ] `Alt Space` is the prefix: `c` new window, `x` kill pane (with confirm),
      `z` zoom, `,` rename, `Tab`/`]`/`[` window switching, `s` copy mode,
      `d` detach, `n` the resize table, `r` reload.
- [ ] **Nothing on Ctrl reaches tmux.** Inside Claude Code, `Ctrl b`, `Ctrl s`,
      `Ctrl o`, `Ctrl h` all behave as the application expects.
- [ ] **`Shift Enter` adds a newline in Claude Code's prompt** and does not submit,
      after a fresh `tmux attach` and a Claude started since. `Enter` alone still
      submits, and `Shift Enter` at a zsh prompt behaves like `Enter`. Try it from
      the iPad too, because Jump Desktop may not forward Shift on Return.
- [ ] `Ctrl n` / `Ctrl p` move the cursor inside every picker.
- [ ] **`Ctrl s` saves in Neovim**, in an editor pane — nothing on Ctrl is bound
      at the multiplexer, which is the whole reason for it.
- [ ] `Alt e`, `Alt .` and `Alt ,` also appear in the **`Alt /`** menu, and running
      them from there does the same thing as the key.

## Round 5 — theme

- [ ] tmux status bar, pane borders, popup borders and all three pickers are Outback
      Dusk and match each other.
- [ ] Claude Code's own TUI is on `custom:outback-dusk` (`/theme` shows it).
- [ ] Nothing renders as a `?` box — that means the Nerd Font is not applied.

---

## Round 5a — the status line

It is a port: same layout, same fields, same bars as the one that was there before.
So the question is not "does it work" — `tests/phase5-test.sh` answers that — but
whether anything got worse in truecolor. The old file is still at
`~/.claude/statusline-command.sh.pre-cockpit` if you want to compare.

- [ ] The line reads `mk@host  ~/path  branch*   model  ctx:… 5h:… 7d:…`, same as
      before.
- [ ] The colours sit with the rest of the theme rather than beside it. The old
      version used 256-colour approximations (`38;5;242` and friends); these are the
      palette's exact hexes, so the greys and blues should now match the tmux bar and
      the pickers instead of being close to them.
- [ ] The dirty `*` appears within a few seconds of saving a file, and goes within a
      few seconds of committing. **Up to three seconds late is correct** — that is
      the git cache's TTL, and it is what keeps the status line from forking `git`
      on every TUI render.
- [ ] The three bars still read at a glance at your normal window width.

## Round 5b — notifications

**The banner is iTerm2's own** (OSC 9, since 2026-09-27), so it carries iTerm2's name
and icon, and iTerm2's entry in System Settings → Notifications is the one that
matters. It used to go through `osascript` and be attributed to Script Editor, and on
this Mac Script Editor never appeared in that list at all: every banner was accepted
and silently dropped. This round found that.

**"Switch to another app" means on the Mac.** Switching apps on the iPad changes
nothing the Mac can see; through Jump Desktop, iTerm2 stays frontmost and the
notifier correctly decides you are looking at it. Click into another Mac window —
with yabai, *clicking* it is what moves focus, not merely having it on screen.

- [ ] Start a long turn in a Claude pane, focus another Mac app, and wait for it to
      finish. **A banner appears** saying `✅ <repo> finished`.
- [ ] If no banner appears: System Settings → Notifications → iTerm2, and check it is
      allowed, with Banners or Alerts as the style.
- [ ] Do the same but stay looking at that pane in a frontmost terminal. **No
      banner** — you are already looking at it.
- [ ] Same again with the terminal behind a browser. **Banner**, because on screen
      in a hidden window is not being looked at.
- [ ] A turn that ends, gets a follow-up, and ends again gives you **two** banners,
      not one — the markers reset when work resumes.
- [ ] A permission prompt notifies with a sound; a finished turn is silent.
- [ ] **A prompt that stops to ask permission, then finishes, gives you TWO banners.**
      This is the one the first build got wrong: the markers are per session *per
      state*, so the permission banner no longer swallows the finish. Approving a
      prompt fires no `UserPromptSubmit`, so nothing else clears them in between.
- [ ] Known and left as specified: a **second** permission prompt in the same turn is
      silent, because it is the same state. Say if that annoys you — an unanswered
      prompt blocks the turn, so there is an argument for notifying every time.
- [ ] **The `👀` / `✅` rule changed too.** Looking at a finished instance only
      collapses its `✅` to `👀` when a terminal is actually frontmost. Before Phase 5
      the helper that answers that did not exist and the check was skipped, so a
      focused pane counted as seen with the terminal behind a browser. Try it: finish
      a turn, click into a browser without touching the terminal, and the `✅` should
      still be there when you come back.
- [ ] If your terminal is not iTerm2, Terminal, Ghostty, WezTerm or Alacritty, the
      frontmost check will not recognise it and you will get a banner even while
      looking straight at the pane. Fix by exporting `CLAUDE_NOTIFY_TERMINALS` with
      your bundle id — `lsappinfo info -only bundleID "$(lsappinfo front)"` prints it.

## Round 5c — tab labels

- [ ] Start a session and send a first message. Within a turn the window's tab reads
      `<repo>: <the first thing you asked>`, cut to 24 characters.
- [ ] **The width is the judgement call.** With three or four windows open, is 24
      characters of topic right? Too long and the tabs crowd out the fleet bar; too
      short and every tab reads the same. The number is `TOPIC_MAX` at the top of
      `claude/hooks/fleet/claude-tab-label.sh`.
- [ ] Two windows on the same repo still read `repo` and `repo~2` in front of their
      topics — the launcher's disambiguation is preserved.
- [ ] A session started with a slash command gets **no** label; the tab keeps the
      repo name.
- [ ] `Alt Space ,` still renames a window by hand, and the label does not come back
      and overwrite it — it is written once per session.

## Round 5d — nvim, only if you want it

Nothing was installed. `~/.config/nvim` is untouched NvChad and `nvim` at the prompt
is exactly what it was.

- [ ] If you want the cockpit's two keymap decisions, add this to the end of
      `~/.config/nvim/init.lua` with this repo's `nvim/lua` on the runtimepath:
      `pcall(function() require('claude.cockpit').setup() end)`
- [ ] Either way, worth running once inside your real config:
      `:lua require('claude.cockpit').check()` — it lists any mapping of yours on an
      Alt chord tmux eats first. Those mappings are not overridden, they are
      **unreachable**, and they fail silently.
- [ ] **There is already one, found 2026-09-11:** NvChad binds `<A-h>` (horizontal
      terminal) in `nvchad/mappings.lua`, and `tmux.conf` binds `M-h` in the root
      table, so `Alt h` moves pane focus and NvChad's horizontal terminal cannot be
      opened that way at all. `<A-v>` and `<A-i>` are fine — tmux binds neither.
      Nothing here changes your mapping; decide whether you want it rebound.
- [ ] Note the `;` → `:` map in `cockpit.lua` is **already in your `mappings.lua`**
      (line 7), so `setup()` really only adds `[e` / `]e`. The handoff warns that
      with `flash.nvim` installed a plain `;` mapping silently does nothing, because
      flash owns `f`/`t`/`;`/`,` — **you do not have flash**, so that trap does not
      apply here. It will if you ever add it.

---

## Round 6 — the window manager

skhd grabs keys system-wide, and neither `expect` nor `tmux send-keys` reaches that
layer: `osascript` can, but only with an Accessibility grant of its own, which is not
worth opening for a test. So this one is by hand.

- [x] On a tiled space, `Ctrl-Opt-h` / `Ctrl-Opt-l` move focus between windows
      (2026-09-27). This proves skhd has Accessibility and reaches yabai.
- [ ] Inside tmux, `Alt-h` / `Alt-l` still move between panes. skhd must not have
      taken them; preflight 4c checks the file, and this checks the keyboard.
- [ ] `Ctrl-Opt-f` fills the screen and returns; Ctrl-drag moves a window.
- [ ] From the Moonlander (README decision 17): the right middle thumb plus the left
      green thumb and `h`/`l` move focus; Esc/Hyper and `h`/`l` swap; the left red
      thumb, once Oryx makes it Meh, and `h`/`l` warp; and Option-Shift-] types `’`
      in a text field again.
- [ ] The same from the iPad over Jump Desktop.
- [ ] **Meh-l** on the rightmost window of a space → it goes to the next space and
      you follow; on the last space a new one is made, unless it was alone there.
      **Meh-h** on the leftmost brings it back. Checked 2026-11-08 by script and by a
      synthesized Meh-l through skhd; the Moonlander's own thumb is still yours.
- [ ] From Chrome, with no terminal in front, `Ctrl-Opt-/` shows the keys sheet in
      the middle of the screen, and `Esc` closes it (README decision 27). On
      2026-10-03 this passed through skhd with chords sent by `osascript` System
      Events from a Claude Code pane, so on this Mac that route does reach skhd.
      This step is for a real keyboard, and for the iPad.
- [ ] **The local files took** (README decision 28), after `skhd --restart-service`
      and `yabai --restart-service`: `Ctrl-Opt-V` and `Ctrl-Opt-W` open the two apps
      in `skhd/local.skhdrc`; `grep 'load directive' /tmp/skhd_$USER.err.log` finds
      no "could not open file" line from this restart; and the VPN client's window
      floats (`yabai -m query --windows --window` on it reads `"is-floating":true`).
      Then move `skhd/local.skhdrc` aside, restart skhd, and `Ctrl-Opt-h` still
      moves focus: a missing file must cost only those two keys. Put it back.

To undo it: `rm ~/.config/yabai ~/.config/skhd`, then `skhd --stop-service` and
`yabai --restart-service`, which leaves yabai floating everything, as before.

## Round 6a — SIP off, for yabai's scripting addition

Decided 2026-09-28, reversing decision 19. Steps are yabai's wiki's for Apple Silicon
on macOS 13 and later, checked the same day against yabai v7.1.25 on macOS 15.7.4.
Recovery cannot be driven from here, and neither can a sudo password, so this is
yours. Everything after step 4 is the repo's, done in a session afterwards.

1. [x] Shut down. Press and hold the power button until "Loading startup options"
       appears, then Options → Continue. Log in if asked.
2. [x] Utilities → Terminal, and run exactly this. It leaves SIP partly on; `csrutil
       disable` would turn off more than yabai needs. The warning it prints is
       expected.
       ```
       csrutil enable --without fs --without debug --without nvram
       ```
3. [x] Restart into macOS, then run this in a terminal and restart once more:
       ```
       sudo nvram boot-args=-arm64e_preview_abi
       ```
4. [x] `csrutil status` reads `disabled` or `unknown` (the latter is normal on 15),
       and `nvram boot-args` shows `-arm64e_preview_abi`.

Then, in a session here:

5. [x] The sudoers entry that lets yabai load its addition without a password. It
       pins yabai's SHA-256, so **it goes stale on every `brew upgrade yabai`** and
       must be re-run then. **Run it in a real terminal pane, not through Claude
       Code's `!`**: that has no terminal, so sudo cannot ask for the password and
       fails with `a terminal is required` (2026-09-28).
       ```
       echo "$(whoami) ALL=(root) NOPASSWD: sha256:$(shasum -a 256 /opt/homebrew/bin/yabai | cut -d " " -f 1) /opt/homebrew/bin/yabai --load-sa" | sudo tee /private/etc/sudoers.d/yabai
       ```
6. [ ] The addition loads. Without step 6a every attempt fails with
       `(os/kern) protection failure` in `/tmp/yabai_mk.err.log` (README decision 19).
       6a, in a real pane, and again after every `brew upgrade yabai`:
       ```
       sudo ~/projects/claude-cockpit/yabai/patch-sa-abi.sh && sudo yabai --load-sa
       ```
       Then `yabai -m window --opacity 0.9` returns 0 rather than "an error with the
       scripting-addition", and unfocused windows are dimmed. Both confirmed on
       2026-09-30 ("it works"); the box is the user's.
7. [ ] Ctrl-Opt-2 (Opt-Shift-2 from 2026-10-11 to 10-27, Ctrl-Opt-Shift-2 before 2026-10-04) sends a window to space 2 and goes with it; a click on a
       space number in the bar switches to it. Both need a real key or a real click.

To undo it: steps 1–2 with plain `csrutil enable`, then `sudo nvram -d boot-args` and
`sudo rm /private/etc/sudoers.d/yabai`, and `sudo rm -rf /Library/ScriptingAdditions/yabai.osax`
for the patched loader. An Apple Store repair also re-enables SIP.

## Rolling back

The cutover backup is `~/cockpit-cutover-backup-<timestamp>/`, and the displaced
files are beside their live paths:

```bash
rm ~/.config/tmux/tmux.conf ~/.claude/settings.json ~/.claude/hooks ~/.claude/themes
rm ~/.claude/statusline-command.sh
mv ~/.config/tmux/tmux.conf.pre-cockpit ~/.config/tmux/tmux.conf
mv ~/.claude/settings.json.pre-cockpit  ~/.claude/settings.json
mv ~/.claude/statusline-command.sh.pre-cockpit ~/.claude/statusline-command.sh
ln -sfn ~/projects/terminalSetup/hooks ~/.claude/hooks-terminalSetup
ln -sfn ~/projects/terminalSetup/tmux/claude-indicator.conf ~/.config/tmux/claude-indicator.conf
tmux kill-server
```

`~/projects/terminalSetup` was never modified, so that is all it takes.
