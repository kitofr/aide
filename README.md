# curvim.nvim

**The AI pair programmer for Neovim users.** Get Cursor-style AI assistance without leaving your terminal.

![Neovim](https://img.shields.io/badge/Neovim-0.9+-57A143?style=flat-square&logo=neovim)
![Lua](https://img.shields.io/badge/Lua-2C2D72?style=flat-square&logo=lua)
![License](https://img.shields.io/badge/License-MIT-blue?style=flat-square)

<!-- 
TODO: Add demo GIF here
![Demo](assets/demo.gif) 
-->

## Why Curvim?

- **Stay in your flow** — No context switching to a separate IDE
- **Safe by default** — AI changes require explicit approval via diff review
- **Conversation memory** — Sessions persist across restarts
- **Project-aware** — Reads `.curvim` or `.cursorrules` for custom instructions

## Quick Start

```lua
-- lazy.nvim
{
  "yourusername/curvim.nvim",
  config = function()
    require("curvim").setup()
  end,
  keys = {
    { "<leader>cc", "<cmd>CurvimToggle<cr>", desc = "Toggle Curvim" },
    { "<leader>cf", "<cmd>CurvimFix<cr>", desc = "Fix error under cursor" },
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
| `/review` | Code review | Ask |
| `/help` | Show all commands | — |

**Example:** `/fix make it handle null values`

### Fix Errors Instantly

```vim
:CurvimFix
```

Grabs the diagnostic under your cursor and asks the AI to fix it. Bind to `<leader>cf` for quick access.

### Project Configuration

Create a `.curvim` or `curvim.json` in your project root:

```json
{
  "instructions": "This is a TypeScript React project. Use functional components and hooks.",
  "context_files": ["README.md", "tsconfig.json"]
}
```

Or use Cursor's format — `.cursorrules` files are automatically read.

```vim
:CurvimInitProject      " Create a new project config
:CurvimProject          " View current project config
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
:CurvimUndoLast         " Undo the most recent AI change
:CurvimUndo             " Pick from undo history
```

## Commands Reference

| Command | Description |
|---------|-------------|
| `:CurvimToggle` | Toggle chat panel |
| `:CurvimAsk [prompt]` | Ask a question |
| `:CurvimPlan [prompt]` | Plan changes |
| `:CurvimAgent [prompt]` | Agent mode with review |
| `:CurvimFix` | Fix error under cursor |
| `:CurvimAction` | Browse quick actions |
| `:CurvimUndoLast` | Undo last AI change |
| `:CurvimClear` | Clear conversation |
| `:CurvimProject` | Show project config |
| `:CurvimInitProject` | Create project config |
| `:CurvimHealth` | Health check |

## Configuration

```lua
require("curvim").setup({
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
})
```

## Requirements

- Neovim ≥ 0.9.0 (0.10+ recommended)
- [Cursor CLI](https://cursor.sh) (`agent` command)
- Active Cursor authentication

## Telescope Integration

If you have Telescope installed:

```vim
:Telescope curvim sessions    " Browse saved sessions
:Telescope curvim actions     " Browse quick actions  
:Telescope curvim history     " Browse conversation history
:Telescope curvim references  " Pick file to reference
```

## Troubleshooting

### CLI not found

```bash
which agent        # Check if agent is on PATH
agent --version    # Verify it works
```

Or specify the full path:

```lua
require("curvim").setup({
  cli = { command = "/path/to/agent" }
})
```

### Authentication errors

Open Cursor IDE and sign in, then try again.

## License

MIT — see [LICENSE](LICENSE)

---

**[Report Issues](https://github.com/yourusername/curvim.nvim/issues)** · **[Contribute](CONTRIBUTING.md)**


