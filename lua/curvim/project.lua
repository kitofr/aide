---Project-level configuration for Curvim
---Reads .curvim, curvim.json, or .cursorrules from project root

local M = {}

---@class CurvimProjectConfig
---@field instructions? string Custom instructions to include in every prompt
---@field model? string Override model for this project
---@field mode? "ask"|"plan"|"agent" Default mode for this project
---@field context_files? string[] Files to always include as context
---@field ignore_patterns? string[] Glob patterns to ignore

---@type table<string, CurvimProjectConfig> Cache of loaded configs
M.cache = {}

---Config file names to search (in order of priority)
local CONFIG_FILES = {
  ".curvim",
  "curvim.json",
  ".curvim.json",
  ".cursorrules", -- Cursor compatibility
}

---Load project config from a project root
---@param project_root string
---@return CurvimProjectConfig?
function M.load(project_root)
  -- Check cache first
  if M.cache[project_root] then
    return M.cache[project_root]
  end

  for _, filename in ipairs(CONFIG_FILES) do
    local filepath = project_root .. "/" .. filename
    local file = io.open(filepath, "r")
    
    if file then
      local content = file:read("*a")
      file:close()

      if content and content ~= "" then
        local config = nil

        -- .cursorrules is plain text (instructions only)
        if filename == ".cursorrules" then
          config = { instructions = content }
        else
          -- Try parsing as JSON
          local ok, parsed = pcall(vim.json.decode, content)
          if ok and type(parsed) == "table" then
            config = parsed
          else
            -- Treat as plain text instructions
            config = { instructions = content }
          end
        end

        if config then
          M.cache[project_root] = config
          return config
        end
      end
    end
  end

  -- No config found
  M.cache[project_root] = {}
  return nil
end

---Get project config for current project
---@return CurvimProjectConfig?
function M.get()
  local context = require("curvim.context")
  local project_root = context.get_project_root()
  return M.load(project_root)
end

---Get custom instructions for a project
---@param project_root? string
---@return string?
function M.get_instructions(project_root)
  if not project_root then
    local context = require("curvim.context")
    project_root = context.get_project_root()
  end

  local config = M.load(project_root)
  if config and config.instructions then
    return config.instructions
  end
  return nil
end

---Clear cache (e.g., after config file change)
function M.clear_cache()
  M.cache = {}
end

---Check if project has a config file
---@param project_root? string
---@return boolean, string? has_config, filepath
function M.has_config(project_root)
  if not project_root then
    local context = require("curvim.context")
    project_root = context.get_project_root()
  end

  for _, filename in ipairs(CONFIG_FILES) do
    local filepath = project_root .. "/" .. filename
    if vim.fn.filereadable(filepath) == 1 then
      return true, filepath
    end
  end

  return false, nil
end

---Create a default project config file
---@param project_root? string
---@param format? "json"|"text" Default format
---@return boolean, string?
function M.create_default(project_root, format)
  if not project_root then
    local context = require("curvim.context")
    project_root = context.get_project_root()
  end

  format = format or "json"

  local filepath, content

  if format == "json" then
    filepath = project_root .. "/curvim.json"
    content = vim.json.encode({
      instructions = "You are working on this project. Follow best practices and maintain consistency with the existing codebase.",
      -- model = "claude-3-5-sonnet",
      -- mode = "agent",
      context_files = {
        "README.md",
      },
    })
    -- Pretty print
    content = content:gsub(",", ",\n  "):gsub("{", "{\n  "):gsub("}", "\n}")
  else
    filepath = project_root .. "/.curvim"
    content = [[# Curvim Project Instructions
# These instructions are included in every prompt to the AI.

You are working on this project. Follow best practices and maintain consistency with the existing codebase.

## Project-specific guidelines:
# Add your guidelines here
]]
  end

  local file = io.open(filepath, "w")
  if not file then
    return false, "Could not create config file"
  end

  file:write(content)
  file:close()

  -- Clear cache
  M.cache[project_root] = nil

  return true, filepath
end

---Show project config info
function M.show()
  local context = require("curvim.context")
  local project_root = context.get_project_root()

  local has, filepath = M.has_config(project_root)
  local config = M.load(project_root)

  local lines = {
    "Curvim Project Config",
    string.rep("─", 40),
    "",
    "Project: " .. vim.fn.fnamemodify(project_root, ":~"),
    "",
  }

  if has then
    table.insert(lines, "Config file: " .. vim.fn.fnamemodify(filepath, ":t"))
    table.insert(lines, "")

    if config then
      if config.instructions then
        local preview = config.instructions:sub(1, 100):gsub("\n", " ")
        if #config.instructions > 100 then
          preview = preview .. "..."
        end
        table.insert(lines, "Instructions: " .. preview)
      end

      if config.model then
        table.insert(lines, "Model: " .. config.model)
      end

      if config.mode then
        table.insert(lines, "Default mode: " .. config.mode)
      end

      if config.context_files and #config.context_files > 0 then
        table.insert(lines, "Context files: " .. table.concat(config.context_files, ", "))
      end
    end
  else
    table.insert(lines, "No project config found.")
    table.insert(lines, "")
    table.insert(lines, "Create one with :CurvimInitProject")
  end

  vim.notify(table.concat(lines, "\n"), vim.log.levels.INFO)
end

return M
