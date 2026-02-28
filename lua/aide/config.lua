---@class AideConfig
---@field backend string Backend to use (cursor, claude, aider, etc.)
---@field cli AideCliConfig
---@field ui AideUiConfig
---@field keymaps AideKeymapsConfig
---@field notifications AideNotificationsConfig
---@field loop AideLoopConfig
---@field context_budget number Warn when estimated tokens exceed this limit
---@field model? string
---@field debug boolean Enable debug logging
---@field prompt_log boolean Log prompts and responses to disk (cache dir)

---@class AideCliConfig
---@field command string
---@field args string[]
---@field timeout number
---@field output_format "stream-json"|"json"
---@field auto_approve_mcp boolean Auto-approve MCP servers
---@field force_tools boolean Force allow tools without confirmation

---@class AideUiConfig
---@field layout "split"|"float"
---@field split_width number
---@field split_position "right"|"left"
---@field float_width number
---@field float_height number
---@field border string
---@field input_height number Height of the input window (in lines)
---@field inline_diff_threshold number Use inline conflict markers when file edits ≤ this (0 = always use review UI)
---@field icons AideIcons

---@class AideIcons
---@field ask string
---@field plan string
---@field agent string
---@field thinking string
---@field error string
---@field success string
---@field pending string

---@class AideKeymapsConfig
---@field toggle string
---@field cycle_mode string
---@field send string
---@field cancel string
---@field apply string
---@field reject string
---@field apply_all string
---@field reject_all string

---@class AideNotificationsConfig
---@field enabled boolean Enable desktop notifications when unfocused
---@field sound boolean Play sound with notifications (macOS)
---@field on_complete boolean Notify when task completes
---@field on_error boolean Notify on errors
---@field min_duration number Minimum task duration (seconds) before sending a notification

---@class AideLoopConfig
---@field mode "ask"|"plan"|"agent" Default mode for loop tasks
---@field stop_on_error boolean Halt the loop if a task errors
---@field confirm_each boolean Ask user to confirm before each task
---@field max_tasks number Safety cap on number of tasks per loop run

local M = {}

---@type AideConfig
M.defaults = {
  backend = "cursor", -- only cursor is implemented for now
  debug = false, -- enable debug logging
  cli = {
    command = "agent",
    args = {},
    timeout = 300000, -- 5 minutes (increase for complex tasks)
    output_format = "stream-json", -- prefer streaming, fallback to json
    auto_approve_mcp = true, -- auto-approve MCP servers
    force_tools = true, -- force allow tools without confirmation
  },
  ui = {
    layout = "split",
    split_width = 60,
    split_position = "right",
    float_width = 0.4,
    float_height = 0.8,
    border = "rounded",
    input_height = 5, -- height of the prompt input window (lines)
    inline_diff_threshold = 1, -- use inline conflict markers when ≤ N files edited (0 = disabled)
    icons = {
      ask = "󰘥 ",
      plan = "󰙅 ",
      agent = "󰚩 ",
      debug = " ",
      thinking = "󰔟 ",
      error = " ",
      success = " ",
      pending = "󰦖 ",
    },
  },
  keymaps = {
    toggle = "<leader>cc",
    cycle_mode = "<S-Tab>",
    send = "<CR>",
    cancel = "<C-c>",
    apply = "a",
    reject = "x",
    apply_all = "A",
    reject_all = "X",
  },
  notifications = {
    enabled = true, -- enable desktop notifications when Neovim loses focus
    sound = true, -- play sound with notifications (macOS)
    on_complete = true, -- notify when task completes
    on_error = true, -- notify on errors
    min_duration = 10, -- only notify for tasks that took longer than this (seconds)
  },
  loop = {
    mode = "agent", -- default mode for Wiggum loop tasks
    stop_on_error = true, -- halt loop if a task errors
    confirm_each = false, -- ask before each task (safe mode)
    max_tasks = 50, -- safety cap
  },
  context_budget = 100000, -- warn when estimated prompt tokens exceed this
  model = nil, -- use CLI default
  prompt_log = false, -- log prompts and responses to stdpath("cache")/aide/prompts/
}

---@type AideConfig
M.options = vim.deepcopy(M.defaults)

---Merge user config with defaults
---@param opts? table
---@return AideConfig
function M.setup(opts)
  M.options = vim.tbl_deep_extend("force", vim.deepcopy(M.defaults), opts or {})
  M.validate()
  return M.options
end

---Validate configuration
function M.validate()
  local opts = M.options

  -- Validate backend
  vim.validate({
    ["backend"] = { opts.backend, "string" },
  })

  -- Validate CLI config
  vim.validate({
    ["cli.command"] = { opts.cli.command, "string" },
    ["cli.args"] = { opts.cli.args, "table" },
    ["cli.timeout"] = { opts.cli.timeout, "number" },
    ["cli.output_format"] = {
      opts.cli.output_format,
      function(v)
        return v == "stream-json" or v == "json"
      end,
      "stream-json or json",
    },
  })

  -- Validate UI config
  vim.validate({
    ["ui.layout"] = {
      opts.ui.layout,
      function(v)
        return v == "split" or v == "float"
      end,
      "split or float",
    },
    ["ui.split_width"] = { opts.ui.split_width, "number" },
    ["ui.split_position"] = {
      opts.ui.split_position,
      function(v)
        return v == "right" or v == "left"
      end,
      "right or left",
    },
  })
end

---Get current config
---@return AideConfig
function M.get()
  return M.options
end

---Check if debug mode is enabled
---@return boolean
function M.is_debug()
  return M.options.debug == true
end

---Log a debug message (only if debug mode enabled)
---@param msg string
---@param ... any Additional format arguments
function M.debug(msg, ...)
  if M.is_debug() then
    local formatted = string.format(msg, ...)
    vim.notify("[Aide Debug] " .. formatted, vim.log.levels.DEBUG)
  end
end

return M
