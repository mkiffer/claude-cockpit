-- RPC entry point for the cockpit's editors, one Neovim per tmux window (decision
-- 30, docs/decisions.md). The only thing that puts a file into one:
--
--   nvim --headless --server <sock> --remote-expr
--        "v:lua.require('claude').open('<repo>', ['<file>',...], '<note>')"
--
-- Files are a list so a multi-file open from the review picker is one RPC; a bare
-- string is still accepted.
--
-- Not installed: ~/.config/nvim is the user's own. claude-editor-pane.sh registers
-- this file with `--cmd "lua package.preload['claude'] = loadfile(...)"`, which
-- neither lazy.nvim's rtp reset nor vim.loader.enable() removes.
--
-- Never raises: --remote-expr exits 2 for an expression error and for a dead socket
-- alike, so the caller cannot tell them apart. Errors are caught and shown in the
-- editor, and the function always returns a string.

local M = {}

-- For comparing paths: symlinks resolved (`:cd` stores /private/var/... for /var/...)
-- and lowercased, because the volume the repos live on is case-insensitive.
local function norm(p)
  if p == nil or p == "" then
    return ""
  end
  p = vim.uv.fs_realpath(p) or p
  return (vim.fs.normalize(p):gsub("/+$", "")):lower()
end

-- For using paths: resolved but not lowercased.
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
    -- The editor starts in its window's repo; follow only if the caller names another.
    if norm(repo) ~= "" and norm(repo) ~= norm(vim.fn.getcwd(-1, -1)) then
      -- fnameescape, not the args-table form, which does not escape a space.
      vim.cmd.cd(vim.fn.fnameescape(real(repo)))
    end

    -- A list from claude-editor-open.sh, or a bare string. Empties are dropped here.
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

    -- Every file becomes a listed buffer, in marked order; only the first is shown.
    -- Not bufload: loading fires BufReadPost and attaches an LSP per file, which
    -- fifty files off one keypress should not do. They load when visited.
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

  -- Outside the pcall: a partial open is when the note matters most.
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

-- A liveness probe with no side effects.
function M.ping()
  return "pong"
end

-- Two conversations in one repo have two editors, and Claude writes under both.
-- * The swap prompt: nvim's own SwapExists handler already skips it when the swapfile
--   belongs to a running nvim (editor-test.sh checks this). A crash's swapfile still
--   prompts, which is when recovery should be offered.
-- * Reloading: 'autoread' acts only when nvim checks timestamps, which a merely
--   visible pane never does. So check on focus, buffer entry and a pause in typing.
--   checktime is a stat per buffer, not a process. Unsaved buffers are never reloaded.
-- Called with --cmd by claude-editor-pane.sh, before the files and the user's config.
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
