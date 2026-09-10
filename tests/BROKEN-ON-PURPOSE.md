# Every preflight check, broken on purpose

A check that cannot fail reads as coverage and is worse than none. Each check in
`tests/preflight.sh` has been made to fail by changing the thing it is supposed to
notice. This is the record; re-run it after changing preflight.

The rig copies the repo to a scratch directory, mutates the copy, runs preflight
against it and greps for the specific failure. Nothing touches the real repo.

| Check | Mutation | Failure seen |
|---|---|---|
| every `set` takes effect | `pane-border-lines single` → `rounded` | `option did not take: pane-border-lines` |
| no Ctrl in the root table | append `bind -n C-x display-message hi` | `1 Ctrl bindings in the root table` |
| the bar is a `cat` | `status-right` → `#(bash ~/x.sh)` | `status-right runs bash` |
| Alt-arrows left free | append `bind -n M-Up select-pane -U` | `1 Alt-arrow bindings would be dead inside Claude Code` |
| one palette | `#7aa2f7` → `#7aa2f8` in tmux.conf | `has #7aa2f8, which is not in claude-theme.sh` |
| the prefix is ours | `prefix M-Space` → `C-b` | `prefix is C-b, expected M-Space` |
| every script parses | append `if then fi` to claude-theme.sh | `parse: claude/hooks/claude-theme.sh` |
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
| a chooser can close itself | delete the `alt-a:abort` bind | `claude-switcher.sh has no alt-*:abort binding` |
| the menu names real commands | `next-window` → `next-windoww` | `menu names a command tmux does not have` |
| …including aliases | `set` → `sett` | `menu names a command tmux does not have: sett` |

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
