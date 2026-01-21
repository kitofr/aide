---@class CurvimConfig
---@field backend string Backend to use (cursor, claude, aider, etc.)
---@field cli CurvimCliConfig
---@field ui CurvimUiConfig
---@field keymaps CurvimKeymapsConfig
---@field model? string

---@class CurvimCliConfig
---@field command string
---@field args string[]
---@field timeout number
---@field output_format "stream-json"|"json"

---@class CurvimUiConfig
---@field layout "split"|"float"
---@field split_width number
---@field split_position "right"|"left"
---@field float_width number
---@field float_height number
---@field border string
---@field icons CurvimIcons

---@class CurvimIcons
---@field ask string
---@field plan string
---@field agent string
---@field thinking string
---@field error string
---@field success string
---@field pending string

---@class CurvimKeymapsConfig
---@field toggle string
---@field cycle_mode string
---@field send string
---@field cancel string
---@field apply string
---@field reject string
---@field apply_all string
---@field reject_all string

local M = {}

---@type CurvimConfig
M.defaults = {
  backend = "cursor", -- only cursor is implemented for now
  cli = {
    command = "agent",
    args = {},
    timeout = 120000, -- 2 minutes
    output_format = "stream-json", -- prefer streaming, fallback to json
  },
  ui = {
    layout = "split",
    split_width = 60,
    split_position = "right",
    float_width = 0.4,
    float_height = 0.8,
    border = "rounded",
    icons = {
      ask = "󰘥 ",
      plan = "󰙅 ",
      agent = "󰚩 ",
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
  model = nil, -- use CLI default
}

---@type CurvimConfig
M.options = vim.deepcopy(M.defaults)

---Merge user config with defaults
---@param opts? table
---@return CurvimConfig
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
---@return CurvimConfig
function M.get()
  return M.options
end

return M
