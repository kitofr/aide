---Session Manager for Aide
---Handles session lifecycle, persistence, and per-project tracking

local storage = require("aide.storage")
local uv = vim.uv or vim.loop

local M = {}

---@type table<string, string> Map of project root to session_id (in-memory cache)
M.sessions = {}

---@type table<string, ConversationEntry[]> In-memory conversation history
M.conversations = {}

---@type table<string, boolean> Tracks which projects have dirty (unsaved) conversations
M._dirty = {}

---@type any? Timer handle for debounced conversation saves
M._save_timer = nil

---@type number Debounce interval in ms for conversation disk writes
M._save_debounce_ms = 2000

---@class ConversationEntry
---@field role "user"|"assistant"
---@field content string
---@field timestamp number
---@field mode "ask"|"plan"|"agent"

---Initialize session manager
---Loads persisted sessions into memory cache on startup
function M.init()
  local stored_sessions = storage.list_sessions()
  for _, stored in ipairs(stored_sessions) do
    if stored.project_root and stored.session_id then
      M.sessions[stored.project_root] = stored.session_id
    end
  end
end

---Get session ID for a project (from memory or disk)
---@param project_root string
---@return string?
function M.get(project_root)
  -- Check memory first
  if M.sessions[project_root] then
    return M.sessions[project_root]
  end

  -- Try loading from disk
  local stored = storage.load_session(project_root)
  if stored and stored.session_id then
    M.sessions[project_root] = stored.session_id
    return stored.session_id
  end

  return nil
end

---Set session ID for a project (memory + disk)
---@param project_root string
---@param session_id string
---@param backend? string
function M.set(project_root, session_id, backend)
  M.sessions[project_root] = session_id
  storage.save_session(project_root, session_id, backend)
end

---Clear session for a project (memory + disk)
---@param project_root string
function M.clear(project_root)
  M.sessions[project_root] = nil
  M.conversations[project_root] = nil
  storage.delete_session(project_root)
  storage.delete_conversation(project_root)
end

---Check if a project has an active session
---@param project_root string
---@return boolean
function M.has(project_root)
  return M.get(project_root) ~= nil
end

---Get conversation history for a project (loads from disk if not in memory)
---@param project_root string
---@return ConversationEntry[]
function M.get_history(project_root)
  if not M.conversations[project_root] then
    -- Try loading from disk
    local stored = storage.load_conversation(project_root)
    M.conversations[project_root] = stored or {}
  end
  return M.conversations[project_root]
end

---Schedule a debounced flush of dirty conversations to disk
local function schedule_save()
  if M._save_timer then
    M._save_timer:stop()
  else
    M._save_timer = uv.new_timer()
  end
  M._save_timer:start(
    M._save_debounce_ms,
    0,
    vim.schedule_wrap(function()
      M.flush()
    end)
  )
end

---Flush all dirty conversations to disk immediately
function M.flush()
  for project_root, _ in pairs(M._dirty) do
    local history = M.conversations[project_root]
    if history then
      storage.save_conversation(project_root, history)
    end
  end
  M._dirty = {}
  if M._save_timer then
    M._save_timer:stop()
  end
end

---Add entry to conversation history (debounced disk persistence)
---@param project_root string
---@param entry ConversationEntry
function M.add_to_history(project_root, entry)
  if not M.conversations[project_root] then
    -- Load existing history first
    local stored = storage.load_conversation(project_root)
    M.conversations[project_root] = stored or {}
  end
  entry.timestamp = entry.timestamp or vim.fn.localtime()
  table.insert(M.conversations[project_root], entry)

  -- Mark dirty and schedule debounced save
  M._dirty[project_root] = true
  schedule_save()
end

---Clear conversation history for a project
---@param project_root string
function M.clear_history(project_root)
  M.conversations[project_root] = {}
  storage.delete_conversation(project_root)
end

---Get conversation count for a project
---@param project_root string
---@return number
function M.get_conversation_count(project_root)
  local history = M.conversations[project_root]
  return history and #history or 0
end

---List all sessions (from disk)
---@return StoredSession[]
function M.list()
  return storage.list_sessions()
end

---Clear all sessions (memory + disk)
---@return number Number of sessions cleared
function M.clear_all()
  M.sessions = {}
  M.conversations = {}
  local count = storage.clear_all_sessions()
  -- Also clear all conversations
  local conv_dir = storage.get_conversations_dir()
  if vim.fn.isdirectory(conv_dir) == 1 then
    local files = vim.fn.glob(conv_dir .. "/*.json", false, true)
    for _, filepath in ipairs(files) do
      vim.fn.delete(filepath)
    end
  end
  return count
end

---Get session info for display
---@param project_root string
---@return table?
function M.info(project_root)
  local stored = storage.load_session(project_root)
  if not stored then
    return nil
  end

  return {
    session_id = stored.session_id,
    project_root = stored.project_root,
    backend = stored.backend,
    created_at = stored.created_at,
    updated_at = stored.updated_at,
    conversation_count = stored.conversation_count,
    current_history_count = M.get_conversation_count(project_root),
  }
end

---Compact conversation history by replacing it with a summary entry
---@param project_root string
---@param summary string The compacted summary text
---@return number original_count Number of entries that were compacted
function M.compact(project_root, summary)
  local history = M.get_history(project_root)
  local original_count = #history

  if original_count == 0 then
    return 0
  end

  -- Replace history with a single compacted entry
  M.conversations[project_root] = {
    {
      role = "assistant",
      content = "[compacted] " .. summary,
      timestamp = vim.fn.localtime(),
      mode = "ask",
    },
  }

  -- Mark dirty and persist
  M._dirty[project_root] = true
  M.flush()

  return original_count
end

---Build a summary prompt from conversation history (for /compact)
---@param project_root string
---@return string prompt The prompt to send to the AI for summarisation
function M.build_compact_prompt(project_root)
  local history = M.get_history(project_root)

  if #history == 0 then
    return ""
  end

  local parts = { "Summarise the following conversation into a concise context summary." }
  table.insert(parts, "Keep key decisions, file names, and outstanding tasks.")
  table.insert(parts, "Omit redundant back-and-forth. Output only the summary.\n")

  for _, entry in ipairs(history) do
    local role = entry.role == "user" and "User" or "Assistant"
    -- Truncate very long entries
    local content = entry.content
    if #content > 2000 then
      content = content:sub(1, 2000) .. "...[truncated]"
    end
    table.insert(parts, role .. ": " .. content)
  end

  return table.concat(parts, "\n\n")
end

---Get session statistics
---@return table
function M.stats()
  local store_stats = storage.stats()
  local active_sessions = 0
  for _ in pairs(M.sessions) do
    active_sessions = active_sessions + 1
  end

  return {
    active_sessions = active_sessions,
    stored_sessions = store_stats.sessions_count,
    total_conversations = store_stats.total_conversations,
    data_dir = store_stats.data_dir,
  }
end

return M
