local M = {}
local namespace = vim.api.nvim_create_namespace('pinhl')
local temporary_namespace = vim.api.nvim_create_namespace('pinhl.temporary')
local states, temporary = {}, {}
local initialized = false

local defaults = {
    providers = { 'lsp', 'treesitter', 'search' },
    highlight_groups = {
        'PinhlRed',
        'PinhlOrange',
        'PinhlYellow',
        'PinhlGreen',
        'PinhlBlue',
        'PinhlPurple',
    },
    priority = 200,
    timeout_ms = 1000,
    max_file_size = 1024 * 1024,
    excluded_filetypes = {},
    search = { whole_word = true, case_sensitive = true },
    document_highlight = {
        enabled = false,
        highlight_group = 'PinhlDocumentHighlight',
        priority = 150,
    },
}
local config = vim.deepcopy(defaults)
local default_highlights = {
    PinhlRed = { fg = '#1e1e2e', bg = '#f38ba8' },
    PinhlOrange = { fg = '#1e1e2e', bg = '#fab387' },
    PinhlYellow = { fg = '#1e1e2e', bg = '#f9e2af' },
    PinhlGreen = { fg = '#1e1e2e', bg = '#a6e3a1' },
    PinhlBlue = { fg = '#1e1e2e', bg = '#89b4fa' },
    PinhlPurple = { fg = '#1e1e2e', bg = '#cba6f7' },
    PinhlDocumentHighlight = { link = 'LspReferenceText' },
}

local function buffer(bufnr) return bufnr and bufnr ~= 0 and bufnr or vim.api.nvim_get_current_buf() end

local function set_highlights()
    for name, definition in pairs(default_highlights) do
        vim.api.nvim_set_hl(0, name, vim.tbl_extend('force', definition, { default = true }))
    end
end

local function at_cursor(state, row, col, exclude)
    for _, group in ipairs(state.groups) do
        if group ~= exclude then
            if group.pending and group.row == row and group.col == col then return group end
            for _, id in ipairs(group.marks) do
                local mark = vim.api.nvim_buf_get_extmark_by_id(
                    state.bufnr,
                    namespace,
                    id,
                    { details = true }
                )
                local sr, sc, details = unpack(mark)
                if
                    details
                    and details.end_row
                    and details.end_col
                    and not details.invalid
                    and (row > sr or row == sr and col >= sc)
                    and (row < details.end_row or row == details.end_row and col < details.end_col)
                then
                    return group
                end
            end
        end
    end
end

local function remove(state, group)
    for i, item in ipairs(state.groups) do
        if item == group then
            table.remove(state.groups, i)
            break
        end
    end
    if group.cancel then group.cancel() end
    if vim.api.nvim_buf_is_valid(state.bufnr) then
        for _, id in ipairs(group.marks) do
            vim.api.nvim_buf_del_extmark(state.bufnr, namespace, id)
        end
    end
end

local function valid_range(bufnr, range)
    local sr, sc, er, ec = unpack(range)
    if
        type(sr) ~= 'number'
        or type(sc) ~= 'number'
        or type(er) ~= 'number'
        or type(ec) ~= 'number'
        or sr < 0
        or sc < 0
        or er < sr
        or ec < 0
        or sr == er and ec <= sc
    then
        return false
    end
    local count = vim.api.nvim_buf_line_count(bufnr)
    if sr >= count or er >= count then return false end
    local start_line = vim.api.nvim_buf_get_lines(bufnr, sr, sr + 1, false)[1]
    local end_line = vim.api.nvim_buf_get_lines(bufnr, er, er + 1, false)[1]
    return sc <= #start_line and ec <= #end_line
end

local function add_marks(bufnr, ns, ranges, hl_group, priority)
    local marks, seen = {}, {}
    for _, range in ipairs(ranges) do
        local key = table.concat(range, ':')
        if not seen[key] and valid_range(bufnr, range) then
            seen[key] = true
            marks[#marks + 1] = vim.api.nvim_buf_set_extmark(bufnr, ns, range[1], range[2], {
                end_row = range[3],
                end_col = range[4],
                hl_group = hl_group,
                priority = priority,
                right_gravity = true,
                end_right_gravity = false,
                invalidate = true,
            })
        end
    end
    return marks
end

local function context()
    local bufnr = vim.api.nvim_get_current_buf()
    if
        not vim.api.nvim_buf_is_loaded(bufnr)
        or vim.tbl_contains(config.excluded_filetypes, vim.bo[bufnr].filetype)
    then
        return
    end
    local size = vim.api.nvim_buf_get_offset(bufnr, vim.api.nvim_buf_line_count(bufnr))
    if config.max_file_size > 0 and size > config.max_file_size then return end
    local cursor = vim.api.nvim_win_get_cursor(0)
    return {
        bufnr = bufnr,
        win = vim.api.nvim_get_current_win(),
        row = cursor[1] - 1,
        col = cursor[2],
        tick = vim.api.nvim_buf_get_changedtick(bufnr),
        word = vim.fn.expand('<cword>'),
        config = config,
    }
end

local function unchanged(ctx)
    return vim.api.nvim_buf_is_loaded(ctx.bufnr)
        and vim.api.nvim_buf_get_changedtick(ctx.bufnr) == ctx.tick
end

local function collect(ctx, active, done)
    local stopped, cancel = false, nil
    local function finish(ranges, provider)
        stopped, cancel = true, nil
        done(ranges, provider)
    end
    local function attempt(index)
        if stopped or not active() then return end
        if not unchanged(ctx) then
            finish({})
            return
        end
        local provider = ctx.config.providers[index]
        if not provider then
            finish({})
            return
        end
        local function complete(ranges)
            if stopped or not active() then return end
            if not unchanged(ctx) then
                finish({})
                return
            end
            ranges = vim.tbl_filter(
                function(range) return valid_range(ctx.bufnr, range) end,
                ranges
            )
            if #ranges > 0 then
                finish(ranges, provider)
            else
                attempt(index + 1)
            end
        end
        local implementation = require('pinhl.providers.' .. provider)
        if provider == 'lsp' then
            local stop = implementation.collect(ctx, complete)
            if not stopped then cancel = stop end
        else
            complete(implementation.collect(ctx))
        end
    end
    attempt(1)
    return function()
        stopped = true
        if cancel then cancel() end
    end
end

function M.clear_temporary(bufnr)
    bufnr = buffer(bufnr)
    local request = temporary[bufnr]
    temporary[bufnr] = nil
    if request and request.cancel then request.cancel() end
    if vim.api.nvim_buf_is_valid(bufnr) then
        vim.api.nvim_buf_clear_namespace(bufnr, temporary_namespace, 0, -1)
    end
end

function M.clear_all(bufnr)
    bufnr = buffer(bufnr)
    local state = states[bufnr]
    states[bufnr] = nil
    if state then
        for _, group in ipairs(state.groups) do
            if group.cancel then group.cancel() end
        end
    end
    M.clear_temporary(bufnr)
    if vim.api.nvim_buf_is_valid(bufnr) then
        vim.api.nvim_buf_clear_namespace(bufnr, namespace, 0, -1)
    end
    return true
end

function M.clear_current()
    local state = states[vim.api.nvim_get_current_buf()]
    if state then
        local cursor = vim.api.nvim_win_get_cursor(0)
        local group = at_cursor(state, cursor[1] - 1, cursor[2])
        if group then remove(state, group) end
    end
    return true
end

function M.pin()
    if not initialized then M.setup() end
    local ctx = context()
    if not ctx then return false end
    local state = states[ctx.bufnr]
    if not state then
        state = { bufnr = ctx.bufnr, groups = {}, next_highlight = 1 }
        states[ctx.bufnr] = state
    end
    if at_cursor(state, ctx.row, ctx.col) then return true end
    M.clear_temporary(ctx.bufnr)
    vim.lsp.util.buf_clear_references(ctx.bufnr)
    local group = {
        marks = {},
        pending = true,
        row = ctx.row,
        col = ctx.col,
        highlight_group = config.highlight_groups[state.next_highlight],
    }
    state.next_highlight = state.next_highlight % #config.highlight_groups + 1
    state.groups[#state.groups + 1] = group
    local function active()
        return states[ctx.bufnr] == state and vim.tbl_contains(state.groups, group)
    end
    local function apply(ranges, provider)
        if not active() then return end
        if not unchanged(ctx) or at_cursor(state, ctx.row, ctx.col, group) then
            remove(state, group)
            return
        end
        group.pending, group.cancel, group.provider = false, nil, provider
        group.marks =
            add_marks(ctx.bufnr, namespace, ranges, group.highlight_group, config.priority)
        if #group.marks == 0 then remove(state, group) end
    end
    local cancel = collect(ctx, active, apply)
    if active() and group.pending then group.cancel = cancel end
    return true
end

function M.toggle()
    local state = states[vim.api.nvim_get_current_buf()]
    if state then
        local cursor = vim.api.nvim_win_get_cursor(0)
        local group = at_cursor(state, cursor[1] - 1, cursor[2])
        if group then
            remove(state, group)
            return true
        end
    end
    return M.pin()
end

-- Optional CursorHold integration: temporary highlights use a separate namespace.
function M.document_highlight()
    if not initialized then M.setup() end
    local ctx = context()
    if not ctx then return end
    M.clear_temporary(ctx.bufnr)
    local state = states[ctx.bufnr]
    if state and at_cursor(state, ctx.row, ctx.col) then return end
    local request = {}
    temporary[ctx.bufnr] = request
    local function active()
        if
            temporary[ctx.bufnr] ~= request
            or not unchanged(ctx)
            or vim.api.nvim_get_current_win() ~= ctx.win
            or vim.api.nvim_get_current_buf() ~= ctx.bufnr
            or not vim.deep_equal(vim.api.nvim_win_get_cursor(0), { ctx.row + 1, ctx.col })
        then
            return false
        end
        state = states[ctx.bufnr]
        return not state or not at_cursor(state, ctx.row, ctx.col)
    end
    local cancel = collect(ctx, active, function(ranges)
        request.cancel = nil
        add_marks(
            ctx.bufnr,
            temporary_namespace,
            ranges,
            config.document_highlight.highlight_group,
            config.document_highlight.priority
        )
    end)
    if active() then request.cancel = cancel end
end

function M.get_groups(bufnr)
    local state = states[buffer(bufnr)]
    if not state then return {} end
    local groups = {}
    for _, group in ipairs(state.groups) do
        local ranges = {}
        for _, id in ipairs(group.marks) do
            local mark =
                vim.api.nvim_buf_get_extmark_by_id(state.bufnr, namespace, id, { details = true })
            if mark[3] and not mark[3].invalid then
                ranges[#ranges + 1] = { mark[1], mark[2], mark[3].end_row, mark[3].end_col }
            end
        end
        groups[#groups + 1] = {
            highlight_group = group.highlight_group,
            provider = group.provider,
            pending = group.pending,
            ranges = ranges,
        }
    end
    return groups
end

function M.setup(options)
    if options ~= nil and type(options) ~= 'table' then error('pinhl: setup expects a table') end
    local next_config = vim.tbl_deep_extend('force', vim.deepcopy(defaults), options or {})
    assert(
        vim.islist(next_config.providers) and #next_config.providers > 0,
        'pinhl: providers must be a nonempty list'
    )
    for _, provider in ipairs(next_config.providers) do
        assert(
            provider == 'lsp' or provider == 'treesitter' or provider == 'search',
            'pinhl: unknown provider ' .. tostring(provider)
        )
    end
    assert(
        vim.islist(next_config.highlight_groups) and #next_config.highlight_groups > 0,
        'pinhl: highlight_groups must be a nonempty list'
    )
    for _, name in ipairs(next_config.highlight_groups) do
        assert(
            type(name) == 'string' and name ~= '' and not name:find('%s'),
            'pinhl: highlight_groups must contain highlight group names'
        )
    end
    local document_highlight = next_config.document_highlight
    assert(type(document_highlight) == 'table', 'pinhl: document_highlight must be a table')
    assert(
        type(document_highlight.enabled) == 'boolean',
        'pinhl: document_highlight.enabled must be a boolean'
    )
    assert(
        type(document_highlight.highlight_group) == 'string'
            and document_highlight.highlight_group ~= ''
            and not document_highlight.highlight_group:find('%s'),
        'pinhl: document_highlight.highlight_group must be a highlight group name'
    )
    assert(
        type(document_highlight.priority) == 'number'
            and document_highlight.priority >= 0
            and document_highlight.priority % 1 == 0,
        'pinhl: document_highlight.priority must be a nonnegative integer'
    )
    for _, name in ipairs({ 'priority', 'timeout_ms', 'max_file_size' }) do
        local value = next_config[name]
        assert(
            type(value) == 'number' and value >= 0 and value % 1 == 0,
            'pinhl: ' .. name .. ' must be a nonnegative integer'
        )
    end
    assert(next_config.timeout_ms > 0, 'pinhl: timeout_ms must be positive')
    assert(
        type(next_config.search.whole_word) == 'boolean'
            and type(next_config.search.case_sensitive) == 'boolean',
        'pinhl: search options must be booleans'
    )
    assert(vim.islist(next_config.excluded_filetypes), 'pinhl: excluded_filetypes must be a list')
    for _, filetype in ipairs(next_config.excluded_filetypes) do
        assert(type(filetype) == 'string', 'pinhl: excluded_filetypes must contain strings')
    end
    local buffers = vim.tbl_keys(states)
    for _, bufnr in ipairs(vim.tbl_keys(temporary)) do
        buffers[#buffers + 1] = bufnr
    end
    for _, bufnr in ipairs(buffers) do
        M.clear_all(bufnr)
    end
    config = next_config
    local augroup = vim.api.nvim_create_augroup('Pinhl', { clear = true })
    vim.api.nvim_create_autocmd('ColorScheme', { group = augroup, callback = set_highlights })
    vim.api.nvim_create_autocmd({ 'BufUnload', 'BufWipeout' }, {
        group = augroup,
        callback = function(ev) M.clear_all(ev.buf) end,
    })
    vim.api.nvim_create_autocmd(
        { 'CursorMoved', 'CursorMovedI', 'CursorMovedC', 'ModeChanged', 'BufLeave', 'LspDetach' },
        {
            group = augroup,
            callback = function(ev) M.clear_temporary(ev.buf) end,
        }
    )
    if config.document_highlight.enabled then
        vim.api.nvim_create_autocmd('CursorHold', {
            desc = 'Temporarily highlight symbol references',
            group = augroup,
            callback = M.document_highlight,
        })
    end
    set_highlights()
    initialized = true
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
                'pinhl: unknown subcommand '
                    .. args.args
                    .. '; expected '
                    .. table.concat(names, ', ')
            )
        end
        M[method]()
    end, {
        desc = 'Manage pinned symbol highlights',
        nargs = 1,
        complete = function(arg_lead)
            return vim.tbl_filter(function(name) return vim.startswith(name, arg_lead) end, names)
        end,
    })
end

return M
