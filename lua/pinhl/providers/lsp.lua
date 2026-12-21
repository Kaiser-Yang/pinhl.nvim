local M = {}
local method = 'textDocument/documentHighlight'

local function byte_col(bufnr, position, encoding)
    local line = vim.api.nvim_buf_get_lines(bufnr, position.line, position.line + 1, false)[1]
    if not line then return nil end
    local ok, col = pcall(vim.str_byteindex, line, encoding, position.character, false)
    if ok then return col end
end

-- The caller rejects responses after edits, cancellation, or buffer unloads.
function M.collect(ctx, done)
    if #vim.lsp.get_clients({ bufnr = ctx.bufnr, method = method }) == 0 then
        done({})
        return
    end
    local finished, cancel, timer = false, nil, nil
    local encodings = {}
    local function stop_timer()
        if timer and not timer:is_closing() then
            timer:stop()
            timer:close()
        end
    end
    local function finish(ranges)
        if finished then return end
        finished = true
        stop_timer()
        if cancel then cancel() end
        done(ranges)
    end
    timer = vim.defer_fn(function() finish({}) end, ctx.config.timeout_ms)
    cancel = vim.lsp.buf_request_all(ctx.bufnr, method, function(client)
        encodings[client.id] = client.offset_encoding or 'utf-16'
        return vim.lsp.util.make_position_params(ctx.win, encodings[client.id])
    end, function(results)
        if finished then return end
        local ranges = {}
        if
            vim.api.nvim_buf_is_loaded(ctx.bufnr)
            and vim.api.nvim_buf_get_changedtick(ctx.bufnr) == ctx.tick
        then
            for client_id, response in pairs(results) do
                if not response.err and not response.error then
                    for _, reference in ipairs(response.result or {}) do
                        local range = reference.range
                        if range and range.start and range['end'] then
                            local start_col =
                                byte_col(ctx.bufnr, range.start, encodings[client_id] or 'utf-16')
                            local end_col =
                                byte_col(ctx.bufnr, range['end'], encodings[client_id] or 'utf-16')
                            if start_col and end_col then
                                ranges[#ranges + 1] =
                                    { range.start.line, start_col, range['end'].line, end_col }
                            end
                        end
                    end
                end
            end
        end
        finish(ranges)
    end)
    if finished and cancel then cancel() end
    return function()
        finished = true
        stop_timer()
        if cancel then cancel() end
    end
end

return M
