---Quick Actions for Curvim
---Predefined prompts for common tasks

local M = {}

---@class CurvimAction
---@field name string Display name
---@field prompt string Prompt template (use {selection} for selected code)
---@field mode "ask"|"plan"|"agent" Mode to run in
---@field icon? string Icon for display
---@field description? string Description for help

---@type table<string, CurvimAction>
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
    prompt = "Review this code as a senior engineer. Point out issues, suggest improvements, and highlight what's done well.\n\n{selection}",
    mode = "ask",
    icon = "󰈈",
    description = "Get a code review",
  },
  security = {
    name = "Security Audit",
    prompt = "Analyze this code for security vulnerabilities. Identify potential issues and suggest fixes.\n\n{selection}",
    mode = "ask",
    icon = "󰒃",
    description = "Check for security issues",
  },
}

---@type table<string, CurvimAction>
M.custom = {}

---Register a custom action
---@param name string Action key
---@param action CurvimAction Action definition
function M.register(name, action)
  M.custom[name] = action
end

---Get all available actions
---@return table<string, CurvimAction>
function M.all()
  return vim.tbl_extend("force", M.builtin, M.custom)
end

---Get action by name
---@param name string
---@return CurvimAction?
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
    local ctx_mod = require("curvim.context")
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
    vim.notify("Curvim: Unknown action '" .. name .. "'", vim.log.levels.ERROR)
    return
  end

  local prompt = M.expand_prompt(action.prompt, context)

  if prompt == "" or prompt:match("^%s*$") then
    vim.notify("Curvim: No code selected for action", vim.log.levels.WARN)
    return
  end

  local curvim = require("curvim")
  curvim.run(action.mode, prompt)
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
    prompt = "Curvim Action:",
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
      desc = "Curvim: " .. map.desc,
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
      desc = "Curvim: " .. map.desc,
    })
  end
end

return M
