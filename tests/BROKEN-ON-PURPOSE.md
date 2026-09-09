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
