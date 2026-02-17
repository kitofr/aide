---Undo Stack for Aide
---Tracks applied changes and allows reverting them

local storage = require("aide.storage")
local uv = vim.uv or vim.loop

local M = {}

---@type boolean Whether stack has been loaded from disk
M.loaded = false

---@type boolean Whether the stack has unsaved changes (dirty flag)
M._dirty = false

---@type any? Timer handle for deferred disk writes
M._save_timer = nil

---@type number Debounce interval in ms for disk writes
M._save_debounce_ms = 2000

---@class AideChange
---@field id string Unique change ID
---@field file_path string Path to modified file
---@field original string Original content before change
---@field modified string Modified content after change
---@field timestamp number When change was applied
---@field description string? Description of the change
---@field session_id string? Session/task ID for grouping related changes

---@type AideChange[]
M.stack = {}

---@type number Maximum number of changes to keep
M.max_size = 50

---@type string? Current session ID for grouping changes
M.current_session = nil

---@type number Monotonic counter for ID uniqueness within the same second
local _id_counter = 0

---Generate a unique ID
---Uses time + counter + random to avoid collisions even under rapid calls
---@return string
local function generate_id()
  _id_counter = _id_counter + 1
  return string.format("%s-%04x-%04x", os.time(), _id_counter % 0x10000, math.random(0, 0xFFFF))
end

---Start a new session (groups changes together for batch undo)
---@param description? string Optional session description
---@return string Session ID
function M.start_session(description)
  M.current_session = generate_id()
  M.session_description = description
  return M.current_session
end

---End the current session
---Flushes any pending saves to disk immediately
function M.end_session()
  M.current_session = nil
  M.session_description = nil
  -- Flush any pending saves when session ends
  M.save_now()
end

---Get the current session ID
---@return string?
function M.get_current_session()
  return M.current_session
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

---Save undo stack to disk immediately
function M.save_now()
  if not M._dirty then
    return
  end
  -- Cancel any pending deferred save
  if M._save_timer then
    M._save_timer:stop()
  end
  M._dirty = false
  storage.save_undo_stack(M.stack)
end

---Schedule a deferred save to disk (debounced)
---Multiple rapid pushes will coalesce into a single write
function M.save()
  M._dirty = true

  if not M._save_timer then
    M._save_timer = uv.new_timer()
  end

  M._save_timer:start(
    M._save_debounce_ms,
    0,
    vim.schedule_wrap(function()
      M.save_now()
    end)
  )
end

---Push a change onto the stack
---@param file_path string
---@param original string
---@param modified string
---@param description? string
---@param session_id? string Optional session ID (uses current if not provided)
---@return string Change ID
function M.push(file_path, original, modified, description, session_id)
  -- Ensure stack is loaded
  M.load()

  local change = {
    id = generate_id(),
    file_path = file_path,
    original = original,
    modified = modified,
    timestamp = os.time(),
    description = description,
    session_id = session_id or M.current_session,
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
---@return AideChange?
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
---@return AideChange?, number?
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
  if current ~= change.modified then
    local choice = vim.fn.confirm(
      "Aide: File has been modified since change was applied. Undo anyway?",
      "&Yes\n&No",
      2
    )
    if choice ~= 1 then
      return false, "Undo aborted: file was modified externally"
    end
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

  -- Persist to disk immediately (user-initiated action)
  M._dirty = true
  M.save_now()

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
---@return AideChange[]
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

---Get unique session IDs from the stack
---@return string[]
function M.list_sessions()
  M.load()
  local sessions = {}
  local seen = {}

  for i = #M.stack, 1, -1 do
    local change = M.stack[i]
    if change.session_id and not seen[change.session_id] then
      seen[change.session_id] = true
      table.insert(sessions, change.session_id)
    end
  end

  return sessions
end

---Get changes for a specific session
---@param session_id string
---@return AideChange[]
function M.get_session_changes(session_id)
  M.load()
  local changes = {}

  for _, change in ipairs(M.stack) do
    if change.session_id == session_id then
      table.insert(changes, change)
    end
  end

  return changes
end

---Get the most recent session ID
---@return string?
function M.get_last_session()
  M.load()
  for i = #M.stack, 1, -1 do
    if M.stack[i].session_id then
      return M.stack[i].session_id
    end
  end
  return nil
end

---Undo all changes from a specific session
---@param session_id string
---@return number, string[] Number of changes undone and list of files
function M.undo_session(session_id)
  local changes = M.get_session_changes(session_id)
  local count = 0
  local files = {}

  -- Undo in reverse order (most recent first)
  for i = #changes, 1, -1 do
    local change = changes[i]
    local ok, err = M.undo(change.id)
    if ok then
      count = count + 1
      table.insert(files, vim.fn.fnamemodify(change.file_path, ":~:."))
    else
      vim.notify(
        "Aide: Failed to undo " .. change.file_path .. ": " .. (err or "unknown"),
        vim.log.levels.WARN
      )
    end
  end

  return count, files
end

---Undo the last session (all changes from the most recent task)
---@return number, string[] Number of changes undone and list of files
function M.undo_last_session()
  local session_id = M.get_last_session()
  if not session_id then
    return 0, {}
  end
  return M.undo_session(session_id)
end

---Get statistics
---@return table
function M.stats()
  local files = {}
  local sessions = {}
  for _, change in ipairs(M.stack) do
    files[change.file_path] = (files[change.file_path] or 0) + 1
    if change.session_id then
      sessions[change.session_id] = (sessions[change.session_id] or 0) + 1
    end
  end

  return {
    total_changes = #M.stack,
    unique_files = vim.tbl_count(files),
    unique_sessions = vim.tbl_count(sessions),
    files = files,
    sessions = sessions,
  }
end

---Show undo picker using vim.ui.select
function M.pick()
  local changes = M.list()

  if #changes == 0 then
    vim.notify("Aide: No changes to undo", vim.log.levels.INFO)
    return
  end

  local items = {}
  local lookup = {}

  for _, change in ipairs(changes) do
    local diff = os.time() - change.timestamp
    local relative_time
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
        vim.notify("Aide: Change undone", vim.log.levels.INFO)
      else
        vim.notify("Aide: " .. (err or "Failed to undo"), vim.log.levels.ERROR)
      end
    end
  end)
end

return M
