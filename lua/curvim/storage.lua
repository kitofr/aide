---Storage module for Curvim
---Handles persistence of sessions and configuration to disk

local M = {}

---Get the base data directory for curvim
---@return string
function M.get_data_dir()
  local data_dir = vim.fn.stdpath("data")
  return data_dir .. "/curvim"
end

---Get the sessions directory
---@return string
function M.get_sessions_dir()
  return M.get_data_dir() .. "/sessions"
end

---Ensure a directory exists
---@param path string
---@return boolean
local function ensure_dir(path)
  if vim.fn.isdirectory(path) == 0 then
    local ok = vim.fn.mkdir(path, "p")
    return ok == 1
  end
  return true
end

---Get a safe filename from a project root path (using hash to avoid collisions)
---@param project_root string
---@return string
local function path_to_filename(project_root)
  -- Use SHA256 hash to avoid path collisions
  local hash = vim.fn.sha256(project_root)
  return hash:sub(1, 16) .. ".json"
end

---@class StoredSession
---@field session_id string
---@field project_root string
---@field backend string
---@field created_at number
---@field updated_at number
---@field conversation_count number

---Save a session to disk
---@param project_root string
---@param session_id string
---@param backend? string
---@return boolean, string?
function M.save_session(project_root, session_id, backend)
  local sessions_dir = M.get_sessions_dir()
  if not ensure_dir(sessions_dir) then
    return false, "Failed to create sessions directory"
  end

  local filename = path_to_filename(project_root)
  local filepath = sessions_dir .. "/" .. filename

  -- Read existing or create new
  local data = M.load_session(project_root) or {}

  local now = os.time()
  data.session_id = session_id
  data.project_root = project_root
  data.backend = backend or data.backend or "cursor"
  data.created_at = data.created_at or now
  data.updated_at = now
  data.conversation_count = (data.conversation_count or 0) + 1

  local json = vim.json.encode(data)
  local file = io.open(filepath, "w")
  if not file then
    return false, "Failed to open session file for writing"
  end

  file:write(json)
  file:close()

  return true, nil
end

---Load a session from disk
---@param project_root string
---@return StoredSession?
function M.load_session(project_root)
  local sessions_dir = M.get_sessions_dir()
  local filename = path_to_filename(project_root)
  local filepath = sessions_dir .. "/" .. filename

  local file = io.open(filepath, "r")
  if not file then
    return nil
  end

  local content = file:read("*a")
  file:close()

  if not content or content == "" then
    return nil
  end

  local ok, data = pcall(vim.json.decode, content)
  if not ok then
    return nil
  end

  return data
end

---Delete a session from disk
---@param project_root string
---@return boolean
function M.delete_session(project_root)
  local sessions_dir = M.get_sessions_dir()
  local filename = path_to_filename(project_root)
  local filepath = sessions_dir .. "/" .. filename

  local ok = vim.fn.delete(filepath)
  return ok == 0
end

---List all stored sessions
---@return StoredSession[]
function M.list_sessions()
  local sessions_dir = M.get_sessions_dir()
  if vim.fn.isdirectory(sessions_dir) == 0 then
    return {}
  end

  local sessions = {}
  local files = vim.fn.glob(sessions_dir .. "/*.json", false, true)

  for _, filepath in ipairs(files) do
    local file = io.open(filepath, "r")
    if file then
      local content = file:read("*a")
      file:close()

      local ok, data = pcall(vim.json.decode, content)
      if ok and data then
        table.insert(sessions, data)
      end
    end
  end

  -- Sort by updated_at descending (most recent first)
  table.sort(sessions, function(a, b)
    return (a.updated_at or 0) > (b.updated_at or 0)
  end)

  return sessions
end

---Clear all stored sessions
---@return number Number of sessions deleted
function M.clear_all_sessions()
  local sessions_dir = M.get_sessions_dir()
  if vim.fn.isdirectory(sessions_dir) == 0 then
    return 0
  end

  local files = vim.fn.glob(sessions_dir .. "/*.json", false, true)
  local count = 0

  for _, filepath in ipairs(files) do
    if vim.fn.delete(filepath) == 0 then
      count = count + 1
    end
  end

  return count
end

---Get storage statistics
---@return table
function M.stats()
  local sessions = M.list_sessions()
  local total_conversations = 0

  for _, session in ipairs(sessions) do
    total_conversations = total_conversations + (session.conversation_count or 0)
  end

  return {
    sessions_count = #sessions,
    total_conversations = total_conversations,
    data_dir = M.get_data_dir(),
    sessions_dir = M.get_sessions_dir(),
  }
end

---Get the conversations directory
---@return string
function M.get_conversations_dir()
  return M.get_data_dir() .. "/conversations"
end

---Save conversation history to disk
---@param project_root string
---@param history ConversationEntry[]
---@return boolean, string?
function M.save_conversation(project_root, history)
  local conv_dir = M.get_conversations_dir()
  if not ensure_dir(conv_dir) then
    return false, "Failed to create conversations directory"
  end

  local filename = path_to_filename(project_root)
  local filepath = conv_dir .. "/" .. filename

  local data = {
    project_root = project_root,
    updated_at = os.time(),
    entries = history,
  }

  local json = vim.json.encode(data)
  local file = io.open(filepath, "w")
  if not file then
    return false, "Failed to open conversation file for writing"
  end

  file:write(json)
  file:close()

  return true, nil
end

---Load conversation history from disk
---@param project_root string
---@return ConversationEntry[]?
function M.load_conversation(project_root)
  local conv_dir = M.get_conversations_dir()
  local filename = path_to_filename(project_root)
  local filepath = conv_dir .. "/" .. filename

  local file = io.open(filepath, "r")
  if not file then
    return nil
  end

  local content = file:read("*a")
  file:close()

  if not content or content == "" then
    return nil
  end

  local ok, data = pcall(vim.json.decode, content)
  if not ok or not data then
    return nil
  end

  return data.entries
end

---Delete conversation history from disk
---@param project_root string
---@return boolean
function M.delete_conversation(project_root)
  local conv_dir = M.get_conversations_dir()
  local filename = path_to_filename(project_root)
  local filepath = conv_dir .. "/" .. filename

  local ok = vim.fn.delete(filepath)
  return ok == 0
end

---Get the undo directory
---@return string
function M.get_undo_dir()
  return M.get_data_dir() .. "/undo"
end

---Save undo stack to disk
---@param stack CurvimChange[]
---@return boolean, string?
function M.save_undo_stack(stack)
  local undo_dir = M.get_undo_dir()
  if not ensure_dir(undo_dir) then
    return false, "Failed to create undo directory"
  end

  local filepath = undo_dir .. "/stack.json"

  local data = {
    updated_at = os.time(),
    changes = stack,
  }

  local json = vim.json.encode(data)
  local file = io.open(filepath, "w")
  if not file then
    return false, "Failed to open undo file for writing"
  end

  file:write(json)
  file:close()

  return true, nil
end

---Load undo stack from disk
---@return CurvimChange[]?
function M.load_undo_stack()
  local undo_dir = M.get_undo_dir()
  local filepath = undo_dir .. "/stack.json"

  local file = io.open(filepath, "r")
  if not file then
    return nil
  end

  local content = file:read("*a")
  file:close()

  if not content or content == "" then
    return nil
  end

  local ok, data = pcall(vim.json.decode, content)
  if not ok or not data then
    return nil
  end

  return data.changes
end

---Clear undo stack from disk
---@return boolean
function M.clear_undo_stack()
  local undo_dir = M.get_undo_dir()
  local filepath = undo_dir .. "/stack.json"
  local ok = vim.fn.delete(filepath)
  return ok == 0
end

return M


