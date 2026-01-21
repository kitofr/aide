---Statusline components for Curvim
---Provides functions for integration with lualine, heirline, etc.

local M = {}

---@type table Mode icons and labels
local MODE_INFO = {
  ask = { icon = "󰘥", label = "Ask", color = "CurvimModeAsk" },
  plan = { icon = "󰙅", label = "Plan", color = "CurvimModePlan" },
  agent = { icon = "󰚩", label = "Agent", color = "CurvimModeAgent" },
}

---@type table Status icons
local STATUS_ICONS = {
  thinking = "󰔟",
  idle = "",
  error = "",
  success = "",
}

---Get current mode with icon
---@return string
function M.mode()
  local ui = require("curvim.ui")
  local info = MODE_INFO[ui.current_mode] or MODE_INFO.ask
  return info.icon .. " " .. info.label
end

---Get current mode icon only
---@return string
function M.mode_icon()
  local ui = require("curvim.ui")
  local info = MODE_INFO[ui.current_mode] or MODE_INFO.ask
  return info.icon
end

---Get current mode label only
---@return string
function M.mode_label()
  local ui = require("curvim.ui")
  local info = MODE_INFO[ui.current_mode] or MODE_INFO.ask
  return info.label
end

---Get current status icon
---@return string
function M.status()
  local backend = require("curvim.backend")
  local ui = require("curvim.ui")

  if backend.is_running() then
    return STATUS_ICONS.thinking
  elseif ui.is_open() then
    return STATUS_ICONS.idle
  end
  return ""
end

---Check if curvim is active (panel open or request running)
---@return boolean
function M.is_active()
  local backend = require("curvim.backend")
  local ui = require("curvim.ui")
  return ui.is_open() or backend.is_running()
end

---Get session info string
---@return string
function M.session()
  local context = require("curvim.context")
  local session = require("curvim.session")

  local root = context.get_project_root()
  local session_id = session.get(root)

  if session_id then
    -- Truncate session ID for display
    local short_id = session_id:sub(1, 8)
    return "󰆓 " .. short_id
  end
  return ""
end

---Get conversation count for current project
---@return string
function M.conversation_count()
  local context = require("curvim.context")
  local session = require("curvim.session")

  local root = context.get_project_root()
  local count = session.get_conversation_count(root)

  if count > 0 then
    return "󰭻 " .. count
  end
  return ""
end

---Get combined component string (for simple statusline use)
---@return string
function M.component()
  if not M.is_active() then
    return ""
  end

  local parts = {}

  -- Mode
  table.insert(parts, M.mode())

  -- Status indicator
  local status = M.status()
  if status ~= "" then
    table.insert(parts, status)
  end

  return table.concat(parts, " ")
end

---Get full component with session info
---@return string
function M.full()
  if not M.is_active() then
    return ""
  end

  local parts = {}

  table.insert(parts, M.mode())

  local status = M.status()
  if status ~= "" then
    table.insert(parts, status)
  end

  local sess = M.session()
  if sess ~= "" then
    table.insert(parts, sess)
  end

  return table.concat(parts, " ")
end

---Get highlight group for current mode
---@return string
function M.mode_highlight()
  local ui = require("curvim.ui")
  local info = MODE_INFO[ui.current_mode] or MODE_INFO.ask
  return info.color
end

---Lualine component configuration
---@return table
function M.lualine()
  return {
    function()
      return M.component()
    end,
    cond = M.is_active,
    color = function()
      local hl = M.mode_highlight()
      local ok, colors = pcall(vim.api.nvim_get_hl, 0, { name = hl })
      if ok and colors.fg then
        return { fg = string.format("#%06x", colors.fg) }
      end
      return nil
    end,
  }
end

---Heirline component configuration
---@return table
function M.heirline()
  return {
    condition = M.is_active,
    provider = M.component,
    hl = function()
      return M.mode_highlight()
    end,
  }
end

return M
