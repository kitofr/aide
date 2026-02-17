---Quick Actions for Aide
---Predefined prompts for common tasks

local M = {}

---@class AideAction
---@field name string Display name
---@field prompt string Prompt template (use {selection} for selected code)
---@field mode "ask"|"plan"|"agent" Mode to run in
---@field icon? string Icon for display
---@field description? string Description for help

---@type table<string, AideAction>
M.builtin = {
  explain = {
    name = "Explain",
    prompt = "Explain this code in detail. What does it do, and why?\n\n{selection}",
    mode = "ask",
    icon = "󰋖",
    description = "Get a detailed explanation of the code",
  },
  refactor = {
    name = "Refactor",
    prompt = "Refactor this code to be cleaner, more maintainable, and follow best practices. Explain your changes.\n\n{selection}",
    mode = "agent",
    icon = "󰣪",
    description = "Refactor code for better quality",
  },
  tests = {
    name = "Add Tests",
    prompt = "Write comprehensive unit tests for this code. Include edge cases and error conditions.\n\n{selection}",
    mode = "agent",
    icon = "󰙨",
    description = "Generate unit tests",
  },
  docs = {
    name = "Document",
    prompt = "Add comprehensive documentation comments to this code. Include parameter descriptions, return values, and usage examples where appropriate.\n\n{selection}",
    mode = "agent",
    icon = "󰈙",
    description = "Add documentation comments",
  },
  fix = {
    name = "Fix Bugs",
    prompt = "Analyze this code for potential bugs, issues, or improvements. Fix any problems you find and explain what was wrong.\n\n{selection}",
    mode = "agent",
    icon = "",
    description = "Find and fix bugs",
  },
  optimize = {
    name = "Optimize",
    prompt = "Optimize this code for better performance. Explain the optimizations and their impact.\n\n{selection}",
    mode = "agent",
    icon = "󰓅",
    description = "Optimize for performance",
  },
  types = {
    name = "Add Types",
    prompt = "Add type annotations to this code. Use the appropriate type system for this language.\n\n{selection}",
    mode = "agent",
    icon = "󰊄",
    description = "Add type annotations",
  },
  simplify = {
    name = "Simplify",
    prompt = "Simplify this code while maintaining its functionality. Remove unnecessary complexity.\n\n{selection}",
    mode = "agent",
    icon = "󰘦",
    description = "Simplify complex code",
  },
  review = {
    name = "Code Review",
    prompt = "Review this code as a senior engineer. Produce a structured plan with concrete, actionable items I can execute.\n\nFor each issue found, include:\n1. **What** — describe the problem or improvement\n2. **Where** — file and function/line\n3. **Fix** — the specific change to make\n\nPrioritise by severity (critical > high > medium > low). Also highlight what's done well.\n\n{selection}",
    mode = "plan",
    icon = "󰈈",
    description = "Get an actionable code review plan",
  },
  security = {
    name = "Security Audit",
    prompt = "Analyze this code for security vulnerabilities. Identify potential issues and suggest fixes.\n\n{selection}",
    mode = "ask",
    icon = "󰒃",
    description = "Check for security issues",
  },
  split = {
    name = "Split Task",
    prompt = "Break down this task into smaller, independent steps that can be executed one at a time. Each step should be completable in under 2 minutes. Format as a numbered list with clear, specific actions.\n\nTask: {selection}",
    mode = "plan",
    icon = "󰿟",
    description = "Split a large task into smaller steps",
  },
  continue_task = {
    name = "Continue",
    prompt = "Continue where you left off with the previous task.",
    mode = "agent",
    icon = "󰐊",
    description = "Resume interrupted task",
  },
  step_by_step = {
    name = "Step by Step",
    prompt = "Execute only the FIRST incomplete step from the plan. Do not attempt multiple steps. After completing one step, stop and report what was done.\n\nPlan:\n{selection}",
    mode = "agent",
    icon = "󰼛",
    description = "Execute one step at a time",
  },
  fix_error = {
    name = "Fix Error",
    prompt = "Fix this error: {error}\n\nCode context:\n```\n{code_context}\n```",
    mode = "agent",
    icon = "",
    description = "Fix the diagnostic error under cursor",
  },
}

---@type table<string, AideAction>
M.custom = {}

---Register a custom action
---@param name string Action key
---@param action AideAction Action definition
function M.register(name, action)
  M.custom[name] = action
end

---Get all available actions
---@return table<string, AideAction>
function M.all()
  return vim.tbl_extend("force", M.builtin, M.custom)
end

---Get action by name
---@param name string
---@return AideAction?
function M.get(name)
  return M.custom[name] or M.builtin[name]
end

---Get action list for selection UI
---@return table[] List of {name, action} pairs
function M.list()
  local actions = M.all()
  local list = {}

  for key, action in pairs(actions) do
    table.insert(list, {
      key = key,
      name = action.name,
      icon = action.icon or "",
      description = action.description or "",
      mode = action.mode,
    })
  end

  -- Sort alphabetically by name
  table.sort(list, function(a, b)
    return a.name < b.name
  end)

  return list
end

---Expand prompt template with context
---@param prompt string Prompt template
---@param context? table Optional context overrides
---@return string
function M.expand_prompt(prompt, context)
  context = context or {}

  -- Get selection if not provided
  local selection = context.selection
  if not selection then
    local ctx_mod = require("aide.context")
    local sel = ctx_mod.get_visual_selection()
    if sel then
      selection = sel.text
    end
  end

  -- Get current file if not provided
  local file_path = context.file_path
  if not file_path then
    file_path = vim.api.nvim_buf_get_name(0)
  end

  -- Get current buffer content if needed
  local buffer_content = context.buffer_content
  if not buffer_content and prompt:match("{buffer}") then
    local lines = vim.api.nvim_buf_get_lines(0, 0, -1, false)
    buffer_content = table.concat(lines, "\n")
  end

  -- Replace placeholders
  local result = prompt

  if selection then
    result = result:gsub("{selection}", selection)
  else
    -- Remove {selection} placeholder if no selection
    result = result:gsub("\n*{selection}\n*", "\n")
  end

  if file_path and file_path ~= "" then
    result = result:gsub("{file}", file_path)
    result = result:gsub("{filename}", vim.fn.fnamemodify(file_path, ":t"))
  end

  if buffer_content then
    result = result:gsub("{buffer}", buffer_content)
  end

  -- Clean up any remaining placeholders
  result = result:gsub("{%w+}", "")

  return vim.trim(result)
end

---Run an action
---@param name string Action name
---@param context? table Optional context
function M.run(name, context)
  local action = M.get(name)
  if not action then
    vim.notify("Aide: Unknown action '" .. name .. "'", vim.log.levels.ERROR)
    return
  end

  local prompt = M.expand_prompt(action.prompt, context)

  if prompt == "" or prompt:match("^%s*$") then
    vim.notify("Aide: No code selected for action", vim.log.levels.WARN)
    return
  end

  local aide = require("aide")
  aide.run(action.mode, prompt)
end

---Show action picker using vim.ui.select
function M.pick()
  local actions = M.list()

  -- Format for display
  local items = {}
  local lookup = {}

  for _, action in ipairs(actions) do
    local display = string.format("%s %s (%s)", action.icon, action.name, action.mode)
    table.insert(items, display)
    lookup[display] = action.key
  end

  vim.ui.select(items, {
    prompt = "Aide Action:",
    format_item = function(item)
      return item
    end,
  }, function(choice)
    if choice then
      local key = lookup[choice]
      if key then
        M.run(key)
      end
    end
  end)
end

---Fix the diagnostic error under cursor
---@return boolean success
function M.fix_error_under_cursor()
  local buf = vim.api.nvim_get_current_buf()
  local cursor = vim.api.nvim_win_get_cursor(0)
  local line = cursor[1] - 1 -- 0-indexed

  -- Get diagnostics on current line
  local diagnostics = vim.diagnostic.get(buf, { lnum = line })

  if #diagnostics == 0 then
    -- Try nearby lines (2 lines up/down)
    for offset = 1, 2 do
      diagnostics = vim.diagnostic.get(buf, { lnum = line - offset })
      if #diagnostics > 0 then
        line = line - offset
        break
      end
      diagnostics = vim.diagnostic.get(buf, { lnum = line + offset })
      if #diagnostics > 0 then
        line = line + offset
        break
      end
    end
  end

  if #diagnostics == 0 then
    vim.notify("Aide: No diagnostics found near cursor", vim.log.levels.WARN)
    return false
  end

  -- Get the first (most severe) diagnostic
  table.sort(diagnostics, function(a, b)
    return (a.severity or 4) < (b.severity or 4)
  end)
  local diag = diagnostics[1]

  -- Get surrounding code context (5 lines before and after)
  local start_line = math.max(0, line - 5)
  local end_line = math.min(vim.api.nvim_buf_line_count(buf), line + 6)
  local lines = vim.api.nvim_buf_get_lines(buf, start_line, end_line, false)
  local code_context = table.concat(lines, "\n")

  -- Build error message
  local error_msg = diag.message or "Unknown error"
  if diag.source then
    error_msg = "[" .. diag.source .. "] " .. error_msg
  end

  -- Get file info
  local file_path = vim.api.nvim_buf_get_name(buf)
  local file_type = vim.bo[buf].filetype

  local prompt = string.format(
    "Fix this %s error on line %d:\n\n%s\n\nCode context (lines %d-%d):\n```%s\n%s\n```\n\nFile: %s",
    file_type ~= "" and file_type or "code",
    line + 1,
    error_msg,
    start_line + 1,
    end_line,
    file_type,
    code_context,
    file_path ~= "" and vim.fn.fnamemodify(file_path, ":~:.") or "unnamed"
  )

  local aide = require("aide")
  aide.run("agent", prompt)
  return true
end

---Setup keymaps for quick actions
---@param opts? table Keymap options
function M.setup_keymaps(opts)
  opts = opts or {}
  local prefix = opts.prefix or "<leader>c"

  local mappings = {
    { key = "q", action = "pick", desc = "Quick action picker" },
    { key = "e", action = "explain", desc = "Explain code" },
    { key = "r", action = "refactor", desc = "Refactor code" },
    { key = "t", action = "tests", desc = "Add tests" },
    { key = "d", action = "docs", desc = "Add documentation" },
    { key = "f", action = "fix", desc = "Fix bugs" },
    { key = "o", action = "optimize", desc = "Optimize code" },
    { key = "R", action = "review", desc = "Code review" },
  }

  for _, map in ipairs(mappings) do
    local lhs = prefix .. map.key
    local callback

    if map.action == "pick" then
      callback = M.pick
    else
      callback = function()
        M.run(map.action)
      end
    end

    -- Normal mode
    vim.keymap.set("n", lhs, callback, {
      noremap = true,
      silent = true,
      desc = "Aide: " .. map.desc,
    })

    -- Visual mode
    vim.keymap.set("v", lhs, function()
      -- Exit visual mode to set marks, then run
      local esc = vim.api.nvim_replace_termcodes("<Esc>", true, false, true)
      vim.api.nvim_feedkeys(esc, "x", false)
      vim.schedule(callback)
    end, {
      noremap = true,
      silent = true,
      desc = "Aide: " .. map.desc,
    })
  end
end

return M
