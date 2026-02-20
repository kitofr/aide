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

## Phase 7: `.agents/` directory automation (1–2 days)

Aide currently reads `.agents/` skills passively — agents are expected to create and maintain that structure manually. This phase automates the lifecycle.

### 7.1 Initialize `.agents/` scaffold

**Problem:** New projects have no `.agents/` directory. Users have to manually copy skills from other projects or know the convention.

**Change:** Add `:AideInitAgents` command (and a `/init-agents` slash command) that scaffolds the standard directory structure for the current project:

```
.agents/
  skills/
    <detected-language>/
      SKILL.md       ← language/framework description
      WORKFLOW.md    ← standard workflow steps
      TESTING.md     ← test commands for this project
      PREREQUISITES.md
  sessions/          ← agent session logs (gitignored)
  context/           ← persistent context files the agent reads each session
```

Auto-detection logic (same as `project.lua`):
- Language: inferred from `*.lua`, `*.ts`, `*.py`, etc.
- Framework: inferred from `package.json`, `Cargo.toml`, `go.mod`, etc.
- Test command: probe `Makefile`, `package.json scripts.test`, `pytest`, etc.

**Files:**
- `lua/aide/agents.lua` (new) — scaffold, read, validate `.agents/` directory
- `plugin/aide.lua` — add `:AideInitAgents` command
- `lua/aide/commands.lua` — add `/init-agents` slash command

**Tests:** `tests/agents_spec.lua` — test scaffold creation, auto-detection, idempotency.

---

### 7.2 Session log management

**Problem:** There's no record of what each agent session did, making it hard to audit or resume work.

**Change:** After every `M.run()` completes, append a structured session log entry to `.agents/sessions/YYYY-MM-DD.md`:

```markdown
## 2026-02-05 14:32 — Agent · 45s
**Prompt:** refactor auth module to use middleware
**Files changed:** src/auth.ts, src/middleware.ts
**Status:** complete
---
```

**Files:**
- `lua/aide/agents.lua` — `M.log_session(ctx)` appends to session log
- `lua/aide/init.lua` — call `agents.log_session()` in `on_complete`

---

### 7.3 Persistent context files

**Problem:** Users repeat the same context in every prompt ("we use TypeScript strict mode", "never modify legacy/").

**Change:** Aide reads `.agents/context/*.md` files and prepends their content to every prompt (alongside project instructions). These are user-managed "always-on" context files.

**Files:**
- `lua/aide/agents.lua` — `M.get_context(project_root)` reads and concatenates `context/` files
- `lua/aide/init.lua` — inject agents context into prompt pipeline
- `lua/aide/commands.lua` — `/agents-context` shows what's currently loaded

---

## Phase 8: Wiggum loop integration (2–3 days)

The [Ralph Wiggum pattern](https://github.com/michaelshimeles/ralphy) is an external agentic loop: run an AI CLI on a task, observe output, feed result back, repeat until done. This phase brings that loop natively into Neovim via Aide.

**Design principle:** fully self-contained. No external tools, CLIs, or Python dependencies required. The task list is plain Markdown with GFM checkboxes — the same format Aide's own plan mode already produces. The loop parser is forgiving enough to handle prefixed formats (e.g. `- [ ] T001 [P] Description`) by stripping metadata and using the description text, but generates and expects nothing beyond standard checkboxes.

> **Standing decision — external tooling:** If a feature genuinely requires a native binary (e.g. fast tokenizer, parallel runner, file watcher), it will be written in **Rust** and shipped as an optional companion binary. No Python, no Node, no shell script dependencies.

### 8.1 Task list driver (`:AideLoop`)

**Problem:** Users working through a PRD or task list must manually send each task to the agent, wait, then send the next. There's no automation.

**Change:** Add `:AideLoop [file]` command that reads a Markdown task list. Supports two sources:

**External file** (same format as `ralphy --prd`):
```markdown
## Tasks
- [ ] Add auth middleware
- [ ] Write unit tests for auth
- [x] Already done task (skipped)
```

**Current aide plan buffer** — if `:AideLoop` is called with no argument and an `aide-plan-*.md` buffer is open, it uses that buffer directly. This is the natural execution path: `/review` generates a plan → user edits it → `:AideLoop` executes it task by task.

Aide works through unchecked tasks sequentially:
1. Sends the task description to the agent in the configured mode
2. Waits for completion (via the existing command queue)
3. Checks the task off in the source buffer/file (`[ ]` → `[x]`)
4. Moves to the next task
5. Stops if the user presses `<C-c>` or `:AideStop`

A `/loop` slash command also starts the loop on the current plan buffer from within the chat panel — the most ergonomic path: write prompt → get plan → `/loop` to execute it.

**Files:**
- `lua/aide/loop.lua` (new) — task list parsing, sequential execution, progress tracking, plan buffer detection
- `plugin/aide.lua` — add `:AideLoop [file]` command
- `lua/aide/ui.lua` — show loop progress in statusline (`task 2/5`)
- `lua/aide/commands.lua` — add `/loop` slash command

**Tests:** `tests/loop_spec.lua` — test task parsing, completion marking, skip-done logic, plan buffer detection.

---

### 8.2 Loop status in UI

**Problem:** When a loop is running, users can't tell which task is active or how many remain.

**Change:** Extend the panel statusline to show loop state when active:

```
 Agent  ⟳ task 3/7: Add auth middleware
```

`M.set_loop_state(current, total, task_name)` updates the statusline; `M.clear_loop_state()` resets it.

**Files:**
- `lua/aide/ui.lua` — `M.loop_state` field, updated in `get_panel_statusline()`
- `lua/aide/loop.lua` — call `ui.set_loop_state()` before each task

---

### 8.3 Loop configuration

**Change:** Add `loop` section to config:

```lua
require("aide").setup({
  loop = {
    mode = "agent",          -- default mode for loop tasks
    stop_on_error = true,    -- halt loop if a task errors
    confirm_each = false,    -- ask user before each task (safe mode)
    max_tasks = 50,          -- safety cap
  },
})
```

**Files:**
- `lua/aide/config.lua` — add `AideLoopConfig` class and `loop` defaults
- `lua/aide/loop.lua` — read config in loop execution

---

### 8.4 `/loop` slash command

**Change:** `/loop` starts the loop from within the chat panel using the **current aide plan buffer** if one is open, otherwise falls back to `PRD.md` / `TASKS.md` in the project root. Passing an explicit path (`/loop path/to/tasks.md`) overrides both.

This makes the full workflow a single chain:
```
/review → plan opens in editor → inspect/edit → /loop → agent executes each task
```

**Files:**
- `lua/aide/commands.lua` — add `loop` slash command
- `lua/aide/ui.lua` — handle `/loop` in `send_prompt()`, detect open plan buffer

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
     │
Phase 7 (.agents/)    ─── independent, can start anytime (small effort, high value)
     │
Phase 8 (Wiggum loop) ─── depends on Phase 7.1 (task list format) + command queue
```

## Validation criteria (per the WORKFLOW)

For each feature:
1. `make test` — all tests pass
2. `make lint` — luacheck clean
3. `make format` — stylua applied
4. Manual verification in Neovim
5. PROGRESS.md updated
