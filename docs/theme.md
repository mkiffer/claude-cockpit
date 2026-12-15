# Theme: Catppuccin Mocha

Catppuccin Mocha since 2026-12-15, chosen for readability. It replaced Outback Dusk
(sampled from the desktop wallpaper on 2026-09-28, which had replaced Tokyo Night
Storm) role for role: every `CT_` name in `claude/hooks/lib/claude-theme.sh` kept its
job and changed its hex, so no consumer had to change. Each line there names the
Catppuccin colour it took (base, mantle, surface0, text, overlay1 and so on).

Contrast against the terminal background: body text 11.3:1, `CT_DIM` 5.8:1, the
weakest accent (red) 7.1:1, and `CT_COMMENT` 4.4:1. Outback Dusk had comments at
2.7:1 and red at 4.8:1, and that was what made it hard to read: in nvim, comments are
text you do read.

## Where the colours live

`claude-theme.sh` is the source. Bash scripts source it. Files that cannot are listed
in its header and checked against it by preflight section 4: `tmux/tmux.conf`,
`review/claude-diff-preview.sh` (delta's flags) and `claude/themes/catppuccin-mocha.json`
(the Claude Code TUI theme, which also derives shimmer and diff colours). The status
line and the fleet bar must carry no hex of their own.

The mac-desktop-dotfiles repo keeps its own copy of the `CT_` lines and compares it
with this file when both are installed.

**iTerm2 is the one copy preflight cannot see.** It is a colour preset called
*Catppuccin Mocha* in iTerm2's own preferences, applied to the *Claude Copilot* profile.
This table is its durable form; delta runs `--syntax-theme ansi` and git's colours
are ANSI, so it matters more than it looks.

| # | name | hex |
|---|---|---|
| 0 | Black | `#45475a` |
| 1 | Red | `#f38ba8` |
| 2 | Green | `#a6e3a1` |
| 3 | Yellow | `#f9e2af` |
| 4 | Blue | `#89b4fa` |
| 5 | Magenta | `#f5c2e7` |
| 6 | Cyan | `#94e2d5` |
| 7 | White | `#bac2de` |
| 8 | Bright Black | `#585b70` |
| 9 | Bright Red | `#f38ba8` |
| 10 | Bright Green | `#a6e3a1` |
| 11 | Bright Yellow | `#f9e2af` |
| 12 | Bright Blue | `#89b4fa` |
| 13 | Bright Magenta | `#f5c2e7` |
| 14 | Bright Cyan | `#94e2d5` |
| 15 | Bright White | `#a6adc8` |
| | Background Color | `#1e1e2e` |
| | Foreground Color | `#cdd6f4` |
| | Bold Color | `#cdd6f4` |
| | Cursor Color | `#f5e0dc` |
| | Cursor Text Color | `#1e1e2e` |
| | Selection Color | `#585b70` |
| | Selected Text Color | `#cdd6f4` |
| | Link Color | `#89dceb` |
| | Cursor Guide Color | `#313244` |
| | Badge Color | `#fab387` |

The ANSI-16 is Catppuccin's own iTerm2 port, bright variants equal to the base ones
(and Bright White dimmer than White) as upstream has them. Black is surface1, lighter
than the background, so an ANSI-black cell still reads as a cell.

The old `tokyonightstorm.itermcolors` was deleted from the repo root on the user's
instruction (2026-09-11). iTerm2 keeps its own copy of an imported scheme, so the
file was a spare. Do not re-add it; this table replaces it.

## Neovim

The user's own `~/.config/nvim/lua/plugins/colorscheme.lua` (set up at their request
on 2026-09-28) reads `claude-theme.sh` at startup, parses the `CT_NAME='#hex'`
lines, and registers them as a tokyonight style called `mocha`, so every plugin's
highlights derive from this palette. `CT_PINK` (keywords) and `CT_TEAL` (hints) were
added for it. Nothing in this repo installs that file.

Two ways it falls back to tokyonight storm without a word:

- the assignments in `claude-theme.sh` are not one per line;
- the path is wrong. It reads `~/.claude/hooks/lib/claude-theme.sh` by path. When the
  hooks moved into folders (e6aa700) the palette moved under `lib/`, and every editor
  was storm until 2026-11-09, when the path in the user's file was corrected at
  their request.

The btop theme belongs to the desktop and is in mac-desktop-dotfiles.
