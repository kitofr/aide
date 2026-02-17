# Neovim API and Conventions

## Module Pattern

Use the standard Lua module pattern:

```lua
local M = {}

function M.my_function()
  -- ...
end

return M
```

## LuaCATS Annotations

Add LuaDoc annotations to public functions for documentation and tooling:

```lua
---Brief description of the function
---@param name string Parameter description
---@param opts? table Optional parameter
---@return boolean Success
---@return string? Error message
function M.my_function(name, opts)
  -- ...
end
```

## libuv

Use `vim.uv or vim.loop` for Neovim 0.9 compatibility (0.10+ uses `vim.uv`):

```lua
local uv = vim.uv or vim.loop
```

## Lazy Loading

Lazy-require dependencies inside functions, not at module top level, to avoid loading unused modules:

```lua
function M.doSomething()
  local plenary = require("plenary.path")
  -- ...
end
```

## Configuration

Expose a `setup(opts)` function that merges user opts with defaults. Store config in a module-level table.

## Commands

Register with `vim.api.nvim_create_user_command()`. Use `plugin/aide.lua` or similar for command registration.

## Keymaps

Respect user `keymaps` config. Use `vim.keymap.set()` with `{ noremap = true, silent = true, desc = "..." }`.

## Documentation

- Neovim Lua API: `:help lua`
- vim.api: `:help api`
- LuaCATS: https://luals.github.io/wiki/annotations/
