# Dashboard header, opt-in

`ascii-art.txt` is a header for the start screen of
[snacks.nvim](https://github.com/folke/snacks.nvim)'s dashboard, which LazyVim uses.
**Nothing in this repo installs it**, the same as `nvim/lua/claude/cockpit.lua`:
`~/.config/nvim` is your own config, and `install.sh` links nothing there.

To use it, add a plugin spec to your own config, for example
`~/.config/nvim/lua/plugins/dashboard.lua`, with the path to your clone:

```lua
return {
  "folke/snacks.nvim",
  opts = function(_, opts)
    local path = vim.fn.expand("~/projects/claude-cockpit/nvim/extras/dashboard/ascii-art.txt")
    local ok, lines = pcall(vim.fn.readfile, path)
    if not ok or #lines == 0 then return end -- no file: keep the default header
    opts.dashboard = opts.dashboard or {}
    opts.dashboard.preset = opts.dashboard.preset or {}
    opts.dashboard.preset.header = table.concat(lines, "\n")
  end,
}
```

The art is 100 columns wide, so the dashboard needs a window at least that wide to
draw it unwrapped.
