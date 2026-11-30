# Renames in the 2026-11 clarity pass

Older commits, `tests/BROKEN-ON-PURPOSE.md` and [MAC-HANDOFF.md](MAC-HANDOFF.md) use
the old names. Paths are under `claude/hooks/` unless shown otherwise.

| Old | New |
|---|---|
| `fleet/` | `sessions/` |
| `fleet/claude-fleet-update.sh` | `sessions/claude-fleet-bar.sh` |
| `fleet/claude-status.sh` | `sessions/claude-record-state.sh` |
| `fleet/claude-git-refresh.sh` | `sessions/claude-turn-ended.sh` |
| `fleet/claude-live-panes.sh` | `sessions/claude-live-instances.sh` |
| `fleet/claude-is-foreground.sh` | `sessions/claude-terminal-frontmost.sh` |
| `fleet/claude-heartbeat.sh`, `claude-instance-rows.sh`, `claude-notify.sh`, `claude-tab-label.sh` | the same names under `sessions/` |
| `review/claude-diff.sh` | `review/claude-diff-picker.sh` |
| `editor/claude-edit.sh` | `editor/claude-editor-pane.sh` |
| `editor/claude-open.sh` | `editor/claude-editor-open.sh` |
| `editor/claude-edit-toggle.sh` | `editor/claude-editor-toggle.sh` |
| `lib/claude-resolve.sh` | `lib/claude-resolve-pane.sh` |
| `tests/phase5-test.sh` | `tests/statusline-notify-label-test.sh` |
| (new) | `lib/claude-prompt-title.jq`, the first-prompt title shared by the launcher and the tab labeller |
| `CLAUDE_DIR` | `CLAUDE_STATUS_DIR` |
| `CLAUDE_HB` | `CLAUDE_HEARTBEATS` |
| `~/.claude/status/git-refresh-<window>` | `~/.claude/status/turn-ended-<window>` |

The state reader rejects a leftover `git-refresh-<window>` file by its shape, so stale
ones are harmless. Scripts deleted earlier (for example `claude-edit-window.sh`,
`claude-split.sh`, `claude-edit-attach.sh`) were never renamed.

In the same pass the README was split into this `docs/` folder, and `MAC-HANDOFF.md`
moved from the repo root to `docs/history/`.
