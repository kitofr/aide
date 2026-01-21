# curvim.nvim

Cursor Agent workflows in Neovim. Ask questions, plan changes, and let the AI agent propose edits—all within your favorite editor.

![Neovim](https://img.shields.io/badge/Neovim-0.9+-57A143?style=flat-square&logo=neovim)
![Lua](https://img.shields.io/badge/Lua-2C2D72?style=flat-square&logo=lua)
![License](https://img.shields.io/badge/License-MIT-blue?style=flat-square)

## ✨ Features

- **Three Modes**: Ask (Q&A), Plan (strategy), Agent (proposes edits)
- **Streaming Output**: Real-time responses as the AI thinks
- **Safe Editing**: Agent mode requires explicit review before any file changes
- **Beautiful UI**: Right-side chat panel with mode indicator and easy switching
- **Diff Review**: Built-in diff view for reviewing proposed changes file-by-file
- **Context Aware**: Automatically includes current file, selection, and project root
- **Async Everything**: Never blocks your editor

## 📋 Requirements

- Neovim ≥ 0.9.0 (0.10+ recommended)
- Cursor CLI (`agent` command on PATH)
- Active Cursor authentication

## 📦 Installation

### [lazy.nvim](https://github.com/folke/lazy.nvim)

```lua
{
  "yourusername/curvim.nvim",
  config = function()
    require("curvim").setup()
  end,
  keys = {
    { "<leader>cc", "<cmd>CurvimToggle<cr>", desc = "Toggle Curvim" },
    { "<leader>ca", "<cmd>CurvimAsk<cr>", desc = "Curvim Ask" },
    { "<leader>cp", "<cmd>CurvimPlan<cr>", desc = "Curvim Plan" },
    { "<leader>cg", "<cmd>CurvimAgent<cr>", desc = "Curvim Agent" },
  },
}
```

### [packer.nvim](https://github.com/wbthomason/packer.nvim)

```lua
use {
  "yourusername/curvim.nvim",
  config = function()
    require("curvim").setup()
  end
}
```

### [vim-plug](https://github.com/junegunn/vim-plug)

```vim
Plug 'yourusername/curvim.nvim'
lua require("curvim").setup()
```

## 🚀 Quick Start

1. Install the plugin
2. Call `:CurvimToggle` or press `<leader>cc` to open the chat panel
3. Type your question and press `<CR>` to send
4. Use `<S-Tab>` to cycle between Ask/Plan/Agent modes

## 🎮 Commands

| Command | Description |
|---------|-------------|
| `:CurvimAsk [prompt]` | Ask a question (no edits) |
| `:CurvimPlan [prompt]` | Plan changes (no edits) |
| `:CurvimAgent [prompt]` | Agent mode (proposes edits with review) |
| `:CurvimToggle` | Toggle the chat panel |
| `:CurvimCancel` | Cancel running request |
| `:CurvimClear` | Clear conversation history |
| `:CurvimHealth` | Show health status |

## ⌨️ Keymaps

### Global (configurable)

| Key | Action |
|-----|--------|
| `<leader>cc` | Toggle chat panel |

### Chat Panel

| Key | Action |
|-----|--------|
| `<S-Tab>` | Cycle modes (Ask → Plan → Agent) |
| `<CR>` | Send prompt |
| `<C-c>` | Cancel running request |
| `q` | Close panel |

### Review UI

| Key | Action |
|-----|--------|
| `a` | Apply current file's changes |
| `x` | Reject current file's changes |
| `A` | Apply all pending changes |
| `X` | Reject all pending changes |
| `j/k` | Navigate files |
| `<CR>` | View diff |
| `q` | Close review UI |

## 🎯 Modes Explained

### Ask Mode 󰘥

Question and answer mode. Get explanations, understand code, ask anything. No file changes.

```
:CurvimAsk What does this function do?
```

### Plan Mode 󰙅

Planning mode. See what the AI would do before committing. Useful for complex refactoring.

```
:CurvimPlan Refactor this module to use dependency injection
```

### Agent Mode 󰚩

Full agent mode. The AI proposes concrete file edits shown in a review UI. Changes are **never** applied automatically.

```
:CurvimAgent Add unit tests for the UserService class
```

## ⚙️ Configuration

```lua
require("curvim").setup({
  -- CLI configuration
  cli = {
    command = "agent",           -- CLI command
    args = {},                   -- Additional arguments
    timeout = 120000,            -- Timeout in ms
    output_format = "stream-json", -- "stream-json" or "json"
  },
  
  -- UI configuration  
  ui = {
    layout = "split",            -- "split" or "float"
    split_width = 60,            -- Split panel width
    split_position = "right",    -- "right" or "left"
    float_width = 0.4,           -- Float width ratio
    float_height = 0.8,          -- Float height ratio
    border = "rounded",          -- Border style
    icons = {
      ask = "󰘥 ",
      plan = "󰙅 ",
      agent = "󰚩 ",
      thinking = "󰔟 ",
      error = " ",
      success = " ",
      pending = "󰦖 ",
    },
  },
  
  -- Keymap configuration
  keymaps = {
    toggle = "<leader>cc",       -- Toggle panel
    cycle_mode = "<S-Tab>",      -- Cycle modes
    send = "<CR>",               -- Send prompt
    cancel = "<C-c>",            -- Cancel request
    apply = "a",                 -- Apply change
    reject = "x",                -- Reject change
    apply_all = "A",             -- Apply all
    reject_all = "X",            -- Reject all
  },
  
  -- Model override (optional)
  model = nil,                   -- Uses CLI default
})
```

## 🔒 Safety

Curvim prioritizes safety:

- **No automatic file writes**: Agent mode always opens review UI
- **Per-file approval**: Accept or reject changes individually
- **Diff preview**: See exactly what will change before applying
- **Easy rollback**: Rejected changes are simply discarded
- **Async operation**: Never blocks your editor

## 🔧 API

```lua
local curvim = require("curvim")

-- Setup
curvim.setup({...})

-- Run modes
curvim.ask("How does this work?")
curvim.plan("Refactor to use async/await")
curvim.agent("Add error handling")

-- UI control
curvim.toggle()
curvim.open("agent")
curvim.close()

-- Request control
curvim.cancel()
curvim.clear_history()

-- Health check
local health = curvim.health()
```

## 🐛 Troubleshooting

### CLI not found

Make sure `agent` is on your PATH:

```bash
which agent
agent --version
```

Or configure the full path:

```lua
require("curvim").setup({
  cli = { command = "/path/to/agent" }
})
```

### Authentication errors

Sign in to Cursor IDE first, then try again.

### No streaming

Fall back to JSON mode:

```lua
require("curvim").setup({
  cli = { output_format = "json" }
})
```

## 📄 License

MIT License - see [LICENSE](LICENSE) for details.

## 🤝 Contributing

Contributions welcome! Please read the contributing guidelines first.

---

Made with 󰚩 for the Neovim community
