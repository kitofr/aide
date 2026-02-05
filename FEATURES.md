# Curvim Features

A comprehensive overview of all features available in Curvim.

---

## Core Modes

Cycle through modes with `<S-Tab>` in the chat panel: **Agent → Plan → Ask → Debug**

### Agent Mode (󰚩) — Default
Full agent mode where AI proposes concrete file edits. Changes are **never** applied automatically — they go through a review UI first.

```vim
:CurvimAgent Add unit tests for the UserService class
```

### Plan Mode (󰙅)
See what the AI would do before committing. Great for complex refactoring planning.

```vim
:CurvimPlan Refactor this module to use async/await
```

### Ask Mode (󰘥)
Question and answer mode for getting explanations without modifying any files.

```vim
:CurvimAsk What does this function do?
```

### Debug Mode ()
Like Ask mode, but automatically includes debugging context such as:
- Current file diagnostics (errors, warnings)
- File path and filetype
- Project root

Great for troubleshooting issues with full context.

---

## Slash Commands

Type these in the chat panel for quick actions:

| Command     | Description                         | Mode  |
|-------------|-------------------------------------|-------|
| `/explain`  | Explain the selected code in detail | Ask   |
| `/fix`      | Find and fix bugs in the code       | Agent |
| `/test`     | Generate comprehensive unit tests   | Agent |
| `/refactor` | Refactor for better quality         | Agent |
| `/docs`     | Add documentation comments          | Agent |
| `/optimize` | Optimize for performance            | Agent |
| `/simplify` | Simplify complex code               | Agent |
| `/review`   | Code review as a senior engineer    | Ask   |
| `/types`    | Add type annotations                | Agent |
| `/help`     | Show all available commands         | —     |

**Usage:** `/command [additional instructions]`

**Example:** `/fix make it handle null values gracefully`

---

## Quick Actions

### Fix Error Under Cursor

Instantly fix the diagnostic error at your cursor position:

```vim
:CurvimFix
```

Recommended keybinding:
```lua
vim.keymap.set("n", "<leader>cf", "<cmd>CurvimFix<cr>")
```

### Action Picker

Browse all available quick actions:

```vim
:CurvimAction
```

Built-in actions include:
- **Explain** — Get detailed explanation
- **Refactor** — Improve code quality
- **Add Tests** — Generate unit tests
- **Document** — Add documentation
- **Fix Bugs** — Find and fix issues
- **Optimize** — Improve performance
- **Add Types** — Add type annotations
- **Simplify** — Reduce complexity
- **Code Review** — Get review feedback
- **Security Audit** — Check for vulnerabilities

---

## File References

Reference files directly in your prompts using `@`:

```
@src/utils.ts refactor to use async/await
@components/ explain the component structure
@**/*.test.ts show me the testing patterns used
```

Supports:
- Single files: `@path/to/file.lua`
- Directories: `@src/components/`
- Glob patterns: `@**/*.ts`

---

## Multi-File Context

Add multiple files to the context for complex tasks:

```vim
:CurvimContext add src/api.ts
:CurvimContext add src/types.ts
:CurvimContext show          " View current context
:CurvimContext buffers       " Add all open buffers
:CurvimContext clear         " Clear context
```

---

## Review UI

When Agent mode proposes changes, a review UI opens automatically.

### Keybindings

| Key | Action |
|-----|--------|
| `a` | Apply current file's changes |
| `x` | Reject current file's changes |
| `A` | Apply all pending changes |
| `X` | Reject all pending changes |
| `j/k` | Navigate between files |
| `<CR>` | View diff for current file |
| `q` | Close review UI |

### Safety Features

- Changes are **never** applied automatically
- Per-file approval/rejection
- Side-by-side diff preview
- Easy rollback with undo

---

## Undo System

### Undo Last Change

Instantly revert the most recent AI change:

```vim
:CurvimUndoLast
```

### Undo Picker

Browse and select from undo history:

```vim
:CurvimUndo
```

The undo stack **persists across Neovim restarts**.

---

## Project Configuration

Create project-specific instructions that are included in every prompt.

### Supported Files

- `.curvim` — Plain text or JSON
- `curvim.json` — JSON format
- `.cursorrules` — Cursor compatibility

### JSON Format

```json
{
  "instructions": "This is a TypeScript React project. Use functional components and hooks. Follow the existing patterns in the codebase.",
  "model": "claude-3-5-sonnet",
  "context_files": ["README.md", "tsconfig.json"]
}
```

### Plain Text Format

```
# .curvim
You are working on a Neovim plugin written in Lua.
Follow Neovim API conventions and use LuaCATS annotations.
```

### Commands

```vim
:CurvimInitProject         " Create a new project config
:CurvimInitProject text    " Create plain text format
:CurvimProject             " View current project config
```

---

## Session & Conversation Management

### Conversation Continuity

- Sessions persist across Neovim restarts
- Message count shown in winbar
- Resume conversations in the same project

### Commands

```vim
:CurvimClear               " Clear conversation history
:CurvimDebug               " Debug session state
```

---

## MCP (Model Context Protocol) Integration

Use MCP servers configured in Cursor:

```vim
:CurvimMCP                 " List configured servers
:CurvimMCP!                " Open Telescope picker
:CurvimResources           " Browse MCP resources
```

Reference in prompts:
```
@mcp:context7 find React documentation for hooks
```

---

## UI Features

### Chat Panel

- Right-side split (default) or floating window
- Mode indicator with icons
- Spinner animation while thinking
- Context indicator (selection, file)
- Conversation count
- Streaming output

### Winbar Information

The winbar shows:
- Current mode (Ask/Plan/Agent)
- Working indicator with spinner
- Selection context (X lines selected)
- Current model
- Message count

### Panel Keybindings

| Key | Action |
|-----|--------|
| `<S-Tab>` | Cycle modes |
| `<CR>` | Send prompt |
| `<C-c>` | Cancel request |
| `q` | Close panel |
| `t` | Toggle tool details |
| `m` | Change model |
| `gc` | Continue interrupted task |

### Tool Visibility

When the AI uses tools (reading files, searching, running commands), you see a collapsible summary with category icons:

**Collapsed view:**
```
🔧 Tools (5) 📖×2 ✏️×2 🔍  [t to expand]
```

**Category Icons:**
| Icon | Category |
|------|----------|
| 📖 | Reading files |
| ✏️ | Writing/editing files |
| 🔍 | Searching |
| 💻 | Shell commands |
| 📊 | Git operations |
| 🔗 | LSP operations |
| 🌐 | Web/HTTP requests |
| 🔌 | MCP tools |

**Expanded view (press `t`):**
```
🔧 Tools (5) [t to collapse]
┌─────────────────────────────────────────────────
├ 📖 Reading file: src/utils.ts
│   └─ Read
├ ✏️ Editing file: src/api.ts
│   └─ StrReplace
│      ├─ Replacing: "const foo = bar"
│      └─ With: "const foo = await bar"
├ 🔍 Searching: handleError
│   └─ Grep
│      └─ In: src/
└ 💻 Running command: npm test
    └─ Shell
       └─ In: /project
└─────────────────────────────────────────────────
```

The expanded view shows:
- **Action**: What the tool is doing (human-readable)
- **Target**: The file, pattern, or command
- **Tool name**: The actual function called
- **Details**: Additional context (line ranges, replacements, directories)

The tool count is also shown in the winbar.

---

## Telescope Integration

If Telescope is installed:

```vim
:Telescope curvim sessions    " Browse saved sessions
:Telescope curvim actions     " Browse quick actions
:Telescope curvim history     " Browse conversation history
:Telescope curvim references  " Pick file to reference
```

Or use the extension:
```lua
require("telescope").load_extension("curvim")
```

---

## Statusline Integration

Add Curvim status to your statusline:

### Lualine

```lua
require("lualine").setup({
  sections = {
    lualine_x = {
      require("curvim.statusline").lualine(),
    },
  },
})
```

### Heirline

```lua
local curvim_component = require("curvim.statusline").heirline()
```

### Manual

```lua
local statusline = require("curvim.statusline")
statusline.mode()              -- "󰚩 Agent"
statusline.status()            -- "󰔟" (thinking) or ""
statusline.session()           -- "󰆓 abc123"
statusline.is_active()         -- true/false
```

---

## Inline Actions

Virtual text hints and inline code actions:

```vim
:CurvimAction               " Show action menu for selection
```

When diagnostics are present, inline hints can show "Fix with AI" suggestions.

---

## Health Check

Verify your installation:

```vim
:checkhealth curvim
:CurvimHealth               " Quick status
```

Checks:
- Neovim version
- CLI availability
- Authentication status
- Configuration validity
- Storage accessibility

---

## Configuration Options

```lua
require("curvim").setup({
  -- Debug mode
  debug = false,
  
  -- Backend
  backend = "cursor",
  
  -- CLI settings
  cli = {
    command = "agent",
    timeout = 300000,              -- 5 minutes
    output_format = "stream-json",
    auto_approve_mcp = true,
    force_tools = true,
  },
  
  -- UI settings
  ui = {
    layout = "split",              -- "split" or "float"
    split_width = 60,
    split_position = "right",
    border = "rounded",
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
  
  -- Keymaps
  keymaps = {
    toggle = "<leader>cc",
    cycle_mode = "<S-Tab>",
    send = "<CR>",
    cancel = "<C-c>",
    apply = "a",
    reject = "x",
    apply_all = "A",
    reject_all = "X",
  },
  
  -- Model override
  model = nil,
})
```

---

## All Commands Reference

| Command | Description |
|---------|-------------|
| `:CurvimToggle` | Toggle chat panel |
| `:CurvimAsk [prompt]` | Ask a question |
| `:CurvimPlan [prompt]` | Plan changes |
| `:CurvimAgent [prompt]` | Agent mode with review |
| `:CurvimFix` | Fix error under cursor |
| `:CurvimAction [name]` | Run a quick action |
| `:CurvimUndo` | Browse undo history |
| `:CurvimUndoLast` | Undo last AI change |
| `:CurvimClear` | Clear conversation |
| `:CurvimCancel` | Cancel running request |
| `:CurvimContext [cmd]` | Manage file context |
| `:CurvimProject` | Show project config |
| `:CurvimInitProject` | Create project config |
| `:CurvimMCP` | List MCP servers |
| `:CurvimResources` | Browse MCP resources |
| `:CurvimSessions` | Browse sessions (Telescope) |
| `:CurvimHistory` | Browse history (Telescope) |
| `:CurvimReferences` | Pick file reference (Telescope) |
| `:CurvimActions` | Browse actions (Telescope) |
| `:CurvimHealth` | Health check |
| `:CurvimDebug` | Debug session state |
| `:CurvimReview` | Open review UI |

---

## API

```lua
local curvim = require("curvim")

-- Run modes
curvim.ask("How does this work?")
curvim.plan("Refactor to use async")
curvim.agent("Add error handling")
curvim.run("agent", "Custom prompt")

-- UI control
curvim.toggle()
curvim.open("agent")
curvim.close()

-- Request control
curvim.cancel()
curvim.clear_history()

-- Info
curvim.health()
curvim.session_info()
curvim.list_backends()
```
