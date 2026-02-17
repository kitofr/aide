# aide.nvim

**The AI pair programmer for Neovim users.** Backend-agnostic AI assistance without leaving your terminal.

![Neovim](https://img.shields.io/badge/Neovim-0.9+-57A143?style=flat-square&logo=neovim)
![Lua](https://img.shields.io/badge/Lua-2C2D72?style=flat-square&logo=lua)
![License](https://img.shields.io/badge/License-MIT-blue?style=flat-square)

<!-- 
TODO: Add demo GIF here
![Demo](assets/demo.gif) 
-->

## Why Aide?

- **Stay in your flow** — No context switching to a separate IDE
- **Safe by default** — AI changes require explicit approval via diff review
- **Conversation memory** — Sessions persist across restarts
- **Project-aware** — Reads `.aide` or `.cursorrules` for custom instructions
- **Backend-agnostic** — Works with Cursor, Claude Code, and more

## Quick Start

```lua
-- lazy.nvim
{
  "kitofr/aide.nvim",
  config = function()
    require("aide").setup()
  end,
  keys = {
    { "<leader>cc", "<cmd>AideToggle<cr>", desc = "Toggle Aide" },
    { "<leader>cf", "<cmd>AideFix<cr>", desc = "Fix error under cursor" },
  },
}
```

Then:
1. Press `<leader>cc` to open the chat panel
2. Type `/explain` to explain selected code, or just ask a question
3. Use `<S-Tab>` to switch between Ask/Plan/Agent modes

## Features

### Slash Commands

Type these in the chat panel for quick actions:

| Command | Description | Mode |
|---------|-------------|------|
| `/explain` | Explain the selected code | Ask |
| `/fix` | Find and fix bugs | Agent |
| `/test` | Generate unit tests | Agent |
| `/refactor` | Refactor for better quality | Agent |
| `/docs` | Add documentation | Agent |
| `/optimize` | Optimize for performance | Agent |
| `/review` | Code review plan | Plan |
| `/help` | Show all commands | — |

**Example:** `/fix make it handle null values`

### Fix Errors Instantly

```vim
:AideFix
```

Grabs the diagnostic under your cursor and asks the AI to fix it. Bind to `<leader>cf` for quick access.

### Project Configuration

Create a `.aide` or `aide.json` in your project root:

```json
{
  "instructions": "This is a TypeScript React project. Use functional components and hooks.",
  "context_files": ["README.md", "tsconfig.json"]
}
```

Or use Cursor's format — `.cursorrules` files are automatically read.

```vim
:AideInitProject      " Create a new project config
:AideProject          " View current project config
```

### Three Modes

| Mode | Icon | Purpose |
|------|------|---------|
| **Ask** | 󰘥 | Q&A, explanations, no file changes |
| **Plan** | 󰙅 | See what AI would do before committing |
| **Agent** | 󰚩 | Propose edits with review UI |

Press `<S-Tab>` in the chat panel to cycle modes.

### File References

Reference files in your prompts with `@`:

```
@src/utils.ts refactor this to use async/await
```

### Review UI

Agent mode never applies changes automatically. You review each file:

| Key | Action |
|-----|--------|
| `a` | Apply this file |
| `x` | Reject this file |
| `A` | Apply all |
| `X` | Reject all |
| `j/k` | Navigate files |

### Undo Changes

```vim
:AideUndoLast         " Undo the most recent AI change
:AideUndo             " Pick from undo history
```

## Commands Reference

| Command | Description |
|---------|-------------|
| `:AideToggle` | Toggle chat panel |
| `:AideAsk [prompt]` | Ask a question |
| `:AidePlan [prompt]` | Plan changes |
| `:AideAgent [prompt]` | Agent mode with review |
| `:AideFix` | Fix error under cursor |
| `:AideAction` | Browse quick actions |
| `:AideStop` | Stop & revert current task |
| `:AideRevert` | Revert last task |
| `:AideUndoLast` | Undo last AI change |
| `:AideClear` | Clear conversation |
| `:AideProject` | Show project config |
| `:AideInitProject` | Create project config |
| `:AideHealth` | Health check |

## Configuration

```lua
require("aide").setup({
  debug = false,                    -- Enable debug logging
  
  cli = {
    command = "agent",              -- CLI command
    timeout = 300000,               -- 5 minutes
    output_format = "stream-json",  -- "stream-json" or "json"
    auto_approve_mcp = true,        -- Auto-approve MCP servers
    force_tools = true,             -- Allow tools without confirmation
  },
  
  ui = {
    layout = "split",               -- "split" or "float"
    split_width = 60,
    split_position = "right",
    border = "rounded",
  },
  
  keymaps = {
    toggle = "<leader>cc",
    cycle_mode = "<S-Tab>",
    send = "<CR>",
    cancel = "<C-c>",
  },
  
  notifications = {
    enabled = true,
    on_complete = true,
    on_error = true,
    sound = true,
  },
})
```

## Requirements

- Neovim ≥ 0.9.0 (0.10+ recommended)
- [Cursor CLI](https://cursor.sh) (`agent` command)
- Active Cursor authentication

## Telescope Integration

If you have Telescope installed:

```vim
:Telescope aide sessions    " Browse saved sessions
:Telescope aide actions     " Browse quick actions  
:Telescope aide history     " Browse conversation history
:Telescope aide references  " Pick file to reference
```

## Statusline Integration

Aide provides components for popular statusline plugins. When the Aide panel is open, you'll see mode, model, and status in your global statusline.

### lualine

```lua
require("lualine").setup({
  sections = {
    lualine_x = {
      require("aide.statusline").lualine(),
      "filetype",
    },
  },
})
```

### vim-airline

The extension at `autoload/airline/extensions/aide.vim` is auto-detected. Just make sure `aide` is in your extensions list (or let airline auto-discover it):

```vim
let g:airline_extensions = ['aide', 'branch', 'tabline']
```

### heirline

```lua
local Aide = require("aide.statusline").heirline()
-- insert into your heirline StatusLine component
```

### Native statusline (no plugin)

```lua
vim.o.statusline = vim.o.statusline
  .. " %{luaeval('require(\"aide.statusline\").component()')}"
```

### Available functions

| Function | Returns |
|---|---|
| `component()` | Mode + status + model (compact) |
| `full()` | Mode + status + model + conversation count + session |
| `mode()` | Mode icon + label |
| `model_name()` | Current model name (short) |
| `status()` | Status icon (thinking/idle) |
| `is_active()` | `true` if panel is open or request running |

## Troubleshooting

### CLI not found

```bash
which agent        # Check if agent is on PATH
agent --version    # Verify it works
```

Or specify the full path:

```lua
require("aide").setup({
  cli = { command = "/path/to/agent" }
})
```

### Authentication errors

Open Cursor IDE and sign in, then try again.

## License

MIT — see [LICENSE](LICENSE)

---

**[Report Issues](https://github.com/kitofr/aide.nvim/issues)** · **[Contribute](CONTRIBUTING.md)**
