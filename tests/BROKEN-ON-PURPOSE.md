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
