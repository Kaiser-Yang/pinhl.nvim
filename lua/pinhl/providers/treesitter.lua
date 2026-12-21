local M = {}

local function contains(node, row, col)
    local sr, sc, er, ec = node:range()
    return (row > sr or row == sr and col >= sc) and (row < er or row == er and col < ec)
end

local function same_node(a, b) return a:id() == b:id() end

local function collect(ctx)
    local parser = vim.treesitter.get_parser(ctx.bufnr)
    parser:parse()
    local node = vim.treesitter.get_node({
        bufnr = ctx.bufnr,
        pos = { ctx.row, ctx.col },
        ignore_injections = false,
    })
    if not node then return {} end
    local language_tree = parser:language_for_range({ ctx.row, ctx.col, ctx.row, ctx.col + 1 })
    local query = vim.treesitter.query.get(language_tree:lang(), 'locals')
    if not query then return {} end
    local root = node
    while root:parent() do
        root = root:parent()
    end
    local scopes, definitions, references = { root }, {}, {}
    local target
    for id, captured, metadata in query:iter_captures(root, ctx.bufnr, 0, -1) do
        local capture = query.captures[id]
        if capture == 'local.scope' then
            scopes[#scopes + 1] = captured
        elseif capture:match('^local%.definition') and capture ~= 'local.definition.associated' then
            definitions[#definitions + 1] =
                { node = captured, metadata = metadata, capture = capture }
            if contains(captured, ctx.row, ctx.col) then target = captured end
        elseif capture == 'local.reference' then
            references[#references + 1] = captured
            if contains(captured, ctx.row, ctx.col) then target = captured end
        end
    end
    if not target then return {} end

    local scope_nodes = {}
    for _, scope in ipairs(scopes) do
        scope_nodes[scope:id()] = scope
    end
    local function enclosing_scope(item, parent)
        local current = parent and item:parent() or item
        while current do
            if scope_nodes[current:id()] then return current end
            current = current:parent()
        end
        return root
    end
    local function definition_scope(definition)
        local scope = enclosing_scope(definition.node)
        local kind = definition.capture:match('^local%.(definition.*)')
        if
            definition.metadata[kind .. '.scope'] == 'parent'
            or definition.metadata['definition.scope'] == 'parent'
        then
            scope = enclosing_scope(scope, true)
        end
        return scope
    end
    local word = vim.treesitter.get_node_text(target, ctx.bufnr)
    local candidates = {}
    for _, definition in ipairs(definitions) do
        if vim.treesitter.get_node_text(definition.node, ctx.bufnr) == word then
            definition.scope = definition_scope(definition)
            candidates[#candidates + 1] = definition
        end
    end
    local function resolve(item)
        for _, definition in ipairs(candidates) do
            if same_node(item, definition.node) then return definition.node end
        end
        local scope = enclosing_scope(item)
        while scope do
            for _, definition in ipairs(candidates) do
                if same_node(scope, definition.scope) then return definition.node end
            end
            if same_node(scope, root) then break end
            scope = enclosing_scope(scope, true)
        end
    end
    local definition = resolve(target)
    -- Unresolved globals fall through to another provider rather than claiming semantic accuracy.
    if not definition then return {} end
    local ranges = { { definition:range() } }
    for _, reference in ipairs(references) do
        if vim.treesitter.get_node_text(reference, ctx.bufnr) == word then
            local resolved = resolve(reference)
            if resolved and same_node(resolved, definition) then
                ranges[#ranges + 1] = { reference:range() }
            end
        end
    end
    return ranges
end

function M.collect(ctx)
    local ok, ranges = pcall(collect, ctx)
    return ok and ranges or {}
end

return M
