---Slash Commands for Aide
---Parses /command syntax in prompts and expands to full actions

local M = {}

---@class SlashCommand
---@field name string Command name (without /)
---@field description string Short description
---@field prompt string Prompt template
---@field mode "ask"|"plan"|"agent" Mode to use
---@field requires_selection? boolean Whether selection is required

---@type table<string, SlashCommand>
M.commands = {
  explain = {
    name = "explain",
    description = "Explain the selected code",
    prompt = "Explain this code in detail. What does it do, how does it work, and why?\n\n```\n{selection}\n```",
    mode = "ask",
    requires_selection = true,
  },
  fix = {
    name = "fix",
    description = "Fix bugs in the code",
    prompt = "Find and fix any bugs or issues in this code. Explain what was wrong.\n\n```\n{selection}\n```",
    mode = "agent",
    requires_selection = true,
  },
  test = {
    name = "test",
    description = "Generate tests for the code",
    prompt = "Write comprehensive unit tests for this code. Include edge cases.\n\n```\n{selection}\n```",
    mode = "agent",
    requires_selection = true,
  },
  refactor = {
    name = "refactor",
    description = "Refactor for better quality",
    prompt = "Refactor this code to be cleaner and more maintainable. Explain your changes.\n\n```\n{selection}\n```",
    mode = "agent",
    requires_selection = true,
  },
  docs = {
    name = "docs",
    description = "Add documentation",
    prompt = "Add comprehensive documentation comments to this code.\n\n```\n{selection}\n```",
    mode = "agent",
    requires_selection = true,
  },
  optimize = {
    name = "optimize",
    description = "Optimize for performance",
    prompt = "Optimize this code for better performance. Explain the optimizations.\n\n```\n{selection}\n```",
    mode = "agent",
    requires_selection = true,
  },
  simplify = {
    name = "simplify",
    description = "Simplify complex code",
    prompt = "Simplify this code while maintaining functionality.\n\n```\n{selection}\n```",
    mode = "agent",
    requires_selection = true,
  },
  review = {
    name = "review",
    description = "Code review with actionable plan",
    prompt = "Review this code as a senior engineer. Produce a structured plan with concrete, actionable items I can execute.\n\nFor each issue found, include:\n1. **What** — describe the problem or improvement\n2. **Where** — file and function/line\n3. **Fix** — the specific change to make\n\nPrioritise by severity (critical > high > medium > low).\n\n```\n{selection}\n```",
    mode = "plan",
    requires_selection = true,
  },
  types = {
    name = "types",
    description = "Add type annotations",
    prompt = "Add type annotations to this code.\n\n```\n{selection}\n```",
    mode = "agent",
    requires_selection = true,
  },
  compact = {
    name = "compact",
    description = "Compress conversation history to save tokens",
    prompt = "", -- Special handling in ui.send_prompt
    mode = "ask",
    requires_selection = false,
  },
  commit = {
    name = "commit",
    description = "Generate a git commit message from staged/unstaged changes",
    prompt = "", -- Special handling in ui.send_prompt
    mode = "ask",
    requires_selection = false,
  },
  continue = {
    name = "continue",
    description = "Continue an interrupted response",
    prompt = "", -- Special handling in ui.send_prompt
    mode = "ask",
    requires_selection = false,
  },
  context = {
    name = "context",
    description = "Show what context the AI will receive",
    prompt = "", -- Special handling in ui.send_prompt
    mode = "ask",
    requires_selection = false,
  },
  clear = {
    name = "clear",
    description = "Clear conversation and start fresh",
    prompt = "", -- Special handling in ui.send_prompt
    mode = "ask",
    requires_selection = false,
  },
  help = {
    name = "help",
    description = "Show available commands",
    prompt = "", -- Special handling
    mode = "ask",
    requires_selection = false,
  },
  ["init-agents"] = {
    name = "init-agents",
    description = "Scaffold .agents/ directory for this project",
    prompt = "", -- Special handling in ui.send_prompt
    mode = "ask",
    requires_selection = false,
  },
  ["agents-context"] = {
    name = "agents-context",
    description = "Show what .agents/context/ files are loaded",
    prompt = "", -- Special handling in ui.send_prompt
    mode = "ask",
    requires_selection = false,
  },
  ["loop"] = {
    name = "loop",
    description = "Start a Wiggum loop on the current plan buffer or a file (/loop [file])",
    prompt = "", -- Special handling in ui.send_prompt
    mode = "agent",
    requires_selection = false,
  },
  ["loop-stop"] = {
    name = "loop-stop",
    description = "Stop the active Wiggum loop after the current task",
    prompt = "", -- Special handling in ui.send_prompt
    mode = "ask",
    requires_selection = false,
  },
}

---Pattern to match slash commands at the start of input
---Allows hyphens in command names (e.g. /init-agents, /loop-stop)
local COMMAND_PATTERN = "^/(%-?%w+[%w%-]*)%s*(.*)"

---Check if input starts with a slash command
---@param input string
---@return boolean
function M.is_command(input)
  return input:match("^/") ~= nil
end

---Parse a slash command from input
---@param input string
---@return string? command_name
---@return string? remaining_text
function M.parse(input)
  local cmd, rest = input:match(COMMAND_PATTERN)
  if cmd then
    return cmd:lower(), rest or ""
  end
  return nil, nil
end

---Get a command by name
---@param name string
---@return SlashCommand?
function M.get(name)
  return M.commands[name:lower()]
end

---Expand a slash command to a full prompt
---@param input string The user input starting with /
---@param context? table Context with selection, file_path, etc.
---@return string? expanded_prompt
---@return string? mode
---@return string? error
function M.expand(input, context)
  local cmd_name, extra_text = M.parse(input)

  if not cmd_name then
    return nil, nil, "Invalid command format"
  end

  -- Special handling for /help
  if cmd_name == "help" then
    return M.get_help_text(), "ask", nil
  end

  local cmd = M.get(cmd_name)
  if not cmd then
    local suggestions = M.get_suggestions(cmd_name)
    local err = "Unknown command: /" .. cmd_name
    if #suggestions > 0 then
      err = err .. ". Did you mean: " .. table.concat(suggestions, ", ") .. "?"
    end
    return nil, nil, err
  end

  -- Get selection if needed
  local selection = ""
  if context and context.selection and context.selection.text then
    selection = context.selection.text
  end

  if cmd.requires_selection and selection == "" then
    -- Try to get current buffer content as fallback
    local lines = vim.api.nvim_buf_get_lines(0, 0, -1, false)
    if #lines > 0 then
      selection = table.concat(lines, "\n")
    else
      return nil, nil, "/" .. cmd_name .. " requires a selection or file content"
    end
  end

  -- Build the prompt
  local prompt = cmd.prompt
  prompt = prompt:gsub("{selection}", selection)

  -- Add any extra text from the user
  if extra_text and extra_text ~= "" then
    prompt = prompt .. "\n\nAdditional instructions: " .. extra_text
  end

  return prompt, cmd.mode, nil
end

---Get suggestions for a mistyped command
---@param input string
---@return string[]
function M.get_suggestions(input)
  local suggestions = {}
  input = input:lower()

  for name, _ in pairs(M.commands) do
    -- Simple prefix match
    if name:sub(1, #input) == input then
      table.insert(suggestions, "/" .. name)
    -- Or if input is contained in name
    elseif name:find(input, 1, true) then
      table.insert(suggestions, "/" .. name)
    end
  end

  table.sort(suggestions)
  return suggestions
end

---Get help text listing all commands
---@return string
function M.get_help_text()
  local lines = {
    "Available slash commands:",
    "",
  }

  -- Sort commands alphabetically
  local names = {}
  for name, _ in pairs(M.commands) do
    if name ~= "help" then
      table.insert(names, name)
    end
  end
  table.sort(names)

  for _, name in ipairs(names) do
    local cmd = M.commands[name]
    table.insert(lines, string.format("  /%s - %s (%s)", name, cmd.description, cmd.mode))
  end

  table.insert(lines, "")
  table.insert(lines, "Usage: /command [additional instructions]")
  table.insert(lines, "Example: /fix make it more efficient")

  return table.concat(lines, "\n")
end

---Get completion candidates for slash commands
---@param prefix string Current input after /
---@return string[]
function M.complete(prefix)
  local candidates = {}
  prefix = prefix:lower()

  for name, cmd in pairs(M.commands) do
    if name:sub(1, #prefix) == prefix or prefix == "" then
      table.insert(candidates, {
        word = "/" .. name,
        menu = cmd.description,
        kind = cmd.mode,
      })
    end
  end

  table.sort(candidates, function(a, b)
    return a.word < b.word
  end)

  return candidates
end

---Register a custom slash command
---@param name string
---@param command SlashCommand
function M.register(name, command)
  M.commands[name:lower()] = command
end

return M
