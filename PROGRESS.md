# Aide – Development Log

## Original prompt

Neovim plugin that brings Cursor Agent-style AI workflows into the editor. Backend-agnostic AI assistance without leaving the terminal. Safe by default with diff review for all edits.

---

## Current State (2026-02-17)

### Implemented

- **Core modes**: Ask, Plan, Agent, Debug — cycle with `<S-Tab>`
- **Backend**: Cursor CLI (`agent`) with stream-json parsing
- **UI**: Split or float layout, streaming output, thinking indicator, tool visibility
- **Review UI**: Per-file diff review with apply/reject (a, x, A, X)
- **Undo system**: Session-based undo; `:AideStop` reverts current task, `:AideUndoLast` reverts last completed
- **Project config**: `.aide`, `aide.json`, `.cursorrules` — instructions, context_files, model
- **File references**: `@file` expansion in prompts
- **MCP integration**: `@mcp:` references, `:AideMCP`, `:AideResources`
- **Slash commands**: `/explain`, `/fix`, `/test`, `/refactor`, `/docs`, `/optimize`, `/review`, `/help`
- **Quick actions**: `:AideFix`, `:AideAction` with built-in actions
- **Session continuity**: Persists across Neovim restarts
- **Telescope**: Sessions, actions, history, references pickers
- **Statusline**: lualine, heirline, airline, native
- **Notifications**: Desktop notifications on complete/error
- **Health check**: `:checkhealth aide`, `:AideHealth`
- **Inline**: Virtual text hints, action menu for selection

### TODO

- [ ] Additional backends (Claude Code, Aider, etc.)
- [ ] Improve tool result visibility (optional expanded view)
- [ ] Session export/import
- [ ] More slash commands as needed

### Validation

- `make test` — all tests pass
- `make lint` — luacheck passes
- `make format` — stylua applied
- `:checkhealth aide` — health check passes

---

## Key Implementation Decisions

1. **Backend abstraction**: `backends/interface.lua` defines protocol; backends self-register. Cursor is the primary implementation.
2. **Chunk-based streaming**: Backend parses CLI output into `AideChunk`; init.lua handles UI updates and review/undo.
3. **Project instructions hidden**: Sent to AI but not shown in chat panel; display_prompt preserves user text.
4. **Undo by session**: Each `run()` starts a session; all edits from that task grouped for revert.
5. **LuaCATS annotations**: Public functions use `---@param`, `---@return` for documentation and tooling.
6. **vim.uv fallback**: Use `vim.uv or vim.loop` for Neovim 0.9 compatibility.
