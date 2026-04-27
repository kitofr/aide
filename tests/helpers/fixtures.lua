---Test fixtures and helpers
local M = {}

---Create a temporary file with content
---@param content string
---@param suffix? string File suffix (e.g., ".lua")
---@return string path
function M.create_temp_file(content, suffix)
  suffix = suffix or ".txt"
  local path = vim.fn.tempname() .. suffix
  local file = io.open(path, "w")
  if file then
    file:write(content)
    file:close()
  end
  return path
end

---Create a temporary directory
---@return string path
function M.create_temp_dir()
  local path = vim.fn.tempname()
  vim.fn.mkdir(path, "p")
  return path
end

---Clean up a path (file or directory)
---@param path string
function M.cleanup_path(path)
  if vim.fn.isdirectory(path) == 1 then
    vim.fn.delete(path, "rf")
  elseif vim.fn.filereadable(path) == 1 then
    vim.fn.delete(path)
  end
end

---Create a test buffer with content
---@param lines string[]
---@param filetype? string
---@return number bufnr
function M.create_test_buffer(lines, filetype)
  local buf = vim.api.nvim_create_buf(false, true)
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, lines)
  if filetype then
    vim.bo[buf].filetype = filetype
  end
  return buf
end

---Sample context for testing
---@return AideContext
function M.sample_context()
  return {
    file_path = "/tmp/test.lua",
    file_type = "lua",
    project_root = "/tmp",
    buffer_content = "local x = 1\nprint(x)",
    cursor_position = { 1, 0 },
    selection = nil,
  }
end

---Sample request for testing
---@param mode? string
---@return AideRequest
function M.sample_request(mode)
  return {
    mode = mode or "ask",
    prompt = "test prompt",
    context = M.sample_context(),
  }
end

---Wait for condition with timeout
---@param condition function
---@param timeout_ms? number
---@param interval_ms? number
---@return boolean success
function M.wait_for(condition, timeout_ms, interval_ms)
  timeout_ms = timeout_ms or 1000
  interval_ms = interval_ms or 50
  local elapsed = 0

  while elapsed < timeout_ms do
    if condition() then
      return true
    end
    vim.wait(interval_ms)
    elapsed = elapsed + interval_ms
  end

  return false
end

return M
