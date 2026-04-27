---Window and Buffer Management
---Handles creation and lifecycle of Aide windows and buffers
---
---Responsibilities:
--- - Create and find buffers (panel, input)
--- - Create windows (split, float, zen layouts)
--- - Window/buffer lifecycle management
--- - Layout configuration
---
---Does NOT handle:
--- - Rendering content (see render.lua)
--- - Keymaps (see keymaps.lua)
--- - State management (see state.lua)
---
---@module aide.ui.window

local config = require("aide.config")
local state = require("aide.ui.state")

local M = {}

---Check if a window is an Aide window (panel or input)
---@param win number Window handle
---@return boolean
function M.is_aide_window(win)
  local s = state.get()
  return win == s.panel_win or win == s.input_win
end

---Find buffer by name pattern
---@param pattern string Pattern to match buffer name
---@return number? bufnr Buffer number if found
function M.find_buffer_by_name(pattern)
  for _, buf in ipairs(vim.api.nvim_list_bufs()) do
    if vim.api.nvim_buf_is_valid(buf) then
      local buf_name = vim.api.nvim_buf_get_name(buf)
      if buf_name:match(pattern) then
        return buf
      end
    end
  end
  return nil
end

---Find window displaying a buffer
---@param buf number Buffer number
---@return number? winnr Window number if found
function M.find_window_for_buffer(buf)
  for _, win in ipairs(vim.api.nvim_list_wins()) do
    if vim.api.nvim_win_is_valid(win) then
      if vim.api.nvim_win_get_buf(win) == buf then
        return win
      end
    end
  end
  return nil
end

---Create the chat panel buffer
---Reuses existing buffer if found
---@return number bufnr
function M.create_panel_buffer()
  -- Reuse existing buffer if found
  local existing = M.find_buffer_by_name("aide://chat")
  if existing and vim.api.nvim_buf_is_valid(existing) then
    vim.bo[existing].modifiable = false
    return existing
  end

  local buf = vim.api.nvim_create_buf(false, true)

  vim.bo[buf].buftype = "nofile"
  vim.bo[buf].bufhidden = "hide"
  vim.bo[buf].swapfile = false
  -- Use a custom filetype so markdown LSPs/linters (markdownlint, etc.) don't attach.
  -- The FileType autocmd in plugin/aide.lua links the syntax to markdown for highlighting.
  vim.bo[buf].filetype = "aide"
  vim.bo[buf].modifiable = false

  pcall(vim.api.nvim_buf_set_name, buf, "aide://chat")

  return buf
end

---Create the input buffer
---Reuses existing buffer if found
---@return number bufnr
function M.create_input_buffer()
  -- Reuse existing buffer if found
  local existing = M.find_buffer_by_name("aide://input")
  if existing and vim.api.nvim_buf_is_valid(existing) then
    return existing
  end

  local buf = vim.api.nvim_create_buf(false, true)

  vim.bo[buf].buftype = "nofile"
  vim.bo[buf].bufhidden = "hide"
  vim.bo[buf].swapfile = false
  vim.bo[buf].filetype = "aide-input"

  -- Enable completion
  vim.bo[buf].omnifunc = "v:lua.require'aide.ui.input'.complete"

  pcall(vim.api.nvim_buf_set_name, buf, "aide://input")

  return buf
end

---Apply window padding (foldcolumn for left margin)
---@param win number Window handle
local function apply_window_padding(win)
  local cfg = config.get()
  if cfg.ui.padding then
    vim.wo[win].foldcolumn = "2"
  end
end

---Lock an Aide window (make it non-modifiable outside insert mode)
---@param win number Window handle
local function lock_aide_window(win)
  vim.wo[win].number = false
  vim.wo[win].relativenumber = false
  vim.wo[win].signcolumn = "no"
  vim.wo[win].wrap = true
  vim.wo[win].linebreak = true
  vim.wo[win].breakindent = true
  vim.wo[win].conceallevel = 2
  vim.wo[win].concealcursor = "nc"
end

---Create split layout windows
---@param panel_buf number Panel buffer
---@param input_buf number Input buffer
---@return number panel_win, number input_win
function M.create_split_layout(panel_buf, input_buf)
  local cfg = config.get()

  -- Determine split direction and size
  local split_pos = cfg.ui.split_position or "right"
  local split_width = cfg.ui.split_width or 60

  -- Create the main panel window
  local split_cmd
  if split_pos == "left" then
    split_cmd = string.format("topleft %dvs", split_width)
  elseif split_pos == "right" then
    split_cmd = string.format("botright %dvs", split_width)
  elseif split_pos == "top" then
    split_cmd = string.format("topleft %dsp", split_width)
  else -- bottom
    split_cmd = string.format("botright %dsp", split_width)
  end

  vim.cmd(split_cmd)
  local panel_win = vim.api.nvim_get_current_win()
  vim.api.nvim_win_set_buf(panel_win, panel_buf)

  apply_window_padding(panel_win)
  lock_aide_window(panel_win)

  -- Create input window below panel
  local input_height = cfg.ui.input_height or 5
  vim.cmd(string.format("botright %dsp", input_height))
  local input_win = vim.api.nvim_get_current_win()
  vim.api.nvim_win_set_buf(input_win, input_buf)

  apply_window_padding(input_win)

  -- Update state
  local s = state.get()
  s.panel_win = panel_win
  s.panel_buf = panel_buf
  s.input_win = input_win
  s.input_buf = input_buf

  return panel_win, input_win
end

---Create float layout windows
---@param panel_buf number Panel buffer
---@param input_buf number Input buffer
---@return number panel_win, number input_win
function M.create_float_layout(panel_buf, input_buf)
  local cfg = config.get()

  local width = math.floor(vim.o.columns * (cfg.ui.float_width or 0.4))
  local height = math.floor(vim.o.lines * (cfg.ui.float_height or 0.8))

  local col = vim.o.columns - width - 2
  local row = 2

  -- Input height
  local input_height = cfg.ui.input_height or 5
  local panel_height = height - input_height - 1

  -- Create panel window
  local panel_win = vim.api.nvim_open_win(panel_buf, true, {
    relative = "editor",
    width = width,
    height = panel_height,
    col = col,
    row = row,
    style = "minimal",
    border = cfg.ui.border or "rounded",
    title = " Aide ",
    title_pos = "center",
  })

  apply_window_padding(panel_win)
  lock_aide_window(panel_win)

  -- Create input window
  local input_win = vim.api.nvim_open_win(input_buf, true, {
    relative = "editor",
    width = width,
    height = input_height,
    col = col,
    row = row + panel_height + 1,
    style = "minimal",
    border = cfg.ui.border or "rounded",
  })

  apply_window_padding(input_win)

  -- Update state
  local s = state.get()
  s.panel_win = panel_win
  s.panel_buf = panel_buf
  s.input_win = input_win
  s.input_buf = input_buf

  return panel_win, input_win
end

---Close Aide windows
function M.close_windows()
  local s = state.get()

  if s.panel_win and vim.api.nvim_win_is_valid(s.panel_win) then
    vim.api.nvim_win_close(s.panel_win, true)
  end

  if s.input_win and vim.api.nvim_win_is_valid(s.input_win) then
    vim.api.nvim_win_close(s.input_win, true)
  end

  s.panel_win = nil
  s.input_win = nil
end

---Check if Aide UI is currently open
---@return boolean
function M.is_open()
  local s = state.get()
  return s.panel_win ~= nil
    and vim.api.nvim_win_is_valid(s.panel_win)
    and s.input_win ~= nil
    and vim.api.nvim_win_is_valid(s.input_win)
end

return M
