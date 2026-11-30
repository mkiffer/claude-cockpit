# Theme: Outback Dusk

Sampled from the desktop wallpaper on 2026-09-28, a eucalyptus ridge over a river at
sunset. It replaced Tokyo Night Storm role for role: every `CT_` name in
`claude/hooks/lib/claude-theme.sh` kept its job and changed its hex, so no consumer
had to change. The background is the dusk over the far ranges, body text is ghost-gum
bark, focus is the high sky, attention is the sun on the horizon, error is the red
cliffs, success is eucalyptus leaf and yellow is wattle.

Contrast against the terminal background: body text 12.2:1, `CT_DIM` 5.1:1 (it has
to stay readable; see the note in `claude-theme.sh`), the weakest accent (red) 4.8:1,
and `CT_COMMENT` 2.7:1, where Tokyo Night had it too, for text nobody needs to read.

## Where the colours live

`claude-theme.sh` is the source. Bash scripts source it. Files that cannot are listed
in its header and checked against it by preflight section 4: `tmux/tmux.conf`,
`review/claude-diff-preview.sh` (delta's flags) and `claude/themes/outback-dusk.json`
(the Claude Code TUI theme, which also derives shimmer and diff colours). The status
line and the fleet bar must carry no hex of their own.

The mac-desktop-dotfiles repo keeps its own copy of the `CT_` lines and compares it
with this file when both are installed.

**iTerm2 is the one copy preflight cannot see.** It is a colour preset called
*Outback Dusk* in iTerm2's own preferences, applied to the *Claude Copilot* profile.
This table is its durable form; delta runs `--syntax-theme ansi` and git's colours
are ANSI, so it matters more than it looks.

| # | name | hex |
|---|---|---|
| 0 | Black | `#16151f` |
| 1 | Red | `#e5634d` |
| 2 | Green | `#a6c06a` |
| 3 | Yellow | `#f2c94c` |
| 4 | Blue | `#6f9ef2` |
| 5 | Magenta | `#bc9ae8` |
| 6 | Cyan | `#76c3db` |
| 7 | White | `#c8bba4` |
| 8 | Bright Black | `#645e82` |
| 9 | Bright Red | `#f07e6a` |
| 10 | Bright Green | `#bad283` |
| 11 | Bright Yellow | `#f7d873` |
| 12 | Bright Blue | `#8fb5f6` |
| 13 | Bright Magenta | `#ceb4f0` |
| 14 | Bright Cyan | `#97d4e6` |
| 15 | Bright White | `#ecdfc8` |
| | Background Color | `#211f30` |
| | Foreground Color | `#ecdfc8` |
| | Bold Color | `#ecdfc8` |
| | Cursor Color | `#f5993f` |
| | Cursor Text Color | `#211f30` |
| | Selection Color | `#4a3f6e` |
| | Selected Text Color | `#ecdfc8` |
| | Link Color | `#76c3db` |
| | Cursor Guide Color | `#2c2940` |
| | Badge Color | `#f5993f` |

The bright variants are the base colours lifted toward white. Black is darker than
the background so that an ANSI-black cell still reads as a cell.

The old `tokyonightstorm.itermcolors` was deleted from the repo root on the user's
instruction (2026-09-11). iTerm2 keeps its own copy of an imported scheme, so the
file was a spare. Do not re-add it; this table replaces it.

## Neovim

The user's own `~/.config/nvim/lua/plugins/colorscheme.lua` (set up at their request
on 2026-09-28) reads `claude-theme.sh` at startup, parses the `CT_NAME='#hex'`
lines, and registers them as a tokyonight style called `outback`, so every plugin's
highlights derive from this palette. `CT_PINK` (keywords) and `CT_TEAL` (hints) were
added for it. Nothing in this repo installs that file.

Two ways it falls back to tokyonight storm without a word:

- the assignments in `claude-theme.sh` are not one per line;
- the path is wrong. It reads `~/.claude/hooks/lib/claude-theme.sh` by path. When the
  hooks moved into folders (e6aa700) the palette moved under `lib/`, and every editor
  was storm until 2026-11-09, when the path in the user's file was corrected at
  their request.

The btop theme belongs to the desktop and is in mac-desktop-dotfiles.
