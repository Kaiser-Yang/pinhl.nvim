# pinhl.nvim

Pin symbol references in different colors and keep them highlighted while you
move around the buffer. Toggle a highlighted occurrence to remove its group.

The default provider order is **LSP → Tree-sitter → word search**. Each provider
is tried until one returns matches. Pin several symbols at once; each group uses
the next highlight group in your list. Highlights belong to the buffer and follow edits
using extmarks. No key mappings are installed.

## Requirements

- Neovim **0.11+**.
- No required plugin dependencies.
- LSP is optional: an attached client must support `textDocument/documentHighlight`.
- Tree-sitter is optional: install a parser and a `locals.scm` query for the
  buffer language. [nvim-treesitter](https://github.com/nvim-treesitter/nvim-treesitter)
  provides parsers and queries for many languages.

## Installation

With [lazy.nvim](https://github.com/folke/lazy.nvim), enabling automatic highlights:

```lua
{
    'Kaiser-Yang/pinhl.nvim',
    event = 'CursorHold',
    cmd = 'Pinhl',
    opts = {
        document_highlight = { enabled = true },
    },
}
```

With Neovim's built-in `vim.pack` (Neovim 0.12+):

```lua
vim.pack.add({ 'https://github.com/Kaiser-Yang/pinhl.nvim' })
require('pinhl').setup()
```

With another package manager, install `Kaiser-Yang/pinhl.nvim` and call
`require('pinhl').setup()` after loading it. Calling `pin()` or `toggle()` without
setup initializes the defaults.

Commands are created by `setup()`. Declare `cmd = 'Pinhl'` in your lazy-loading
spec so the command can trigger loading. When automatic document highlights are
enabled, use `event = 'CursorHold'` to load when the cursor first rests.

## Key mappings

Choose your own keys with `vim.keymap.set()`. For example:

```lua
vim.keymap.set('n', 'grh', function() require('pinhl').toggle() end,
    { desc = 'Toggle pinned references' })
vim.keymap.set('n', 'grH', function() require('pinhl').clear_all() end,
    { desc = 'Clear buffer pinned references' })
```

Requiring the module inside the callbacks allows lazy managers to load the plugin
on first use. These keys are examples; the plugin never sets them itself. Call
`require('pinhl').pin()` for a key that only adds a group, or
`require('pinhl').clear_current()` for a key that only removes the group under the
cursor.

## Configuration

All defaults:

```lua
require('pinhl').setup({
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
    search = {
        whole_word = true,
        case_sensitive = true,
    },
    document_highlight = {
        enabled = false,
        highlight_group = 'PinhlDocumentHighlight',
        priority = 150,
    },
})
```

| Option | Behavior |
| --- | --- |
| `providers` | Ordered nonempty list of `lsp`, `treesitter`, and/or `search`, shared by pinned and temporary highlights. Omit a provider to disable it. |
| `highlight_groups` | Nonempty list of highlight group names; cycles for successive pinned symbols. |
| `priority` | Extmark priority for pinned highlights. |
| `timeout_ms` | Positive LSP timeout in milliseconds; falls back when it expires. |
| `max_file_size` | Skip buffers larger than this number of bytes; `0` disables the limit. |
| `excluded_filetypes` | Filetypes in which new highlights are disabled. |
| `search.whole_word` | Restrict search to complete keyword matches using the buffer's `iskeyword`. |
| `search.case_sensitive` | Case sensitivity of word search, independent of `ignorecase` and `smartcase`. |
| `document_highlight.enabled` | Enable automatic temporary highlights on `CursorHold`. Defaults to `false`. |
| `document_highlight.highlight_group` | Highlight group for temporary references, independent of pinned groups. |
| `document_highlight.priority` | Extmark priority for temporary highlights. |

For example, use only LSP and Tree-sitter:

```lua
require('pinhl').setup({ providers = { 'lsp', 'treesitter' } })
```

The plugin supplies default definitions for `PinhlRed`, `PinhlOrange`,
`PinhlYellow`, `PinhlGreen`, `PinhlBlue`, and `PinhlPurple`.
`PinhlDocumentHighlight` links to `LspReferenceText` by default. Existing theme or
user definitions are preserved; undefined default groups are restored on
`ColorScheme`. Custom group names are used directly and must be defined by your
theme or configuration.

For example, define your own groups and select them by name:

```lua
vim.api.nvim_set_hl(0, 'MyPinnedReference', { fg = '#1e1e2e', bg = '#f38ba8' })
vim.api.nvim_set_hl(0, 'MyDocumentReference', { link = 'Visual' })

require('pinhl').setup({
    highlight_groups = { 'MyPinnedReference', 'Search' },
    document_highlight = {
        enabled = true,
        highlight_group = 'MyDocumentReference',
    },
})
```

Place custom definitions in your colorscheme configuration or a `ColorScheme`
autocmd if they should survive theme changes. Calling `setup()` again clears
existing pins and pending requests before applying the new configuration.

## API and commands

```lua
local pinhl = require('pinhl')
pinhl.toggle()               -- Toggle the group under the cursor, or pin a new one.
pinhl.pin()                  -- Pin the symbol under the cursor; existing groups are kept.
pinhl.clear_current()        -- Remove the group under the cursor.
pinhl.clear_all()            -- Clear all pinned/temporary highlights in the current buffer.
pinhl.clear_all(bufnr)       -- Clear a particular buffer; 0 also means the current buffer.
pinhl.get_groups(bufnr)      -- Snapshot of groups in a buffer, for inspection/integration.
pinhl.document_highlight()   -- Optional temporary highlight with provider fallback; skips pins.
pinhl.clear_temporary(bufnr) -- Clear only temporary highlights and their pending request.
```

`pin()` and `toggle()` return `false` when a buffer is excluded, otherwise `true`.
LSP results arrive asynchronously; a `true` return value does not guarantee that
a provider found matches. Clear functions succeed even when there is nothing to
clear. `get_groups()` returns a fresh list of
`{ highlight_group, provider, pending, ranges }` records. Ranges are
`{ start_row, start_col, end_row, end_col }`, zero-based, byte-indexed, end-exclusive.
`provider` is unset while a request is pending.

| Command | API |
| --- | --- |
| `:Pinhl toggle` | `toggle()` |
| `:Pinhl pin` | `pin()` |
| `:Pinhl clear` | `clear_current()` |
| `:Pinhl clear_all` | `clear_all()` |

`:Pinhl` requires one subcommand and supports Tab completion.

## Optional temporary highlights

Enable temporary highlights on `CursorHold` through setup:

```lua
require('pinhl').setup({
    document_highlight = {
        enabled = true,
        highlight_group = 'PinhlDocumentHighlight',
        priority = 150,
    },
})
```

The plugin manages its own `CursorHold` autocmd. Temporary highlights use the same
`providers` list as pinned highlights: by default, LSP → Tree-sitter → word search.
Missing LSP support, empty/error responses, and LSP timeouts fall through to the
next provider. Invalid ranges are discarded; if none remain, the next provider
is tried. Setup does not add one autocmd per client.
Temporary highlights use the configured group and a separate namespace. They
clear on cursor movement, mode changes, buffer leave, and LSP detach. Pins remain
until you toggle or clear them, unload their buffer, or call `setup()` again.
Disabling automatic highlights through setup also cancels pending requests.

Remove other automatic document highlight integrations when enabling this
feature. If you prefer your own `CursorHold` integration, leave `enabled = false`
and call `require('pinhl').document_highlight()` yourself. The manual API remains
available regardless of `enabled`. Pending temporary requests are canceled on
movement or clearing, and stale results after edits, buffer changes, or a new pin
cannot trigger fallback highlights at the old cursor position.

## Provider behavior

- **LSP:** combines and deduplicates document highlights from attached clients,
  with each client's position encoding converted to byte columns. Empty results,
  errors, and timeouts fall through to the next provider. Requests are canceled
  when their pin is removed. Responses after edits, unloads, or cancellation are
  ignored. Moving the cursor does not cancel a manual pin request.
- **Tree-sitter:** uses `local.scope`, `local.definition*`, and `local.reference`
  captures from the language's `locals` query to resolve a definition and its
  references through enclosing scopes. Supports parent-scope definition metadata
  and injected languages. This is query-based, best-effort resolution; it depends
  on query quality and does not replace a language server's semantic analysis.
  Missing parsers/queries and unresolved symbols fall through to the next provider.
- **Search:** matches the original word under the cursor throughout the current
  buffer. It may include comments, strings, and unrelated symbols with the same
  spelling. It does not modify the search register or `hlsearch`.

Pins are a snapshot of matches at the time of the request. Existing ranges follow
edits, but newly typed references are not discovered until you clear and repin.
Completely deleted ranges are invalidated. Pinning operates in the current buffer,
not across files.

## Development

Run from the repository root with Neovim and Python 3 installed:

```sh
XDG_STATE_HOME="$PWD/.test-state" nvim --headless -u tests/minimal.lua -l tests/run.lua
stylua --check lua tests
```

Tests exercise actual Neovim extmarks, a real C Tree-sitter parser, and a local
stdio LSP server. GitHub Actions runs them on Neovim 0.11 and stable. The MIT license
applies to this plugin. The initial pinning behavior was extracted from
[Kaiser-Yang/dotfiles](https://github.com/Kaiser-Yang/dotfiles).
