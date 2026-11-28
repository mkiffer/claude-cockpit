# Every preflight check, broken on purpose

A check that cannot fail reads as coverage and is worse than none. Each check in
`tests/preflight.sh` has been made to fail by changing the thing it is supposed to
notice. This is the record; re-run it after changing preflight.

The rig copies the repo to a scratch directory, mutates the copy, runs preflight
against it and greps for the specific failure. Nothing touches the real repo.

**Since 2026-09-27 part of this record also runs:** `bash tests/mutation-test.sh`
keeps the mutations below that later work is most likely to move code under, as
runnable ones. The prose here is still the reasoning. The rig is the part you can
re-run, and its own breakages are at the end of this file.

| Check | Mutation | Failure seen |
|---|---|---|
| every `set` takes effect | `pane-border-lines single` → `rounded` | `option did not take: pane-border-lines` |
| no Ctrl in the root table | append `bind -n C-x display-message hi` | `1 Ctrl bindings in the root table` |
| the bar is a `cat` | `status-right` → `#(bash ~/x.sh)` | `status-right runs bash` |
| Alt-arrows left free | append `bind -n M-Up select-pane -U` | `1 Alt-arrow bindings would be dead inside Claude Code` |
| one palette | `#6f9ef2` → `#6f9ef3` in tmux.conf | `has #6f9ef3, which is not in claude-theme.sh` |
| one palette, btop (4f since 2026-11-29, against `lib/desk-lib.sh`) | `cpu_box` `#4a4566` → `#4a4567` in btop/themes/outback-dusk.theme | `has #4a4567, which is not in claude-theme.sh` (now `... not in lib/desk-lib.sh`) |
| the prefix is ours | `prefix M-Space` → `C-b` | `prefix is C-b, expected M-Space` |
| every script parses | append `if then fi` to claude-theme.sh | `parse: claude/hooks/lib/claude-theme.sh` |
| no Pre/PostToolUse | write a settings.json containing `PreToolUse` | `PreToolUse hook is registered` |

**The first row is why the check exists at all.** `set -g pane-border-lines rounded`
is in the handoff as a reason tmux must be >= 3.3. It is not a valid value at any
version: typed at a prompt it answers `unknown value: rounded` and exits 1, but
inside a config file the option is silently left at `single` and the parse does not
abort. "The config loads" was never the same claim as "the config took effect", and
only the read-back check can tell them apart.

**Two portability notes the rig itself turned up.** `sed` in an interactive shell
here is aliased to GNU `gsed`, so `sed -i` at the prompt behaves the GNU way while
the same line in a script gets BSD `/usr/bin/sed` and needs `-i ''`. The rig uses
`perl -pi -e` instead, which is the same on both. And `/bin/true` does not exist on
macOS -- it is `/usr/bin/true`, which is worth knowing before timing 100 forks with
the handoff's one-liner and reading the cost of 100 failed lookups.

## Phase 1 — `tests/hooks-test.sh`

Same rig, same rule.

| Check | Mutation | Failure seen |
|---|---|---|
| `--session-end` asks tmux nothing | hoist `look_around` above the branch | `--session-end made 2 tmux calls` |
| the two regex copies agree | prefix the bar's copy with `XX` | `the two working-regex copies have drifted` |
| the regex matches every measured row | break the `shells? still running` arm | `working row did not match: ✻ Cogitated for 17s · 1 shell still running` |
| …and no finished row | add `for [0-9]+s` to the pattern | `finished row matched: ✻ Cogitated for 17s` |
| `@claude-role` excludes a pane | delete the guard | `an editor view was counted as an instance` |
| a shell is never an instance | add `zsh` to the command test | `a shell was counted as an instance` |

**The first row is not hypothetical — it is how the bug was found.** The focus
lookup originally sat above the `session_end` branch, so `--session-end` made two
tmux calls inside the 1500ms Claude Code allows that whole batch. A live server
cannot show you a call that should not have happened; only a recording stub can.

The `@claude-role` row also cost a second attempt, and the reason is worth keeping:
the first mutation anchored on `continue$` and the line carries a trailing comment,
so nothing was changed and the check "passed". **A mutation that does not apply
looks exactly like a check that cannot fail.** Confirm the mutation landed before
believing either result.

## Phase 2 — `tests/pickers-test.sh`

| Check | Mutation | Failure seen |
|---|---|---|
| the `ls --` guard | drop `--` from `ls -t` | `only 0 of 2 family rows are titled` |
| the `grep --` guard | drop `--` from `grep -m1 -H` | `only 0 of 2 family rows are titled` |
| a worktree's `.git` is a file | `-e` → `-d` in claude-repos.sh | `expected 1 worktree row, got 0` |
| worktrees offer no NEW row | drop the `$owner` guard | `a worktree offered a NEW row` |
| the drill is only conversations | force the `-z $drill` branch true | `the drill offered a NEW row` |
| a chooser can close itself | delete the `ct_fzf_close_bind alt-s` bind | `claude-launcher.sh has no alt-s close binding` |
| a held Alt s leaves it open | guard `600` → `0` in `ct_fzf_close_bind` | `the repeat of the opening Alt s closed the picker` |
| a second Alt s still closes it | delete the launcher's close bind | `the second press did not close the picker` |
| a popup finds brew tools | drop the PATH prepend in `claude-lib.sh` | both section 8 checks: `drew 0, typed text in the pane 1` |
| the preview renders | drop the scratch `export HOME` (with a real Claude in `%0`) | `the preview is blank -- check --with-shell` |
| the menu names real commands | `next-window` → `next-windoww` | `menu names a command tmux does not have` |
| …including aliases | `set` → `sett` | `menu names a command tmux does not have: sett` |
| Alt s is NEW-only | `new_only=1` → `new_only=0` | `Alt s rows are not NEW-only: [ 2 family; 2 new;]`, `Alt s drew a RESUME or LIVE row` |
| normal mode swallows letters | the `:ignore` bind → `x:ignore` only | `normal mode typed into the query` |
| j moves down | `j:down` → `j:ignore` | `j did not move down` |
| k moves up | `k:up` → `k:ignore` | `k did not move up` |
| i enters insert mode | bind `I` instead of `i` | `insert mode did not filter`, `the filter left alpha on screen` |
| Esc leaves insert mode | the esc transform → always `abort` | `Esc from insert mode did not return to normal` |

**The vim-mode checks (2026-10-11) had two inert first drafts.** "Letters do not
type" matched `xz` on the prompt line, so a mutation that let `z` through and
ignored only `x` passed it: the check now fails on any letter after the prompt. And
"Esc in insert mode did not close the picker" read `sel.out`, which an abort leaves
empty too, so it could not fail. It is gone; the prompt-line check fails if the
picker closes. Also: the pointer cannot be the witness for j/k, because fzf 0.66
draws its gutter with the same `▌` the theme uses for the pointer. The preview's
repo name is the witness.

**The two Alt s repeat checks (2026-09-26) went wrong twice before they measured
anything, and both are traps in the rig rather than the subject.**

- **`press-keys.exp` delays are whole seconds.** `expect -timeout 0.25` is an error,
  the error kills the spawned client, and a dead client takes its popup with it — so
  every sub-second schedule reproduced "the popup flashes and closes" whether the
  fix was in or not. A delay of `0` is the repeat: the second key is already waiting
  when the popup's job starts.
- **Matching `claude > qqz` in the client log could not pass.** fzf redraws only what
  changed, so the query is never on the same line as the prompt. The witness is
  where typed text lands instead: fzf's query while the popup is up, the pane's shell
  once it is gone, and `capture-pane` reads the pane.

**And both then passed while the real bug shipped.** The scratch server took this
shell's PATH, which has brew; the live server, started by iTerm with no login
shell, has none — so on the real machine the launcher's `fzf` was *command not
found* and the popup closed in 80ms. The rig was green because its world was
kinder than the real one. The popup now gets `-e PATH=/usr/bin:/bin:/usr/sbin:/sbin`.

The preview check was not inert but **environment-dependent**: the rig used the real
`$HOME`, so the real `~/.claude/status` named the scratch server's `%0` as a live
Claude pane whenever the real `%0` was one. It failed exactly when a session was
running in the first pane, which is most of the time a human runs preflight.

**Three of these checks were inert when first written, and each was inert for a
different reason worth keeping.**

- The menu-table extraction used `sed -n '/^TABLE$/,/^TABLE$/p'`. The *opening*
  heredoc marker is `<<'TABLE'`, which does not match `^TABLE$` — so the range
  started at the **closing** marker and ran to end of file, yielding no rows. The
  check passed because it never checked anything.
- The `alt-a:abort` check was a bare `grep` for the string, and both scripts
  *explain* `alt-a:abort` in a comment. Deleting the binding left the prose, so the
  check stayed green. It is anchored on the `--bind` line now.
- `tmux list-commands <name>` **exits 0 and prints nothing** for a command tmux does
  not have, so it cannot be a validity test — the same shape as the Windows
  machine's `rename-tab --tab-id`, which exits 0 for an id that does not exist. The
  check is membership in the full list instead, and that list prints
  `set-option (set)`, so the parenthesised **alias** has to count: the menu really
  does use `set`, and an aliases-blind check reported the working table as broken.

A mutation that fails to apply also looks exactly like an inert check. Three perl
one-liners here silently matched nothing; the rig uses Python with an `assert` on
the anchor now, so a mutation that does not land says so.

## Phase 3 — `tests/editor-test.sh`

| Check | Mutation | Failure seen |
|---|---|---|
| a view already on target is left alone | delete the `[ "$pw" = "$DIV_WANT" ] && continue` | `a view already on target was resized anyway` |
| the clamp | delete the low-bound assignment in `div_clamp` | `the low clamp let the target reach 25` |
| an unknown action is an error | make the `*)` case a no-op | `an unknown action did not fail` |
| no split on `main` / `edit` | delete the window-name refusal | `claude-split built one on main` |
| the no-editor gate | replace the `have_editor` block with `:` | `SPLIT_NO_EDITOR was not set` |
| the new pane is tagged | delete the `set -p ... @claude-role editor-view` | `the new pane carries no role -- discovery would count it` |
| the origin window's view wins | force the preference branch false | `Enter walked to the edit window with the file already beside it` |
| the editor sits after `main` | delete the `move-window -a` | `the new edit window was left wherever new-window put it` |
| the 50-file cap | `CLAUDE_OPEN_MAX` 50 → 500 | `expected 50 files past the cap, got 60` |
| focus before zoom | swap the two calls | `focus/zoom order is wrong (select-pane line 6, resize line 5)` |
| the view is zoomed, never closed | `resize-pane -Z` → `kill-pane` | `the view was closed rather than zoomed` |
| symlinks resolved before comparing | delete `fs_realpath` from `norm()` | `tabpages 2 -> 3` |
| a stale socket is cleared | make the `rm -f "$sock"` a no-op | `the editor bound the conventional socket with the corpse still in place` |
| a live socket is never evicted | take the socket instead of a private name | `the live socket was not stepped around` |

**Three of these were inert on the first pass, and each for a reason worth keeping.**

- The no-editor gate's expected text was the wording of the check's own **ok**
  message, and the rig only looked for the string anywhere in the output. It matched
  the passing line. The rig now requires the text to appear on a line containing
  `FAIL`, which is the only thing that distinguishes a check that fired from a check
  that read its own success.
- The symlink row was grepping for the wrong failure. Removing `fs_realpath` does not
  change what `getcwd()` reports — `:tcd` resolves the path itself — so the first
  assertion still passes and only the *reuse* one breaks. A mutation can land, break
  something real, and still look inert if you are watching the wrong assertion.
- **The stale-socket check could not fail at all**, and the reason is structural
  rather than a typo: `claude-edit.sh` removes its own socket on the way out, so
  looking at the filesystem after the run proves nothing, and the stub `nvim` binds
  happily whether or not the corpse is still there. The observation had to move
  *inside* the moment being tested — the stub now records whether the file existed at
  the instant it was asked to `--listen`. A check whose subject has already been
  cleaned up by the time you look is indistinguishable from a check that passes.

## Phase 4 — `tests/review-test.sh`

| Check | Mutation | Failure seen |
|---|---|---|
| the `-z` guard | drop `-z` and the NUL-delimited read | `the spaced path came back as ["spaced name.txt"]` |
| `-uall` lists files, not directories | `-uall` → `-unormal` | `the untracked directory was collapsed` |
| tracked before untracked | `done` → `done \| sort -r` | `the groups are interleaved` |
| the picker clears its own argv | delete `set --` | `the picker's list is empty -- the sourced helper ate the pane id` |
| `--max-line-length` | delete the flag | `unified: the row is 410 columns wide in a 100-column pane` |
| the cache seal is checked | delete the sentinel test | `an unsealed file was served as a complete render` |
| the popup is the pane | ask for pane+2 | `wrong geometry` |
| it anchors on the conversation | force the role branch false | `the panel anchored on the editor` |
| the clamp | delete the height clamp | `no clamp` |
| `Alt d` closes it | delete `alt-d:abort` | `the second press did not close the picker` |
| Enter closes it too | delete `+abort` | `a key after Enter went nowhere, so the picker is still up` |
| Enter carries every marked row | `{+2}` → `{2}` | `the editor holds [deep.txt]` |
| `--multi` belongs to this picker | delete `--multi` | `the editor holds [long.txt]` |
| the not-a-repo screen | force the branch false | `no not-a-repo screen` |
| the empty state | replace the refresh loop with `:` | `no empty state for a clean repo` |

**Two of these were inert on the first attempt, and neither was a typo.**

- **The `+abort` check could not fail, because the rig destroyed its own subject.**
  "Enter closes the popup" was asked by pressing Enter in one `press` call and looking
  for the consequence in the next — but each call attaches a fresh client, and **a
  tmux popup belongs to the client that opened it and dies when that client
  detaches**. So the popup was always gone by the time the question was asked, with
  or without the binding. Deleting `+abort` left the whole section green. Both halves
  are driven through one attachment now. The general form is worth keeping: *a check
  whose subject is torn down by the harness between the action and the assertion
  cannot fail* — the same shape as the stale-socket check in Phase 3, where the script
  cleaned up before anyone looked.
- **A mutation that applies and still changes nothing** looks exactly like a check
  that cannot fail. `done | sort` was supposed to interleave the two groups; in ASCII
  a leading space sorts before `?`, so ` M path` rows stay ahead of `?? path` rows and
  the output was byte-identical. `sort -r` was the mutation the check deserved.

**And one failure was the check being wrong rather than the code.** The
quote-and-parentheses assertion compared a full path against a basename, because
`bufname('%')` returns whichever form the buffer was created with — relative to the
tabpage cwd in one case, absolute in the other. `fnamemodify(..., ':t')` is what the
question actually was.

## Phase 5 — `tests/phase5-test.sh`

Same rule, run through a harness that refuses to score a mutation it could not
apply: it diffs the file after the `perl -pi -e` and prints **INERT MUTATION** if
nothing changed, because a mutation that does not land and a check that cannot fail
produce the same green.

All 61 checks have been made to fail. The mutations, grouped by subject.

**One of them found a live crash rather than confirming a guard.** `oid` is assigned
only inside the `# branch.oid` arm of the parse loop, so a `git status` answering
with a detached head and *no* oid line reached `${oid:0:7}` with the name unset and
`set -u` aborted the whole script — which for a status line means an empty row and
an error written wherever Claude Code sends a status-line command's stderr, i.e.
nowhere anyone would look. Written up here because the check came second: the bug
was found by handing the script a stub `git` and asking what it did, which is the
same move that produced the row above it.

### The status line — `claude/statusline-command.sh`

| Check | Mutation | Failure seen |
|---|---|---|
| the line carries every field | blank the model argument | `missing from the line: [Opus 5]` |
| 42.7% fills three of eight | rounding `+50` → `+99` (a ceil) | `unexpected ctx bar` |
| 0/6/7/50/100 round right | the same ceil | `bar for 6% is not ░░░░░░░░` |
| a missing percentage draws no bar | treat `""` as 0 instead of returning | `a payload with no percentages still drew a bar` |
| non-JSON still draws a line | `exit 1` when jq cannot parse | `non-JSON payload: rc=1 out=[]` |
| an empty payload exits 0 | `exit 0` → `exit 3` | `empty payload rc=3` |
| git runs once, then not again | never read the cache | `git spawns: 1 after one render, 3 after three` |
| a stale cache respawns git | force `fresh=1` | `a cache older than the TTL respawns git` |
| a non-repo caches the miss | only write the cache when a branch was found | `non-repo forked git 2 times in two renders` |
| the cache is a subdirectory | touch a plain file in the status dir | `1 plain files in the status dir; a scanner would read them` |
| a detached HEAD shows the sha | drop the `(detached)` translation | `a detached HEAD printed the literal (detached)` |
| …and one with no oid line survives | drop the `oid=''` initialiser | `rc=1 err=[… line 170: oid: unbound variable]` |
| a clean tree has no asterisk | hardcode `*` into `git_info` | `a clean tree printed the dirty marker` |
| an untracked file is dirty | drop `?` from the status-line case | `an untracked file did not mark the tree dirty` |
| `~` replaces the home prefix | remove the substitution | `the home prefix was not replaced with ~` |
| …and only the prefix | `${cwd/#$HOME/~}` → `${cwd/$HOME/~}` | `the home path was replaced somewhere other than the start` |
| the palette is sourced | point `LIB` at a nonexistent path | `CT_BLUE not found in the output` |

**The anchored-`~` check was inert on the first attempt, and the reason generalises.**
`${var/pat/rep}` replaces the first match and `${var/#pat/rep}` replaces a match at
the start — **which are the same thing whenever the match IS at the start**, and for
a cwd the home path always is. The check was written against an ordinary path, so
deleting the anchor changed nothing. It now asserts both halves, and the second half
uses a path with the home string deeper inside it, which is the only shape that can
tell the two forms apart.

**`a payload with no percentages still drew a bar` is the check worth keeping in
mind.** An empty bar and a missing bar look nearly identical on screen and mean
completely different things — zero, versus the payload not saying.

### The notifier — `claude/hooks/fleet/claude-notify.sh`

| Check | Mutation | Failure seen |
|---|---|---|
| the stub is really on the path | — (asserted first, see below) | — |
| the title names the repo | run the frontmost check unconditionally | `unexpected notification` |
| once per work cycle | let the noclobber redirect fail open | `the marker did not suppress the second notification` |
| …and silently | put `2>/dev/null` back after the redirect | `stderr on the dedup path` |
| permission has a sound | — (see the row below) | `no sound on permission` |
| a finished turn is silent | give `done` a sound too | `a finished turn should not make a sound` |
| an unknown state is a no-op | accept `running` as a state | `a non-done/permission state was not a no-op` |
| gate order: no lsappinfo when off-screen | drop the `visible` guard | `gate order wrong: lsappinfo=[front` |
| frontmost terminal suppresses | compare `$front` against `""` | `a pane the user is looking at still notified` |
| a backgrounded terminal does not | `exit 0` whenever the pane is visible | `a backgrounded terminal suppressed the notification` |
| `session_attached` is a count | drop the `-gt 0` test | `session_attached=0 was treated as visible` |
| a quote cannot end the literal | delete the quote-escaping line | `quote not escaped` |
| a backslash is escaped first | delete the backslash-escaping line | `backslash not escaped` |

**Rig B asserts its own stub before it asserts anything else**, because every "did
NOT happen" check below it reads a zero, and a stub that is being bypassed produces
exactly that zero. The `frontmost check runs unconditionally` mutation is the one
that proves it: it failed nine checks at once, starting with `the osascript stub
logged nothing; every check below is inert`.

### The tab label — `claude/hooks/fleet/claude-tab-label.sh`

| Check | Mutation | Failure seen |
|---|---|---|
| renamed to alias plus topic | take the alias from the cwd | `name is [repo: wire up the notifier]` |
| the marker follows the rename | never write the marker | `no marker after a successful rename` |
| a second pass is idempotent | stop truncating the alias at the colon | `name is [myrepo: wire up...: wire up...]` |
| the launcher's `~2` survives | take the alias from the cwd | `name is [repo: ...]` |
| a long topic is cut | delete the truncation | `name is [myrepo: xxx…107 chars]` |
| array content is read | force the string branch | `name is [myrepo]` |
| tags are stripped | delete the `gsub("<[^>]*>"; "")` | `name is [myrepo: <system-reminder>noise</]` |
| a slash-command session is skipped | drop the `(local command session)` arm | `name is [myrepo: (local command session)]` |
| no transcript ⇒ no marker | write the marker up front | `name=[myrepo] marker=[yes]` |
| a dash-leading name is not options | drop the `--` from `rename-window` | `name is [-dashy]` |
| a `#{...}` cannot be expanded | delete the `${topic//#/##}` line | `a #{...} in the topic was expanded into the window name` |
| a `#[...]` cannot restyle the bar | the same | `a #[...] in the topic was not escaped` |

**Three of these were inert, one of them found dead code, and one of them found a way in.**

- **`automatic-rename is turned off` could not be made to fail, and the line it was
  testing was doing nothing.** The script set the option off before renaming, on the
  theory that tmux would otherwise overwrite the label with `zsh`. Measured on tmux
  3.5a: **`rename-window` already sets `automatic-rename` off for the window it
  renames** — `show -wv` reads `on` before the call and `off` after. `new-window -n
  <name>` does the same at creation, and `tmux/tmux.conf` sets it off globally on top
  of both. Triply redundant. The line is gone, the check with it, and the
  measurement is written into the script. **The mutation that was supposed to break
  the check is what proved the code was never doing anything** — which is the best
  argument for this file that Phase 5 produced.
- **The escape/truncate order check was inert because tmux erases the difference.**
  It asserted that escaping after the cut cannot leave a dangling `#`, and it held
  with the order reversed. Chasing that turned up why: **`rename-window` consumes
  one level of escaping**, so `a##` and `a#` are stored as the same window name —
  there is nowhere for a check to see the two orders differ. It was also not the
  hazard it was written up as, since the topic is last in the name and a trailing
  `#` has nothing after it. The check is gone, replaced by a comment where it was,
  and the script's own note now gives the real (duller) reason for the order: the
  budget should count characters the user typed.

- **The `--` check was inert because the guard only matters for the WHOLE argument.**
  It was written with a topic of `--force the thing`, but the argument
  `rename-window` receives is `<alias>: <topic>` — which starts with the alias, so a
  dash in the topic can never reach the front. The alias comes from the window's own
  name, and `bind ,` lets the user set that to anything, so the reachable case is a
  window named `-dashy`. That is what it tests now.

**The two `#` rows are the one genuine security finding in Phase 5, and neither was
on the list of things to test.** The topic is the first thing typed into a Claude
session — arbitrary text, and in an agentic session not necessarily typed by a
person. Measured on tmux 3.5a, 2026-09-10:

- **`rename-window` format-expands its argument.** Renaming to `topic #{session_name}
  #S` stores `topic i i`. So a prompt could put tmux's own state into a tab.
- **A stored `#[fg=red]` is applied as STYLE**, not shown as text, because
  `tmux.conf` draws the name through `#W`. So a prompt could restyle the status bar.
- **`#(shell command)` is NOT executed.** This was the one worth checking hardest,
  since it is the form that would be a real command injection: renaming to `topic
  #(touch /tmp/PWNED)` stored `topic ` and the file never appeared, with two seconds
  to do so. Doubling every `#` makes all three inert.

### The frontmost helper and the fleet updater — added once `MAC-HANDOFF.md` arrived

Reading the handoff turned up a rule that had never been applied and a marker rename
that had broken a contract between two scripts. Neither had any coverage at all,
which is how both survived.

| Check | Mutation | Failure seen |
|---|---|---|
| a known terminal in front exits 0 | — (covered by the two below) | — |
| "could not tell" is its own answer | `exit 2` → `exit 1` on an empty id | `an empty bundle id did not exit 2` |
| the terminal override works | read a different variable name | `the override did not take` |
| the marker test matches what the notifier writes | glob back to bare `notify-$sid` | `the notify-marker test did not match what the notifier writes` |
| retraction sweeps per-state markers | drop the `-*` from the `rm` | `retraction failed` |
| a missing helper is not "they are looking" | guard back to `[ ! -x "$fg" ] \|\|` | `a missing helper was treated as 'they are looking at it'` |
| a permission does not swallow the finish | one marker per session again | `the permission marker suppressed the finish` |
| new work sweeps every notify marker | drop `"$notify"-*` from the clear | `markers survived a running state: notify-…-done notify-…-permission` |

**Two of these were inert on the first attempt, and both for the same reason: the rig
never reached the code.**

- **The marker-shape check could not fail**, because every fleet case in the rig used
  state `done` with no `viewed` marker — which makes the *first* half of the
  retraction condition true on its own, so the notify-marker test was never
  evaluated. A `permission` state is the only case where the marker test can trigger
  retraction alone, and that is what it uses now.
- **The missing-helper check could not fail**, because the guard being mutated
  (`[ -x "$fg" ] &&` back to `[ ! -x "$fg" ] ||`) only differs when the file is
  absent — and the rig always had it. It now `chmod -x`es the helper for one run,
  which is the pre-Phase-5 state exactly.

Both are the same shape as the popup check in Phase 2: **a check whose subject the
harness never puts into the failing state cannot fail.** That is now three times.

### The seam — `claude/hooks/fleet/claude-status.sh`

| Check | Mutation | Failure seen |
|---|---|---|
| `running` reaches the labeller | delete the call | `the labeller was not called on running` |
| …once, then never again | drop the `[ -e ]` marker test | `the labeller ran despite the marker` |
| `SessionStart` does not | drop the `running` test | `the labeller ran on idle` |
| `done` reaches the notifier | delete the call | `the notifier was not called on done` |
| `running` does not | add `running` to the notifier's case | `the notifier ran on running` |

### Preflight's own new checks

| Check | Mutation | Failure seen |
|---|---|---|
| reserved keys agree | append `bind -n M-g …` to tmux.conf | `tmux binds M-g, which cockpit.lua does not reserve` |
| …in both directions | delete `'M-d'` from the module | `tmux binds M-d, which cockpit.lua does not reserve` |
| the status line sources the palette | point its `LIB` elsewhere | `no longer sources claude-lib.sh` — **only after the check was tightened**, see below |
| statusLine names brew bash | `statusLine.command` → `bash …` | `statusLine runs 'bash …', which does not start with /opt/homebrew/bin/bash` |

**A fourth was inert, and the mutation is what showed it.** `theme: the status line
sources the palette` was written as `grep -q claude-lib.sh "$SL"` — and pointing the
script's `LIB` at a nonexistent path left the check green, because the script's own
header explains at length *why* it sources the library, so the string is in four
comments. What actually caught the mutation was the phase5 suite's `CT_BLUE not
found in the output` assertion, one section further down. The check is anchored on
the assignment now (`^LIB=.*claude-lib\.sh`), which fails on the same mutation.
**A check that matches prose is a check that matches prose**, and this repo's files
are mostly prose.

**The `statusLine` check exists because the old one could not see it.** Section 7
asserted "every hook command names brew bash absolutely" and walked `.hooks` only —
so `statusLine` ran as plain `bash` for the whole of Phases 0–4 while the check
reported clean. Invoking a script by name that way ignores its shebang, and `bash`
on a PATH without brew first is **3.2**, where `printf -v` into a named variable and
character-wise `${x:0:n}` do not behave. Nothing had broken yet only because nothing
under `statusLine` had needed bash 5 until now.

---

## Round 2, 2026-09-12 — the clip path, found by hand

The first defect this repo's **manual** rounds found, and it had been live since the
bar was written. `clip()` ended `CLIP="$CLIP…"`, unbraced; bash absorbs the
ellipsis's leading `\342` into the identifier, looks up `CLIP\342`, and `set -u`
aborts. The user saw it as a Stop hook error mid-turn — `CLIP?: unbound variable` —
and the bar stopped updating from then on.

**Why nothing above caught it, which is the part worth keeping.** The line only runs
when `cut=1`, and the budget is `FLEET_COLS/_named - 3`: **51 columns with one named
instance, 24 with two.** Every existing check renders one pane, so the line was
unreachable in the whole suite. That is the second inert-check mode in `CLAUDE.md` —
the subject was live code, but the two states were indistinguishable where the checks
looked. It took two instances holding badges at once, which is Round 2's entire
premise, and the README had already predicted Round 2 was the check most likely to
find something.

| Check | Mutation | Failure seen |
|---|---|---|
| two long names: renderer exits 0 | `${CLIP}` → `$CLIP` | `renderer exited 1` |
| …nothing unbound on stderr | same | `line 237: CLIP?: unbound variable` |
| …a clipped label reached the bar | same | `no ellipsis in the bar` (empty output) |
| no unbraced expansion before a glyph | same | `claude/hooks/fleet/claude-fleet-update.sh:237` |

All four were confirmed to fail against the restored bug and pass against the fix.

**The lint itself was wrong twice before it was right, both in ways this file already
warns about.**

1. **Dialect.** It began as `grep -E '[^\x00-\x7F]'`. Under the ugrep an interactive
   PATH resolves, that is a byte class and it found exactly the one line. Under the
   BSD grep `preflight.sh` actually gets, it is the literal set `{\, x, 0-7, F}` and
   it matched `$USER `, `$LIB"` and fifty other innocent lines. Same pattern, same
   repo, two answers. `CLAUDE.md` says never depend on which grep you got; this is
   what that costs. It is `perl` now, which reads bytes everywhere.
2. **Prose.** The corrected lint then flagged **its own explanatory comment**, which
   writes the broken form deliberately in order to explain it. Comment lines are
   skipped now. That is the fourth mode — *a check that matches prose* — arriving as
   a false alarm rather than a false pass, in a repo that is mostly comments.

---

## Phase 6, 2026-09-12 — the branch by builtin, the dirty marker by cached git

The status line's two halves were split. The branch is read from `.git/HEAD` with
builtins on every render; only dirtiness stays behind the 3-second cache. This is
`MAC-HANDOFF.md`'s "builtins for the branch (walks up to `.git`, follows a worktree's
`gitdir:` file)", with the dirty marker the spec leaves out kept as the cached half —
the README had already named the hybrid as the next move here.

The section A rig changed shape with it. It used to hand the script `/w/repo`, a path
that does not exist, and let a stubbed `git` answer both halves. A branch reader that
reads files cannot be tested through a path with no files at it, so the fixtures are
now **real directories with hand-written `.git` files** — not `git init`, because
what is under test is a format reader and a real `git` in a rig whose premise is that
the stub is never reached would be a second subject. The shapes were checked against
an actual `git worktree add` and `git submodule add` first: a worktree's `.git` holds
an **absolute** `gitdir:`, a submodule's holds a **relative** one.

| Check | Mutation | Failure seen |
|---|---|---|
| git asked for status only, never `--branch` | put `--branch` back on the call | `git was still asked for --branch` |
| an old-format `git-` cache is ignored | cache filename back to `git${key}` | `an old-format git- cache file was still read` |
| a non-repo never forks git at all | `if [ -n "$branch" ]` → `if true` | `non-repo forked git 1 times in two renders` |
| …and writes no cache entry | same | `a non-repo still wrote a cache entry` |
| a branch change shows on the next render | *(see the revert below)* | `no branch after the HEAD change` |
| a cwd below the root still finds the branch | `d="${d%/*}"` → `break` | `no branch from a subdirectory` |
| a worktree's `gitdir:` file is followed | `[ -f "$d/.git" ]` → `if false` | `no branch from a worktree` |
| a relative `gitdir:` resolves against the file | `$d/$gitdir` → `$cwd/$gitdir` | `no branch from a relative gitdir` |
| a detached HEAD shows seven characters | `${_head:0:7}` → `$_head` | `printed more than seven characters` |
| a `.git` with no readable HEAD still draws | silence stderr after the open | `err=[... HEAD: No such file or directory]` |

**The last one was not a mutation — it was a real defect the check found on its first
run.** `read -r _head < "$gitdir/HEAD" 2>/dev/null` looks like it silences the
failure and does not: redirections are applied **left to right**, so the open fails
and prints *before* `2>` has moved stderr anywhere. A status line that writes to
stderr writes it wherever Claude Code sends that, which is nowhere anyone looks —
the same invisible-degradation class as the `set -u` abort the old reader had. The
fix is `read -r _head 2>/dev/null < "$gitdir/HEAD"`, and the order is now commented
at both reads.

**One check was inert on its first writing, and it is the second failure mode again.**
`a relative gitdir: resolves against the .git file's directory` was run from
`$W/sub` — the directory that *holds* the `.git` file. There `$d` and `$cwd` are the
same string, so swapping one for the other changes real code and nothing observable:
the mutation applied, and every assertion still passed. It is run from `$W/sub/deep`
now, one level down, where the two bases differ. Nothing was wrong with the
assertion; the **fixture** could not tell the two states apart.

**A second harness fault, caught the same way.** The stale-cache check read its cache
file without testing it was there, so a missing file aborted the whole script — and
the mutation aimed at the check *after* it never ran, while the one failure on screen
pointed somewhere else entirely. That is the third mode, the harness destroying the
subject, and it cost a real mutation before it was spotted. The read is guarded now.

**The strongest mutation available was the previous implementation itself.** Running
the new suite against `git show HEAD:claude/statusline-command.sh` fails **14**
checks. A revert cannot pass quietly.

### The dead `automatic-rename off`, removed

`claude-launcher.sh` set `automatic-rename off` on a window it had just created with
`new-window -n`. Phase 5 recorded it as dead three times over but left it alone as
Phase 2 code. Re-measured here before touching it, on tmux 3.5a and with
**`-f /dev/null`** so the repo's own config could not colour the answer — the earlier
attempt at this measurement ran on a scratch server that had loaded
`~/.config/tmux/tmux.conf` and reported a global default of `off`, which is this
repo's setting and not tmux's:

| | `automatic-rename` |
|---|---|
| global default, no config | `on` |
| window after `new-window -n mywin` | `off` |
| window after `new-window` with no `-n` | *(unset — inherits)* |
| window after `rename-window` | `off` |

So `-n` sets it by itself, and the call was redundant. `pickers-test.sh` stays at 19
and no check was touched to keep it there — nothing asserted the line; the only
mentions of `automatic-rename` under `tests/` are the prose in this file and in
`phase5-test.sh` explaining why there is no check for it.

---

## 2026-09-27 — `tests/mutation-test.sh`, the rig that keeps these runnable

Seeded with eight rows from the tables above: the ones on code that backlog items 2–6
(README, *Catching up with Windows*) will move. They are the fleet updater's clip and
retraction, the seam's marker sweep, discovery's role and shell guards, the launcher's
owner guard and close bind, and the diff preview's seal. `--list` names them.
`claude_lock` has no check at all, so it has no row; item 5 brings both.

A mutation rig is a check too, so it was broken the same way. It was run against a
scratch copy of the repo with bad mutations appended, one for each verdict other than
`killed`:

| Verdict | Made to happen by | Seen |
|---|---|---|
| INERT, anchor missing | an anchor that is not in the file | `anchor found 0 times` |
| INERT, nothing changed | old and new the same string | `is byte-identical after the mutation` |
| SURVIVED | rewrite a comment in `claude-live-panes.sh` | `hooks-test.sh still passes` |
| WRONG | the role-guard mutation, expecting the shell guard's text | `failed, but not with "a shell was counted…"`, followed by the FAIL line it did produce |
| BASELINE | the copy's subject broken before any mutation | `hooks-test.sh fails unmutated, so nothing it says counts` |

**BASELINE exists because a red suite kills every mutation.** If a suite was already
failing for some other reason, each mutation would then look as though it had been
caught. **WRONG exists for the same reason at a finer grain.** A mutation can break
something real without breaking the thing its row names (the symlink row in Phase 3).
The rig also requires the expected text to be on a `FAIL` line, not just anywhere in
the output, because a check's `ok` message can carry the same words (the no-editor
gate, Phase 3).

**Preflight's glyph lint caught the rig on its first run.** The `fleet-clip` row has
to write `CLIP="$CLIP` followed by an ellipsis, because that is the defect. Written out
literally in `mutation-test.sh`, that string is the defect, so section 2 flagged the
file and failed. The lint was right: the lint does not know the line is a string
rather than code. The rig now writes the ellipsis as `$'\xe2\x80\xa6'`, and the
mutation it produces is byte-for-byte the same. It was re-run and was still killed.

---

## 2026-09-27 — the hooks Claude Code keeps the stdout of print nothing

Backlog item 2. Until now `claude-fleet-update.sh` printed the bar as well as writing
`.rendered`. Claude Code adds a `SessionStart` or `UserPromptSubmit` hook's stdout to
the conversation, so every prompt carried tmux markup into the model's context. The
fix is at the source rather than a `>/dev/null` in `settings.json`: the updater prints
nothing on any path, including the rate gate and the lock-busy exit, which used to
print the cache. `hooks-test.sh` section 9 runs every command those two events hold,
exactly as `settings.json` spells them, against the stubbed hooks.

| Check | Mutation | Failure seen |
|---|---|---|
| none of them prints to stdout | put `printf '%s' "$markup"` back after the cache write | `a hook's stdout goes into the conversation` |
| it ran what the file holds | the section's `jq` path `.hooks[$e]` → `.hook[$e]` | `ran only 0 hook commands out of settings.json -- the check below is inert` |
| a clipped label reached the bar | *(existing row, `fleet-clip`)* | still `renderer exited 1`, now read from `.rendered` |

**The second row is there because an empty loop passes.** If the `jq` path finds no
commands, nothing runs, nothing prints, and "none of them prints" would be true. The
section counts what it ran, and the mutation shows that count failing.

**The stubbed hooks are not optional here.** `running` calls the tab labeller, and
the hook commands name `~/.claude/hooks`. Under the rig's HOME that path would lead
to the repo's own hooks and the real tmux, and the labeller would have renamed a
window on the live server. The section gives the commands a HOME whose
`.claude/hooks` is the stubbed copy.

**The clip check moved from stdout to `.rendered`, and now deletes it first.** Section
2's refresh writes a `.rendered` of its own. If the clip run died before writing, a
check reading the file would have been reading section 2's bar. It would still have
failed, but on the wrong evidence.

All three mutations are rows in `tests/mutation-test.sh` (`hook-stdout`,
`hook-stdout-ran`, `fleet-clip`) and all three are killed.

## 2026-09-27 — preflight 4c, the window manager

| Check | Mutation | Failure seen |
|---|---|---|
| yabairc is executable | `chmod -x yabai/yabairc` in a scratch copy, confirmed `! -x` before the run | `yabai/yabairc is not executable` |
| no skhd chord on the Meta layer | `ctrl + alt - h` → `alt - h` | `skhdrc binds the terminal's Meta layer: alt - h` |
| yabai by absolute path | `: /opt/homebrew/bin/yabai --restart-service` → `: yabai --restart-service` | `skhdrc calls yabai relative to PATH` |
| mouse modifier leaves clicks alone | `mouse_modifier ctrl` → `cmd` | `mouse_modifier cmd takes a click the terminal or browser uses` |
| the live layout is the file's | `layout bsp` → `float` | `yabai's live layout is 'bsp', yabairc sets 'float'` |

**The first row is by hand because the rig mutates text, not modes.** The scratch
copy is made with `rsync -a`, which keeps the bit, so the unmutated copy passes it.

The other four are rows in `tests/mutation-test.sh` (`skhd-meta`, `skhd-relpath`,
`yabai-mouse`, `yabai-layout`), all four killed on 2026-09-27. The baseline needs
skhd running, and skhd needs Accessibility, a click in System Settings.
`yabai-layout` also needs yabai running: with it stopped the check
skips, and the rig reports that as WRONG, correctly.

### 2026-10-03 — 4c, the keys sheet

| Check | Mutation | Failure seen |
|---|---|---|
| every chord has English | skhdrc `-m space --rotate 90` → `-m space --mirror y-axis` | `keys sheet has no English for: yabai -m space --mirror y-axis` |
| no chord dropped | keys-sheet.sh `0x2C) printf '/' ;;` → `0x2C) ;;` | `keys sheet shows 25 of skhdrc's 26 chords` |

The second one drops a single key, not every key. A check that only noticed an
empty sheet would pass it. Both are rows in `tests/mutation-test.sh` (`keys-raw`,
`keys-drop`).

### 2026-10-04 — 1b, the iTerm2 profile, and the app keys

| Check | Mutation | Failure seen |
|---|---|---|
| the profile runs the window script | none needed: the live profile still ran `/opt/homebrew/bin/tmux new -A -s claude` | `iTerm2 profile 'Claude Copilot' runs '/opt/homebrew/bin/tmux new -A -s claude', not the cockpit's window script` |
| ... and the script it names exists | a copy of the plist, `Command` → `/nope/iterm/cockpit-window.sh`, via `PREFLIGHT_ITERM_PLIST` | `... runs /nope/iterm/cockpit-window.sh, which is not an executable file` |
| every app chord has English | keys-sheet.sh `*"/usr/bin/open -a "*)` → `*"/usr/bin/open -a XX"*)` | `keys sheet has no English for: /usr/bin/open -a "Google Chrome"` |

The first row is the bug the check was written for, seen live before the fix. The same
plist copy with `Command` set to the real script passed, so the check can pass. 1b reads
iTerm's plist, which the rig's scratch copy does not contain, so neither 1b row is in
`tests/mutation-test.sh`; the third is (`keys-app`). Until the profile is switched, 1b
is red, and so is every preflight baseline in the rig.

### 2026-10-08 — 4c, a wallpaper click does not reveal the desktop

| Check | Mutation | Failure seen |
|---|---|---|
| reveal-on-click is off | a scratch plist with `EnableStandardClickToShowDesktop` true, via `PREFLIGHT_WM_PLIST` | `macOS reveals the desktop on a wallpaper click (1), and a yabai focus can be one` |
| ... and unset is not off | a scratch plist without the key | `... (unset, so Always) ...` |

The live setting, 0 since the user changed it, passed. The subject is macOS's own
preference, which the rig's scratch copy does not contain, so neither row is in
`tests/mutation-test.sh`.

### 2026-10-11 — 4c, skhd moves to Opt-Shift

The Meta-layer rule was "no chord of only alt and shift". With every chord now
Opt-Shift it became "no bare alt, and no alt+shift on a key whose shifted character
tmux binds", the list read from tmux.conf. The Claude menu moved from `M-?` to `M-/`
on the same day, so that list is empty today and the second half guards the next
binding. Each mutation was made in an `rsync -a` scratch copy, confirmed to differ,
and preflight run there:

| Check | Mutation | Failure seen |
|---|---|---|
| no bare-alt chord | skhdrc `alt + shift - h` → `alt - h` | `skhdrc binds the terminal's Meta layer: alt - h` |
| no alt+shift on a key tmux binds shifted | tmux.conf `bind -n M-a display-popup` → `M-B` | `skhdrc binds the terminal's Meta layer: alt + shift - b` |
| ... and the tmux list was read at all | tmux.conf `bind -n M-h if` → `M-y` | `read no M- bindings from tmux.conf, where M-h is one` |

All three are rows in `tests/mutation-test.sh` (`skhd-meta`, its anchor moved;
`skhd-shifted`; `skhd-mkeys`). The rig cannot score them yet, because preflight's
baseline is red on 1b (above).

### 2026-10-27 — 4c, skhd moves to Ctrl-Opt, Meh and Hyper

With no chord on Opt-Shift any more, the rule went back to "no chord of only alt and
shift", and the tmux.conf reading went with it: there is no shifted exception left
to read for. So `skhd-mkeys` was deleted, its subject gone, and `skhd-shifted` now
mutates skhdrc instead of tmux.conf. Each mutation was made in an `rsync -a` scratch
copy, confirmed to differ with `cmp`, and preflight run there:

| Check | Mutation | Failure seen |
|---|---|---|
| no bare-alt chord | skhdrc `ctrl + alt - h` → `alt - h` | `skhdrc binds the terminal's Meta layer: alt - h` |
| no alt+shift chord | skhdrc `ctrl + alt - b : ` → `alt + shift - b : ` | `skhdrc binds the terminal's Meta layer: alt + shift - b` |
| ... and skhd's own names pass | skhdrc `ctrl + alt + shift - h : ` → `meh - h : ` | none: `none of 36 bindings is only alt and shift`, as it should |

The third is the check's other side: `meh` and `hyper` are words, not `ctrl`, and a
rule that read them as alt-only would refuse a valid file. The first two are rows in
`tests/mutation-test.sh` (`skhd-meta`, `skhd-shifted`). Preflight's baseline is red
on 6c, the editor's stale-socket test, which fails the same with this change stashed.

### 2026-11-29 — 4c, this Mac's own app keys go local

The app keys and the window rule that name this Mac's own apps moved to
`skhd/local.skhdrc` and `yabai/local.yabairc`, which git ignores. skhdrc `.load`s the
first and yabairc sources the second (README decision 28). 4c now holds the local
files, and their committed `.example`s, to skhdrc's rules. A rig row cannot name a
file a clone lacks, or the apps it holds, so the rows break the examples. The rule
code is the same loop either way:

| Check | Mutation | Failure seen |
|---|---|---|
| no Meta-layer chord, in the example | `ctrl + alt - v : ` → `alt - v : ` | `skhd binds the terminal's Meta layer: alt - v (local.skhdrc.example)` |
| yabai by absolute path, in the example | the VPN placeholder's command → `yabai -m window --focus west` | `skhdrc calls yabai relative to PATH: yabai -m window --focus west` |
| every line a comment or a chord | the `w` line loses its ` : ` | `skhd/local.skhdrc.example has a line that is not a chord: ...` |
| the example's chords have English | the VPN placeholder's command → `.../yabai -m space --mirror y-axis` | `keys sheet has no English for: yabai -m space --mirror y-axis (local.skhdrc.example)` |
| the local rules parse | yabai example `manage=off` → `manage=off )` | `parse: yabai/local.yabairc.example` |
| skhdrc loads the local file | skhdrc `.load "local.skhdrc"` line deleted | `skhdrc does not .load "local.skhdrc": ...` |
| yabairc sources it | `&& source "...local.yabairc"` → `&& : "..."` | `yabairc does not source local.yabairc: ...` |
| the sheet follows the `.load` | keys-sheet.sh depth bound `-lt 4` → `-lt 0` | `keys sheet shows 34 of skhd's 36 chords` |
| ... relative to skhdrc's directory | keys-sheet.sh `target="$dir/$target"` → `:` | `keys sheet shows 34 of skhd's 36 chords` |

All nine are rows in `tests/mutation-test.sh` (`skhd-local-meta`,
`skhd-local-relpath`, `skhd-local-junk`, `keys-local-raw`, `yabai-local-parse`,
`skhd-load`, `yabai-source`, `keys-follow`, `keys-relative`). The last two need
`skhd/local.skhdrc` to exist: without it there is nothing for the sheet to drop, and
the rig reports SURVIVED. The rig copies the working tree, so on this Mac it has one.

The real local files were broken once by hand, all four at once in an `rsync -a`
scratch copy, confirmed with `diff`, with preflight run there. Each failure line
below names a different check, and each appeared:

| Check | Mutation in the real local file | Failure seen |
|---|---|---|
| no Meta-layer chord | `ctrl + alt - v : ` → `alt - v : ` | `skhd binds the terminal's Meta layer: alt - v (local.skhdrc)` |
| every chord has English | the `w` command → `.../yabai -m space --mirror y-axis` | `keys sheet has no English for: yabai -m space --mirror y-axis (skhd)` |
| every line a comment or a chord | a line `this is not a chord` appended | `skhd/local.skhdrc has a line that is not a chord: this is not a chord` |
| the local rules parse | yabai `manage=off` → `manage=off )` | `parse: yabai/local.yabairc` |

The last check is new for a reason found in skhd's source: a loaded file that does
not parse frees the whole mode map, so one bad line there costs every chord in
skhdrc, Hyper-R included. A MISSING file only warns, which is why nothing requires
one to exist.

---

## 2026-09-27 — preflight 4d, the bar

| Check | Mutation | Failure seen |
|---|---|---|
| sketchybarrc is executable | `chmod -x sketchybar/sketchybarrc` in a scratch copy, confirmed `! -x` before the run | `sketchybar/sketchybarrc is not executable` |
| no timer faster than 30s | clock `update_freq=30` → `5` | `sketchybar polls faster than every 30s: update_freq=5` |
| sketchybar by absolute path | update.sh's `"$SB"` → bare `sketchybar` | `sketchybar calls a binary relative to PATH` |
| one bar height | yabairc `external_bar all:28:0` → `all:24:0` | `bar height: sketchybar is 28, yabai reserves 24` |

The first row is by hand for the reason 4c's is. The other three are rows in
`tests/mutation-test.sh` (`sb-poll`, `sb-relpath`, `sb-height`). The baseline needs
sketchybar running.

---

## 2026-09-27 — the banner is iTerm2's, and the rows it replaced

MANUAL-TEST Round 5b's first run found that no banner had ever been shown. `osascript
-e 'display notification …'` is attributed to Script Editor, Script Editor never
appeared in this Mac's System Settings → Notifications, and so every banner was
accepted with exit 0 and dropped. **The notifier's rig was green throughout,
because it stubbed `osascript`.** That is the kinder-world trap from Phase 2's Alt s
checks again: the stub answered the question the real system was never asked. The
same text as OSC 9, written to the client's tty with Finder in front, showed as an
iTerm2 banner first time, and that is the delivery now.

The two escaping rows in *The notifier* table above (`a quote cannot end the
literal`, `a backslash is escaped first`) tested AppleScript escaping, and there is
no AppleScript any more. They are replaced by these:

| Check | Mutation | Failure seen |
|---|---|---|
| a BEL or ESC in the repo name cannot end the sequence | delete the `[![:print:]]` replacement | `a control character in the repo name reached the tty` |
| …nor a C1 ST (U+009C) | the same | `a C1 control in the repo name reached the tty` |
| a quote and a backslash arrive unescaped | — (a regression guard for the old escaping) | — |
| one banner, on the client used last | pick the first client listed instead | `the banner went to the wrong client, or to both` |
| permission has a sound | `sound=` empty for permission | `no sound on permission` |
| a finished turn is silent | give `done` the Ping | `a finished turn should not make a sound` |

The four mutations are in `tests/mutation-test.sh` (`notify-*`) and all four are
killed. The checks also compare the bytes written to the stub tty exactly, rather than
grepping for a substring. A substring match would pass with junk on either side, and
junk on either side of an OSC is exactly what a bad repo name would produce.

**The quote row is unmutated on purpose.** The mutation that breaks it would be to
put the AppleScript escaping back, and that can't be written as a one-anchor
replacement against code that no longer contains it. The row is there to catch that
if it ever returns.

---

## 2026-09-27 — preflight 4e, the focus border

| Check | Mutation | Failure seen |
|---|---|---|
| borders by absolute path | `/opt/homebrew/bin/borders style=round` → `borders style=round` | `borders/bordersrc calls borders relative to PATH` |
| colours from the palette | `active_color="$(argb "$CT_ORANGE")"` → `active_color=0xfff5993f` | `borders/bordersrc has 1 literal colours; take them from claude-theme.sh` (`lib/desk-lib.sh` since 2026-11-29) |

Rows in `tests/mutation-test.sh` (`borders-relpath`, `borders-hex`). The baseline needs
borders running.

---

## 2026-09-29 — the editor's server goes headless

| Check | Mutation | Failure seen |
|---|---|---|
| the editor server runs headless | drop `--headless` from the `--listen` call | `the editor server draws a UI of its own` |
| and it titles the window yabai finds it by | drop the `-c "set title titlestring=..."` argument | `the server sets no window title` |

Rows in `tests/mutation-test.sh` (`edit-headless`, `edit-title`); both killed. Both
checks read the argv the nvim stub logged, not `claude-edit.sh`'s text. The script's
comments say "headless" and "titlestring" several times, so a check that grepped the
file would pass with the flags deleted.

---

## 2026-09-29 — the editor's window (`claude-edit-window.sh`)

| Check | Mutation | Failure seen |
|---|---|---|
| sections A and B never reached yabai or osascript | the socket gate made `return 0` | `the desktop was reached from a server that is not the user's own` |
| the terminal takes the next window east, before it opens | delete the pre-open `--insert east` | `insert/open order is wrong` |
| a window that opened elsewhere is moved | delete the `--space` move | `the window was left on the space macOS picked` |
| the headless server's tmux window takes no screen | `desk=-d` → `desk=` | `the edit window was not built with -d` |
| Alt e builds no side view on the desktop | `if ew_desktop` → `if false` | `Alt e built a side view on the desktop` |

Rows `ewin-*` in `tests/mutation-test.sh`; all five killed.

**The gate mutation reached the real desktop the first time it ran.** The check still
killed it. But section D of `editor-test.sh` runs the copy's own hooks against a
scratch tmux server, and with the gate open they called the real yabai and osascript.
They opened a real iTerm2 window, and iTerm gave it the real `$HOME`, so it attached
to the user's live editor as a second UI. The window was closed by id.
`mutation-test.sh`'s `fresh_copy` now points both at `/usr/bin/false` in every copy,
and it refuses to run if that rewrite did not land. A suite that stubs them rewrites
the same lines, so it still gets its stubs. Re-run afterwards: killed, no window.
The lesson is general. A mutation removes a guard, so the rig must not rely on that
guard for its own safety.

---

## 2026-09-29 — the way back from the editor (`claude-edit-back.sh`, `desktop()`)

| Check | Mutation | Failure seen |
|---|---|---|
| the server maps the way back after the user's config | drop the `-c "lua require('claude').desktop()"` argument | `the server never calls desktop()` |
| Alt e and Alt h are the cockpit's in n, i and t mode | delete the `<M-h>` map | `the way back is not mapped in every mode` |
| Alt h in the leftmost window crosses | the edge test made `if false` | `Alt h at the edge did not cross` |
| the terminal the press came from is recorded | delete the `edit-term` write | `edit-term is '', expected 40` |
| a stale record falls back to a scan | delete the scan | `the way back gave up when its record was stale` |

Rows `back-*` in `tests/mutation-test.sh`; all five killed. The map check runs against
a live server with the user's real LazyVim config loaded, and it reads each map's
`desc` rather than whether a map exists. A map of the user's on the same key would
therefore fail it. `edit-title` was re-anchored when its line gained a continuation,
and it is still killed.

---

## 2026-09-29 — the centre line as yabai's ratio (`ew_ratio`)

| Check | Mutation | Failure seen |
|---|---|---|
| Alt . moves yabai's split | the `--ratio` call made `:` | `the split was not set to 0.65` |
| a terminal on the right still gets its share | delete the `100 - r` flip | `the ratio ignored which side the terminal is on` |
| columns are counted across both windows | total = the terminal's columns alone | `the clamp measured the terminal alone` |
| an editor on another space leaves splits alone | delete the same-space test | `a ratio was set between windows on different spaces` |
| a new window lands on the stored line | delete the create-time `ew_ratio` | `the new window was left at yabai's split` |
| Alt . is mapped in the editor | delete the `<M-.>` map | `the way back is not mapped in every mode` |

Rows `ratio-*` in `tests/mutation-test.sh`; all six killed.

**`ratio-cols` was not killed by the first set of checks**, which is the "applied and
changed nothing" failure. Moving 60 to 65 is allowed whether the total is the pair's
400 columns or the terminal's 200, so no check could tell the two apart. The check
that kills it moves 65 to 70, which only the pair's total allows.

**One behaviour is unmutated on purpose:** the columns are read *before* the window
opens, because tmux is half as wide a moment later. The stub's tmux answers the same
width at every call, so the rig cannot see the race. A mutation that read the width
after the open would pass. That is recorded here rather than claimed as covered.

**The same test bug twice:** `desk_has -- ' --space '` and `desk_has -- ' --ratio '`
passed `--` as the pattern, which every log line contains, so both checks failed on
correct behaviour. Both were caught by failing on the first run, not by passing
wrongly, and are fixed.

---

## 2026-09-29 — the editor follows the conversation (`claude-edit-follow.sh`)

| Check | Mutation | Failure seen |
|---|---|---|
| a scratch server's window switch does not reach the editor | delete the `ew_desktop` gate | `the follower acted for a server that is not the user's` |
| a window deep in a repo puts the editor on that repo | the `.git` walk stops after one level | `the editor is on '...', expected .../alpha` |
| the launcher window leaves the editor alone | drop `main` from the skip list | `switching to main moved the editor` |
| a window that moved during the switch is followed | three rounds cut to one | `the editor stopped at '.../beta'` |
| a second follower exits while the first holds the lock | the lock's `|| exit 0` removed | `a follower queued behind the lock` |
| a window switch runs the follower (preflight 3) | delete the `set-hook` line | `no follower on session-window-changed` |
| ...with the session id quoted (preflight 3) | drop the quotes round `'#{session_id}'` | `its session id is unquoted` |

Rows `follow-*` in `tests/mutation-test.sh`; all seven killed. The follower's checks
run a **real** Neovim with the module preloaded, and read the tabpage it is on. The
stubbed tmux answers the follower from a queue, one line per question, so the
trailing-edge check can move the window between rounds. The preflight check reads
the hook back from a server that loaded `tmux.conf` (`show-hooks`), not the file,
whose comments name the script and the quotes. `follow-walk`'s expected text was
first `expected `, which would match other failures, and was pinned to its own message.

---

## 2026-09-29 — the side views removed

`claude-split.sh`, the `editor-view` role, the view preference in `claude_open`, the
zoom that put a view away, and the tmux half of `claude-divider.sh` are gone
(README decision 24). The checks that covered them went with them. The checks that
would have been left **inert** by the cut were rewritten or removed, not kept green:

- **"Alt e builds no side view on the desktop"** could no longer fail, because no
  code can build a view. It became "and leaves tmux on the conversation", which
  fails if the desktop path also selects the headless editor's pane. Its mutation
  row, `ewin-toggle`, anchored on the removed `if ew_desktop` branch, is deleted:
  it would have been reported INERT.
- **"the return trip built a pane"** (section 17) is removed for the same reason.
- **Section D's view checks** became one check that a scratch server's rebuilt
  editor is headless with **zero** UIs. That fails if the host draws, and also if
  the gate lets a scratch server open a real window.
- **The off-desktop divider** has a new check: a press must neither move the stored
  line nor resize a pane.

Section C 14 (two UIs, one grid, at `min()`) stays. It measures nvim, not this repo,
and it is the reason for decision 24's shape.

Every mutation aimed at the changed files (`edit-*`, `ewin-*`, `back-*`, `ratio-*`,
`follow-*`) was re-run after the cut, so any anchor the cut moved would show INERT.

---

## 2026-10-25 — preflight 5, every hook script has a spec

`claude/hooks/` moved into five folders, each with a `SPEC.md` (README decision 29).
Preflight 5 gained three checks. Each was broken in a copy of the tree, and the copy
was listed to confirm the mutation had landed:

| Check | Broken by | Failed with |
|-------|-----------|-------------|
| every hook script is in a folder | copy `claude-heartbeat.sh` to `claude/hooks/` | `scripts loose at claude/hooks/: claude-heartbeat.sh` |
| every hook script has a section in its folder's SPEC.md | rename the heading `## claude-repos.sh` to `## repos` | `no SPEC.md section for: pickers/claude-repos.sh` |
| every SPEC.md section names a script that exists | rename `review/claude-diff.sh` to `claude-gone.sh` | `SPEC.md sections for scripts that are not there: review/claude-diff.sh` |

The checks match on the `## claude-x.sh` **heading**, not on the name anywhere in
the spec. Every spec names its neighbours in prose, so a bare search would have
been the fourth inert mode. The first run of the third mutation printed nothing
because the **harness** was broken: the `sed` range that lifted the check out of
`preflight.sh` stopped on the `ok` line and dropped its `|| bad` continuation.
That run doesn't count; the table above is from a rerun with the whole block.

Every row in `tests/mutation-test.sh` was re-run after the move, so any anchor the
new paths broke would show up as INERT.

---

## 2026-10-27 — `claude-lib.sh` gives the bare PATH ghcup too

The editor's nvim server inherits the tmux server's launchd PATH, so
haskell-language-server found no `ghc` or `cabal` and ignored the project's `.cabal`
file. `claude-lib.sh` now prepends `~/.ghcup/bin` and `~/.cabal/bin` the same way it
prepends brew. `tests/hooks-test.sh` **sources** the lib under `env -i` with launchd's
PATH and checks the result. It doesn't grep, because the comment above the block
names both directories, which is the fourth inert mode.

| Check | Mutation | Failure seen |
|---|---|---|
| a bare PATH gets brew and ghcup | `for _d in "$HOME/.ghcup/bin" "$HOME/.cabal/bin"; do` → `for _d in; do` | `claude-lib.sh left a bare PATH without: …/.cabal/bin …/.ghcup/bin` |

The mutation was confirmed landed (`grep` showed `for _d in; do`) before the run. It
is also `lib-ghcup-path` in `tests/mutation-test.sh`.

## 2026-11-06 — a new session opens on the dashboard

After a reboot the profile command made a session with one empty shell, and the only
list of resumable conversations had nothing launching it. `tests/pickers-test.sh`
section 9 runs the real `iterm/cockpit-window.sh` in a pty against a scratch server,
which it selects with `TMUX_TMPDIR`. `env -u TMUX` keeps that off the live server.

| Check | Mutation | Failure seen |
|---|---|---|
| the dashboard opens on a new session (`window-dashboard`) | the window script's `-n main "${BASH_SOURCE[0]}" --dashboard` → `-n main` | `a fresh session did not open on the dashboard` |
| its mode stops at its own pane (`window-leak`) | `new -A -s claude -n main` → `new -A -s claude -e CLAUDE_LAUNCHER_STARTUP=1 -n main` | `the dashboard's mode leaked into a later window` |
| Esc leaves a login shell (`window-login`) | the fallback's `exec -l` → `exec` | `Esc on the dashboard did not leave a login shell` |
| reopening attaches (`window-attach`) | `new -A -s claude` → `new -s claude` | `reopening did not attach the same session` |
| a missing launcher keeps the session (`window-catch`) | the fallback's `exec -l ...` → `exit 1` | `a launcher that could not start took the session with it` |
| `exit` ends the session (`launcher-exit`) | the launcher's Esc path `exec`s a shell instead of exiting | `typing exit at the dashboard's shell did not end the session` |

`launcher-exit` is the first build of this feature, kept as a mutation: the launcher
`exec`'d the shell while the wrapper waited underneath, so `exit` opened a second one.
A false lead worth keeping: the Esc check failed on that build for a different reason.
After a resume the loop stays in that repo's drill, so one Esc only goes up a level.
The check now sends two.

All six are in `tests/mutation-test.sh`, and all six were killed on a full run.

## 2026-11-08 — 4c, warp falls through to the space beside

`skhd/warp-or-space.sh` is a new command on the Meh h and l chords, so the keys
sheet needs English for it, and preflight 4c's existing check is what holds it. Made
in an `rsync -a` scratch copy, confirmed to differ with `cmp`, preflight run there:

| Check | Mutation | Failure seen |
|---|---|---|
| every chord has English | keys-sheet.sh's `*"warp-or-space.sh "*)` line deleted | `keys sheet has no English for: $HOME/.config/skhd/warp-or-space.sh west` |

Not in `tests/mutation-test.sh`: preflight's baseline is red on `editor-test.sh`'s
stale-socket check, which the rig would score as BASELINE. The script itself moves
real windows, so it has no suite. It was run live on 2026-11-08 with two throwaway
iTerm windows on empty spaces, covering each of its branches: alone in the last space
(nothing), east of the last (a new space), west into an existing one, a plain warp,
and one real Meh-l through skhd.


## 2026-11-08 — every window owns its editor (README decision 30)

`tests/editor-test.sh` was rewritten with the change. Section B runs against a tmux
and nvim stub, C against a live nvim, and D against a real server with two windows
and two editors. Every row below is in `tests/mutation-test.sh`. Each was run against
a scratch copy of its own and killed. `div-onecall` and `div-perwindow` share their
expected text, and each fails it for its own reason.

| Check | Mutation | Failure seen |
|---|---|---|
| an open goes only to the origin window's editor (`route-window`) | match any editor, not the origin's window | `the open went to another window's editor` |
| Alt d's Enter in a second window uses that window's editor (`route-review`, `review-test.sh` 16) | the same mutation | `the nasty repo's Enter did not build its own editor` |
| the new pane is tagged inside the lock (`open-role`) | the `set -p ... @claude-role editor ; ...` call → `:` | `the new pane was not tagged by claude-open` |
| a new editor is built at the stored line (`open-width`) | drop `-l "$DIV_ED_COLS"` | `no editor was split off the origin at 79 columns` |
| a width tmux refuses falls back (`open-fallback`) | the second `split-window` → `:` | `a refused width left the window with no editor` |
| a bare Alt e sends no RPC (`open-bare`) | delete the no-files early return in `_open_rpc` | `a bare focus spent a process on an empty RPC` |
| the editor is never its own way back (`open-self`) | drop the `origin != ed_pane` guard | `the editor was recorded as its own way back` |
| nothing is built with nobody attached (`open-client`) | delete the `list-clients` gate | `an editor was built or focused with no client attached` |
| Alt e does not follow an origin into another window (`toggle-window`) | drop the same-window test | `Alt e followed an origin into another window` |
| a vanished origin falls back to the window's conversation (`toggle-fallback`) | the fallback `select-pane` → `:` | `a vanished origin left the keyboard in the editor` |
| each window is clamped to its own width (`div-perwindow`) | clamp every window against the pressed one's width | `the editors were not resized as one call to 69 and 65` |
| every resize is one tmux call (`div-onecall`) | drop the `;` between chained commands | same text |
| with no editor the stored line stays (`div-noeditor`) | delete the no-editor return | `the stored line moved to 65 with no editor to show it` |
| the editor draws in its pane (`edit-headless`) | add `--headless` back | `the editor was not started as --listen <sock> --cmd ...` |
| `setup()` runs before the files are read (`edit-setup`) | drop `--cmd "$SETUP"` | `setup() is not called with --cmd` |
| no files opens the repo directory (`edit-dir`) | delete `files=(.)` | `with no files the editor was not pointed at .` |
| the socket is recorded on the pane (`edit-sockopt`) | delete the `@claude-edit-sock` set | `@claude-edit-sock was not set` |
| the socket is named for server and pane (`edit-sockname`) | drop the server pid from the name | `the editor did not bind edit-777-4.sock with the corpse cleared` |
| a stale socket is cleared (`edit-stale`) | delete the `rm -f` in the stale branch | same text, `listen ... present` in the log |
| a live socket is stepped around (`edit-live`) | the private name → `:` | `the live socket was not stepped around` |
| a changed file is reloaded on focus (`lua-autoread`) | `pcall(vim.cmd.checktime)` → `local _ = 0` | `the editor still shows 'old' after FocusGained` |
| a window switch runs nothing (`no-switch-hook`, preflight 3) | add a `session-window-changed` hook to `tmux.conf` | `a window switch runs something` |

**Two checks would have been inert, and one was.**

- **The autoread check runs on `--clean`, on purpose.** LazyVim runs `checktime` on
  FocusGained by itself, so against the user's config, deleting ours changes
  nothing. Measured first: bare nvim with `autoread` on did **not** reload on
  `doautocmd FocusGained`, but did on an explicit `checktime`.
- **The swap check (C 20) has no mutation.** Its subject is nvim's own `nvim.swapfile`
  autocmd, which is not in this repo. It is a measurement, like C 23, kept so that a
  config which clears it shows up as a red check.
- **The old stale-socket measurement had stopped holding**, and that is the inert
  check here. It was red in preflight's baseline because nvim 0.12.6 binds over a
  stale file. It now measures what is true: a *live* socket fails `--listen`, which
  is the case `claude-edit.sh` must handle, and the probe tells the two apart.

**Removed with the code they covered**, not kept green: every `ewin-*`, `back-*`,
`ratio-*` and `follow-*` row, `edit-title`, the old `edit-headless` (which asserted
the opposite of the new one), the desktop disarm in `fresh_copy` (nothing in the
hooks calls yabai or osascript now), and section C 14, the `min()` measurement. It
measured views of one server, which nothing makes any more.

---

## 2026-11-29 — preflight 4f, the desktop's own library

sketchybar, borders and the keys sheet stopped reaching into the cockpit. They source
`lib/desk-lib.sh` (sketchybar's plugins, `bordersrc`) or parse it (`skhd/keys.sh`)
instead of `~/.claude/hooks/lib/claude-lib.sh` and `claude-theme.sh`. The btop row
moved out of section 4 into 4f with them. Every row below is in
`tests/mutation-test.sh`. Each was first applied to a scratch copy and its diff
read, to confirm it landed, and was then run through the rig and killed.

| Check | Mutation | Failure seen |
|---|---|---|
| the copy matches the installed cockpit palette (`desk-cross`) | `CT_ORANGE='#f5993f'` → `'#f5993e'` in `lib/desk-lib.sh` | `desk-lib.sh and claude-theme.sh disagree (< desk-lib, > cockpit): < CT_ORANGE=#f5993e > CT_ORANGE=#f5993f` |
| the source path really is desk-lib.sh from there (`desk-depth`) | cpu.sh's `../../lib/desk-lib.sh` → `../lib/desk-lib.sh` | `sketchybar/plugins/cpu.sh sources ../lib/desk-lib.sh, which is not lib/desk-lib.sh from there` |
| a script using its names sources it (`desk-unsourced`) | delete wifi.sh's source line | `sketchybar/plugins/wifi.sh uses the desktop palette or lock but does not source lib/desk-lib.sh` |
| every name used is defined (`desk-name`) | sketchybarrc `$CT_BG_DARK` → `$CT_BG_DRK` | `desktop: sketchybar/sketchybarrc uses CT_BG_DRK, which lib/desk-lib.sh does not define` |
| the bar restates no colour (`sb-hex`) | sketchybarrc front_app `label.color="$(argb "$CT_BLUE")"` → `label.color=0xff6f9ef2` | `sketchybar has 1 literal colours; take them from lib/desk-lib.sh` |
| btop's hexes are desk-lib.sh's (`btop-hex`) | `theme[main_bg]="#211f30"` → `"#211f31"` | `theme: btop/themes/outback-dusk.theme has #211f31, which is not in lib/desk-lib.sh` |
| the keys sheet parses desk-lib.sh (`keys-theme`) | keys.sh's THEME default back to `$DIR/../claude/hooks/lib/claude-theme.sh` | `skhd/keys.sh reads its palette from '../claude/hooks/lib/claude-theme.sh', not lib/desk-lib.sh` |
| no desktop code line reaches into the cockpit (`desk-reach`) | update.sh's lock → `$HOME/.claude/status/locks/sketchybar` | `desktop code reaches into the cockpit (.claude/ or claude/hooks/):` |

**The cross-check reads the LIVE `~/.claude/hooks/lib/claude-theme.sh`**, on purpose:
the desktop repo will have no `claude/` of its own. So `desk-cross` needs the cockpit
installed for its baseline, and it compares a scratch copy's `desk-lib.sh` with the
real install, which is the main checkout's file, not the copy's.
`PREFLIGHT_CLAUDE_THEME=/nonexistent` shows the skip. With that one exception, the
4f checks read only `$REPO`.

**`desk-cross` also fails the btop row**, because btop carries `#f5993f`. That is
correct: the mutated copy no longer has btop's colour. The expected text is the
cross-check's own.

**Every check that loops over files fails when it finds nothing.** The source check,
the name check and the reach check each count what they looked at, and fail on zero
rather than passing, so a `find` that stopped matching cannot pass them.

**Two rows had gone INERT and were re-anchored** (the "mutation did not apply" mode):

- `sb-poll` anchored on the bare `update_freq=30`. When the CPU item got a timer of
  its own the anchor started matching twice, and the rig refused to apply it. It now
  anchors on `--set clock update_freq=30`.
- `borders-hex` anchored on `active_color="$(argb "$CT_BLUE")"`. The focused colour has
  been `CT_ORANGE` since the Outback Dusk palette, so the anchor matched nothing. The
  table above already said `CT_ORANGE`, so the prose had moved on and the rig had not.
