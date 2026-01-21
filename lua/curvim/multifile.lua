---Multi-file Context Manager for Curvim
---Manages multiple files as context for AI requests

-- Use vim.uv (0.10+) with fallback to vim.loop (0.9.x)
local uv = vim.uv or vim.loop

local M = {}

---@class CurvimFileContext
---@field path string Absolute file path
---@field relative string Relative path from project root
---@field content string? File content (lazy loaded)
---@field language string? Detected language
---@field lines number? Line count
---@field size number? File size in bytes
---@field added_at number Timestamp when added

---@type CurvimFileContext[]
M.files = {}

---@type string? Current project root
M.project_root = nil

---Maximum total context size (in characters)
M.max_context_size = 100000 -- ~100KB

---Get file language from extension
---@param path string
---@return string
local function get_language(path)
  local ext = vim.fn.fnamemodify(path, ":e")
  local lang_map = {
    lua = "lua", py = "python", js = "javascript", ts = "typescript",
    jsx = "jsx", tsx = "tsx", rs = "rust", go = "go", rb = "ruby",
    java = "java", c = "c", cpp = "cpp", h = "c", hpp = "cpp",
    cs = "csharp", php = "php", swift = "swift", kt = "kotlin",
    sh = "bash", sql = "sql", json = "json", yaml = "yaml",
    yml = "yaml", toml = "toml", xml = "xml", html = "html",
    css = "css", md = "markdown", vim = "vim",
  }
  return lang_map[ext] or ext
end

---Get project root
---@return string
local function get_project_root()
  if M.project_root then
    return M.project_root
  end

  local context = require("curvim.context")
  M.project_root = context.get_project_root()
  return M.project_root
end

---Make path relative to project root
---@param path string
---@return string
local function make_relative(path)
  local root = get_project_root()
  if path:sub(1, #root) == root then
    return path:sub(#root + 2)
  end
  return path
end

---Read file content
---@param path string
---@return string?, string?
local function read_file(path)
  local stat = uv.fs_stat(path)
  if not stat then
    return nil, "File not found"
  end

  if stat.size > 500000 then -- 500KB limit per file
    return nil, "File too large"
  end

  local file = io.open(path, "r")
  if not file then
    return nil, "Cannot read file"
  end

  local content = file:read("*a")
  file:close()
  return content, nil
end

---Add a file to the context
---@param path string File path (absolute or relative)
---@return boolean, string?
function M.add(path)
  -- Resolve to absolute path
  local abs_path
  if path:match("^/") then
    abs_path = path
  elseif path:match("^~") then
    abs_path = vim.fn.expand(path)
  else
    abs_path = get_project_root() .. "/" .. path
  end

  abs_path = vim.fn.fnamemodify(abs_path, ":p")

  -- Check if already added
  for _, file in ipairs(M.files) do
    if file.path == abs_path then
      return true, nil -- Already in context
    end
  end

  -- Verify file exists
  local stat = vim.loop.fs_stat(abs_path)
  if not stat then
    return false, "File not found: " .. path
  end

  if stat.type ~= "file" then
    return false, "Not a file: " .. path
  end

  -- Add to context
  local file_ctx = {
    path = abs_path,
    relative = make_relative(abs_path),
    content = nil, -- Lazy load
    language = get_language(abs_path),
    lines = nil,
    size = stat.size,
    added_at = os.time(),
  }

  table.insert(M.files, file_ctx)
  return true, nil
end

---Add multiple files (glob pattern or list)
---@param pattern string|string[]
---@return number, string[] Added count and errors
function M.add_many(pattern)
  local paths = {}

  if type(pattern) == "table" then
    paths = pattern
  else
    -- Expand glob
    local root = get_project_root()
    local full_pattern = root .. "/" .. pattern
    paths = vim.fn.glob(full_pattern, false, true)
  end

  local count = 0
  local errors = {}

  for _, path in ipairs(paths) do
    local ok, err = M.add(path)
    if ok then
      count = count + 1
    elseif err then
      table.insert(errors, err)
    end
  end

  return count, errors
end

---Add current buffer to context
---@return boolean, string?
function M.add_current()
  local path = vim.api.nvim_buf_get_name(0)
  if path == "" then
    return false, "Buffer has no file"
  end
  return M.add(path)
end

---Add all open buffers to context
---@return number Number added
function M.add_open_buffers()
  local count = 0
  for _, buf in ipairs(vim.api.nvim_list_bufs()) do
    if vim.api.nvim_buf_is_loaded(buf) then
      local path = vim.api.nvim_buf_get_name(buf)
      if path ~= "" then
        local ok = M.add(path)
        if ok then
          count = count + 1
        end
      end
    end
  end
  return count
end

---Remove a file from context
---@param path string
---@return boolean
function M.remove(path)
  local abs_path = vim.fn.fnamemodify(path, ":p")

  for i, file in ipairs(M.files) do
    if file.path == abs_path or file.relative == path then
      table.remove(M.files, i)
      return true
    end
  end

  return false
end

---Clear all files from context
function M.clear()
  M.files = {}
end

---Get list of files in context
---@return CurvimFileContext[]
function M.list()
  return M.files
end

---Get list of relative paths
---@return string[]
function M.list_paths()
  local paths = {}
  for _, file in ipairs(M.files) do
    table.insert(paths, file.relative)
  end
  return paths
end

---Check if a file is in context
---@param path string
---@return boolean
function M.has(path)
  local abs_path = vim.fn.fnamemodify(path, ":p")
  for _, file in ipairs(M.files) do
    if file.path == abs_path or file.relative == path then
      return true
    end
  end
  return false
end

---Get file content (lazy loads)
---@param file CurvimFileContext
---@return string?
local function get_content(file)
  if file.content then
    return file.content
  end

  local content, err = read_file(file.path)
  if content then
    file.content = content
    file.lines = #vim.split(content, "\n")
  end

  return content
end

---Build context string for all files
---@param max_size? number Maximum total size
---@return string
function M.build_context(max_size)
  max_size = max_size or M.max_context_size

  local parts = {}
  local total_size = 0

  for _, file in ipairs(M.files) do
    local content = get_content(file)
    if content then
      local formatted = string.format(
        "File: %s\n```%s\n%s\n```",
        file.relative,
        file.language or "",
        content
      )

      if total_size + #formatted <= max_size then
        table.insert(parts, formatted)
        total_size = total_size + #formatted
      else
        -- Truncate or skip
        local remaining = max_size - total_size
        if remaining > 200 then
          local truncated = content:sub(1, remaining - 100)
          local formatted_truncated = string.format(
            "File: %s (truncated)\n```%s\n%s\n... [truncated]\n```",
            file.relative,
            file.language or "",
            truncated
          )
          table.insert(parts, formatted_truncated)
        end
        break
      end
    end
  end

  return table.concat(parts, "\n\n")
end

---Get context summary
---@return table
function M.summary()
  local total_lines = 0
  local total_size = 0

  for _, file in ipairs(M.files) do
    total_size = total_size + (file.size or 0)
    if file.lines then
      total_lines = total_lines + file.lines
    end
  end

  return {
    file_count = #M.files,
    total_lines = total_lines,
    total_size = total_size,
    files = M.list_paths(),
  }
end

---Show file picker using vim.ui.select
function M.pick_remove()
  local files = M.list()

  if #files == 0 then
    vim.notify("Curvim: No files in context", vim.log.levels.INFO)
    return
  end

  local items = {}
  local lookup = {}

  for _, file in ipairs(files) do
    local display = file.relative
    table.insert(items, display)
    lookup[display] = file.path
  end

  vim.ui.select(items, {
    prompt = "Remove from Context:",
  }, function(choice)
    if choice then
      M.remove(lookup[choice])
      vim.notify("Curvim: Removed " .. choice .. " from context", vim.log.levels.INFO)
    end
  end)
end

---Display current context in floating window
function M.show()
  local summary = M.summary()

  if summary.file_count == 0 then
    vim.notify("Curvim: No files in context", vim.log.levels.INFO)
    return
  end

  local lines = {
    "Curvim Multi-file Context",
    string.rep("─", 40),
    string.format("Files: %d | Lines: %d | Size: %.1fKB",
      summary.file_count,
      summary.total_lines,
      summary.total_size / 1024
    ),
    "",
  }

  for _, file in ipairs(M.files) do
    local line = string.format("  %s (%s)", file.relative, file.language or "?")
    table.insert(lines, line)
  end

  table.insert(lines, "")
  table.insert(lines, "Press 'a' to add, 'd' to remove, 'c' to clear, 'q' to close")

  -- Create floating window
  local buf = vim.api.nvim_create_buf(false, true)
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, lines)
  vim.bo[buf].modifiable = false
  vim.bo[buf].buftype = "nofile"

  local width = 50
  local height = #lines
  local win = vim.api.nvim_open_win(buf, true, {
    relative = "editor",
    width = width,
    height = height,
    col = (vim.o.columns - width) / 2,
    row = (vim.o.lines - height) / 2,
    style = "minimal",
    border = "rounded",
    title = " Context Files ",
    title_pos = "center",
  })

  -- Keymaps
  local opts = { buffer = buf, noremap = true, silent = true }

  vim.keymap.set("n", "q", function()
    vim.api.nvim_win_close(win, true)
  end, opts)

  vim.keymap.set("n", "a", function()
    vim.api.nvim_win_close(win, true)
    vim.ui.input({ prompt = "Add file: " }, function(input)
      if input and input ~= "" then
        local ok, err = M.add(input)
        if ok then
          vim.notify("Curvim: Added " .. input, vim.log.levels.INFO)
        else
          vim.notify("Curvim: " .. (err or "Failed"), vim.log.levels.ERROR)
        end
      end
    end)
  end, opts)

  vim.keymap.set("n", "d", function()
    vim.api.nvim_win_close(win, true)
    M.pick_remove()
  end, opts)

  vim.keymap.set("n", "c", function()
    M.clear()
    vim.api.nvim_win_close(win, true)
    vim.notify("Curvim: Context cleared", vim.log.levels.INFO)
  end, opts)
end

return M
