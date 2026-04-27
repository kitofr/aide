---Statusline Generation
---Handles panel and input statusline/winbar formatting
---
---Responsibilities:
--- - Generate panel statusline with mode, status, model
--- - Generate input winbar with token count
--- - Mode indicators and icons
--- - Activity/progress formatting
---
---Does NOT handle:
--- - State management (see state.lua)
--- - Updating windows (caller's responsibility)
---
---@module aide.ui.statusline

local M = {}

-- Mode configuration
local MODE_LABELS = {
  ask = "Ask",
  plan = "Plan",
  agent = "Agent",
  debug = "Debug",
}

-- Spinner animation frames
local SPINNER_FRAMES = { "⠋", "⠙", "⠹", "⠸", "⠼", "⠴", "⠦", "⠧", "⠇", "⠏" }

---Get icon for mode
---@param mode string Mode name
---@return string icon
local function get_mode_icon(mode)
  local icons = {
    ask = "💬",
    plan = "📋",
    agent = "🤖",
    debug = "🐛",
  }
  return icons[mode] or "❓"
end

---Generate panel statusline
---@param opts table Options: mode, is_done, is_busy, is_thinking, activity, model_display, loop_state, spinner_frame
---@return string statusline Formatted statusline string
function M.get_panel_statusline(opts)
  local left = {}
  local right = {}

  -- Left: mode badge (always first)
  local icon = get_mode_icon(opts.mode)
  local label = MODE_LABELS[opts.mode] or opts.mode
  table.insert(left, "%#AideMode" .. label .. "#  " .. icon .. label .. "  %*")

  -- Left: loop progress (takes priority over generic busy indicator)
  if opts.loop_state then
    local ls = opts.loop_state
    local short = ls.task:sub(1, 30) .. (ls.task:len() > 30 and "…" or "")
    local spinner = SPINNER_FRAMES[opts.spinner_frame] or SPINNER_FRAMES[1]
    table.insert(
      left,
      "%#DiagnosticInfo# " .. spinner .. string.format(" task %d/%d: %s ", ls.current, ls.total, short) .. "%*"
    )
  -- Left: status indicator (done / busy / thinking)
  elseif opts.is_done and not opts.is_busy then
    local activity = opts.activity or "done"
    table.insert(left, "%#DiagnosticOk# ✓ " .. activity .. " %*")
  elseif opts.is_busy or opts.is_thinking then
    local spinner = SPINNER_FRAMES[opts.spinner_frame] or SPINNER_FRAMES[1]
    local activity = opts.activity or "working"
    table.insert(left, "%#DiagnosticInfo# " .. spinner .. " " .. activity .. " %*")
  end

  -- Left: model
  if opts.model_display then
    table.insert(left, "%#AideStlModel# " .. opts.model_display .. " %*")
  end

  -- Right: compact help hint
  table.insert(right, "%#AideStlHints# ? help %*")

  return table.concat(left, "%#AideStlSep#│%*") .. "%=" .. table.concat(right, "")
end

---Generate input winbar with token count
---@param prompt string Input prompt text
---@return string winbar Formatted winbar string
function M.get_input_winbar(prompt)
  local tokens = require("aide.tokens")
  local token_count = tokens.estimate(prompt)
  local max_context = 128000 -- Default max context

  -- Show warning if approaching limit
  local color = "Normal"
  if token_count > max_context * 0.8 then
    color = "WarningMsg"
  elseif token_count > max_context * 0.6 then
    color = "DiagnosticWarn"
  end

  return string.format("%%#%s# ~%d tokens %%*", color, token_count)
end

return M
