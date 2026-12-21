if vim.g.loaded_pinhl then return end
vim.g.loaded_pinhl = true

for command, method in pairs({
    PinhlToggle = 'toggle',
    PinhlPin = 'pin',
    PinhlClear = 'clear_current',
    PinhlClearAll = 'clear_all',
}) do
    vim.api.nvim_create_user_command(command, function() require('pinhl')[method]() end, {
        desc = 'pinhl: ' .. method,
    })
end
