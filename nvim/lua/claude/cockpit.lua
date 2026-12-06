-- Cockpit-side editor decisions, as an opt-in module:
--
--   require('claude.cockpit').setup()
--
-- Nothing installs or requires it (CLAUDE.md: settled, not to be reopened without
-- asking). ~/.config/nvim is the user's own config, and the editor the cockpit drives
-- is that config, with the RPC module injected by claude-editor-pane.sh. To opt in,
-- put this repo's nvim/lua on the runtimepath and add to ~/.config/nvim/init.lua:
--   pcall(function() require('claude.cockpit').setup() end)

local M = {}

-- Keys tmux takes before nvim can see them: every root-table `bind -n` Alt chord plus
-- the prefix. An nvim mapping on one of these is unreachable, silently. Preflight 4b
-- checks this list against tmux/tmux.conf in both directions.
M.reserved = {
    'M-Space',  -- the prefix
    'M-h', 'M-l', 'M-j', 'M-k',   -- pane focus, or cross to the next window
    'M-a', 'M-s', 'M-/',          -- switcher, launcher, menu
    'M-d',                        -- the review panel
    'M-v', 'M-V',                 -- the Live-DOM artifact viewer and picker
    'M-e',                        -- the editor toggle
    'M-.', 'M-,',                 -- the divider
}

-- Reports, never repairs: `:lua require('claude.cockpit').check()` lists mappings
-- that collide with a reserved key; what to do about them is the user's call.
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

    -- `;` for `:`, a preference. `,` keeps its own job (repeat-find backwards).
    map({ 'n', 'v' }, ';', ':', { desc = 'command mode' })

    -- Move a line with [e and ]e, because the usual Alt j/k are tmux's pane keys.
    -- `==` re-indents; `.-2` because `:m` counts from before the line is removed.
    map('n', '[e', ':m .-2<CR>==',        { silent = true, desc = 'move line up' })
    map('n', ']e', ':m .+1<CR>==',        { silent = true, desc = 'move line down' })
    map('v', '[e', ":m '<-2<CR>gv=gv",    { silent = true, desc = 'move selection up' })
    map('v', ']e', ":m '>+1<CR>gv=gv",    { silent = true, desc = 'move selection down' })

    return M
end

return M
