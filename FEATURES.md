# Aide Features

A comprehensive overview of all features available in Aide.

---

## Core Modes

Cycle through modes with `<S-Tab>` in the chat panel: **Agent → Plan → Ask → Debug**

### Agent Mode (󰚩) — Default
Full agent mode where AI proposes concrete file edits. Changes are **never** applied automatically — they go through a review UI first.

```vim
:AideAgent Add unit tests for the UserService class
```

### Plan Mode (󰙅)
See what the AI would do before committing. Great for complex refactoring planning.

```vim
:AidePlan Refactor this module to use async/await
```

### Ask Mode (󰘥)
Question and answer mode for getting explanations without modifying any files.

```vim
:AideAsk What does this function do?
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
:AideFix
```

Recommended keybinding:
```lua
vim.keymap.set("n", "<leader>cf", "<cmd>AideFix<cr>")
```

### Action Picker

Browse all available quick actions:

```vim
:AideAction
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
:AideContext add src/api.ts
:AideContext add src/types.ts
:AideContext show          " View current context
:AideContext buffers       " Add all open buffers
:AideContext clear         " Clear context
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
:AideUndoLast
```

### Undo Picker

Browse and select from undo history:

```vim
:AideUndo
```

The undo stack **persists across Neovim restarts**.

---

## Project Configuration

Create project-specific instructions that are included in every prompt.

### Supported Files

- `.aide` — Plain text or JSON
- `aide.json` — JSON format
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
# .aide
You are working on a Neovim plugin written in Lua.
Follow Neovim API conventions and use LuaCATS annotations.
```

### Commands

```vim
:AideInitProject         " Create a new project config
:AideInitProject text    " Create plain text format
:AideProject             " View current project config
```

---

## Session & Conversation Management

### Conversation Continuity

- Sessions persist across Neovim restarts
- Message count shown in winbar
- Resume conversations in the same project

### Commands

```vim
:AideClear               " Clear conversation history
:AideDebug               " Debug session state
```

---

## MCP (Model Context Protocol) Integration

Use MCP servers configured in Cursor:

```vim
:AideMCP                 " List configured servers
:AideMCP!                " Open Telescope picker
:AideResources           " Browse MCP resources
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
:Telescope aide sessions    " Browse saved sessions
:Telescope aide actions     " Browse quick actions
:Telescope aide history     " Browse conversation history
:Telescope aide references  " Pick file to reference
```

Or use the extension:
```lua
require("telescope").load_extension("aide")
```

---

## Statusline Integration

Add Aide status to your statusline:

### Lualine

```lua
require("lualine").setup({
  sections = {
    lualine_x = {
      require("aide.statusline").lualine(),
    },
  },
})
```

### Heirline

```lua
local aide_component = require("aide.statusline").heirline()
```

### Manual

```lua
local statusline = require("aide.statusline")
statusline.mode()              -- "󰚩 Agent"
statusline.status()            -- "󰔟" (thinking) or ""
statusline.session()           -- "󰆓 abc123"
statusline.is_active()         -- true/false
```

---

## Inline Actions

Virtual text hints and inline code actions:

```vim
:AideAction               " Show action menu for selection
```

When diagnostics are present, inline hints can show "Fix with AI" suggestions.

---

## Health Check

Verify your installation:

```vim
:checkhealth aide
:AideHealth               " Quick status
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
require("aide").setup({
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
| `:AideToggle` | Toggle chat panel |
| `:AideAsk [prompt]` | Ask a question |
| `:AidePlan [prompt]` | Plan changes |
| `:AideAgent [prompt]` | Agent mode with review |
| `:AideFix` | Fix error under cursor |
| `:AideAction [name]` | Run a quick action |
| `:AideUndo` | Browse undo history |
| `:AideUndoLast` | Undo last AI change |
| `:AideClear` | Clear conversation |
| `:AideCancel` | Cancel running request |
| `:AideContext [cmd]` | Manage file context |
| `:AideProject` | Show project config |
| `:AideInitProject` | Create project config |
| `:AideMCP` | List MCP servers |
| `:AideResources` | Browse MCP resources |
| `:AideSessions` | Browse sessions (Telescope) |
| `:AideHistory` | Browse history (Telescope) |
| `:AideReferences` | Pick file reference (Telescope) |
| `:AideActions` | Browse actions (Telescope) |
| `:AideHealth` | Health check |
| `:AideDebug` | Debug session state |
| `:AideReview` | Open review UI |

---

## API

```lua
local aide = require("aide")

-- Run modes
aide.ask("How does this work?")
aide.plan("Refactor to use async")
aide.agent("Add error handling")
aide.run("agent", "Custom prompt")

-- UI control
aide.toggle()
aide.open("agent")
aide.close()

-- Request control
aide.cancel()
aide.clear_history()

-- Info
aide.health()
aide.session_info()
aide.list_backends()
```
