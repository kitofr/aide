---
title: Aide
project: aide
document: DESIGN-DOCUMENT.md
version: 0.1.0
status: active
last_updated: 2026-02-17
authors: Aide contributors
---

# Aide Design Specification

## Table of Contents

```
1. Purpose and Scope
2. Technical Foundation
3. Architecture
4. Modes and Flow
5. Key Components
6. Data and Configuration
7. Extension Points
```

## 1. Purpose and Scope

This document defines the target structure and behavior of Aide, a Neovim plugin that brings Cursor Agent-style AI workflows into the editor.

Primary scope:
- **Backend-agnostic** AI assistance via CLI (Cursor `agent` primary, extensible)
- **Four modes**: Ask (Q&A), Plan (planning only), Agent (edits with review), Debug (Q&A + diagnostics)
- **Safe by default**: Agent mode never applies changes automatically; all edits go through diff review UI
- **Session continuity**: Conversations persist across Neovim restarts
- **Project-aware**: Reads `.aide`, `aide.json`, or `.cursorrules` for custom instructions
- **MCP support**: Model Context Protocol integration for tools and resources

Out of scope (for now):
- Native model hosting, custom LLM backends beyond CLI wrappers
- Collaborative multi-user sessions
- Voice or non-text input

## 2. Technical Foundation

- **Runtime**: Neovim ≥ 0.9.0 (0.10+ recommended for `vim.uv`)
- **Language**: Lua 5.1 (Neovim LuaJIT)
- **Entry point**: `lua/aide/init.lua` via `require("aide").setup(opts)`
- **Plugin loader**: `plugin/aide.lua` registers commands and autoloads
- **CLI**: Cursor `agent` command; output format `stream-json` or `json`
- **Storage**: `vim.fn.stdpath("data")/aide/` for sessions, undo history

## 3. Architecture

```
┌─────────────────────────────────────────────────────────────────┐
│  User (commands, keymaps, Telescope)                            |
└────────────────────────────┬────────────────────────────────────┘
                             │
┌────────────────────────────▼────────────────────────────────────┐
│  init.lua (M.run, M.ask, M.plan, M.agent)                       │
│  - Context gathering (context.lua)                              │
│  - Project instructions (project.lua)                           │
│  - References expansion (references.lua)                        │
│  - MCP expansion (mcp.lua)                                      │
└────────────────────────────┬────────────────────────────────────┘
                             │
┌────────────────────────────▼────────────────────────────────────┐
│  backend.lua (orchestrator)                                     │
│  - Spawns CLI process                                           │
│  - Delegates to backend module (backends/cursor.lua)            │
│  - Parses stream-json output → AideChunk                        │
└────────────────────────────┬────────────────────────────────────┘
                             │
┌────────────────────────────▼────────────────────────────────────┐
│  UI (ui.lua) + Review (review.lua) + Undo (undo.lua)            │
│  - Chat panel, streaming text, tool visibility                  │
│  - Review UI for file edits (apply/reject)                      │
│  - Undo sessions for revert                                     │
└─────────────────────────────────────────────────────────────────┘
```

### Module Layout

| Module                   | Responsibility                                    |
|--------------------------|---------------------------------------------------|
| `init.lua`               | Setup, `run()`, mode entry points, keymaps        |
| `config.lua`             | User config with defaults                         |
| `backend.lua`            | Job spawning, chunk parsing, delegates to backend |
| `backends/interface.lua` | Backend protocol, registration                    |
| `backends/cursor.lua`    | Cursor CLI command building and parsing           |
| `context.lua`            | Gather file, selection, project root              |
| `project.lua`            | Load `.aide`, `aide.json`, `.cursorrules`         |
| `references.lua`         | Expand `@file` references in prompts              |
| `mcp.lua`                | Expand `@mcp:` references                         |
| `session.lua`            | Session ID per project, history                   |
| `ui.lua`                 | Chat panel, winbar, streaming, tool display       |
| `review.lua`             | Diff review UI, apply/reject                      |
| `undo.lua`               | Undo sessions, revert by task                     |
| `commands.lua`           | Neovim commands (`:AideAsk`, etc.)                |
| `actions.lua`            | Quick actions (explain, fix, refactor, etc.)      |
| `inline.lua`             | Inline hints, virtual text                        |
| `telescope.lua`          | Telescope extension                               |
| `notify.lua`             | Desktop notifications                             |
| `health.lua`             | Health check                                      |
| `storage.lua`            | Persistence helpers                               |

## 4. Modes and Flow

### Modes

| Mode  | Icon | Behavior                                                |
|-------|------|---------------------------------------------------------|
| Ask   | 󰘥    | Q&A only; no file edits                                 |
| Plan  | 󰙅    | Planning; opens plan editor with output; no edits       |
| Agent | 󰚩    | Proposes edits; opens review UI; user applies/rejects   |
| Debug |      | Like Ask; auto-includes diagnostics, file path, project |

### Request Flow

1. User invokes mode (command, keymap, slash command)
2. `init.run(mode, prompt)`:
   - Check CLI availability
   - Cancel any running job
   - Gather context (file, selection, project root)
   - Expand `@file` and `@mcp:` references
   - Prepend project instructions (hidden from display)
   - Prepend debug context if Debug mode
   - Get/create session ID
   - Open UI, set busy, start undo session
   - Call `backend.run(request, callbacks)`
3. Backend spawns CLI, streams output, parses chunks
4. On chunk: update UI (text, thinking, tool_call, file_edit, error)
5. On complete: add to history, notify, open plan editor or review UI
6. On error: show error, notify, end undo session

### Chunk Types

- `text` — streaming assistant output
- `thinking` — extended thinking (styled separately)
- `tool_call` — AI invoked a tool (shown inline)
- `tool_result` — tool output (usually not shown)
- `file_edit` — proposed file change (path, diff)
- `error` — error message
- `session` — session ID for continuity
- `done` — completion marker

## 5. Key Components

### Backend Interface

Backends implement: `check()`, `get_version()`, `build_command()`, `parse_line()`. They self-register via `require("aide.backends.cursor")`.

### Review UI

When Agent mode produces `file_edits`, `review.open(edits)` shows a buffer with per-file diffs. Keys: `a` apply, `x` reject, `A`/`X` all.

### Undo System

Each `run()` starts an undo session. All file edits from that task are grouped. `:AideStop` reverts the current session; `:AideUndoLast` reverts the last completed session.

### Project Configuration

- `.aide` (plain text or JSON)
- `aide.json` (JSON)
- `.cursorrules` (Cursor-compatible)

Fields: `instructions`, `context_files`, `model`.

## 6. Data and Configuration

### Config (`config.lua`)

- `backend` — backend name (default `cursor`)
- `cli` — command, timeout, output_format, auto_approve_mcp, force_tools
- `ui` — layout, split_width, border, icons
- `keymaps` — toggle, cycle_mode, send, cancel, apply, reject
- `notifications` — enabled, on_complete, on_error, sound
- `model` — optional model override

### Storage Paths

- Sessions: `$XDG_DATA_HOME/nvim/aide/sessions/`
- Undo: `$XDG_DATA_HOME/nvim/aide/undo/`

## 7. Extension Points

- **Backends**: Implement `AideBackendModule`, call `interface.register(name, backend)`
- **Actions**: Add entries to `actions.lua` for quick actions
- **Slash commands**: Parsed in `commands.lua`; map to modes and actions
- **Statusline**: `aide.statusline` for lualine, heirline, airline
