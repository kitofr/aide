---Wiggum loop — execute a Markdown task list sequentially via Aide
---Each unchecked `- [ ]` item is sent as a prompt; the item is ticked
---`- [x]` in its source (buffer or file) when the run completes.
---@module aide.loop

local M = {}

-- ---------------------------------------------------------------------------
-- State
-- ---------------------------------------------------------------------------

---@class AideLoopState
---@field tasks AideLoopTask[]       All parsed tasks
---@field current number             1-based index of the active task
---@field source_buf number?         Buffer number when sourced from a buffer
---@field source_file string?        File path when sourced from a file
---@field running boolean
---@field stopped boolean            Set to abort after the current task

---@class AideLoopTask
---@field text string                Prompt text sent to the agent
---@field raw string                 Original line as it appears in the source
---@field line number                0-based line index in source
---@field done boolean               Already checked off

---@type AideLoopState?
M._state = nil

-- ---------------------------------------------------------------------------
-- Task parsing
-- ---------------------------------------------------------------------------

---Strip spec-kit / ralphy prefixes: `T001`, `[P]`, `[US1]`, etc.
---@param text string
---@return string
local function clean_task_text(text)
  -- Remove leading task IDs like T001, T012
  text = text:gsub("^T%d+%s*", "")
  -- Remove [P] parallel markers
  text = text:gsub("%[P%]%s*", "")
  -- Remove story labels like [US1], [US2]
  text = text:gsub("%[%u%u?%d+%]%s*", "")
  return vim.trim(text)
end

---Parse GFM checkbox task items from a list of lines.
---Recognises both `- [ ]` and `- [x]` (and uppercase X).
---@param lines string[]
---@return AideLoopTask[]
function M.parse_tasks(lines)
  local tasks = {}
  for i, line in ipairs(lines) do
    -- Match `- [ ] text` or `* [ ] text` with optional leading whitespace
    local done, text = line:match("^%s*[-*]%s+%[([xX ]?)%]%s+(.+)$")
    if text then
      table.insert(tasks, {
        text = clean_task_text(text),
        raw = line,
        line = i - 1, -- 0-based for nvim API
        done = (done == "x" or done == "X"),
      })
    end
  end
  return tasks
end

---Return only tasks that are not yet done
---@param tasks AideLoopTask[]
---@return AideLoopTask[]
function M.pending_tasks(tasks)
  return vim.tbl_filter(function(t)
    return not t.done
  end, tasks)
end

-- ---------------------------------------------------------------------------
-- Source detection
-- ---------------------------------------------------------------------------

---Find an open aide-plan-*.md buffer, return bufnr or nil
---@return number?
function M.find_plan_buffer()
  for _, buf in ipairs(vim.api.nvim_list_bufs()) do
    if vim.api.nvim_buf_is_valid(buf) and vim.api.nvim_buf_is_loaded(buf) then
      local name = vim.api.nvim_buf_get_name(buf)
      if name:match("aide%-plan%-.*%.md$") then
        return buf
      end
    end
  end
  return nil
end

---Resolve the task source: returns {buf, file, lines} from the best available source.
---Priority: explicit file arg > open aide-plan buffer > PRD.md / TASKS.md in project root
---@param file_arg? string  Explicit path passed by the user
---@return number? buf
---@return string? file
---@return string[]? lines
---@return string? err
function M.resolve_source(file_arg)
  -- 1. Explicit path
  if file_arg and file_arg ~= "" then
    if vim.fn.filereadable(file_arg) ~= 1 then
      return nil, nil, nil, "Cannot read file: " .. file_arg
    end
    local lines = vim.fn.readfile(file_arg)
    if type(lines) ~= "table" then
      return nil, nil, nil, "Cannot read file: " .. file_arg
    end
    return nil, file_arg, lines, nil
  end

  -- 2. Open aide-plan buffer
  local plan_buf = M.find_plan_buffer()
  if plan_buf then
    local lines = vim.api.nvim_buf_get_lines(plan_buf, 0, -1, false)
    return plan_buf, nil, lines, nil
  end

  -- 3. Fallback: PRD.md or TASKS.md in project root
  local ok, ctx = pcall(require, "aide.context")
  if ok then
    local root = ctx.get_project_root()
    for _, name in ipairs({ "PRD.md", "TASKS.md", "tasks.md", "prd.md" }) do
      local path = root .. "/" .. name
      if vim.fn.filereadable(path) == 1 then
        local lines = vim.fn.readfile(path)
        return nil, path, lines, nil
      end
    end
  end

  return nil,
    nil,
    nil,
    "No task source found. Pass a file path, open an aide plan, or create PRD.md in the project root."
end

-- ---------------------------------------------------------------------------
-- Tick completed tasks
-- ---------------------------------------------------------------------------

---Mark a task as done in its source (buffer or file)
---@param task AideLoopTask
---@param buf number?
---@param file string?
local function tick_task(task, buf, file)
  -- Replace `- [ ]` with `- [x]` on the task's line
  local new_line = task.raw:gsub("%[[ ]%]", "[x]", 1)

  if buf and vim.api.nvim_buf_is_valid(buf) then
    vim.schedule(function()
      -- Find the line again (it may have shifted slightly)
      local lines = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
      for i, line in ipairs(lines) do
        if line == task.raw then
          vim.api.nvim_buf_set_lines(buf, i - 1, i, false, { new_line })
          break
        end
      end
    end)
  elseif file then
    vim.schedule(function()
      local lines = vim.fn.readfile(file)
      if type(lines) == "table" then
        for i, line in ipairs(lines) do
          if line == task.raw then
            lines[i] = new_line
            break
          end
        end
        vim.fn.writefile(lines, file)
      end
    end)
  end
end

-- ---------------------------------------------------------------------------
-- Loop execution
-- ---------------------------------------------------------------------------

---Advance to the next pending task, or finish the loop
local function advance()
  local state = M._state
  if not state or state.stopped then
    M._finish("stopped")
    return
  end

  -- Find next undone task
  while state.current <= #state.tasks do
    local task = state.tasks[state.current]
    if not task.done then
      break
    end
    state.current = state.current + 1
  end

  if state.current > #state.tasks then
    M._finish("complete")
    return
  end

  local task = state.tasks[state.current]
  local remaining = M.pending_count()
  local ui = require("aide.ui")

  -- Position = number of tasks we've started or finished (including current)
  local pos = 0
  for i = 1, state.current do
    if not state.tasks[i].done or i == state.current then
      pos = pos + 1
    end
  end
  -- Total = tasks already done + remaining (including current)
  local total = pos + remaining - 1

  ui.set_loop_state(pos, total, task.text)
  ui.append_line(string.format("⟳ Loop task %d: %s", state.current, task.text))
  ui.append_line("")

  local cfg = require("aide.config").get()
  local mode = (cfg.loop and cfg.loop.mode) or "agent"

  -- confirm_each: ask before running
  if cfg.loop and cfg.loop.confirm_each then
    local choice = vim.fn.confirm(string.format("Run task: %s", task.text), "&Yes\n&Skip\n&Stop", 1)
    if choice == 2 then
      task.done = true
      state.current = state.current + 1
      advance()
      return
    elseif choice == 3 then
      M._finish("stopped")
      return
    end
  end

  local aide = require("aide")
  aide.run(mode, task.text)
  -- after aide.run() returns (queued or started), the on_complete/on_error
  -- callbacks will call M.on_task_done() via the hook set up in start()
end

---Called by the hook after each task completes or errors
---@param success boolean
function M.on_task_done(success)
  local state = M._state
  if not state or not state.running then
    return
  end

  local task = state.tasks[state.current]
  if not task then
    return
  end

  local cfg = require("aide.config").get()

  if success then
    task.done = true
    tick_task(task, state.source_buf, state.source_file)
    state.current = state.current + 1
  else
    if cfg.loop and cfg.loop.stop_on_error then
      local ui = require("aide.ui")
      ui.append_line("✗ Loop stopped due to error on task: " .. task.text)
      M._finish("error")
      return
    end
    -- skip the failed task and continue
    state.current = state.current + 1
  end

  advance()
end

---Finish the loop and clean up
---@param reason "complete"|"stopped"|"error"
function M._finish(reason)
  local state = M._state
  M._state = nil

  local ui = require("aide.ui")
  ui.clear_loop_state()

  if not state then
    return
  end

  local done = vim.tbl_filter(function(t)
    return t.done
  end, state.tasks)

  local msgs = {
    complete = string.format("✓ Loop complete — %d/%d tasks done", #done, #state.tasks),
    stopped = string.format("◼ Loop stopped — %d/%d tasks done", #done, #state.tasks),
    error = string.format("✗ Loop aborted — %d/%d tasks done", #done, #state.tasks),
  }

  ui.append_line("")
  ui.append_line(msgs[reason] or msgs.complete)
end

-- ---------------------------------------------------------------------------
-- Public API
-- ---------------------------------------------------------------------------

---@return number Number of remaining undone tasks in the current loop
function M.pending_count()
  if not M._state then
    return 0
  end
  local count = 0
  for i = M._state.current, #M._state.tasks do
    if not M._state.tasks[i].done then
      count = count + 1
    end
  end
  return count
end

---@return boolean
function M.is_running()
  return M._state ~= nil and M._state.running
end

---Stop the loop after the current task finishes
function M.stop()
  if M._state then
    M._state.stopped = true
    local ui = require("aide.ui")
    ui.append_line("◼ Loop will stop after the current task completes.")
  end
end

---Start the loop from a source
---@param file_arg? string Explicit file path (optional)
---@return boolean success
---@return string? err
function M.start(file_arg)
  if M.is_running() then
    return false, "A loop is already running. Use :AideStop to cancel it."
  end

  local cfg = require("aide.config").get()

  local buf, file, lines, err = M.resolve_source(file_arg)
  if err then
    return false, err
  end

  local tasks = M.parse_tasks(lines)
  local pending = M.pending_tasks(tasks)

  if #pending == 0 then
    return false, "No unchecked tasks found in the source."
  end

  -- Safety cap
  local max = (cfg.loop and cfg.loop.max_tasks) or 50
  if #pending > max then
    return false,
      string.format(
        "Too many tasks (%d). Increase loop.max_tasks (currently %d) to proceed.",
        #pending,
        max
      )
  end

  M._state = {
    tasks = tasks,
    current = 1,
    source_buf = buf,
    source_file = file,
    running = true,
    stopped = false,
  }

  local ui = require("aide.ui")
  local source_label = buf and ("aide-plan buffer #" .. buf)
    or (file and vim.fn.fnamemodify(file, ":~:."))
    or "unknown"
  ui.append_line(string.format("⟳ Starting loop: %d task(s) from %s", #pending, source_label))
  ui.append_line("")

  -- Advance immediately to the first task
  advance()
  return true, nil
end

return M
