-- Cockpit-side editor decisions, as an OPT-IN module.
--
--   require('claude.cockpit').setup()
--
-- ---------------------------------------------------------------------------------
-- THIS FILE IS NOT INSTALLED, AND THAT IS THE PHASE 5 DECISION RATHER THAN AN
-- UNFINISHED STEP.
--
-- The handoff assumed a ported LazyVim tree would land in ~/.config/nvim. On this
-- machine that path is the user's own NvChad -- chadrc, copilot, lspconfig, conform,
-- a lazy-lock.json with real pins -- and install.sh refuses to write over it on
-- purpose. Of the three ways offered in README decision 6, the answer taken on
-- 2026-09-10 was the first: LEAVE NvChad ALONE, and port only the DECISIONS the
-- handoff's keymap list actually contains, into a file that can be required or
-- ignored.
--
-- So nothing here runs unless the user asks for it. `nvim` at the prompt is the same
-- NvChad it was before this repo existed, and the editor the cockpit drives is that
-- same NvChad -- claude-edit.sh injects its RPC module with
--   --cmd "lua package.preload['claude'] = ..."
-- rather than putting anything on the runtimepath, which is why the editor has
-- worked since Phase 3 with no nvim config of ours at all.
--
-- To opt in, one line at the end of ~/.config/nvim/init.lua:
--   pcall(function() require('claude.cockpit').setup() end)
-- with this repo's nvim/lua on the runtimepath. Nothing in this repo will add it.
-- ---------------------------------------------------------------------------------

local M = {}

-- THE MULTIPLEXER OWNS THESE, AND THE LIST IS CHECKED AGAINST tmux/tmux.conf.
--
-- Every one of them is a `bind -n` in the ROOT table, which means tmux consumes the
-- key before the terminal ever sees it: an nvim mapping on M-j is not overridden by
-- tmux, it is UNREACHABLE, and it fails silently -- the key just does the tmux thing
-- and the mapping looks broken for no visible reason.
--
-- tests/preflight.sh asserts this list is exactly tmux.conf's root-table Alt
-- bindings, in both directions. Two places naming the same keys is one place for
-- them to drift, and the drift is invisible until a keypress does the wrong thing.
M.reserved = {
    'M-Space',  -- the prefix
    'M-h', 'M-l', 'M-j', 'M-k',   -- pane focus, or cross to the next window
    'M-a', 'M-s', 'M-/',          -- switcher, launcher, menu
    'M-d',                        -- the review panel
    'M-e',                        -- the editor toggle
    'M-.', 'M-,',                 -- the divider
}

-- A REPORT, NOT A REPAIR. Unmapping these automatically would silently break a
-- mapping the user chose, and the whole premise of this file is that it does not
-- touch what it was not asked to. `:lua require('claude.cockpit').check()` prints
-- what collides; what to do about it is the user's call.
function M.check()
    local hit = {}
    for _, key in ipairs(M.reserved) do
        -- tmux writes Alt as ESC-prefixed; nvim spells the same chord <M-x>.
        local lhs = '<' .. key:gsub('^M%-', 'M-') .. '>'
        for _, mode in ipairs({ 'n', 'i', 'v' }) do
            for _, m in ipairs(vim.api.nvim_get_keymap(mode)) do
                if m.lhs == lhs then
                    hit[#hit + 1] = mode .. ' ' .. lhs .. '  ->  ' .. (m.rhs or m.desc or '?')
                end
            end
        end
    end
    if #hit == 0 then
        vim.notify('cockpit: no mapping collides with a tmux root binding')
    else
        vim.notify('cockpit: these mappings can never fire -- tmux takes the key first:\n'
            .. table.concat(hit, '\n'), vim.log.levels.WARN)
    end
    return hit
end

function M.setup()
    local map = vim.keymap.set

    -- `;` FOR `:`. The single most-pressed key in the handoff's list, and the one
    -- decision here that is pure preference rather than a consequence of the
    -- multiplexer. `,` is left alone: it is vim's own repeat-find-backwards and
    -- taking it costs more than the semicolon saves.
    map({ 'n', 'v' }, ';', ':', { desc = 'command mode' })

    -- MOVE A LINE WITH [e AND ]e, BECAUSE Alt j/k ARE NOT AVAILABLE.
    --
    -- The usual binding for this is Alt-j / Alt-k, and on this machine those are
    -- `bind -n M-j select-pane -D` and `bind -n M-k select-pane -U` -- tmux root
    -- bindings, so the keys never arrive. This is the substitution the handoff's
    -- keymap list is really about: not a preference, a consequence.
    --
    -- `==` re-indents the moved line, and `.-2` rather than `.-1` because `:m`
    -- counts from BEFORE the line is removed.
    map('n', '[e', ':m .-2<CR>==',        { silent = true, desc = 'move line up' })
    map('n', ']e', ':m .+1<CR>==',        { silent = true, desc = 'move line down' })
    map('v', '[e', ":m '<-2<CR>gv=gv",    { silent = true, desc = 'move selection up' })
    map('v', ']e', ":m '>+1<CR>gv=gv",    { silent = true, desc = 'move selection down' })

    return M
end

return M
