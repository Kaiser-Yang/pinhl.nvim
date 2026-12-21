if vim.g.loaded_pinhl then return end
vim.g.loaded_pinhl = true

local subcommands = {
    toggle = 'toggle',
    pin = 'pin',
    clear = 'clear_current',
    clear_all = 'clear_all',
}
local names = vim.tbl_keys(subcommands)
table.sort(names)

vim.api.nvim_create_user_command('Pinhl', function(args)
    local method = subcommands[args.args]
    if not method then
        error(
            'pinhl: unknown subcommand ' .. args.args .. '; expected ' .. table.concat(names, ', ')
        )
    end
    require('pinhl')[method]()
end, {
    desc = 'Manage pinned symbol highlights',
    nargs = 1,
    complete = function(arg_lead)
        return vim.tbl_filter(function(name) return vim.startswith(name, arg_lead) end, names)
    end,
})
