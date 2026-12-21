local M = {}

function M.collect(ctx)
    local line = vim.api.nvim_buf_get_lines(ctx.bufnr, ctx.row, ctx.row + 1, false)[1] or ''
    if vim.fn.match(line:sub(ctx.col + 1), [[^\k]]) == -1 then return {} end
    local word = ctx.word
    if word == '' then return {} end
    local options = ctx.config.search
    local pattern = (options.case_sensitive and [[\C]] or [[\c]])
        .. (options.whole_word and [[\<]] or '')
        .. [[\V]]
        .. vim.fn.escape(word, [[\]])
        .. (options.whole_word and [[\>]] or '')
    local ranges = {}
    for _, match in ipairs(vim.fn.matchbufline(ctx.bufnr, pattern, 1, '$')) do
        ranges[#ranges + 1] = {
            match.lnum - 1,
            match.byteidx,
            match.lnum - 1,
            match.byteidx + #match.text,
        }
    end
    return ranges
end

return M
