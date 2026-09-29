-- RPC entry point for the cockpit. ONE Neovim for the whole tmux session, ONE
-- TABPAGE PER REPO, and this is the only thing that puts a file into it.
--
--   nvim --headless --server <sock> --remote-expr
--        "v:lua.require('claude').open('<repo>', ['<file>',...], '<note>')"
--
-- The file argument is a LIST because the review picker will be --multi: Enter
-- there can arrive with fifty paths, and they travel in ONE expression rather than
-- one RPC each. A bare string is still accepted -- Alt e sends no files at all.
--
-- ---------------------------------------------------------------------------------
-- HOW THIS MODULE IS FOUND, WHICH IS NOT HOW THE HANDOFF ASSUMED.
--
-- The handoff expects this file to sit inside a LazyVim tree that install.sh links
-- to ~/.config/nvim, so `require('claude')` resolves off the runtimepath. THAT TREE
-- IS NOT LIVE ON THIS MACHINE and may never be: ~/.config/nvim is the user's own
-- NvChad config, install.sh refuses to clobber it, and the editor still has to work.
--
-- So claude-edit.sh registers this file in `package.preload` before any config runs:
--
--   nvim --cmd "lua package.preload['claude'] = loadfile(vim.env.CLAUDE_NVIM_LUA)"
--
-- package.preload is searched by `package.loaders[1]`, and NEITHER of the two things
-- a user config does to the module system touches it: lazy.nvim's
-- `performance.rtp.reset` rewrites the runtimepath, and `vim.loader.enable()`
-- replaces loaders 2 and 3 (rtp and C libraries) while leaving 1 alone. Verified
-- 2026-09-10 against this machine's real config: a server started with the flag
-- above answered `require('claude').ping()` with NvChad fully loaded.
--
-- The path arrives in an ENVIRONMENT VARIABLE rather than inside the --cmd string,
-- so no repo path has to survive a layer of Lua quoting.
--
-- ---------------------------------------------------------------------------------
-- NEVER RAISE. `--remote-expr` exits 2 for an expression error AND for a dead socket
-- (measured: rc 2, `E247 ... connection refused` on stderr), so the caller cannot
-- tell them apart and treats neither as "there is no editor". An error here must
-- therefore surface IN the editor: everything is wrapped in pcall and the function
-- always returns a string.

local M = {}

-- SYMLINKS ARE RESOLVED, AND THAT IS NOT TIDINESS -- IT IS A SECOND TABPAGE PER REPO.
-- `:tcd` stores the resolved path, so `getcwd()` afterwards reports /private/var/...
-- for a repo the caller named as /var/... . find_tab then never matches its own
-- tabpage and every open makes another one. Caught 2026-09-10 by a fixture under
-- mktemp -d, which on macOS is exactly such a path -- and /tmp is the same symlink.
--
-- Comparison is also case-insensitive, because the volume this machine's repos live
-- on is: /tmp/CaseProbeXY and /tmp/caseprobexy were the same directory, measured the
-- same day. So git, tmux and a hook can each report a different spelling of one path
-- and they must all land on the same tabpage.
local function norm(p)
  if p == nil or p == "" then
    return ""
  end
  p = vim.uv.fs_realpath(p) or p
  return (vim.fs.normalize(p):gsub("/+$", "")):lower()
end

-- The path to hand to :tcd and to resolve files against -- resolved, but not
-- lowercased: norm() is for COMPARING, this is for USING.
local function real(p)
  return vim.fs.normalize(vim.uv.fs_realpath(p) or p)
end

-- The tabpage already claimed by this repo, if there is one. A tabpage is claimed
-- by its own :tcd, so `haslocaldir(-1, nr) == 1` means "some repo has this one".
local function find_tab(repo)
  for _, tp in ipairs(vim.api.nvim_list_tabpages()) do
    local nr = vim.api.nvim_tabpage_get_number(tp)
    if vim.fn.haslocaldir(-1, nr) == 1 and norm(vim.fn.getcwd(-1, nr)) == repo then
      return tp
    end
  end
end

-- A start screen, whatever the distribution calls it. NvChad is what is live here;
-- the others are listed so the LazyVim tree the handoff describes, or a plain nvim,
-- behaves the same rather than leaving a stray empty tabpage on the left.
local DASHBOARDS = {
  nvdash = true,
  snacks_dashboard = true,
  dashboard = true,
  alpha = true,
  starter = true,
}

-- A tabpage nobody has claimed: no :tcd, one window, and nothing in it worth
-- keeping. Claiming it in place is what stops the FIRST open from leaving the start
-- screen behind as its own tabpage.
local function free_tab()
  for _, tp in ipairs(vim.api.nvim_list_tabpages()) do
    local nr = vim.api.nvim_tabpage_get_number(tp)
    local wins = vim.api.nvim_tabpage_list_wins(tp)
    if vim.fn.haslocaldir(-1, nr) == 0 and #wins == 1 then
      local buf = vim.api.nvim_win_get_buf(wins[1])
      local named = vim.api.nvim_buf_get_name(buf) ~= ""
      if DASHBOARDS[vim.bo[buf].filetype] or (not named and not vim.bo[buf].modified) then
        return tp
      end
    end
  end
end

--- Switch to `repo`'s tabpage (creating it if needed) and open `files` in it.
--- @param repo string absolute repo root. Empty means "leave the editor alone".
--- @param files string|string[] paths, absolute or relative to `repo`. Empty, or an
---        empty list, means "just switch to the repo" -- which is all Alt e sends.
--- @param note string|nil surfaced to the user when non-empty. The picker's 50-file
---        cap uses it to say what it did NOT open, and this is where that is read:
---        the caller focuses the editor immediately afterwards, so a message here
---        lands in front of you.
--- @return string always "" on success, "error" if something was caught
function M.open(repo, files, note)
  local ok, err = pcall(function()
    local key = norm(repo)
    if key ~= "" then
      local tp = find_tab(key) or free_tab()
      if tp then
        vim.api.nvim_set_current_tabpage(tp)
      else
        vim.cmd.tabnew()
      end
      -- fnameescape, NOT the args-table form. Measured on the Windows tree:
      -- vim.cmd({ cmd = "drop", args = { p } }) does NOT escape a space, so a path
      -- with one opened an empty buffer named up to the space. :tcd happens to
      -- survive the same mistake because it takes the rest of the line, which is
      -- what makes the bug look intermittent.
      vim.cmd.tcd(vim.fn.fnameescape(real(repo)))
    end

    -- ONE ARGUMENT, TWO SHAPES: a list from claude-open.sh, a bare string from
    -- anything older. Empties are dropped here rather than guarded at every use.
    local list = {}
    if type(files) == "table" then
      for _, f in ipairs(files) do
        if type(f) == "string" and f ~= "" then
          list[#list + 1] = f
        end
      end
    elseif type(files) == "string" and files ~= "" then
      list[1] = files
    end

    for i, f in ipairs(list) do
      local p = vim.fs.normalize(f)
      if not p:match("^/") then
        p = real(repo) .. "/" .. p
      end
      list[i] = p
    end

    -- EVERY file becomes a listed buffer, in the order it was marked; only the
    -- FIRST goes in the window. bufadd returns the existing buffer for a file
    -- already open and hands out numbers in call order, so the marks read left to
    -- right across the bufferline exactly as they did in the picker.
    --
    -- DELIBERATELY NOT bufload. Loading fires BufReadPost per file and attaches an
    -- LSP to each; fifty of those off one keypress is precisely the kind of work
    -- this cockpit does not start behind your back. They load when you navigate.
    for _, p in ipairs(list) do
      local b = vim.fn.bufadd(p)
      vim.bo[b].buflisted = true
    end

    if list[1] then
      -- :drop reuses a window already showing the file instead of stacking another.
      vim.cmd.drop(vim.fn.fnameescape(list[1]))
    end

    vim.cmd.stopinsert()
  end)

  -- Outside the pcall: a partial open is exactly when the caller most wants its
  -- note seen.
  if type(note) == "string" and note ~= "" then
    vim.schedule(function()
      vim.notify(note, vim.log.levels.WARN)
    end)
  end

  if not ok then
    vim.schedule(function()
      vim.notify("claude.open: " .. tostring(err), vim.log.levels.WARN)
    end)
    return "error"
  end
  return ""
end

-- A liveness probe with no side effects, for the tests and for claude-edit.sh's
-- "is anyone actually behind this socket" question.
function M.ping()
  return "pong"
end

-- ---------------------------------------------------------------------------------
-- THE WAY BACK TO THE TERMINAL (README decision 26). The editor is an iTerm2 window
-- of its own, with no tmux in it, so Alt e and Alt h reach nvim here. claude-edit.sh
-- calls desktop() with -c, after the user's config, so these maps win over any of
-- theirs on the same keys. They are made here and not in ~/.config/nvim, which is
-- the user's (decision 6).
--
-- The script is named by claude-edit.sh in $CLAUDE_EDIT_BACK, like the module's own
-- path, so no repo path is written into Lua.

--- Start the back script, detached. Returns true if a job was started.
function M.back()
  local cmd = vim.env.CLAUDE_EDIT_BACK
  if cmd == nil or cmd == "" then
    return false
  end
  return vim.fn.jobstart({ cmd }, { detach = true }) > 0
end

--- Alt h: the window to the left, or, from the leftmost window, the terminal.
--- Returns "cross" when it went to the terminal, "move" when it stayed in nvim.
function M.left()
  if vim.fn.winnr("h") == vim.fn.winnr() then
    M.back()
    return "cross"
  end
  vim.cmd.wincmd("h")
  return "move"
end

--- Alt l: the window to the right. The terminal is west of the editor (decision
--- 25), so there is nothing to cross to on this side.
function M.right()
  vim.cmd.wincmd("l")
end

--- Alt , and Alt .: the centre line, from inside the editor. tmux binds them in the
--- terminal; here they reach nvim, so they start the same script tmux does. It sits
--- beside the back script, so no second path has to be passed in.
--- @param dir string "left" or "right", as claude-divider.sh takes it
function M.divider(dir)
  local back = vim.env.CLAUDE_EDIT_BACK
  if back == nil or back == "" then
    return false
  end
  local script = vim.fn.fnamemodify(back, ":h") .. "/claude-divider.sh"
  return vim.fn.jobstart({ script, dir }, { detach = true }) > 0
end

function M.desktop()
  -- Terminal mode too: a :terminal would otherwise swallow the way out.
  local modes = { "n", "i", "v", "t" }
  local function map(lhs, fn, desc)
    vim.keymap.set(modes, lhs, function()
      fn()
    end, { desc = desc, silent = true })
  end
  map("<M-e>", M.back, "claude: back to the terminal")
  map("<M-h>", M.left, "claude: window left, or back to the terminal")
  map("<M-l>", M.right, "claude: window right")
  -- The keys point the way the line moves, as in tmux: `,` and `.` are `<` and `>`.
  map("<M-,>", function() M.divider("left") end, "claude: centre line left")
  map("<M-.>", function() M.divider("right") end, "claude: centre line right")
end

return M
