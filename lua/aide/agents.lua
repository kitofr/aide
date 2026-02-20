---Agents directory management for Aide
---Handles .agents/ scaffold creation, session logging, and persistent context
---@module aide.agents

local uv = vim.uv or vim.loop

local M = {}

---@class AgentSessionCtx
---@field mode string
---@field prompt string
---@field project_root string
---@field duration? number Seconds
---@field file_count? number
---@field files_changed? string[]
---@field success boolean

-- ---------------------------------------------------------------------------
-- Internal helpers
-- ---------------------------------------------------------------------------

---Read all lines from a file, returning nil on failure
---@param path string
---@return string?
local function read_file(path)
  local f = io.open(path, "r")
  if not f then
    return nil
  end
  local content = f:read("*a")
  f:close()
  return content
end

---Write content to a file, creating parent dirs as needed
---@param path string
---@param content string
---@param append? boolean
---@return boolean, string?
local function write_file(path, content, append)
  local mode = append and "a" or "w"
  local f = io.open(path, mode)
  if not f then
    return false, "Cannot open " .. path
  end
  f:write(content)
  f:close()
  return true
end

---Create a directory (and parents) if it doesn't exist
---@param path string
local function mkdir_p(path)
  vim.fn.mkdir(path, "p")
end

---Detect primary language in a project root
---@param root string
---@return string language, string? framework
local function detect_project(root)
  local lang = "generic"
  local framework

  local probes = {
    { file = "Cargo.toml", lang = "rust" },
    { file = "go.mod", lang = "go" },
    { file = "package.json", lang = "typescript" },
    { file = "pyproject.toml", lang = "python" },
    { file = "setup.py", lang = "python" },
    { file = "requirements.txt", lang = "python" },
    { file = "*.lua", lang = "lua" },
    { file = "Gemfile", lang = "ruby" },
    { file = "pom.xml", lang = "java" },
    { file = "build.gradle", lang = "java" },
  }

  for _, probe in ipairs(probes) do
    local path = root .. "/" .. probe.file
    if probe.file:match("%*") then
      -- glob: check if any matching files exist
      if #vim.fn.glob(root .. "/" .. probe.file, false, true) > 0 then
        lang = probe.lang
        break
      end
    elseif uv.fs_stat(path) then
      lang = probe.lang
      break
    end
  end

  -- Framework hints
  if lang == "typescript" then
    if uv.fs_stat(root .. "/next.config.js") or uv.fs_stat(root .. "/next.config.ts") then
      framework = "Next.js"
    elseif uv.fs_stat(root .. "/vite.config.ts") or uv.fs_stat(root .. "/vite.config.js") then
      framework = "Vite"
    elseif uv.fs_stat(root .. "/svelte.config.js") then
      framework = "SvelteKit"
    end
  elseif lang == "lua" then
    if uv.fs_stat(root .. "/plugin") or uv.fs_stat(root .. "/lua") then
      framework = "Neovim plugin"
    end
  end

  return lang, framework
end

---Detect the project's test command
---@param root string
---@return string
local function detect_test_command(root)
  if uv.fs_stat(root .. "/Makefile") then
    local content = read_file(root .. "/Makefile") or ""
    if content:match("^test:") or content:match("\ntest:") then
      return "make test"
    end
  end
  if uv.fs_stat(root .. "/package.json") then
    local content = read_file(root .. "/package.json") or ""
    if content:match('"test"') then
      return "npm test"
    end
  end
  if uv.fs_stat(root .. "/Cargo.toml") then
    return "cargo test"
  end
  if uv.fs_stat(root .. "/go.mod") then
    return "go test ./..."
  end
  if uv.fs_stat(root .. "/pyproject.toml") or uv.fs_stat(root .. "/setup.py") then
    return "pytest"
  end
  return "# add your test command here"
end

---Detect the project's lint command
---@param root string
---@return string
local function detect_lint_command(root)
  if uv.fs_stat(root .. "/Makefile") then
    local content = read_file(root .. "/Makefile") or ""
    if content:match("^lint:") or content:match("\nlint:") then
      return "make lint"
    end
  end
  if uv.fs_stat(root .. "/.luacheckrc") then
    return "luacheck lua/"
  end
  if uv.fs_stat(root .. "/package.json") then
    local content = read_file(root .. "/package.json") or ""
    if content:match('"lint"') then
      return "npm run lint"
    end
  end
  if uv.fs_stat(root .. "/Cargo.toml") then
    return "cargo clippy"
  end
  return "# add your lint command here"
end

-- ---------------------------------------------------------------------------
-- Scaffold templates
-- ---------------------------------------------------------------------------

---@param lang string
---@param framework? string
---@return string
local function skill_md(lang, framework)
  local desc = framework and (lang .. " / " .. framework) or lang
  return string.format(
    [[---
name: "%s"
description: "Used when working on %s projects."
---

# %s Skill

This document describes conventions for working on this project.

## Language & Runtime

- Language: **%s**%s

## Code Style

- Follow existing patterns in the codebase
- Prefer small, focused functions
- Add documentation for public APIs

## Architecture

- Describe key modules and their responsibilities here
- Add links to important files
]],
    lang,
    desc,
    desc:sub(1, 1):upper() .. desc:sub(2),
    lang,
    framework and ("\n- Framework: **" .. framework .. "**") or ""
  )
end

---@param test_cmd string
---@param lint_cmd string
---@return string
local function testing_md(test_cmd, lint_cmd)
  return string.format(
    [[# Testing & Validation

## Run Tests

```bash
%s
```

## Lint

```bash
%s
```

## Workflow

1. Make the smallest change that moves the work forward
2. Run tests after every change
3. Lint before considering a change complete
4. Commit with a clear, conventional commit message
]],
    test_cmd,
    lint_cmd
  )
end

local WORKFLOW_MD = [[# Workflow

Build in small steps and validate every change.
Treat each iteration as: implement → act → pause → observe → adjust.

1. **Pick a goal.** Define a single feature or fix to implement.
2. **Implement small.** Make the smallest change that moves the project forward.
3. **Run tests.** Verify nothing is broken.
4. **Lint and format.** Ensure code style is consistent.
5. **Update PROGRESS.md.** Note what was done and any TODOs left by this session.
6. **Iterate.** Change one thing at a time, then repeat.
]]

local PREREQUISITES_MD = [[# Prerequisites

## Environment

List any tools, environment variables, or setup steps required before working
on this project.

```bash
# Example:
# export MY_API_KEY="..."
# npm install
```

## Dependencies

- List runtime dependencies here
- List dev/tooling dependencies here
]]

local CONTEXT_EXAMPLE_MD = [[# Project Context

This file is automatically included in every Aide prompt.
Edit it to add project-wide context that the AI should always know.

## Project Overview

Describe the project here.

## Key Conventions

- List important coding conventions
- List architecture decisions
- List things the AI should never touch (e.g. `legacy/`)

## Current Focus

What is being actively worked on right now?
]]

-- ---------------------------------------------------------------------------
-- Public API
-- ---------------------------------------------------------------------------

---Get the .agents/ root for a project
---@param project_root string
---@return string
function M.agents_dir(project_root)
  return project_root .. "/.agents"
end

---Check if a project has a .agents/ directory
---@param project_root string
---@return boolean
function M.has_agents_dir(project_root)
  return uv.fs_stat(M.agents_dir(project_root)) ~= nil
end

---Initialize the .agents/ scaffold for a project
---@param project_root string
---@param opts? {force?: boolean} force recreates existing files
---@return boolean success
---@return string[] created List of created file paths
function M.init(project_root, opts)
  opts = opts or {}
  local lang, framework = detect_project(project_root)
  local test_cmd = detect_test_command(project_root)
  local lint_cmd = detect_lint_command(project_root)

  local agents = M.agents_dir(project_root)
  local skill_dir = agents .. "/skills/" .. lang
  local sessions_dir = agents .. "/sessions"
  local context_dir = agents .. "/context"

  mkdir_p(skill_dir)
  mkdir_p(sessions_dir)
  mkdir_p(context_dir)

  local created = {}

  local files = {
    { path = skill_dir .. "/SKILL.md", content = skill_md(lang, framework) },
    { path = skill_dir .. "/WORKFLOW.md", content = WORKFLOW_MD },
    { path = skill_dir .. "/TESTING.md", content = testing_md(test_cmd, lint_cmd) },
    { path = skill_dir .. "/PREREQUISITES.md", content = PREREQUISITES_MD },
    { path = context_dir .. "/00-project.md", content = CONTEXT_EXAMPLE_MD },
  }

  for _, f in ipairs(files) do
    if opts.force or not uv.fs_stat(f.path) then
      write_file(f.path, f.content)
      table.insert(created, f.path)
    end
  end

  -- Add sessions/ to .gitignore if not already there
  local gitignore = project_root .. "/.gitignore"
  local gi_content = read_file(gitignore) or ""
  if not gi_content:match("%.agents/sessions") then
    write_file(gitignore, "\n.agents/sessions/\n", true)
  end

  return true, created
end

---Read all .agents/context/*.md files and return their combined content
---Returns empty string if no context directory or no files
---@param project_root string
---@return string
function M.get_context(project_root)
  local context_dir = M.agents_dir(project_root) .. "/context"
  if not uv.fs_stat(context_dir) then
    return ""
  end

  local files = vim.fn.glob(context_dir .. "/*.md", false, true)
  if #files == 0 then
    return ""
  end

  table.sort(files) -- deterministic order (00-, 01-, etc.)

  local parts = {}
  for _, path in ipairs(files) do
    local content = read_file(path)
    if content and content:match("%S") then -- non-empty
      local name = vim.fn.fnamemodify(path, ":t:r")
      table.insert(parts, string.format("<!-- agents/context/%s -->\n%s", name, content))
    end
  end

  return table.concat(parts, "\n\n")
end

---Append a session log entry to .agents/sessions/YYYY-MM-DD.md
---@param ctx AgentSessionCtx
function M.log_session(ctx)
  if not M.has_agents_dir(ctx.project_root) then
    return
  end

  local sessions_dir = M.agents_dir(ctx.project_root) .. "/sessions"
  mkdir_p(sessions_dir)

  local date = os.date("%Y-%m-%d")
  local time = os.date("%H:%M")
  local log_path = sessions_dir .. "/" .. date .. ".md"

  local mode_name = ctx.mode:sub(1, 1):upper() .. ctx.mode:sub(2)
  local duration_str = ""
  if ctx.duration and ctx.duration > 0 then
    if ctx.duration < 60 then
      duration_str = string.format(" · %.0fs", ctx.duration)
    else
      duration_str =
        string.format(" · %dm %ds", math.floor(ctx.duration / 60), math.floor(ctx.duration) % 60)
    end
  end

  local short_prompt = ctx.prompt:sub(1, 80):gsub("\n", " ")
  if #ctx.prompt > 80 then
    short_prompt = short_prompt .. "…"
  end

  local status = ctx.success and "complete" or "failed"

  local entry = string.format(
    "## %s %s — %s%s\n**Prompt:** %s\n",
    date,
    time,
    mode_name,
    duration_str,
    short_prompt
  )

  if ctx.files_changed and #ctx.files_changed > 0 then
    entry = entry .. "**Files changed:** " .. table.concat(ctx.files_changed, ", ") .. "\n"
  elseif ctx.file_count and ctx.file_count > 0 then
    entry = entry .. string.format("**Files changed:** %d file(s)\n", ctx.file_count)
  end

  entry = entry .. "**Status:** " .. status .. "\n\n---\n\n"

  write_file(log_path, entry, true)
end

---Show what context files are loaded for the current project
---@param project_root string
---@return string
function M.describe_context(project_root)
  local context_dir = M.agents_dir(project_root) .. "/context"
  if not uv.fs_stat(context_dir) then
    return "No .agents/context/ directory found. Run :AideInitAgents to create one."
  end

  local files = vim.fn.glob(context_dir .. "/*.md", false, true)
  if #files == 0 then
    return ".agents/context/ exists but contains no .md files."
  end

  table.sort(files)
  local lines = { "Loaded context files from .agents/context/:", "" }
  for _, path in ipairs(files) do
    local name = vim.fn.fnamemodify(path, ":t")
    local content = read_file(path) or ""
    local words = select(2, content:gsub("%S+", ""))
    table.insert(lines, string.format("  • %s (%d words)", name, words))
  end
  return table.concat(lines, "\n")
end

return M
