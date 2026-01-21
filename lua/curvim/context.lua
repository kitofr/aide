---Context extraction for Curvim
---Handles project root detection, buffer context, and selection extraction

-- Use vim.uv (0.10+) with fallback to vim.loop (0.9.x)
local uv = vim.uv or vim.loop

local M = {}

---@class CurvimContext
---@field project_root string
---@field file_path? string
---@field file_type? string
---@field selection? CurvimSelection
---@field buffer_content? string

---@class CurvimSelection
---@field start_line number
---@field end_line number
---@field start_col number
---@field end_col number
---@field text string

---Find git root from a starting path
---@param start_path string
---@return string?
local function find_git_root(start_path)
  local path = start_path
  local max_depth = 50 -- prevent infinite loops

  for _ = 1, max_depth do
    local git_dir = path .. "/.git"
    local stat = uv.fs_stat(git_dir)
    if stat then
      return path
    end

    local parent = vim.fn.fnamemodify(path, ":h")
    if parent == path then
      break -- reached filesystem root
    end
    path = parent
  end

  return nil
end

---Get project root (git root or cwd)
---@param buf? number Buffer number (defaults to current buffer)
---@return string
function M.get_project_root(buf)
  buf = buf or vim.api.nvim_get_current_buf()

  -- Try to get file path from buffer
  local file_path = vim.api.nvim_buf_get_name(buf)
  local start_dir

  if file_path and file_path ~= "" then
    start_dir = vim.fn.fnamemodify(file_path, ":p:h")
  else
    start_dir = vim.fn.getcwd()
  end

  -- Try git root first
  local git_root = find_git_root(start_dir)
  if git_root then
    return git_root
  end

  -- Fallback to cwd
  return vim.fn.getcwd()
end

---Get visual selection text
---@return CurvimSelection?
function M.get_visual_selection()
  local mode = vim.fn.mode()

  -- Check if we're in visual mode or just exited from it
  local start_pos, end_pos

  if mode:match("[vV\22]") then
    -- Currently in visual mode
    start_pos = vim.fn.getpos("v")
    end_pos = vim.fn.getpos(".")
  else
    -- Check visual marks (after visual mode)
    start_pos = vim.fn.getpos("'<")
    end_pos = vim.fn.getpos("'>")

    -- No valid selection
    if start_pos[2] == 0 and end_pos[2] == 0 then
      return nil
    end
  end

  -- Normalize positions (start before end)
  local start_line = math.min(start_pos[2], end_pos[2])
  local end_line = math.max(start_pos[2], end_pos[2])
  local start_col = start_pos[3]
  local end_col = end_pos[3]

  if start_pos[2] > end_pos[2] then
    start_col, end_col = end_col, start_col
  end

  -- Get lines
  local lines = vim.api.nvim_buf_get_lines(0, start_line - 1, end_line, false)
  if #lines == 0 then
    return nil
  end

  local text = table.concat(lines, "\n")

  return {
    start_line = start_line,
    end_line = end_line,
    start_col = start_col,
    end_col = end_col,
    text = text,
  }
end

---Get current buffer context
---@param buf? number Buffer number (defaults to current buffer)
---@param include_content? boolean Include full buffer content
---@return CurvimContext
function M.get_context(buf, include_content)
  buf = buf or vim.api.nvim_get_current_buf()

  local file_path = vim.api.nvim_buf_get_name(buf)
  local file_type = vim.bo[buf].filetype

  local context = {
    project_root = M.get_project_root(buf),
    file_path = file_path ~= "" and file_path or nil,
    file_type = file_type ~= "" and file_type or nil,
    selection = M.get_visual_selection(),
    buffer_content = nil,
  }

  if include_content then
    local lines = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
    context.buffer_content = table.concat(lines, "\n")
  end

  return context
end

return M
