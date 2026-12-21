# pinhl.nvim

Pin symbol references in different colors and keep them highlighted while you
move around the buffer. Toggle a highlighted occurrence to remove its group.

The default provider order is **LSP → Tree-sitter → word search**. Each provider
is tried until one returns matches. Pin several symbols at once; each group uses
the next color in your palette. Highlights belong to the buffer and follow edits
using extmarks. No key mappings are installed.

## Requirements

- Neovim **0.11+**.
- No required plugin dependencies.
- LSP is optional: an attached client must support `textDocument/documentHighlight`.
- Tree-sitter is optional: install a parser and a `locals.scm` query for the
  buffer language. [nvim-treesitter](https://github.com/nvim-treesitter/nvim-treesitter)
  provides parsers and queries for many languages.

## Installation

With [lazy.nvim](https://github.com/folke/lazy.nvim):

```lua
{
    'Kaiser-Yang/pinhl.nvim',
    opts = {},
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

## Key mappings

Choose your own keys with `vim.keymap.set()`. For example:

```lua
local pinhl = require('pinhl')
pinhl.setup()

vim.keymap.set('n', 'grh', pinhl.toggle, { desc = 'Toggle pinned references' })
vim.keymap.set('n', 'grH', pinhl.clear_all, { desc = 'Clear buffer pinned references' })
```

Put the mappings after loading the plugin, for example in your lazy.nvim
`config` function. These keys are examples; the plugin never sets them itself.
Use `pinhl.pin` for a key that only adds a group, or `pinhl.clear_current` for a
key that only removes the group under the cursor.

## Configuration

All defaults:

```lua
require('pinhl').setup({
    providers = { 'lsp', 'treesitter', 'search' },
    colors = { '#f38ba8', '#fab387', '#f9e2af', '#a6e3a1', '#89b4fa', '#cba6f7' },
    foreground = '#1e1e2e',
    priority = 200,
    timeout_ms = 1000,
    max_file_size = 1024 * 1024,
    excluded_filetypes = {},
    search = {
        whole_word = true,
        case_sensitive = true,
    },
})
```

| Option | Behavior |
| --- | --- |
| `providers` | Ordered nonempty list of `lsp`, `treesitter`, and/or `search`. Omit a provider to disable it. |
| `colors` | Nonempty list of background colors in `#RRGGBB` format; cycles for successive groups. |
| `foreground` | Text color for pinned groups in `#RRGGBB` format. |
| `priority` | Extmark highlight priority. |
| `timeout_ms` | Positive LSP timeout in milliseconds; falls back when it expires. |
| `max_file_size` | Skip buffers larger than this number of bytes; `0` disables the limit. |
| `excluded_filetypes` | Filetypes in which new highlights are disabled. |
| `search.whole_word` | Restrict search to complete keyword matches using the buffer's `iskeyword`. |
| `search.case_sensitive` | Case sensitivity of word search, independent of `ignorecase` and `smartcase`. |

For example, use only LSP and Tree-sitter:

```lua
require('pinhl').setup({ providers = { 'lsp', 'treesitter' } })
```

Groups use the highlight names `Pinhl1`, `Pinhl2`, and so on. You can define these
groups yourself to override the palette. Defaults are restored on `ColorScheme`
when the groups are undefined. Calling `setup()` again clears existing pins and
pending requests before applying the new configuration.

## API and commands

```lua
local pinhl = require('pinhl')
pinhl.toggle()               -- Toggle the group under the cursor, or pin a new one.
pinhl.pin()                  -- Pin the symbol under the cursor; existing groups are kept.
pinhl.clear_current()        -- Remove the group under the cursor.
pinhl.clear_all()            -- Clear all pinned/temporary highlights in the current buffer.
pinhl.clear_all(bufnr)       -- Clear a particular buffer; 0 also means the current buffer.
pinhl.get_groups(bufnr)      -- Snapshot of groups in a buffer, for inspection/integration.
pinhl.document_highlight()   -- Optional temporary LSP highlight; skips pinned symbols.
pinhl.clear_temporary(bufnr) -- Clear only temporary highlights and their pending request.
```

`pin()` and `toggle()` return `false` when a buffer is excluded, otherwise `true`.
LSP results arrive asynchronously; a `true` return value does not guarantee that
a provider found matches. Clear functions succeed even when there is nothing to
clear. `get_groups()` returns a fresh list of
`{ color, provider, pending, ranges }` records. Ranges are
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

To add temporary LSP highlights on `CursorHold`:

```lua
local group = vim.api.nvim_create_augroup('MyPinhl', { clear = true })
vim.api.nvim_create_autocmd('CursorHold', {
    group = group,
    callback = function() require('pinhl').document_highlight() end,
})
```

Temporary highlights use `LspReferenceText` and a separate namespace. They clear
on cursor movement, mode changes, and buffer leave. Pins remain until you toggle
or clear them, unload their buffer, or call `setup()` again. Disable any separate
automatic `vim.lsp.buf.document_highlight()` integration when using this feature,
so the two integrations do not draw overlapping temporary highlights.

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
stylua --check lua plugin tests
```

Tests exercise actual Neovim extmarks, a real C Tree-sitter parser, and a local
stdio LSP server. GitHub Actions runs them on Neovim 0.11 and stable. The MIT license
applies to this plugin. The initial pinning behavior was extracted from
[Kaiser-Yang/dotfiles](https://github.com/Kaiser-Yang/dotfiles).
