# Aide – Development Log

## Original prompt

Neovim plugin that brings Cursor Agent-style AI workflows into the editor. Backend-agnostic AI assistance without leaving the terminal. Safe by default with diff review for all edits.

---

## Current State (2026-02-05)

### Implemented

- **Core modes**: Ask, Plan, Agent, Debug — cycle with `<S-Tab>`
- **Backend**: Cursor CLI (`agent`) with stream-json parsing
- **UI**: Split or float layout, streaming output, thinking indicator, tool visibility
- **Review UI**: Per-file diff review with apply/reject (a, x, A, X)
- **Undo system**: Session-based undo; `:AideStop` reverts current task, `:AideUndoLast` reverts last completed
- **Project config**: `.aide`, `aide.json`, `.cursorrules` — instructions, context_files, model
- **File references**: `@file` expansion in prompts
- **MCP integration**: `@mcp:` references, `:AideMCP`, `:AideResources`
- **Slash commands**: `/explain`, `/fix`, `/test`, `/refactor`, `/docs`, `/optimize`, `/review`, `/simplify`, `/types`, `/compact`, `/commit`, `/continue`, `/context`, `/clear`, `/help`
- **Quick actions**: `:AideFix`, `:AideAction` with built-in actions
- **Session continuity**: Persists across Neovim restarts
- **Telescope**: Sessions, actions, history, references pickers
- **Statusline**: lualine, heirline, airline, native
- **Notifications**: Desktop notifications on complete/error
- **Health check**: `:checkhealth aide`, `:AideHealth`
- **Inline**: Virtual text hints, action menu for selection

### Phase 1 — Quick Wins (completed 2026-02-17)

- [x] **Configurable input height** — `ui.input_height` config option (default 3), used in both split and float layouts
- [x] **`/compact` command** — compresses conversation history into a summary to save tokens
- [x] **`/commit` command** — generates conventional commit message from `git diff --staged` (or unstaged)
- [x] **Prompt logging** — when `prompt_log` or `debug` is enabled, logs prompt+response to `stdpath("cache")/aide/prompts/`

### Sticky Aide windows (completed 2026-02-05)

- [x] **Aide panel stays pinned** — `lock_aide_window()` sets `winfixwidth` + `winfixbuf` (0.10+) on both panel and input windows so Neovim never reuses them for other buffers
- [x] **Buffers open in main editor** — `focus_main_editor()` ensures plan buffers, exports, and other splits always open to the left of the Aide panel, not inside it

### Phase 2 — Enhanced Context (completed 2026-02-05)

- [x] **@mentions system** (`lua/aide/mentions.lua`) — `@diagnostics`, `@buffers`, `@quickfix`, `@git`, `@selection` expand into structured context blocks. Integrated into omnifunc completion and the prompt-building pipeline in `init.lua`. Custom mentions can be registered via `mentions.register()`. 16 tests.
- [x] **File picker for @ references** — "Browse project files…" entry in the omnifunc completion menu. On selection, opens Telescope (if available) or falls back to `vim.ui.select` with `git ls-files`. Inserts the chosen path into the input buffer.
- [x] **Repo map** (`lua/aide/repo_map.lua`) — Treesitter-based extraction of top-level definitions (functions, classes, structs) from project files. Supports Lua, Python, JavaScript/TypeScript, Go, Rust, Ruby. Cached per project root with 2-minute TTL. Truncated to 3000 chars max. Automatically prepended to prompts. 8 tests.

### New slash commands (2026-02-05)

- [x] **`/continue`** — resumes an interrupted AI response; sends last ~60 lines as context with instruction to pick up where it left off
- [x] **`/context`** — shows what context the AI will receive (repo map, mentions, project instructions)
- [x] **`/clear`** — clears conversation history and shows welcome screen (equivalent to `:AideClear`)

### TODO

- [ ] Phase 3: Direct API providers (OpenAI, Claude, Ollama)
- [ ] Phase 4: Token awareness and context budget
- [ ] Phase 5: Inline conflict markers
- [ ] Phase 6: Zen mode
- [ ] Additional backends (Claude Code, Aider, etc.)
- [ ] Improve tool result visibility (optional expanded view)
- [ ] Session export/import

---

## Competitive Analysis: avante.nvim (2026-02-05)

Reviewed [yetone/avante.nvim](https://github.com/yetone/avante.nvim) (17k+ stars) to identify features aide.nvim could adopt. Below are gaps ranked by impact.

### High Impact — Features aide.nvim should add

| # | Feature | What avante does | Aide gap | Effort |
|---|---------|-----------------|----------|--------|
| 1 | **Direct API providers** | Native HTTP to Claude, OpenAI, Gemini, Copilot, Ollama, Azure, Bedrock, Cohere — no CLI dependency | Aide requires Cursor CLI (`agent`). Users without Cursor can't use it at all. | Large |
| 2 | **@mentions system** | `@codebase`, `@diagnostics`, `@file`, `@buffers`, `@quickfix` — structured context injection via completion menu | Aide has `##`/`@@` for files only. No `@diagnostics`, `@buffers`, `@quickfix`, `@codebase`. | Medium |
| 3 | **Repo map / codebase indexing** | Treesitter-based definition extraction per file, cached and auto-updated via `fs_event` watcher. Sends project structure to AI as context. | Aide sends no structural context about the project beyond manually referenced files. | Medium |
| 4 | **Inline suggestions (ghost text)** | Copilot-style ghost text completions: auto-suggest as you type, accept with Tab, cycle with Alt+arrows. | Aide has inline virtual text for actions, but no predictive ghost-text completions. | Large |
| 5 | **Token counting** | Rust-based tokenizer (HuggingFace), shows token count in UI, helps users stay within context limits. | No token awareness. Users have no idea how much context they're sending. | Medium |
| 6 | **Prompt logging / replay** | Logs every prompt+response to disk with timestamps. Keybindings to browse prev/next logged prompts. | No prompt logging. Debugging AI behavior requires re-running. | Small |

### Medium Impact — Polish and UX improvements

| # | Feature | What avante does | Aide gap | Effort |
|---|---------|-----------------|----------|--------|
| 7 | **`/compact` command** | Compresses conversation history to save tokens while retaining key context. | No history compaction — conversations grow unbounded. | Small |
| 8 | **`/commit` command** | Auto-generates a git commit message from staged changes. | Missing. Easy win since we already have project context. | Small |
| 9 | **Conflict-style diffs** | Uses git-merge-style conflict markers (`<<<<<<<` / `=======` / `>>>>>>>`) for inline edits with jump keymaps (`]x`, `[x`). | Aide uses a separate review UI. Inline conflict markers would be faster for small edits. | Medium |
| 10 | **Configurable input height** | Input window height is configurable (`windows.input.height`). | Aide hardcodes input height to 3 lines. | Tiny |
| 11 | **File selector with picker** | `@` in input opens a picker (Telescope/fzf/mini.pick) to add files to context. | `@@` works but no picker integration — must type the path. | Small |
| 12 | **Zen mode** | Full-terminal AI chat mode (like claude code / codex CLI). | No equivalent. | Medium |

### Lower Priority — Nice to have

| # | Feature | What avante does | Aide gap |
|---|---------|-----------------|----------|
| 13 | **Dual-boost mode** | Sends prompt to two providers, combines outputs. | Exotic; low demand. |
| 14 | **Image/clipboard paste** | Supports pasting images into prompts via img-clip.nvim. | Out of scope for CLI-based backend. |
| 15 | **render-markdown.nvim integration** | Uses custom filetype `Avante` with markdown rendering. | Aide uses `markdown` filetype already, could add render-markdown support. |
| 16 | **Custom shortcuts (#triggers)** | `#refactor`, `#test` expand to prompt templates via completion. | Aide has slash commands which serve the same purpose. |

### What Aide does better than Avante

- **Simpler setup**: No Rust build step, no binary dependencies, no API keys to configure. Just `require("aide").setup()` + Cursor CLI.
- **Plan → Build workflow**: `/review` produces an editable plan buffer that you can curate and execute. Avante has no equivalent.
- **Session-based undo**: Every AI task is an undo session. `:AideStop` reverts the entire task. Avante has per-edit undo but no session grouping.
- **Desktop notifications**: Notifies on task completion when Neovim is in the background.
- **Lightweight**: Pure Lua, no plenary/nui.nvim dependencies required at runtime.

### Recommended priorities for aide.nvim

1. ~~**@mentions for context** (#2)~~ ✅ Done (Phase 2)
2. ~~**Repo map** (#3)~~ ✅ Done (Phase 2)
3. ~~**`/compact` and `/commit`** (#7, #8)~~ ✅ Done (Phase 1)
4. ~~**Configurable input height** (#10)~~ ✅ Done (Phase 1)
5. ~~**Prompt logging** (#6)~~ ✅ Done (Phase 1)
6. **Direct API providers** (#1) — Next up. Biggest barrier to adoption.
7. **Token counting** (#5) — Even a rough character-based estimate helps users.

### Validation

- `make test` — 145 tests pass (7 test files)
- `make lint` — luacheck 0 warnings / 0 errors across 26 files
- `make format` — stylua applied
- `:checkhealth aide` — health check passes

### Next Steps

See `PLAN.md` for the full implementation plan.
Next up: **Phase 3** (Direct API providers — OpenAI, Claude, Ollama) or **Phase 4** (Token awareness).

---

## Key Implementation Decisions

1. **Backend abstraction**: `backends/interface.lua` defines protocol; backends self-register. Cursor is the primary implementation.
2. **Chunk-based streaming**: Backend parses CLI output into `AideChunk`; init.lua handles UI updates and review/undo.
3. **Project instructions hidden**: Sent to AI but not shown in chat panel; display_prompt preserves user text.
4. **Undo by session**: Each `run()` starts a session; all edits from that task grouped for revert.
5. **LuaCATS annotations**: Public functions use `---@param`, `---@return` for documentation and tooling.
6. **vim.uv fallback**: Use `vim.uv or vim.loop` for Neovim 0.9 compatibility.
