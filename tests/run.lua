local pinhl = require('pinhl')
local passed, failures = 0, {}
local clients = {}
local test_number = 0
assert(vim.fn.exists(':Pinhl') == 0, 'requiring pinhl must not register commands before setup')

local function equal(expected, actual)
    assert(
        vim.deep_equal(expected, actual),
        ('expected %s, got %s'):format(vim.inspect(expected), vim.inspect(actual))
    )
end

local function test(name, fn)
    for _, client in ipairs(clients) do
        client:stop(true)
    end
    clients = {}
    pinhl.clear_all()
    vim.cmd.enew({ bang = true })
    test_number = test_number + 1
    vim.api.nvim_buf_set_name(0, vim.fn.getcwd() .. '/tests/fixture-' .. test_number .. '.txt')
    vim.bo.filetype = 'text'
    pinhl.setup({ providers = { 'search' } })
    local ok, err = xpcall(fn, debug.traceback)
    if ok then
        passed = passed + 1
        print('PASS ' .. name)
    else
        failures[#failures + 1] = name .. ': ' .. err
        print('FAIL ' .. failures[#failures])
    end
end

local function lines(values, row, col)
    vim.api.nvim_buf_set_lines(0, 0, -1, false, values)
    vim.api.nvim_win_set_cursor(0, { row or 1, col or 0 })
end

local function groups() return pinhl.get_groups() end

local function wait_complete()
    assert(
        vim.wait(2000, function()
            local current = groups()
            return #current == 0 or not current[1].pending
        end, 10),
        'highlight request did not complete'
    )
end

local function attach(mode)
    local bufnr = vim.api.nvim_get_current_buf()
    local id = vim.lsp.start({
        name = 'pinhl-test-' .. mode,
        cmd = { 'python3', vim.fn.getcwd() .. '/tests/lsp_server.py', mode },
        root_dir = vim.fn.getcwd(),
    }, {
        bufnr = bufnr,
        reuse_client = function() return false end,
    })
    assert(id, 'could not start test LSP')
    local client = vim.lsp.get_client_by_id(id)
    clients[#clients + 1] = client
    assert(
        vim.wait(2000, function() return client.initialized end, 10),
        'LSP initialization timed out'
    )
    return client
end

test('setup registers commands without default mappings', function()
    equal('', vim.fn.maparg('grh', 'n'))
    equal('', vim.fn.maparg('grH', 'n'))
    equal(2, vim.fn.exists(':Pinhl'))
    equal(0, vim.fn.exists(':PinhlToggle'))
    lines({ 'alpha alpha' })
    vim.cmd('Pinhl toggle')
    equal(2, #groups()[1].ranges)
    vim.cmd('Pinhl clear')
    equal({}, groups())
    vim.cmd('Pinhl pin')
    equal(2, #groups()[1].ranges)
    vim.cmd('Pinhl clear_all')
    equal({}, groups())
end)

test('Pinhl validates subcommands and completes names', function()
    equal({ 'clear', 'clear_all', 'pin', 'toggle' }, vim.fn.getcompletion('Pinhl ', 'cmdline'))
    equal({ 'clear', 'clear_all' }, vim.fn.getcompletion('Pinhl cl', 'cmdline'))
    equal({ 'toggle' }, vim.fn.getcompletion('Pinhl to', 'cmdline'))
    assert(not pcall(vim.cmd, 'Pinhl'))
    assert(not pcall(vim.cmd, 'Pinhl unknown'))
    assert(not pcall(vim.cmd, 'Pinhl pin extra'))
end)

test('whole word, case sensitive search with multiple colors', function()
    lines({ 'alpha alpha alphabet Alpha beta beta' })
    pinhl.pin()
    equal({ { 0, 0, 0, 5 }, { 0, 6, 0, 11 } }, groups()[1].ranges)
    vim.api.nvim_win_set_cursor(0, { 1, 27 })
    pinhl.pin()
    equal(2, #groups())
    equal('PinhlOrange', groups()[2].highlight_group)
    vim.api.nvim_win_set_cursor(0, { 1, 7 })
    pinhl.toggle()
    equal(1, #groups())
    equal('PinhlOrange', groups()[1].highlight_group)
end)

test('search options and punctuation', function()
    pinhl.setup({
        providers = { 'search' },
        search = { case_sensitive = false, whole_word = false },
    })
    lines({ 'foo Foo foobar . foo' })
    pinhl.pin()
    equal(4, #groups()[1].ranges)
    pinhl.clear_all()
    vim.api.nvim_win_set_cursor(0, { 1, 15 })
    pinhl.pin()
    equal({}, groups())
end)

test('custom highlight groups cycle and preserve their definitions', function()
    vim.api.nvim_set_hl(0, 'CustomPinhlFirst', { bg = '#112233' })
    vim.api.nvim_set_hl(0, 'CustomPinhlSecond', { bg = '#445566' })
    pinhl.setup({
        providers = { 'search' },
        highlight_groups = { 'CustomPinhlFirst', 'CustomPinhlSecond' },
        priority = 123,
    })
    lines({ 'alpha beta gamma' })
    for _, col in ipairs({ 0, 6, 11 }) do
        vim.api.nvim_win_set_cursor(0, { 1, col })
        pinhl.pin()
    end
    equal(
        { 'CustomPinhlFirst', 'CustomPinhlSecond', 'CustomPinhlFirst' },
        vim.tbl_map(function(group) return group.highlight_group end, groups())
    )
    equal(
        123,
        vim.api.nvim_buf_get_extmarks(
            0,
            vim.api.nvim_create_namespace('pinhl'),
            0,
            -1,
            { details = true }
        )[1][4].priority
    )
    local marks = vim.api.nvim_buf_get_extmarks(
        0,
        vim.api.nvim_create_namespace('pinhl'),
        0,
        -1,
        { details = true }
    )
    equal('CustomPinhlFirst', marks[1][4].hl_group)
    equal('CustomPinhlSecond', marks[2][4].hl_group)
    equal(0x112233, vim.api.nvim_get_hl(0, { name = 'CustomPinhlFirst' }).bg)
end)

test('default highlight groups preserve theme overrides and restore on ColorScheme', function()
    pinhl.setup()
    equal(0xf38ba8, vim.api.nvim_get_hl(0, { name = 'PinhlRed' }).bg)
    equal('LspReferenceText', vim.api.nvim_get_hl(0, { name = 'PinhlDocumentHighlight' }).link)
    vim.api.nvim_set_hl(0, 'PinhlRed', { bg = '#abcdef' })
    pinhl.setup()
    equal(0xabcdef, vim.api.nvim_get_hl(0, { name = 'PinhlRed' }).bg)
    vim.api.nvim_set_hl(0, 'PinhlRed', {})
    vim.api.nvim_exec_autocmds('ColorScheme', {})
    equal(0xf38ba8, vim.api.nvim_get_hl(0, { name = 'PinhlRed' }).bg)
end)

test('word search preserves the search register and hlsearch', function()
    lines({ 'alpha alpha' })
    vim.fn.setreg('/', 'existing search')
    vim.o.hlsearch = false
    pinhl.pin()
    equal('existing search', vim.fn.getreg('/'))
    equal(false, vim.o.hlsearch)
end)

test('buffer isolation, clear and setup reset', function()
    lines({ 'alpha alpha' })
    pinhl.pin()
    local first = vim.api.nvim_get_current_buf()
    vim.cmd.enew()
    lines({ 'beta beta' })
    pinhl.pin()
    pinhl.clear_all(0)
    equal({}, groups())
    equal(1, #pinhl.get_groups(first))
    pinhl.setup()
    equal({}, pinhl.get_groups(first))
end)

test('extmarks follow edits and disappear after deleting the word', function()
    lines({ 'alpha alpha' })
    pinhl.pin()
    vim.api.nvim_buf_set_text(0, 0, 0, 0, 0, { 'x ' })
    equal({ { 0, 2, 0, 7 }, { 0, 8, 0, 13 } }, groups()[1].ranges)
    vim.api.nvim_buf_set_text(0, 0, 2, 0, 7, { '' })
    equal(1, #groups()[1].ranges)
end)

test('excluded filetypes and file size limit', function()
    lines({ 'alpha alpha' })
    pinhl.setup({ excluded_filetypes = { 'text' } })
    equal(false, pinhl.pin())
    pinhl.setup({ max_file_size = 2 })
    equal(false, pinhl.pin())
    pinhl.setup({ max_file_size = 0, providers = { 'search' } })
    equal(true, pinhl.pin())
    equal(1, #groups())
end)

test('setup validation', function()
    for _, options in ipairs({
        { highlight_groups = {} },
        { providers = { 'unknown' } },
        { timeout_ms = 0 },
        { priority = -1 },
        { highlight_groups = { '' } },
        { highlight_groups = { 123 } },
        { document_highlight = { enabled = 'yes' } },
        { document_highlight = { highlight_group = '' } },
        { document_highlight = { priority = -1 } },
        { search = { whole_word = 'yes' } },
    }) do
        assert(not pcall(pinhl.setup, options), 'accepted invalid setup ' .. vim.inspect(options))
    end
end)

test('fallback without a parser or LSP', function()
    pinhl.setup()
    lines({ 'alpha alpha' })
    pinhl.pin()
    equal('search', groups()[1].provider)
end)

test('Tree-sitter distinguishes shadowed variables', function()
    vim.bo.filetype = 'c'
    vim.treesitter.query.set(
        'c',
        'locals',
        [[
        [(translation_unit) (function_definition) (compound_statement)] @local.scope
        (parameter_declaration declarator: (identifier) @local.definition.parameter)
        (init_declarator declarator: (identifier) @local.definition.var)
        (identifier) @local.reference
    ]]
    )
    pinhl.setup({ providers = { 'treesitter' } })
    lines({
        'int f(int value) {',
        '  value++;',
        '  { int value = 1; value++; }',
        '  return value;',
        '}',
    }, 2, 2)
    pinhl.pin()
    equal(1, #groups())
    equal('treesitter', groups()[1].provider)
    equal({ { 0, 10, 0, 15 }, { 1, 2, 1, 7 }, { 3, 9, 3, 14 } }, groups()[1].ranges)
    vim.api.nvim_win_set_cursor(0, { 3, 19 })
    pinhl.pin()
    equal(2, #groups())
    equal({ { 2, 8, 2, 13 }, { 2, 19, 2, 24 } }, groups()[2].ranges)
end)

test('Tree-sitter parent-scope definition metadata', function()
    vim.bo.filetype = 'c'
    vim.treesitter.query.set(
        'c',
        'locals',
        [[
        [(translation_unit) (compound_statement)] @local.scope
        ((function_definition
            declarator: (function_declarator declarator: (identifier) @local.definition.function)) @local.scope
            (#set! definition.function.scope "parent"))
        (parameter_declaration declarator: (identifier) @local.definition.parameter)
        (identifier) @local.reference
    ]]
    )
    pinhl.setup({ providers = { 'treesitter' } })
    lines(
        { 'int f() { return 1; }', 'int g(int f) { return f; }', 'int h() { return f(); }' },
        1,
        4
    )
    pinhl.pin()
    equal('treesitter', groups()[1].provider)
    equal({ { 0, 4, 0, 5 }, { 2, 17, 2, 18 } }, groups()[1].ranges)
end)

test('Tree-sitter missing query and unresolved globals fall back', function()
    vim.bo.filetype = 'c'
    pinhl.setup()
    lines({ 'int f() { return unknown + unknown; }' }, 1, 17)
    pinhl.pin()
    equal('search', groups()[1].provider)
    pinhl.clear_all()
    vim.treesitter.query.set('c', 'locals', '')
    pinhl.pin()
    equal('search', groups()[1].provider)
end)

test('real LSP UTF-16 requests and deduplicated responses', function()
    pinhl.setup()
    lines({ '😀 alpha alpha', 'alpha' }, 1, 5)
    attach('normal')
    pinhl.pin()
    wait_complete()
    equal('lsp', groups()[1].provider)
    equal({ { 0, 5, 0, 10 }, { 0, 11, 0, 16 }, { 1, 0, 1, 5 } }, groups()[1].ranges)
end)

test('multiple LSP clients merge duplicate responses', function()
    pinhl.setup()
    lines({ 'alpha alpha' })
    attach('normal')
    attach('normal')
    pinhl.pin()
    wait_complete()
    equal('lsp', groups()[1].provider)
    equal(2, #groups()[1].ranges)
end)

for _, mode in ipairs({ 'empty', 'error', 'unsupported', 'invalid' }) do
    test('LSP ' .. mode .. ' response falls back to original word after moving', function()
        pinhl.setup()
        lines({ 'alpha alpha beta beta' })
        attach(mode)
        pinhl.pin()
        vim.api.nvim_win_set_cursor(0, { 1, 12 })
        wait_complete()
        equal('search', groups()[1].provider)
        equal({ { 0, 0, 0, 5 }, { 0, 6, 0, 11 } }, groups()[1].ranges)
    end)
end

test('LSP timeout falls back and late response is ignored', function()
    pinhl.setup({ timeout_ms = 30 })
    lines({ 'alpha alpha' })
    attach('delayed')
    pinhl.pin()
    wait_complete()
    equal('search', groups()[1].provider)
    vim.wait(350, function() return false end, 10)
    equal(1, #groups())
    equal('search', groups()[1].provider)
end)

test('pending toggle cancels and cannot repin on response', function()
    pinhl.setup()
    lines({ 'alpha alpha' })
    attach('delayed')
    pinhl.toggle()
    equal(true, groups()[1].pending)
    pinhl.toggle()
    vim.wait(350, function() return false end, 10)
    equal({}, groups())
end)

test('edits invalidate pending LSP requests', function()
    pinhl.setup()
    lines({ 'alpha alpha' })
    attach('delayed')
    pinhl.pin()
    vim.api.nvim_buf_set_text(0, 0, 0, 0, 0, { 'x' })
    wait_complete()
    equal({}, groups())
end)

test('buffer unload cancels pending requests', function()
    pinhl.setup()
    lines({ 'alpha alpha' })
    attach('delayed')
    local bufnr = vim.api.nvim_get_current_buf()
    pinhl.pin()
    vim.api.nvim_buf_delete(bufnr, { force = true })
    vim.wait(350, function() return false end, 10)
    equal({}, pinhl.get_groups(bufnr))
end)

local function temporary_marks()
    return vim.api.nvim_buf_get_extmarks(
        0,
        vim.api.nvim_create_namespace('pinhl.temporary'),
        0,
        -1,
        { details = true }
    )
end

local function temporary_ranges()
    return vim.tbl_map(
        function(mark) return { mark[2], mark[3], mark[4].end_row, mark[4].end_col } end,
        temporary_marks()
    )
end

test('temporary highlights fall back to search without an LSP', function()
    pinhl.setup({ document_highlight = { enabled = true } })
    lines({ 'alpha alpha' })
    vim.api.nvim_exec_autocmds('CursorHold', {})
    equal({ { 0, 0, 0, 5 }, { 0, 6, 0, 11 } }, temporary_ranges())
end)

test('temporary highlights try Tree-sitter before search without an LSP', function()
    vim.bo.filetype = 'c'
    vim.treesitter.query.set(
        'c',
        'locals',
        [[
        [(translation_unit) (function_definition) (compound_statement)] @local.scope
        (parameter_declaration declarator: (identifier) @local.definition.parameter)
        (identifier) @local.reference
    ]]
    )
    pinhl.setup({ document_highlight = { enabled = true } })
    lines(
        { 'int f(int value) {', '  return value;', '}', 'int g(int value) { return value; }' },
        1,
        10
    )
    vim.api.nvim_exec_autocmds('CursorHold', {})
    equal({ { 0, 10, 0, 15 }, { 1, 9, 1, 14 } }, temporary_ranges())
end)

for _, mode in ipairs({ 'empty', 'error', 'unsupported', 'invalid' }) do
    test('temporary highlights fall back after LSP ' .. mode, function()
        pinhl.setup({ document_highlight = { enabled = true } })
        lines({ 'alpha alpha' })
        attach(mode)
        vim.api.nvim_exec_autocmds('CursorHold', {})
        assert(vim.wait(1000, function() return #temporary_marks() == 2 end, 10))
        equal({ { 0, 0, 0, 5 }, { 0, 6, 0, 11 } }, temporary_ranges())
    end)
end

test('temporary LSP timeout falls back and ignores the late response', function()
    pinhl.setup({ timeout_ms = 30, document_highlight = { enabled = true } })
    lines({ 'alpha alpha' })
    attach('delayed')
    vim.api.nvim_exec_autocmds('CursorHold', {})
    assert(vim.wait(1000, function() return #temporary_marks() == 2 end, 10))
    local marks = temporary_marks()
    vim.wait(350, function() return false end, 10)
    equal(marks, temporary_marks())
end)

test('temporary highlights respect disabled providers and their order', function()
    pinhl.setup({ providers = { 'lsp' }, document_highlight = { enabled = true } })
    lines({ 'alpha alpha' })
    vim.api.nvim_exec_autocmds('CursorHold', {})
    equal({}, temporary_marks())
    pinhl.setup({ providers = { 'search', 'lsp' }, document_highlight = { enabled = true } })
    attach('delayed')
    vim.api.nvim_exec_autocmds('CursorHold', {})
    equal(2, #temporary_marks())
end)

test('edits prevent late empty LSP responses from applying fallback highlights', function()
    pinhl.setup({ document_highlight = { enabled = true } })
    lines({ 'alpha alpha' })
    attach('delayed_empty')
    vim.api.nvim_exec_autocmds('CursorHold', {})
    vim.api.nvim_buf_set_text(0, 0, 0, 0, 0, { 'x ' })
    vim.wait(350, function() return false end, 10)
    equal({}, temporary_marks())
end)

test('pinning cancels pending temporary fallback highlights', function()
    pinhl.setup({ document_highlight = { enabled = true } })
    lines({ 'alpha alpha' })
    attach('delayed_empty')
    vim.api.nvim_exec_autocmds('CursorHold', {})
    pinhl.pin()
    wait_complete()
    equal('search', groups()[1].provider)
    equal({}, temporary_marks())
end)

test('automatic document highlights are opt-in and setup does not duplicate autocmds', function()
    local function count()
        return #vim.api.nvim_get_autocmds({ group = 'Pinhl', event = 'CursorHold' })
    end
    pinhl.setup()
    equal(0, count())
    pinhl.setup({ document_highlight = { enabled = true } })
    equal(1, count())
    pinhl.setup({ document_highlight = { enabled = true } })
    equal(1, count())
    pinhl.setup({ document_highlight = { enabled = false } })
    equal(0, count())
end)

test('automatic document highlights use a separate custom group and priority', function()
    vim.api.nvim_set_hl(0, 'CustomDocumentHighlight', { bg = '#123456' })
    vim.api.nvim_set_hl(0, 'CustomPinnedHighlight', { bg = '#654321' })
    pinhl.setup({
        providers = { 'search' },
        highlight_groups = { 'CustomPinnedHighlight' },
        document_highlight = {
            enabled = true,
            highlight_group = 'CustomDocumentHighlight',
            priority = 75,
        },
    })
    lines({ 'alpha alpha' })
    attach('normal')
    attach('normal')
    local ns = vim.api.nvim_create_namespace('pinhl.temporary')
    vim.api.nvim_exec_autocmds('CursorHold', {})
    assert(
        vim.wait(
            1000,
            function() return #vim.api.nvim_buf_get_extmarks(0, ns, 0, -1, {}) == 2 end,
            10
        )
    )
    local marks = vim.api.nvim_buf_get_extmarks(0, ns, 0, -1, { details = true })
    equal('CustomDocumentHighlight', marks[1][4].hl_group)
    equal(75, marks[1][4].priority)
    equal(1, #vim.api.nvim_get_autocmds({ group = 'Pinhl', event = 'CursorHold' }))
    pinhl.pin()
    equal({}, vim.api.nvim_buf_get_extmarks(0, ns, 0, -1, {}))
    local pinned = vim.api.nvim_buf_get_extmarks(
        0,
        vim.api.nvim_create_namespace('pinhl'),
        0,
        -1,
        { details = true }
    )
    equal('CustomPinnedHighlight', pinned[1][4].hl_group)
    equal(200, pinned[1][4].priority)
end)

test('disabling automatic document highlights cancels pending requests', function()
    pinhl.setup({ document_highlight = { enabled = true } })
    lines({ 'alpha alpha' })
    attach('delayed')
    vim.api.nvim_exec_autocmds('CursorHold', {})
    pinhl.setup({ document_highlight = { enabled = false } })
    vim.wait(350, function() return false end, 10)
    equal(
        {},
        vim.api.nvim_buf_get_extmarks(
            0,
            vim.api.nvim_create_namespace('pinhl.temporary'),
            0,
            -1,
            {}
        )
    )
end)

test('movement cancels pending temporary highlights even if the cursor returns', function()
    pinhl.setup({ document_highlight = { enabled = true } })
    lines({ 'alpha alpha' })
    attach('delayed')
    vim.api.nvim_exec_autocmds('CursorHold', {})
    vim.api.nvim_exec_autocmds('CursorMovedC', {})
    vim.wait(350, function() return false end, 10)
    equal(
        {},
        vim.api.nvim_buf_get_extmarks(
            0,
            vim.api.nvim_create_namespace('pinhl.temporary'),
            0,
            -1,
            {}
        )
    )
end)

test('LSP detach clears temporary highlights and preserves pins', function()
    pinhl.setup({ providers = { 'search' }, document_highlight = { enabled = true } })
    lines({ 'alpha alpha beta beta' }, 1, 12)
    local client = attach('normal')
    pinhl.pin()
    vim.api.nvim_win_set_cursor(0, { 1, 0 })
    vim.api.nvim_exec_autocmds('CursorHold', {})
    local ns = vim.api.nvim_create_namespace('pinhl.temporary')
    assert(
        vim.wait(
            1000,
            function() return #vim.api.nvim_buf_get_extmarks(0, ns, 0, -1, {}) > 0 end,
            10
        )
    )
    vim.lsp.buf_detach_client(vim.api.nvim_get_current_buf(), client.id)
    equal({}, vim.api.nvim_buf_get_extmarks(0, ns, 0, -1, {}))
    equal(1, #groups())
end)

test('temporary highlights clear on movement and do not cover pins', function()
    pinhl.setup()
    lines({ 'alpha alpha beta beta' })
    attach('normal')
    local ns = vim.api.nvim_create_namespace('pinhl.temporary')
    pinhl.document_highlight()
    assert(
        vim.wait(
            1000,
            function() return #vim.api.nvim_buf_get_extmarks(0, ns, 0, -1, {}) > 0 end,
            10
        )
    )
    vim.api.nvim_exec_autocmds('CursorMoved', {})
    equal({}, vim.api.nvim_buf_get_extmarks(0, ns, 0, -1, {}))
    pinhl.pin()
    wait_complete()
    pinhl.document_highlight()
    vim.wait(100, function() return false end, 10)
    equal({}, vim.api.nvim_buf_get_extmarks(0, ns, 0, -1, {}))
    equal(1, #groups())
end)

for _, client in ipairs(clients) do
    client:stop(true)
end
print(('%d passed, %d failed'):format(passed, #failures))
if #failures > 0 then
    vim.cmd.cquit(1)
else
    vim.cmd.qa({ bang = true })
end
