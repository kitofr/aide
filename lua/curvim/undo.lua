---Undo Stack for Curvim
---Tracks applied changes and allows reverting them

local storage = require("curvim.storage")

local M = {}

---@type boolean Whether stack has been loaded from disk
M.loaded = false

---@class CurvimChange
---@field id string Unique change ID
---@field file_path string Path to modified file
---@field original string Original content before change
---@field modified string Modified content after change
---@field timestamp number When change was applied
---@field description string? Description of the change

---@type CurvimChange[]
M.stack = {}

---@type number Maximum number of changes to keep
M.max_size = 50

---Generate a unique ID
---@return string
local function generate_id()
  return string.format("%s-%04x", os.time(), math.random(0, 0xFFFF))
end

---Load undo stack from disk (if not already loaded)
function M.load()
  if M.loaded then
    return
  end

  local stored = storage.load_undo_stack()
  if stored then
    M.stack = stored
  end
  M.loaded = true
end

---Save undo stack to disk
function M.save()
  storage.save_undo_stack(M.stack)
end

---Push a change onto the stack
---@param file_path string
---@param original string
---@param modified string
---@param description? string
---@return string Change ID
function M.push(file_path, original, modified, description)
  -- Ensure stack is loaded
  M.load()

  local change = {
    id = generate_id(),
    file_path = file_path,
    original = original,
    modified = modified,
    timestamp = os.time(),
    description = description,
  }

  table.insert(M.stack, change)

  -- Trim stack if too large
  while #M.stack > M.max_size do
    table.remove(M.stack, 1)
  end

  -- Persist to disk
  M.save()

  return change.id
end

---Get the most recent change for a file
---@param file_path string
---@return CurvimChange?
function M.get_latest(file_path)
  M.load()
  for i = #M.stack, 1, -1 do
    if M.stack[i].file_path == file_path then
      return M.stack[i]
    end
  end
  return nil
end

---Get a change by ID
---@param id string
---@return CurvimChange?, number?
function M.get(id)
  M.load()
  for i, change in ipairs(M.stack) do
    if change.id == id then
      return change, i
    end
  end
  return nil, nil
end

---Undo a specific change
---@param id string
---@return boolean, string?
function M.undo(id)
  local change, idx = M.get(id)
  if not change then
    return false, "Change not found: " .. id
  end

  -- Read current file content
  local file = io.open(change.file_path, "r")
  if not file then
    return false, "Cannot read file: " .. change.file_path
  end

  local current = file:read("*a")
  file:close()

  -- Verify the file still has the modified content
  -- (simple check - in practice might need fuzzy matching)
  if current ~= change.modified then
    vim.notify(
      "Curvim: File has been modified since change was applied. Undo anyway?",
      vim.log.levels.WARN
    )
  end

  -- Write original content back
  file = io.open(change.file_path, "w")
  if not file then
    return false, "Cannot write file: " .. change.file_path
  end

  file:write(change.original)
  file:close()

  -- Reload buffer if open
  for _, buf in ipairs(vim.api.nvim_list_bufs()) do
    if vim.api.nvim_buf_get_name(buf) == change.file_path then
      vim.api.nvim_buf_call(buf, function()
        vim.cmd("checktime")
      end)
      break
    end
  end

  -- Remove from stack
  table.remove(M.stack, idx)

  -- Persist to disk
  M.save()

  return true, nil
end

---Undo the most recent change for a file
---@param file_path string
---@return boolean, string?
function M.undo_latest(file_path)
  local change = M.get_latest(file_path)
  if not change then
    return false, "No changes to undo for: " .. file_path
  end
  return M.undo(change.id)
end

---Undo all changes for a file
---@param file_path string
---@return number Number of changes undone
function M.undo_all_for_file(file_path)
  local count = 0
  while true do
    local ok = M.undo_latest(file_path)
    if not ok then
      break
    end
    count = count + 1
  end
  return count
end

---Get list of changes (most recent first)
---@param file_path? string Optional filter by file
---@return CurvimChange[]
function M.list(file_path)
  M.load()
  local result = {}

  for i = #M.stack, 1, -1 do
    local change = M.stack[i]
    if not file_path or change.file_path == file_path then
      table.insert(result, change)
    end
  end

  return result
end

---Get unique files with pending undo changes
---@return string[]
function M.list_files()
  local files = {}
  local seen = {}

  for _, change in ipairs(M.stack) do
    if not seen[change.file_path] then
      seen[change.file_path] = true
      table.insert(files, change.file_path)
    end
  end

  return files
end

---Clear all changes
function M.clear()
  M.stack = {}
  storage.clear_undo_stack()
end

---Clear changes for a specific file
---@param file_path string
---@return number Number of changes removed
function M.clear_for_file(file_path)
  local count = 0
  local new_stack = {}

  for _, change in ipairs(M.stack) do
    if change.file_path == file_path then
      count = count + 1
    else
      table.insert(new_stack, change)
    end
  end

  M.stack = new_stack
  return count
end

---Undo the most recent change (any file)
---@return boolean, string?
function M.undo_last()
  M.load()
  if #M.stack == 0 then
    return false, "No changes to undo"
  end
  local change = M.stack[#M.stack]
  return M.undo(change.id)
end

---Get statistics
---@return table
function M.stats()
  local files = {}
  for _, change in ipairs(M.stack) do
    files[change.file_path] = (files[change.file_path] or 0) + 1
  end

  return {
    total_changes = #M.stack,
    unique_files = vim.tbl_count(files),
    files = files,
  }
end

---Show undo picker using vim.ui.select
function M.pick()
  local changes = M.list()

  if #changes == 0 then
    vim.notify("Curvim: No changes to undo", vim.log.levels.INFO)
    return
  end

  local items = {}
  local lookup = {}

  for _, change in ipairs(changes) do
    local relative_time = ""
    local diff = os.time() - change.timestamp
    if diff < 60 then
      relative_time = "just now"
    elseif diff < 3600 then
      relative_time = math.floor(diff / 60) .. "m ago"
    else
      relative_time = math.floor(diff / 3600) .. "h ago"
    end

    local short_path = vim.fn.fnamemodify(change.file_path, ":~:.")
    local display = string.format("%s (%s)", short_path, relative_time)

    table.insert(items, display)
    lookup[display] = change.id
  end

  vim.ui.select(items, {
    prompt = "Undo Change:",
  }, function(choice)
    if choice then
      local id = lookup[choice]
      local ok, err = M.undo(id)
      if ok then
        vim.notify("Curvim: Change undone", vim.log.levels.INFO)
      else
        vim.notify("Curvim: " .. (err or "Failed to undo"), vim.log.levels.ERROR)
      end
    end
  end)
end

return M


