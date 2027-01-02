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
| one palette, btop | *moved to the mac-desktop-dotfiles repo's `tests/BROKEN-ON-PURPOSE.md` with 4f* | |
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
  rather than a typo: `claude-editor-pane.sh` removes its own socket on the way out, so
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

## Phase 5 — `tests/statusline-notify-label-test.sh`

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

### The notifier — `claude/hooks/sessions/claude-notify.sh`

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

### The tab label — `claude/hooks/sessions/claude-tab-label.sh`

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

### The seam — `claude/hooks/sessions/claude-record-state.sh`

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
| no unbraced expansion before a glyph | same | `claude/hooks/sessions/claude-fleet-bar.sh:237` |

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
`statusline-notify-label-test.sh` explaining why there is no check for it.

---

## 2026-09-27 — `tests/mutation-test.sh`, the rig that keeps these runnable

Seeded with eight rows from the tables above: the ones on code that backlog items 2–6
(the README's *Catching up with Windows*, since removed; `git show e39f975~1:README.md`)
will move. They are the fleet updater's clip and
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
| SURVIVED | rewrite a comment in `claude-live-instances.sh` | `hooks-test.sh still passes` |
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

Backlog item 2. Until now `claude-fleet-bar.sh` printed the bar as well as writing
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

*Moved on 2026-11-29 to the mac-desktop-dotfiles repo's `tests/BROKEN-ON-PURPOSE.md`: preflight 4c, the window manager, with its keys-sheet entry.*

## 2026-10-04 — 1b, the iTerm2 profile, and the app keys

| Check | Mutation | Failure seen |
|---|---|---|
| the profile runs the window script | none needed: the live profile still ran `/opt/homebrew/bin/tmux new -A -s claude` | `iTerm2 profile 'Claude Copilot' runs '/opt/homebrew/bin/tmux new -A -s claude', not the cockpit's window script` |
| ... and the script it names exists | a copy of the plist, `Command` → `/nope/iterm/cockpit-window.sh`, via `PREFLIGHT_ITERM_PLIST` | `... runs /nope/iterm/cockpit-window.sh, which is not an executable file` |

*Moved on 2026-11-29 to the mac-desktop-dotfiles repo's `tests/BROKEN-ON-PURPOSE.md`: this entry's third row, the app keys (`keys-app`), which is 4c's.*

The first row is the bug the check was written for, seen live before the fix. The same
plist copy with `Command` set to the real script passed, so the check can pass. 1b reads
iTerm's plist, which the rig's scratch copy does not contain, so neither 1b row is in
`tests/mutation-test.sh`; the third is (`keys-app`). Until the profile is switched, 1b
is red, and so is every preflight baseline in the rig.

*Moved on 2026-11-29 to the mac-desktop-dotfiles repo's `tests/BROKEN-ON-PURPOSE.md`: 4c's entries of 2026-10-08, 10-11, 10-27 and 11-29.*

---

*Moved on 2026-11-29 to the mac-desktop-dotfiles repo's `tests/BROKEN-ON-PURPOSE.md`: preflight 4d, the bar.*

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

*Moved on 2026-11-29 to the mac-desktop-dotfiles repo's `tests/BROKEN-ON-PURPOSE.md`: preflight 4e, the focus border.*

---

## 2026-09-29 — the editor's server goes headless

| Check | Mutation | Failure seen |
|---|---|---|
| the editor server runs headless | drop `--headless` from the `--listen` call | `the editor server draws a UI of its own` |
| and it titles the window yabai finds it by | drop the `-c "set title titlestring=..."` argument | `the server sets no window title` |

Rows in `tests/mutation-test.sh` (`edit-headless`, `edit-title`); both killed. Both
checks read the argv the nvim stub logged, not `claude-editor-pane.sh`'s text. The script's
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
(decision 24). The checks that covered them went with them. The checks that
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

`claude/hooks/` moved into five folders, each with a `SPEC.md` (decision 29).
Preflight 5 gained three checks. Each was broken in a copy of the tree, and the copy
was listed to confirm the mutation had landed:

| Check | Broken by | Failed with |
|-------|-----------|-------------|
| every hook script is in a folder | copy `claude-heartbeat.sh` to `claude/hooks/` | `scripts loose at claude/hooks/: claude-heartbeat.sh` |
| every hook script has a section in its folder's SPEC.md | rename the heading `## claude-repos.sh` to `## repos` | `no SPEC.md section for: pickers/claude-repos.sh` |
| every SPEC.md section names a script that exists | rename `review/claude-diff-picker.sh` to `claude-gone.sh` | `SPEC.md sections for scripts that are not there: review/claude-diff-picker.sh` |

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

*Moved on 2026-11-29 to the mac-desktop-dotfiles repo's `tests/BROKEN-ON-PURPOSE.md`: 4c, warp falls through to the space beside (2026-11-08).*


## 2026-11-08 — every window owns its editor (decision 30)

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
  is the case `claude-editor-pane.sh` must handle, and the probe tells the two apart.

**Removed with the code they covered**, not kept green: every `ewin-*`, `back-*`,
`ratio-*` and `follow-*` row, `edit-title`, the old `edit-headless` (which asserted
the opposite of the new one), the desktop disarm in `fresh_copy` (nothing in the
hooks calls yabai or osascript now), and section C 14, the `min()` measurement. It
measured views of one server, which nothing makes any more.

---

*Moved on 2026-11-29 to the mac-desktop-dotfiles repo's `tests/BROKEN-ON-PURPOSE.md`: preflight 4f, the desktop's own library.*

---

## 2026-11-29 — preflight 7, the tracked settings.json has no `autoMode`

`claude/settings.json` is `~/.claude/settings.json` through the install's symlink, so
Claude Code rewrites it in place. On 2026-11-28 it wrote an `autoMode` block naming a
private repo. The working file is Claude Code's and is left uncommitted on purpose;
the risk is that the key gets **committed** into a public tree. So the check reads
`git show HEAD:claude/settings.json`, not the working file. That has a cost: the rig's
scratch copy has no `.git`, so there is no HEAD to read. There the check reads the
file instead, and `fresh_copy` writes HEAD's `settings.json` into every copy. Copied
as it is, the live file's `autoMode` would make every preflight row BASELINE in the
main checkout. A row that adds the key to that file is therefore a commit that brought
the key in.

| Check | Mutation | Failure seen |
|---|---|---|
| no `autoMode` in the tracked file (`settings-automode`) | `"autoMode": { "environment": [] },` added after `"autoUpdatesChannel"`, in the copy that stands in for HEAD | `claude/settings.json (no .git, so the file stands in for HEAD) has an autoMode key` |
| ... read from HEAD in a real checkout | the same key, in a throwaway clone of the worktree: first in the working file only, then committed | working file only: `HEAD:claude/settings.json carries no autoMode key`; committed: `HEAD:claude/settings.json has an autoMode key` |

The first row runs in the rig and is killed. The second can't be a rig row, because
the rig's copy has no history. It was run by hand once, and it shows both halves:
the live machine's state passes, and a commit fails. The check uses `jq has()` on
the parsed JSON rather than a `grep`, because this file's `$comment` and any future
prose could name the key.

**The rig's byte-identical test compares that row with HEAD's file**, which is what
the copy held before the mutation, and not with the working file. Against the live
working file every settings row would differ before any mutation was applied, so the
"applied and changed nothing" verdict could never fire for it.

---

## 2026-11-29 — section 2 lints the whole repo again (`cockpit_find`)

The desktop left for the mac-desktop-dotfiles repo, so `cockpit_find` no longer
prunes `yabai/ skhd/ sketchybar/ borders/ btop/ lib/` and `tests/desktop-*`; it
skips `.git` only. The mutation puts a stray script back in one of the folders it
used to prune, so the two scopes give different answers there. Both runs were made
on an rsync copy of the worktree, with HEAD's `settings.json` in it.

| Check | Mutation | Failure seen |
|---|---|---|
| every script parses, in every folder | add `lib/stray.sh` holding `if then fi` (present in the copy, absent from the worktree) | `parse: lib/stray.sh` |
| no literal tab, in every folder | the same file's second line carries a tab (`printf '\t'`, so none in the script that made it) | `literal tabs in: lib/stray.sh` |
| ... and it is the new scope that catches it | the same copy, with the old prune of `$REPO/lib` put back in `cockpit_find` (`cmp` with the worktree: differs at line 121) | none: 50 passed, 0 failed. The old scope cannot see the file |

The unbraced-glyph lint goes through the same function and was not mutated
separately. Not a rig row: the rig changes one existing file and cannot add one.

---

## 2026-11-29 — the clarity pass: one state reader, no palette copy, renamed paths

The review/clarity refactor moved code under several checks, removed two, and added
five. Paths below are the new ones (`fleet/` is now `sessions/`, `phase5-test.sh` is
`statusline-notify-label-test.sh`; `docs/history/renames.md` has the full list).

**Removed, because their subject is gone.** `claude-fleet-bar.sh` (was
`claude-fleet-update.sh`) carried copies of the palette and of `CLAUDE_WORKING_RE`,
on the claim that it "sources nothing at all". It sourced `claude-lib.sh` a few
lines below the rate gate, and only the gate has to run before that. The copies are
gone, and with them:

| Check that went | Why |
|---|---|
| `hooks-test.sh` 3, "the working regex is identical in both files" | there is one copy; the bar calls `claude_working` |
| preflight 4, "theme: claude/hooks/fleet/claude-fleet-update.sh agrees with claude-theme.sh" | the file has no hex left, so scanning it for stray ones could not fail. Replaced by the "no literal hex" row below |
| `hooks-test.sh` 8, "fleet/claude-fleet-update.sh sets LC_ALL itself" | it no longer does; the lib it sources does, and the lib's own row and the hostile-locale discovery row stay |

**Added.**

| Check | Mutation (`mutation-test.sh` name) | Failure seen |
|---|---|---|
| `hooks-test.sh` 13, the state reader keeps the newest file per pane and skips temp files, dotfiles and non-state files | drop the `.*\|*.tmp-*` skip in `claude_parse_state_file` (`state-skip`) | killed: `the state reader returned [...]` (the half-written temp file won) |
| ... newest wins | `-gt` to `-lt` in `claude_read_session_states` (`state-newest`) | killed: `the state reader returned [...]` (the oldest file won) |
| preflight 4, the fleet bar takes every colour from the palette (no literal hex) | put `C_RUN='#6f9ef2'` back after `bar_file=` (`fleet-hex`) | killed: `theme: claude/hooks/sessions/claude-fleet-bar.sh has 1 literal hexes; use the CT_ names` |
| preflight 2, `claude/hooks/lib/claude-prompt-title.jq` compiles | `def prompt_title:` loses its colon (`jq-compile`) | killed: `the jq module claude/hooks/lib/claude-prompt-title.jq does not compile` |
| `pickers-test.sh` 7, the switcher's two-phase draw, now anchored on the `--bind "start:reload(...)"` line and the `--no-scrape` call | delete the start:reload bind line (`switcher-reload`) | killed: `the switcher's two-phase draw is broken` |

The switcher row replaced a bare `grep -q 'start:reload'`, which the rewritten
comment above the call also contains: the fourth inert mode, caught while rewriting
the comment rather than by a mutation. The preflight tab and glyph lints now include
`*.jq` files.

**Re-anchored.** Thirteen rows' anchors named variables or comments that the pass
renamed or rewrote (`fleet-clip`, `hook-stdout`, `launcher-exit`, `launcher-owner`,
`route-window`, `route-review`, `open-role`, `open-fallback`, `open-self`,
`toggle-window`, `div-perwindow`, `div-noeditor`, `edit-sockname`). `launcher-exit`
used to anchor on a comment; it now anchors on the code around the Esc branch.
`launcher-owner` now deletes the `[ -z "$owner" ] || continue` guard. Every row's
anchor was checked to occur exactly once, and the rig was run over all of them:
**49 killed, 0 not**. That run was made from a throwaway clone with the pass committed, because `fresh_copy` puts HEAD's `settings.json` into every copy: run from the uncommitted worktree, HEAD still names `fleet/`, so `hooks-test.sh` (and preflight, which runs it) fail at baseline with `the fleet updater wrote no .rendered` and every row on them reads BASELINE. Once the pass is committed, the rig runs from the checkout as before.

---

## Live-DOM HTML & SVG artifacts (`tests/artifacts-test.sh`)

| Check | Mutation (`mutation-test.sh` name) | Failure seen |
|---|---|---|
| `artifacts-test.sh` A, leading tabs inside extracted HTML blocks survive intact | drop `body="${body#\|}"` in `claude-artifact-list.sh` (`artifact-tab-guard`) | killed: `leading tab was stripped from extracted block` (the `\|` stays in front of `\t`) |
| `artifacts-test.sh` A, transcript extracts assistant blocks only, newest first | change `select(.type == "assistant")` to `select(.type != "none")` in `claude-artifacts.jq` (`artifact-user-turn`) | killed: `transcript rows wrong` (user prompt blocks enter the list) |
| `artifacts-test.sh` A, transcript stamp cache hits on warm run | replace `[ "$stamp" != "$want_stamp" ]` with `true` (`artifact-stamp-cache`) | killed: `transcript cache missed` (`jq` respawns on an unchanged transcript) |
| `artifacts-test.sh` B, socket path over 103 bytes is refused | raise the guard to `-gt 250` in `claude-artifact-open.sh` (`artifact-sunpath`) | killed: `overlong socket path (>103 bytes) was accepted` (or fails later; Swift also guards it, so test checks the script's own gate) |
| `artifacts-test.sh` C, pressed in an editor pane (`%4`), the popup anchors on `%3` | turn `if [ -n "$role" ]` into `if false` in `claude-artifact-popup.sh` (`artifact-role-step`; since decision 42 the step is `claude_artifact_context` in `claude-artifact-list.sh`, and the mutation moved with it) | killed: `popup did not step off the editor pane onto %3` |
| `artifacts-test.sh` C, with a single artifact, Alt v opens Live-DOM directly | change `-eq 1` to `-eq 999` in `claude-artifact-toggle.sh` (`artifact-single-open`; since decision 42 it counts `own`, the rows outside the archive group) | killed: `single-artifact toggle did not go straight to open` |
| `artifacts-test.sh` D, offline rules block a page's fetch | replace `self.webView.configuration.userContentController.add(list)` with `_ = list` in `claude-webview.swift` (`artifact-offline-rules`) | killed: `page reached the network past the offline rules`. A first version of this check listened with a one-shot `nc` and looked for the page's request line; under this mutation WebKit took the only connection without sending one, so the check failed with `the loopback listener never answered` instead. The listener now answers 200 and the page records whether its fetch got through. |
| `artifacts-test.sh` D, offline rules still let a page load a file beside it | delete the `^file:` `ignore-previous-rules` line in `claude-webview.swift` (`artifact-offline-file`) | killed: `a relative file: asset did not load under the offline rules` (the page itself does not load either) |
| `artifacts-test.sh` D, a viewer started without `--allow-eval` refuses EVAL | change `guard config.allowEval else {` to `guard true else {` (`artifact-eval-gate`) | killed: `EVAL ran on a viewer started without --allow-eval` |
| `artifacts-test.sh` D, PLACE left docks over the terminal window's left half | shift the left frame to `anchor.minX + 40` in `placedFrame` (`artifact-place-left`) | killed: `PLACE left did not dock over the left half` |
| `artifacts-test.sh` D, PLACE right docks over the right half | start the right frame at `anchor.minX` (`artifact-place-right`) | killed: `PLACE right did not dock over the right half` |
| `artifacts-test.sh` D, PLACE centre floats inside the terminal window | make the centred frame the whole anchor (`artifact-place-centre`) | killed: `PLACE centre did not float inside the terminal window` |
| `artifacts-test.sh` D, PLACE refuses an unknown placement | fall back to `.centre` on an unknown name (`artifact-place-refuse`) | killed: `PLACE accepted 'middle'` |
| `artifacts-test.sh` D, one key moves the float round centred, left, right | `.right` stays `.right` in `Placement.next` (`artifact-place-next`) | killed: `PLACE next did not go round centred, left, right` |
| `artifacts-test.sh` D, a hidden viewer quits once idle | multiply the idle limit by 1000 (`artifact-idle-exit`) | killed: `a hidden viewer was still running 6s after its 2s idle exit`. The check sends no `CLOSE` to that viewer, so nothing but the idle exit can end it inside the 6s. |

The first nine artifact rows were run on 2026-12-06 from the uncommitted worktree, whose `settings.json` matches HEAD: **9 killed, 0 not**. The five placement and idle rows were run on 2026-12-12 from the working tree: **5 killed, 0 not**. The `artifact-place-next` row was run on 2026-12-13 on the Mac: **1 killed, 0 not**.

| Check | Mutation (`mutation-test.sh` name) | Failure seen |
|---|---|---|
| `artifacts-test.sh` E, a refused publish is not archived | `select($m != null)` → `select(true)` in `claude-artifact-archive.sh` (`archive-result-gate`) | killed: `a publish the tool refused was archived`. The first run of this row **survived**: the records were TAB-separated, `read` folded the empty fields of a result-less record together, and the garbled record was skipped for the wrong reason. That was a real bug too: a publish without `root`, the usual kind, had its timestamp read as the root. The records now use the unit separator, and the check's publish has no `root`. |
| `artifacts-test.sh` E, the page's published files are archived beside it | tag the `files` records `X` instead of `F` (`archive-files-map`) | killed: `the published page or its file was not archived` |
| `artifacts-test.sh` E, the commit reaches the remote | `push -q --dry-run` (`archive-push`) | killed: `the archive commit never reached the remote` (a local bare repo stands in for GitHub) |
| `artifacts-test.sh` E, a turn with nothing new starts no jq | seek to 0, not the offset (`archive-offset`) | killed: `the archive re-read a transcript it had already read` (a jq wrapper counts calls) |
| `artifacts-test.sh` E, Alt v's list offers the archived page | read `.published` from `/dev/null` in `claude-artifact-list.sh` (`archive-list-source`) | killed: `the archived page is not in Alt v's list` |
| `artifacts-test.sh` E, a republish updates the same folder | append `$RANDOM` to the folder name (`archive-same-folder`) | killed: `a republish did not update the archived page in place` |

The six archive rows were run on 2026-12-12 from the working tree: **6 killed, 0 not**.

| Check | Mutation (`mutation-test.sh` name) | Failure seen |
|---|---|---|
| `artifacts-test.sh` E, a second push inside the debounce window is held back | replace the debounce test with `true` (`archive-push-debounce`) | killed: `a second push went up inside the debounce window` |
| `artifacts-test.sh` E, no push starts while another holds the push lock | replace `claude_lock ... artifact-push` with `:` (`archive-push-lock`) | killed: `a push started while another held the push lock` (the check holds a fresh lock by hand and sets the debounce to 0) |
| `artifacts-test.sh` E, settings.json runs the archive at SessionEnd | delete the SessionEnd entry (`archive-session-end-registered`) | killed: `the archive is not registered on SessionEnd` |
| `artifacts-test.sh` E, SessionEnd pushes without waiting out the debounce | the final push at SessionEnd without `now` (`archive-session-end-push`) | killed: `SessionEnd's push waited for the debounce` |
| `artifacts-test.sh` E, SessionEnd pushes a held-back commit with nothing new | `session_push` that only exits (`archive-session-end-idle`) | killed: `SessionEnd with nothing new left a held-back commit unpushed`. The check first confirms the debounce really held the commit back, and fails on its own if not, so it cannot pass on a commit that was already up. |

| `artifacts-test.sh` E, a CDN library is stored beside the page and the page points at it | the rewrite becomes `1;` (`archive-vendor-rewrite`) | killed: `the CDN library was not stored beside the page, or the page still names the CDN` |
| `artifacts-test.sh` E, a URL off the CDN list is left alone and never fetched | add `example.com` to the CDN list (`archive-vendor-hosts`) | killed: `a URL off the CDN list was fetched or rewritten` |
| `artifacts-test.sh` E, a failed download leaves the page's link as it was | keep a fetched file whatever its exit code (`archive-vendor-exitcode`) | killed: `a failed download changed the page or left a file behind`. The first run **survived**: the curl stand-in wrote nothing for a failed transfer, so the size test downstream caught it instead. Real curl leaves part of a body on a timeout, and the stand-in now does too. |
| `artifacts-test.sh` E, a stored library is not fetched again | drop the cache test (`archive-vendor-cache`) | killed: `a stored library was fetched again` |
| `artifacts-test.sh` E, the archived page opens its `<head>` with the policy | no tag after `<head>` (`archive-csp-tag`) | killed: `the archived page carries no policy blocking outside requests` |
| `artifacts-test.sh` E, the policy allows no network source | add `https:` to `default-src` (`archive-csp-network`) | killed: `the archived page's policy allows a network source`. The first version of this check matched `http` anywhere in the tag and failed on the tag's own name, `http-equiv`: a check that matched prose. It reads the `content` value now. |
| `artifacts-test.sh` E, the published file is left as it was | rewrite the source instead of the copy (`archive-published-untouched`) | killed: `the archive changed the published file` |
| `artifacts-test.sh` E, the policy does not name `'self'` | put `'self'` back at the front of `default-src` (`archive-csp-self`) | killed: `the archived page's policy names 'self'`. Run 2026-12-15 on the Mac with `archive-csp-network` and `archive-csp-tag`: **3 killed, 0 not**. The check tests for `'self'` before the policy's expected shape, because with `'self'` in it the shape no longer matches and the failure would otherwise read as *no policy at all* |

| `artifacts-test.sh` E, a republished page replaces the archived copy by rename | write the copy in place with `cat >` (`archive-rename`) | killed: `a republish wrote the archived page in place, which the viewer misses` (the check compares inodes, read with perl; that the viewer reloads on a rename is rig D's existing *atomic file replacement* check) |

**Not yet confirmed on the Mac.** These rows were run on 2026-12-12 in a Linux
stand-in that runs only rig E (GNU `timeout` for `gtimeout`, bash 5.2): **2 killed,
0 not** for decision 34's two, **3 killed, 0 not** for decision 35's three and **7
killed, 0 not** for decision 36's seven (curl is a stand-in that reads the hook's
`-K` file), **1 killed, 0 not** for decision 37's one, and
the existing `archive-push` row still killed. *SessionEnd archives a publish that no
Stop saw* has no row of its own: it is the same code path as every Stop, and what is
new is the registration, which `archive-session-end-registered` breaks. The new check *once the
window has passed, the next push carries every commit held back* has no row: the only
thing it can lose is the push itself, which `archive-push` already breaks. Run
`bash tests/mutation-test.sh archive-push-debounce archive-push-lock
archive-session-end-registered archive-session-end-push archive-session-end-idle
archive-vendor-rewrite archive-vendor-hosts archive-vendor-exitcode archive-vendor-cache
archive-csp-tag archive-csp-network archive-published-untouched archive-rename` on the
Mac.

---

## 2026-12-13 — the divider moves in a narrow window

Alt , and Alt . were silent no-ops on the user's 149-column window: Claude's 110
and the editor's 60 cannot both fit under 171 columns, and the clamp pinned both
bounds at the editor's 55%. The keys reached tmux; that was confirmed by pressing
them through `press-keys.exp` (which gained `alt-comma` and `alt-period`) at a
149-column scratch server, before and after the fix.

| Check | Mutation (`mutation-test.sh` name) | Failure seen |
|---|---|---|
| `editor-test.sh` 7b, at 149 columns Alt , still moves the line | the narrow floor reverts to `CLAUDE_DIV_MIN_LEFT` (`div-narrow`) | killed: `the keys are pinned` |
| `editor-test.sh` 7b, a press at the limit says so | `ctmux display-message` becomes `:` (`div-limit-msg`) | killed: `a press at the limit was silent` |

Run on the Mac on 2026-12-13 with the three existing `div-*` rows: **5 killed, 0 not**.

---

## 2026-12-13 — preflight 8, the cockpit crate (decision 39)

The Rust port's first check. The crate is the user's to write, so this section
starts as a skip. Its two `cargo test` outcomes were proven against throwaway crates
in a scratch directory: the section was cut out of preflight with `sed` and run
under `/bin/bash` 3.2, with `ok`, `bad` and `skip` stubbed to print. None of these
can be a `mutation-test.sh` row yet. Every row needs an anchor in the crate, and
the crate is still a commented guide. **Add `cargo-test` to the rig when the first
real test lands**, by mutating that test's assertion.

| Check | Mutation | Failure seen |
|---|---|---|
| skips until there is a crate | none: the commented guide `Cargo.toml` as committed | `skip cockpit/Cargo.toml has no [package] yet` |
| ... and passes a real one | a 4-line `[package]` and one passing `#[test]` | `ok cargo test: test result: ok. 1 passed` |
| a failing test fails preflight | that test's `assert_eq!(1, 1)` → `assert_eq!(1, 2)` (grep count 1) | `FAIL cargo test failed in cockpit/` with `t::p --- FAILED` |
| a crate that does not compile | `main` → `let x: u8 = "no";` | `FAIL cargo test failed in cockpit/` with `error[E0308]: mismatched types` |

**Two section-2 changes came with it**, proven the same way on a copy of the tree:

| Check | Mutation | Failure seen |
|---|---|---|
| no literal tab, now in `.rs` and `.toml` too | a tab-indented line appended to `cockpit/src/main.rs` and `cockpit/Cargo.toml` | `literal tabs in: cockpit/Cargo.toml cockpit/src/main.rs` |
| `cockpit_find` skips `cockpit/target` | a `gen.sh` holding `if then fi` and a tab, put under `cockpit/target/debug/build/x/`. With the prune: clean. Prune removed from `cockpit_find`: | `parse: cockpit/target/...gen.sh` and `literal tabs in: cockpit/target/...gen.sh` |

The prune row is a check on the lint's *scope*, so it has to be seen both ways. The
clean result alone could also mean the file was never planted. Cargo's output can
hold generated `.rs` files and build scripts, and none of them are ours to lint.

`tests/mutation-test.sh` changed too. `fresh_copy` excludes `/cockpit/target`, and
the rig exports one `CARGO_TARGET_DIR` under its `$TMP`, so section 8 does not
rebuild clap in every scratch copy.

`cockpit/promote.sh` is tooling, not a check, but its refusals were run against a
scratch crate with a scratch `HOME`:

- a failing test leaves the live binary unchanged (`tests failed; nothing installed`);
- a held lock exits (`another promote is running`);
- `--rollback` swaps the two builds both ways (0.2.0 → 0.1.0 → 0.2.0);
- the guide `Cargo.toml` is refused (`no [package] table yet`).

Passing a scratch `HOME` also hides rustup's own config, which lives under
`~/.rustup`. Pass the real `RUSTUP_HOME` and `CARGO_HOME` with it, or cargo answers
"no default is configured".

## 2026-12-13 — Alt / reads tmux.conf's notes (decision 40)

The menu's table is gone, and with it Phase 2's two rows *the menu names real
commands* and *…including aliases*: there are no payloads left to name. The table
had drifted while those checks were green: it labelled `Alt Space '` as *back to the
previous window*, which is bound on `l`. They checked that each payload existed, not
that its key was the key.

| Check | Mutation (`mutation-test.sh` name) | Failure seen |
|---|---|---|
| `pickers-test.sh` 6, every root-table binding carries a note | drop Alt k's `-N` (`menu-note-missing`) | killed: `a root-table binding has no GROUP: note` |
| `pickers-test.sh` 6b, Alt / lists every noted key | the prefix marker `P: ` becomes `Q: ` (`menu-prefix-table`) | killed: `Alt / listed 13 rows; tmux.conf notes 29 keys`. The first run scored **WRONG**: the expected text was `noted keys`, which the message never says. |
| `pickers-test.sh` 6c, Enter replays the key | `send-keys -K -c` becomes `send-keys -t` (`menu-replay`) | killed: `did not zoom the window` |
| `pickers-test.sh` 6c, `;` survives quoting | `key_arg` stops quoting (`menu-quote`) | killed: `left focus on` |

**One mutation survived, and the code went instead of the check.** The replay first
waited 0.2s (`run-shell -d`) for the popup to close. Removing the wait still passed.
A probe then held the popup open a second past the replay, and the key still fired
with and without the wait. So the wait was guarding against nothing, which is the
*applied and changed nothing* way a check goes inert, and the wait was deleted. (A
`send-keys -K` from **outside** a popup, while it ran `sleep`, was swallowed, so do
not generalise this to other callers.)

The re-anchored `no-switch-hook` row (its `M-,` line now carries a note) was re-run:
killed.

---

## 2026-12-15 — the archive reads the claude-artifacts MCP server (decision 41)

| Check | Mutation (`mutation-test.sh` name) | Failure seen |
|---|---|---|
| `artifacts-test.sh` E, a publish_files page is archived with its files, slug and version | drop `publish_files` from the cheap filter (`archive-mcp-filter`) | killed: `a publish_files page was not archived as published` |
| `artifacts-test.sh` E, a turn that only reads an MCP artifact starts no jq | loosen the filter to any `claude-artifacts__` name (`archive-mcp-filter-loose`) | killed: `a turn with no MCP publish ran jq` (the jq wrapper counts calls) |
| `artifacts-test.sh` E, a publish_version page is archived from the call's content | the leading-object parse tries no prefix (`archive-mcp-leading-object`) | killed: `a publish_version page was not archived`. That turn's result is written as one text block with the prose glued to the object, as the server has done; the other turns use two blocks, as the transcripts show. A first version split on the first newline, which passed the two-block turns and would have missed the glued form |
| `artifacts-test.sh` E, an MCP publish marked is_error is not archived | `select(true)` for the `is_error` gate (`archive-mcp-error-gate`) | killed: `an MCP publish marked is_error was archived`. The refused result deliberately carries an object with a link, or the url test would stop it on its own and this check could not fail |
| `artifacts-test.sh` E, the publish_files page's other files are archived | tag MCP file records `X` (`archive-mcp-files`) | killed: `a publish_files page was not archived as published` |
| `artifacts-test.sh` E, an MCP republish under a new title stays in its folder | skip the lookup of the artifact's existing folder (`archive-mcp-same-folder`) | killed: `an MCP republish did not land in the artifact's folder` |
| `artifacts-test.sh` E, a publish_version page is archived | never extract the content (`archive-mcp-content`) | killed: `a publish_version page was not archived` |
| `artifacts-test.sh` E, an edit_version on the archived version is replayed | join with the `old_text`, so an edit changes nothing (`archive-mcp-replay`) | killed: `an edit_version on the archived version was not replayed` |
| the same | delete the kept page instead of keeping it (`archive-mcp-pristine`) | killed: same message |
| `artifacts-test.sh` E, an edit on an unseen version keeps the older copy and says so | drop the `base_version` test (`archive-mcp-version-gate`) | killed: `an edit_version on an unseen version was replayed, or not recorded`. The check's edit applies cleanly as text, so only the version test stops it |
| the same | no *(older copy)* mark in `INDEX.md` (`archive-mcp-older-label`) | killed: same message |

`archive-published-untouched` and `archive-rename` were re-anchored: the copy moved
into `keep_page`, where it returns rather than continues. Run on the Mac on 2026-12-15
with every `archive-*` row: **31 killed, 0 not**.

**The same day, from the user's first try:** Alt v could not open a published page.
With two `published` rows Alt v went to the picker, whose Enter started the viewer
inside the popup, and the popup's terminal hung it up when it closed. The check runs a
real popup on a scratch server (client by `attach-client.exp`), starts a hidden viewer
from it with `claude-artifact-open.sh`, and pings it after the popup has gone.

| Check | Mutation (`mutation-test.sh` name) | Failure seen |
|---|---|---|
| `artifacts-test.sh` D, a viewer started from inside a popup outlives it | start the viewer without the `setsid` wrapper (`artifact-popup-setsid`) | killed: `the viewer started from a popup died when the popup closed`. Before the fix, HEAD's open script gave the same failure by hand, and the socket was left behind, which is how a killed viewer differs from a closed one |

## 2026-12-15 — Alt v lists the archive, in a picker sized to its rows (decision 42)

Rig A gains an archive fixture for its repo's project: three pages whose folder names
sort a, b, c but which were published b, c, a, so name order is not age order; one
older copy, with an escaped quote in its title; one page this session also published;
and one page under another project. Rig C asserts the popup's exact `-x -y -w -h`
against the stub's 120x45 pane, and runs the toggle on a one-file repo that also has
two archived pages. All twelve were run together against the fix: 12 killed, 0 not.

| Check | Mutation (`mutation-test.sh` name) | Failure seen |
|---|---|---|
| `artifacts-test.sh` A, the archive group lists this project's other pages, newest first, titled | never call `_al_archive_rows` (`archive-group-source`) | killed: `archive rows wrong` |
| same | insert every row at the end, keeping glob order (`archive-group-order`) | killed: `archive rows wrong` (a before b) |
| same | drop the ` (older copy)` suffix (`archive-group-older`) | killed: `archive rows wrong` |
| `artifacts-test.sh` A, a page this session published shows once, under published | drop the archive's `seen[]` skip (`archive-group-dedupe`) | killed: `this session's page is missing, untitled or listed twice`. The anchor includes the line before it, because the same skip in the published group is indented four more and would otherwise match too |
| `artifacts-test.sh` A, `CLAUDE_ARTIFACT_ARCHIVE_MAX` caps the archive group | never break out of the output loop (`archive-group-cap`) | killed: `the archive cap did not hold` |
| `artifacts-test.sh` C, archived pages do not count for the one-artifact shortcut | count archive rows too (`archive-toggle-count`) | killed: `archived pages sent Alt v to the picker` |
| `artifacts-test.sh` C, the popup is sized to its rows and centred over the pane | height rows + 4, not + 5 (`artifact-popup-height`) | killed: `popup geometry wrong` |
| same | pass the top edge as `-y` (`artifact-popup-bottom`) | killed: `popup geometry wrong` |
| same | width the whole pane (`artifact-popup-width`) | killed: `popup geometry wrong` |

The rig C geometry is checked against numbers the test computes from the same list,
so it proves the script does what its spec says, not that the spec fits fzf. Both
constants were measured by drawing the popup on a scratch server with a client
attached by `expect` (`docs/macos-traps.md`, *Popups*).

## 2026-12-15 — Catppuccin Mocha, and the TUI check stops skipping four palette keys

The palette went from Outback Dusk to Catppuccin Mocha, name for name
(`docs/theme.md`). The TUI theme's skip list had excused `bashBorder`,
`pink_FOR_SUBAGENTS_ONLY`, `rainbow_violet` and `planMode` as wallpaper colours
outside the palette; they have been `CT_PINK` and `CT_TEAL` since those were added,
so only `fastMode` (Catppuccin maroon) is still excused. The rows above that quote
Outback Dusk hexes record what was run at the time. `statusline-notify-label-test.sh`
section 13 matched CT_BLUE's old SGR and failed on the new palette, which is the
check doing its job; it now expects `38;2;137;180;250`.

| Check | Mutation (`mutation-test.sh` name) | Failure seen |
|---|---|---|
| preflight 4, the TUI theme's non-derived keys are palette hexes | `bashBorder` `#F5C2E7` → `#EC7F9C`, the old pink (`tui-hex`) | by hand, the section's loop over a mutated copy: `theme: TUI key bashBorder = #ec7f9c is not in claude-theme.sh`; on the unmutated file it passes. Before this change the key was skipped and the same mutation passed |

## 2026-12-16 — preflight 8 gets its first real test (section 01)

The crate's first test is clap's `Cli::command().debug_assert()`, written by the
user. It checks the CLI's attributes, which compile whatever they say, so the
mutation is a clap mistake rather than a broken assertion: a second `-h`, which
clashes with the auto-generated `--help`. This is the `cargo-test` row the
2026-12-13 entry asked for.

| Check | Mutation (`mutation-test.sh` name) | Failure seen |
|---|---|---|
| preflight 8, `cargo test` passes | a field `#[arg(short = 'h')] clash: bool` added under `cmd: Cmd,` in `Cli` (`cargo-test`) | killed: `cargo test failed in cockpit/` |
| the test catches what the compiler does not | by hand, in a scratch copy of the crate: `short = 'h'` on `hook state`'s `--shadow` | `cargo build` clean and `cockpit bar` runs; `cargo test` fails: `Short option names must be unique for each argument, but '-h' is in use by both 'shadow' and 'help'` |

The second row is why the check exists: clap only runs these assertions in a debug
build, and only on the subcommand a command line reaches, so `bar` never sees a
mistake in `hook state`. A release build skips them entirely.

## 2026-12-17 — the crate's tests become their own suite; preflight --quick

Preflight 8's `cargo test` moved into `tests/cockpit-test.sh`, which preflight 8 now
calls like sections 6 to 6f. The reason is cost: the `cargo-test` mutation reran the
whole of preflight (about five minutes) to watch one `cargo test` fail. It now runs
the suite alone, so the same breakage is seen in seconds. A second row keeps the old
path, through preflight 8, honest.

| Check | Mutation (`mutation-test.sh` name) | Failure seen |
|---|---|---|
| `cockpit-test.sh`, `cargo test` passes | the same `-h` clash under `cmd: Cmd,` (`cargo-test`, re-pointed from `preflight.sh`) | killed: `cargo test failed in cockpit/`, in 4.7s |
| preflight 8 reports a failing `cockpit-test.sh` | the same `-h` clash (`cargo-test-preflight`) | killed: `cockpit-test.sh failed`, in about 5 min |

`preflight.sh --quick` skips 6b (pickers) and 6d (review), which take 78s and 79s of a
3.7-minute run. It is a mode, not a check: the two rigs print as `skip`, so a quick
run's report line can never read as a full one. `--quick` was run once and showed
`55 passed, 0 failed, 2 skipped`.

---

## 2026-12-17 — four bugs the golden fixtures found (decision 44)

Section 02's capture recorded what the bash does, and four of those things were bugs.
They were fixed in bash before the port, so shadow mode does not flag them. Each
check below was run against the fix with the fix undone.

| Check | Mutation (`mutation-test.sh` name) | Failure seen |
|---|---|---|
| `hooks-test.sh` 1b, `--session-end` draws the other sessions by name | the pane list becomes `""` again (`se-asks-nothing`) | killed: `drew the bar without the other sessions` |
| `hooks-test.sh` 1b, the ending pane is left out | the `!= "$TMUX_PANE"` filter removed (`se-ending-pane`) | killed: `drew the pane whose session is ending` |
| `hooks-test.sh` 14, no session id keeps the cwd in its own field | the split goes back to `IFS=$'\t' read -r sid cwd` (`rs-sid-shift`) | killed: `the cwd moved into the session id` |
| `hooks-test.sh` 14, a session id holding `/` is treated as none | the name check accepts anything non-empty (`rs-sid-path`) | killed: `was used as a path` |
| `hooks-test.sh` 15, an empty window name does not shift the list | each line is re-read through `IFS=$'\t' read` first (`li-empty-name`) | killed: `shifted the instance list` |

Run on the Mac on 2026-12-17: **5 killed, 0 not**.

Section 1's old check, "`--session-end` makes no tmux calls", was the bug written as a
requirement. It is now "no call but the pane list, made once". 1b's ghost row (a
state file whose pane tmux does not list is not drawn) is why the fix is a pane list
and not the state files alone. It has no mutation of its own: drawing from state
files would be a different fix, not a one-line revert.

---

## 2026-12-17 — the archive reads its subagents' transcripts (decision 45)

| Check | Mutation (`mutation-test.sh` name) | Failure seen |
|---|---|---|
| `artifacts-test.sh` E, a page a subagent published is archived | drop `"${sub_files[@]}"` from the perl's arguments (`archive-subagent-read`) | killed: `a page a subagent published was not archived`. The session's transcript in this check has no publish at all, so the page can only come from the subagent's file |
| `artifacts-test.sh` E, a subagent transcript already read starts no jq | the subagent offset's write becomes `:` (`archive-subagent-offset`) | killed: `the archive re-read a subagent transcript it had already read` (the jq wrapper counts calls, as for `archive-offset`) |
| `artifacts-test.sh` E, at most eight subagent transcripts are read a run | the cap test `$subs_read >= $max` becomes `0` (`archive-subagent-cap`) | killed: `the subagent cap did not hold` (nine files with new lines; the check counts offset files after one run and after two) |

*A subagent's page belongs to its session* has no row: no line assigns the session.
The page gets the parent's id because the parent's run handles it, and breaking that
would mean writing new code, not reverting a line. *A subagent's later republish lands
in the same folder* is `archive-mcp-same-folder`'s path, which that row already breaks.

Run on the Mac on 2026-12-17 with `archive-mcp-filter`, `archive-mcp-filter-loose`
and `archive-offset`, whose anchors are in the perl this change rewrote: **6 killed,
0 not**.

---

## 2026-12-18 — preflight 7 takes the promoted cockpit binary (decision 39)

Section 03's shadow entries are `~/.claude/bin/cockpit hook state <s> --shadow`, and
preflight 7 refused every hook command that did not start with brew bash. The rule now
takes either prefix, and only the promoted path: never `cockpit/target`, which holds
whatever was built last. Until settings.json carries a cockpit entry, a mutation that
dropped the cockpit branch would change nothing preflight could see. So the rule
checks its own cases, accepting the promoted binary and refusing a dev build,
`cockpit.prev` and a bare `bash`, and the mutations break the rule there.

| Check | Mutation (`mutation-test.sh` name) | Failure seen |
|---|---|---|
| every hook command names brew bash or the promoted cockpit | the heartbeat entry's `/opt/homebrew/bin/bash` becomes `bash` (`hook-bare-bash`) | killed: `1 hook commands start with neither /opt/homebrew/bin/bash nor ~/.claude/bin/cockpit` |
| the rule accepts the promoted binary | its `"~/.claude/bin/cockpit "*` branch deleted (`hook-rule-cockpit`) | killed: `the hook-command rule does not accept the promoted cockpit binary` |
| the rule refuses a dev build | the branch loosened to `*"/cockpit "*` (`hook-rule-target`) | killed: `the hook-command rule accepts '~/projects/claude-cockpit/cockpit/target/release/cockpit hook state running'` |

Run on the Mac on 2026-12-18: **3 killed, 0 not**.

---

## 2026-12-26 — the Rust state writer (section 03)

`cockpit/tests/record_state.rs` runs the built binary against all 40 `record-state`
fixtures, live and with `--shadow`. Each mutation was made by hand in a scratch copy of
the crate and followed by `cargo test`.

| Check | Mutation | Failure seen |
|---|---|---|
| `.` and `..` are not session ids | `is_file_safe` names only `""` | `session_id_empty_dot_and_dot_dot_are_unknown` |
| a tab in the cwd is escaped | its arm deleted from `escape_to_one_line` | `cwd_control_characters_become_visible`, and both fixture tests |
| `locks/` is created | dropped from `apply_actions` | `every_fixture_matches_the_bash` |
| another session's markers are kept | the prefix `notify-<sid>-` becomes `notify-` | `every_fixture_matches_the_bash` |
| shadow mode has no side effects | `apply_in_shadow` becomes `apply_actions` | both `shadow_` tests |
| a script's output never reaches stdout | `Stdio::null()` becomes `inherit()` | `every_fixture_matches_the_bash` (the stubs print a word for this) |
| a bad hook call exits 0 | the silent `try_parse` arm disabled | `a_bad_hook_call_is_silent_and_exits_0`, and both fixture tests |
| no temporary file is left | `rename` becomes `copy` | both fixture tests |
| a hung script is killed | the deadline never passes | `a_script_that_hangs_is_killed` |
| no `$TMUX_PANE`, no work | an unset pane becomes `""` | both fixture tests |
| one failed action does not stop the rest | return on the first `Err` | **nothing, at first**: no fixture has an action that fails with work after it. `a_failed_action_does_not_stop_the_rest` was added and kills it |

`cockpit/shadow-diff.sh` was run on made-up state files: a different state, pane or cwd,
epochs 3s apart, a missing shadow file and a shadow-only file each exit 1; epochs 2s
apart and a session older than shadow mode exit 0.

---

## 2026-12-28 — the state writer's logs (section 03)

The error log `status/.cockpit.log` and the shadow trace `status/shadow/.trace.log`. The
fixtures do not list either, so `record_state.rs` leaves both out of the comparison and
tests them on their own. Mutations made by hand in a scratch copy, then `cargo test`.

| Check | Mutation | Failure seen |
|---|---|---|
| a line is added, not written over | `append(true)` becomes `write(true).truncate(true)` | `append_creates_the_file_then_adds_to_it`, `append_moves_a_large_log_aside` |
| the size cap | never rotates; and separately, `>` becomes `>=` | `append_moves_a_large_log_aside`, both times |
| a log that cannot be written is ignored | `let _ =` becomes `.unwrap()` | `append_ignores_a_log_it_cannot_write`, `a_log_that_cannot_be_written_changes_nothing` and three more |
| a bad argument is logged | the call removed | `a_bad_argument_is_logged` |
| the payload's text is never logged | the text added to the line | `a_bad_payload_is_logged_without_its_text` |
| bad JSON is not blamed on the session id | its branch disabled | `parse_reports_the_cause` |
| nothing to remove is not a failure | `NotFound` no longer `Ok` in `remove_if_present` | `removing_what_is_not_there_is_not_logged` |
| ... but a missing script is | `NotFound` skipped in `log_failure` | `a_notifier_that_will_not_start_is_logged` |
| one stuck marker does not stop the others | the loop returns on it; and separately, its error is dropped | `one_stuck_marker_does_not_stop_the_others`, both times |
| a failed shadow write is logged | the call removed from `apply_in_shadow` | `a_failed_write_is_logged` |
| only a shadow run is traced | the trace added to a live run | `only_a_shadow_run_leaves_a_trace`. **Nothing, at first**: `shadow/` did not exist in the live case, so the stray line could not be written. The case now creates it |
| a failed run is not traced as done | the `Err` arm returns the action's name | `only_a_shadow_run_leaves_a_trace` |

`cockpit/shadow-diff.sh` now keeps a history. Run on made-up state files: an agreeing and
a differing result each add one line, and a history it cannot write is reported without
changing the exit code.

## 2027-01-01 — the tmux pane list parser (section 05, step 1)

`parse_panes` and `parse_row` in `cockpit/src/multiplexer.rs`, tested on text alone.
Mutations made by a script in a scratch copy, which checked that each one had changed the
file, then `cargo test multiplexer`.

| Check | Mutation | Failure seen |
|---|---|---|
| empty fields survive the split | empty pieces filtered out | `an_empty_window_name_does_not_move_the_later_fields`, `an_unset_role_is_none` and three more |
| only a tab separates fields | split on any whitespace | `a_cwd_with_a_space_is_kept_whole` |
| the field order | `window_name` and `cwd` swapped in the pattern | `a_full_row_becomes_a_pane` and two more |
| no role is `None` | `""` gives `Some("")` | `an_unset_role_is_none` |
| a bad row is an error, not skipped | failed rows filtered out | `a_row_spoiled_by_the_locale_is_an_error`, `a_client_count_that_is_not_a_number_is_an_error` |
| a client count must be a number | anything else read as 0 | `a_client_count_that_is_not_a_number_is_an_error` |
| two clients still count as on screen | `> 0` becomes `== 1` | `on_screen_needs_an_active_pane_an_active_window_and_a_client` |
| each of the three on-screen conditions | each one removed in turn | the same test, all three times |
| no output is no panes | empty output sent to `parse_row` | `no_output_is_no_panes` |

## 2027-01-01 — finding the current pane (section 05, step 2)

`find_current_pane` in `cockpit/src/multiplexer.rs`, tested with a fake multiplexer. Same
method as step 1, above.

| Check | Mutation | Failure seen |
|---|---|---|
| it matches the id, not what is showing | finds the pane that is on screen | `the_current_pane_is_found_when_it_is_not_on_screen`, `a_pane_that_has_gone_is_not_found` |
| ... and not a position | takes the first pane; and separately, the last | `a_pane_that_has_gone_is_not_found`, both times; the first pane also fails both `the_current_pane_is_found_...` tests |
| a pane off screen is still found | the id must match and the pane be on screen | `the_current_pane_is_found_when_it_is_not_on_screen` |
| a failed listing is an error, not "no pane" | `?` becomes `.unwrap_or_default()` | `a_failed_listing_is_passed_on` |
| outside any pane the answer is `None` | returns the first pane; and separately, an error | `outside_any_pane_there_is_no_current_pane`, both times |

## 2027-01-01 — the tmux adapter (section 05, step 3)

`Tmux` and `run_with_timeout` in `cockpit/src/multiplexer.rs`, tested against a private tmux
server and small programs. Same method as step 1. After the failing runs no private
server, socket file or scratch folder was left behind.

| Check | Mutation | Failure seen |
|---|---|---|
| tabs survive any locale | `LC_ALL` no longer set | `tmux_lists_panes_under_a_c_locale`, `tmux_lists_the_panes_of_a_real_server` |
| ... and the test can see it | the same, with `$TMUX` left in place | **nothing**, run from inside tmux: with `$TMUX` set tmux assumes UTF-8. This is why a private server removes it |
| every session is listed | `-a` removed | **Nothing, at first**: the server had one session. With a second: `tmux_lists_the_panes_of_a_real_server`, `tmux_lists_panes_under_a_c_locale` |
| the format matches the parser | the role left out; and separately, name and path swapped | the same two, both times |
| long output does not block | the pipes read only after the wait | `output_longer_than_a_pipe_holds_arrives_whole`, `a_long_error_message_does_not_block` |
| a hung tmux is stopped | the deadline never reached | `a_tmux_that_hangs_is_killed_at_the_timeout` |
| ... and killed | `kill` and `wait` removed | the same test, on the process still existing |
| a pipe held open by another program | `recv_timeout` becomes `recv` | `a_pipe_held_open_by_another_program_times_out` |
| tmux failing is not an empty list | the exit status ignored; and separately, stderr dropped | `no_tmux_server_is_a_failure_and_not_an_empty_list`, `a_long_error_message_does_not_block` |
| the pane id is the one given | `new` stores `None` | `tmux_returns_the_pane_it_was_given` |
