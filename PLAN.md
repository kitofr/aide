# Aide Improvement Plan

Based on the competitive analysis of [avante.nvim](https://github.com/yetone/avante.nvim), here is a phased implementation plan. Each phase is independently shippable.

---

## Phase 1: Quick wins (1–2 days) ✅ COMPLETED

Small, high-value changes that require minimal refactoring.

### 1.1 Configurable input height

**Problem:** Input window is hardcoded to 3 lines. Users writing longer prompts are cramped.

**Change:** Add `ui.input_height` to `AideUiConfig` (default `3`). Use it in `ui.lua` where the input window is created (`open_split`, `open_float`).

**Files:**
- `lua/aide/config.lua` — add `input_height` field to `AideUiConfig` and `M.defaults.ui`
- `lua/aide/ui.lua` — replace hardcoded height with `cfg.ui.input_height`

**Tests:** Update `config_spec.lua` to verify new default.

---

### 1.2 `/compact` command — compress conversation history

**Problem:** Conversations grow unbounded, wasting tokens on old context.

**Change:** Add `/compact` slash command. When invoked, it sends the full conversation history to the AI with a system prompt asking it to produce a summary, then replaces the history with a single `[compacted]` entry.

**Files:**
- `lua/aide/commands.lua` — add `compact` entry to `M.commands`
- `lua/aide/session.lua` — add `M.compact(project_root)` that replaces history with a summary entry
- `lua/aide/init.lua` — handle `/compact` in the run flow (or do it inline before `run()`)

**Tests:** Add `compact` to `commands_spec.lua`.

---

### 1.3 `/commit` command — generate git commit message

**Problem:** Users manually write commit messages after AI edits.

**Change:** Add `/commit` slash command that runs `git diff --staged` (or `git diff` if nothing staged), sends the diff to the AI in Ask mode, and asks for a conventional commit message.

**Files:**
- `lua/aide/commands.lua` — add `commit` entry
- No special mode handling needed; it's an Ask with a constructed prompt

**Tests:** Add `commit` to `commands_spec.lua`.

---

### 1.4 Prompt logging

**Problem:** No way to debug what was actually sent to the AI.

**Change:** When `config.debug` is true, log each prompt+response to `vim.fn.stdpath("cache") .. "/aide/prompts/"` with timestamps.

**Files:**
- `lua/aide/init.lua` — after building the final prompt, write to log file if debug is on
- `lua/aide/config.lua` — (optional) add `prompt_log` config boolean, defaults to `false`

---

## Phase 2: Enhanced context (3–5 days) ✅ COMPLETED

Improve what context the AI receives — the single biggest lever for output quality.

### 2.1 @mentions system

**Problem:** Users can only reference files with `@@`. No way to inject diagnostics, open buffers, or quickfix items.

**Change:** Extend the completion/reference system with new `@` triggers:

| Mention | What it injects |
|---------|----------------|
| `@diagnostics` | `vim.diagnostic.get()` for current buffer, formatted as `[line:severity] message` |
| `@buffers` | List of open buffer paths + first 20 lines of each |
| `@quickfix` | Current quickfix list entries |
| `@selection` | Current visual selection (already partially supported) |
| `@git` | Output of `git diff` (unstaged changes) |

**Files:**
- `lua/aide/mentions.lua` (new) — `M.expand(mention_name, context) → string`
- `lua/aide/ui.lua` — add `@diagnostics`, etc. to completion candidates alongside `@@`
- `lua/aide/init.lua` — call `mentions.expand()` in the prompt-building pipeline

**Tests:** `tests/mentions_spec.lua` (new) — test each mention type returns expected format.

---

### 2.2 File picker for @ references

**Problem:** Users must type file paths manually with `@@`. Easy to mistype.

**Change:** When user types `@` and triggers completion, add a `Browse files...` entry that opens a Telescope/`vim.ui.select` picker. Selected file path is inserted into the input buffer.

**Files:**
- `lua/aide/ui.lua` — handle special completion item that triggers picker
- `lua/aide/references.lua` — (reuse existing) expand the picked file

---

### 2.3 Repo map — project structure context

**Problem:** The AI has no awareness of the project's structure beyond explicitly referenced files.

**Change:** On first request per session, scan the project for files, extract function/class names using Treesitter (where available), and cache the result. Include a condensed repo map in the prompt (e.g., `file.lua: M.setup(), M.run(), M.cancel()`).

**Implementation:**
1. Walk the project tree (respecting `.gitignore`)
2. For each file, run Treesitter queries for top-level definitions
3. Cache result in memory; invalidate on `BufWritePost`
4. Prepend repo map to prompts (truncate to ~2000 chars max)

**Files:**
- `lua/aide/repo_map.lua` (new) — scanning, Treesitter extraction, caching
- `lua/aide/init.lua` — insert repo map into prompt before project instructions

**Tests:** `tests/repo_map_spec.lua` (new) — test scanning, caching, format output.

---

## Phase 3: Direct API providers (1–2 weeks)

The highest-impact change. Removes the Cursor CLI dependency entirely.

### 3.1 Provider abstraction layer

**Problem:** The current backend interface (`backends/interface.lua`) is built around CLI spawning. Direct HTTP providers don't fit this model.

**Change:** Introduce a `providers/` module parallel to `backends/`. A provider handles HTTP communication directly via `vim.system` + `curl` or `plenary.curl` (optional dep).

```
┌────────────────────────────────────────────┐
│  init.lua  M.run()                         │
└──────────────────┬─────────────────────────┘
                   │
        ┌──────────▼──────────┐
        │  backend.lua        │
        │  (orchestrator)     │
        └──────────┬──────────┘
                   │
     ┌─────────────┼─────────────┐
     ▼             ▼             ▼
 CLI Backend    HTTP Provider   HTTP Provider
 (cursor.lua)  (openai.lua)   (claude.lua)
```

**Key design decisions:**
- Providers implement `M.check()`, `M.stream(request, callbacks)`, `M.cancel()`
- `stream()` spawns a `curl` process or uses `vim.system` to POST to the API
- Response is parsed SSE-style line by line, converted to `AideChunk`
- The `backend.lua` orchestrator detects whether the configured backend is a CLI backend or an HTTP provider and dispatches accordingly

**Files:**
- `lua/aide/providers/init.lua` (new) — provider registry, similar to `backends/interface.lua`
- `lua/aide/providers/openai.lua` (new) — OpenAI-compatible API (works with OpenAI, local models, etc.)
- `lua/aide/providers/claude.lua` (new) — Anthropic Messages API
- `lua/aide/providers/ollama.lua` (new) — Ollama local API
- `lua/aide/config.lua` — add `provider` config section with `name`, `endpoint`, `model`, `api_key_env`
- `lua/aide/backend.lua` — add provider dispatch path alongside CLI path

**Config example:**
```lua
require("aide").setup({
  backend = "openai",  -- or "claude", "ollama", "cursor"
  providers = {
    openai = {
      endpoint = "https://api.openai.com/v1",
      model = "gpt-4o",
      api_key_env = "OPENAI_API_KEY",
    },
    claude = {
      endpoint = "https://api.anthropic.com",
      model = "claude-sonnet-4-20250514",
      api_key_env = "ANTHROPIC_API_KEY",
    },
    ollama = {
      endpoint = "http://localhost:11434",
      model = "llama3",
    },
  },
})
```

### 3.2 System prompt construction

**Problem:** The Cursor CLI handles system prompts internally. Direct providers need us to construct the system prompt.

**Change:** Build a system prompt module that constructs the appropriate system message depending on mode:
- **Ask**: "You are a helpful coding assistant..."
- **Plan**: "You are a senior engineer creating an implementation plan..."
- **Agent**: "You are a coding agent. You have access to tools: edit_file, create_file, read_file, bash..."

**Files:**
- `lua/aide/prompts.lua` (new) — system prompt templates per mode
- `lua/aide/providers/*.lua` — each provider formats messages appropriately

### 3.3 Tool use for Agent mode (providers)

**Problem:** With direct API providers, we need to handle tool definitions and tool-use protocol ourselves.

**Change:** Define tool schemas (edit_file, create_file, read_file, bash) and handle the tool-use loop:
1. Send prompt + tools to provider
2. If response contains tool_use, execute the tool locally
3. Send tool_result back to provider
4. Repeat until provider sends a text response (no more tool calls)

**Files:**
- `lua/aide/tools.lua` (new) — tool definitions, execution, result formatting
- `lua/aide/providers/init.lua` — tool-use loop logic

---

## Phase 4: Token awareness (2–3 days)

### 4.1 Character-based token estimation

**Problem:** Users have no idea how much context they're sending.

**Change:** Estimate tokens as `ceil(#chars * 0.3)` (rough but useful). Show in statusline when a request is active.

**Files:**
- `lua/aide/tokens.lua` (new) — `M.estimate(text) → number`, `M.format(count) → string` (e.g., "~1.2k tokens")
- `lua/aide/ui.lua` — show token estimate in statusline when composing a prompt
- `lua/aide/init.lua` — log token estimate when sending

### 4.2 Context budget warning

**Problem:** Users unknowingly exceed context limits.

**Change:** If estimated tokens exceed a configurable threshold (default 100k), show a warning before sending.

**Files:**
- `lua/aide/config.lua` — add `context_budget` option (default `100000`)
- `lua/aide/init.lua` — check before `backend.run()`

---

## Phase 5: Inline conflict markers (3–5 days)

### 5.1 Git-merge-style inline diffs

**Problem:** Agent mode always opens a separate review UI. For small, single-file edits this is heavyweight.

**Change:** For edits affecting ≤ 2 files, optionally show changes inline using conflict markers (`<<<<<<<` / `=======` / `>>>>>>>`). User resolves with keymaps (`co` = ours, `ct` = theirs, `cb` = both).

**Files:**
- `lua/aide/diff.lua` (new) — conflict marker insertion, resolution keymaps
- `lua/aide/init.lua` — route to inline diff vs review UI based on edit count
- `lua/aide/config.lua` — add `ui.inline_diff_threshold` (default `2`)

---

## Phase 6: Zen mode (2–3 days)

### 6.1 Full-screen AI chat

**Problem:** No equivalent to avante's "zen mode" / claude-code-style full-terminal experience.

**Change:** `:AideZen` opens a full-screen buffer (no file splits) with chat + input. Pure conversation mode. Can be launched from shell: `nvim -c "lua require('aide.api').zen_mode()"`.

**Files:**
- `lua/aide/ui.lua` — add `M.open_zen()` layout variant
- `lua/aide/api.lua` (new) — public API for scripting (`M.zen_mode()`)
- `plugin/aide.lua` — add `:AideZen` command

---

## Execution order & dependencies

```
Phase 1 (quick wins)  ─── no dependencies, start immediately
     │
Phase 2 (context)     ─── can start in parallel with Phase 1
     │
Phase 3 (providers)   ─── depends on understanding Phase 2 context pipeline
     │                     this is the largest effort
Phase 4 (tokens)      ─── can start after Phase 3.1 (needs provider awareness)
     │
Phase 5 (inline diff) ─── independent, can start anytime
     │
Phase 6 (zen mode)    ─── independent, can start anytime
```

## Validation criteria (per the WORKFLOW)

For each feature:
1. `make test` — all tests pass
2. `make lint` — luacheck clean
3. `make format` — stylua applied
4. Manual verification in Neovim
5. PROGRESS.md updated
