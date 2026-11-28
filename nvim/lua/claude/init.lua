-- RPC entry point for the cockpit's editors. ONE NEOVIM PER TMUX WINDOW, in a pane
-- beside that window's conversation (README decision 30), and this is the only thing
-- that puts a file into one.
--
--   nvim --headless --server <sock> --remote-expr
--        "v:lua.require('claude').open('<repo>', ['<file>',...], '<note>')"
--
-- The file argument is a LIST because the review picker is --multi: Enter there can
-- arrive with fifty paths, and they travel in ONE expression rather than one RPC
-- each. A bare string is still accepted.
--
-- ---------------------------------------------------------------------------------
-- HOW THIS MODULE IS FOUND. ~/.config/nvim is the user's own config, and install.sh
-- refuses to clobber it, so claude-edit.sh registers this file in `package.preload`
-- before any config runs:
--
--   nvim --cmd "lua package.preload['claude'] = loadfile(vim.env.CLAUDE_NVIM_LUA)"
--
-- package.preload is searched by `package.loaders[1]`, and NEITHER of the two things
-- a user config does to the module system touches it: lazy.nvim's
-- `performance.rtp.reset` rewrites the runtimepath, and `vim.loader.enable()`
-- replaces loaders 2 and 3 while leaving 1 alone. Verified against this machine's
-- real config.
--
-- ---------------------------------------------------------------------------------
-- NEVER RAISE. `--remote-expr` exits 2 for an expression error AND for a dead socket
-- (measured: rc 2, `E247 ... connection refused` on stderr), so the caller cannot
-- tell them apart and treats neither as "there is no editor". An error here must
-- therefore surface IN the editor: everything is wrapped in pcall and the function
-- always returns a string.

local M = {}

-- SYMLINKS ARE RESOLVED before comparing. `:cd` stores the resolved path, so
-- `getcwd()` reports /private/var/... for a repo the caller named as /var/... -- and
-- mktemp -d and /tmp are both such paths here. Case-insensitive too, because the
-- volume this machine's repos live on is (measured 2026-09-10).
local function norm(p)
  if p == nil or p == "" then
    return ""
  end
  p = vim.uv.fs_realpath(p) or p
  return (vim.fs.normalize(p):gsub("/+$", "")):lower()
end

-- The path to hand to :cd and to resolve files against -- resolved, but not
-- lowercased: norm() is for COMPARING, this is for USING.
local function real(p)
  return vim.fs.normalize(vim.uv.fs_realpath(p) or p)
end

--- Open `files` in this editor, in `repo`.
--- @param repo string absolute repo root. Empty means "leave the cwd alone".
--- @param files string|string[] paths, absolute or relative to `repo`.
--- @param note string|nil surfaced to the user when non-empty. The picker's 50-file
---        cap uses it to say what it did NOT open.
--- @return string always "" on success, "error" if something was caught
function M.open(repo, files, note)
  local ok, err = pcall(function()
    -- ONE EDITOR, ONE REPO, so no tabpage per repo any more: the editor was started
    -- in its window's repo, and this only follows if the caller names another one
    -- (a conversation that changed directory). Same repo, nothing happens.
    if norm(repo) ~= "" and norm(repo) ~= norm(vim.fn.getcwd(-1, -1)) then
      -- fnameescape, NOT the args-table form. Measured on the Windows tree:
      -- vim.cmd({ cmd = "drop", args = { p } }) does NOT escape a space.
      vim.cmd.cd(vim.fn.fnameescape(real(repo)))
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
-- TWO EDITORS, ONE FILE (README decision 30). Two conversations in one repo have two
-- editors now, and Claude writes files under both. What each needs:
--
-- * THE SWAP PROMPT is already handled by nvim. Since 0.10 its own `nvim.swapfile`
--   SwapExists autocmd skips the prompt when the swapfile belongs to a RUNNING nvim
--   (measured on 0.12.6 here, and asserted by tests/editor-test.sh with the user's
--   config loaded). A swapfile left by a CRASH still prompts, and should: that is
--   the only moment recovery is offered. So nothing here touches swapchoice.
--
-- * RELOADING is not automatic. 'autoread' is on by default, but it acts only when
--   nvim checks timestamps, which a pane that is merely visible never does. So this
--   checks on the events that mean "you are looking at it again": the pane gaining
--   focus (tmux has focus-events on), entering a buffer, and a pause in typing.
--   checktime is a stat() per buffer, not a process, so this is not a spawn rate.
--   A buffer with unsaved changes is never reloaded; nvim warns instead.
--
-- Called with --cmd by claude-edit.sh, before the files on its argument list are
-- read, and before the user's config -- which can add to it but has no reason to
-- remove an augroup of ours.
function M.setup()
  pcall(function()
    local group = vim.api.nvim_create_augroup("claude_autoread", { clear = true })
    vim.api.nvim_create_autocmd({ "FocusGained", "BufEnter", "CursorHold", "CursorHoldI" }, {
      group = group,
      desc = "claude: reload files changed by Claude or another editor",
      callback = function()
        -- Not from the command-line window, where checktime is an error (E11).
        if vim.fn.getcmdwintype() == "" then
          pcall(vim.cmd.checktime)
        end
      end,
    })
  end)
end

return M
