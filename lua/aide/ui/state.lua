---UI State Management
---Single source of truth for all UI state
---
---Responsibilities:
--- - Store and manage all UI-related state
--- - Provide getters/setters with clear intent
--- - No rendering logic
--- - No window/buffer management
---
---@module aide.ui.state

local M = {}

-- Use vim.uv (0.10+) with fallback to vim.loop (0.9.x)
local uv = vim.uv or vim.loop

---@class UIState
---@field panel_buf number? Panel buffer handle
---@field panel_win number? Panel window handle
---@field input_buf number? Input buffer handle
---@field input_win number? Input window handle
---@field last_editor_buf number? Last real editor buffer (non-Aide)
---@field last_editor_win number? Last real editor window (non-Aide)
---@field current_mode "ask"|"plan"|"agent"|"debug" Current AI mode
---@field current_model string? Current model name
---@field available_models string[] List of available models
---@field output_lines string[] Output content lines
---@field max_output_lines number Maximum lines to prevent memory leak
---@field is_thinking boolean Whether AI is in thinking mode
---@field is_busy boolean Whether a job is currently running
---@field activity string? Current activity description
---@field is_done boolean Whether task just finished
---@field busy_start_time number? Timestamp when busy session started
---@field current_context table? Current context for display
---@field user_scrolled boolean User manually scrolled, pause auto-scroll
---@field loop_state AideLoopStateDisplay? Loop state for statusline
---@field message_count number Conversation message count
---@field inline_tools table<number, InlineTool> Active inline tools
---@field tool_id_counter number Counter for unique tool IDs
---@field thinking_start_line number? Line where thinking started
---@field thinking_end_line number? Line where thinking ended
---@field thinking_content string[] Thinking text content
---@field thinking_expanded boolean Whether thinking is expanded
---@field thinking_summary_line number? Line with thinking summary
---@field thinking_start_time number? Timestamp when thinking started
---@field thinking_duration number? Duration of thinking in ms
---@field tool_sections table[] Tool call sections
---@field tools_expanded boolean Whether tools are expanded
---@field refresh_timer any? Timer for debounced refresh
---@field refresh_pending boolean Whether refresh is pending
---@field refresh_debounce_ms number Debounce interval for refresh
---@field done_timer any? Timer to clear done indicator
---@field spinner_timer any? Timer for spinner animation
---@field spinner_frame number Current spinner frame

---@type UIState
local state = {
  -- Window/Buffer handles
  panel_buf = nil,
  panel_win = nil,
  input_buf = nil,
  input_win = nil,
  last_editor_buf = nil,
  last_editor_win = nil,

  -- Mode & Model
  current_mode = "agent",
  current_model = nil,
  available_models = {},

  -- Output
  output_lines = {},
  max_output_lines = 2000,

  -- Status
  is_thinking = false,
  is_busy = false,
  activity = nil,
  is_done = false,
  busy_start_time = nil,
  current_context = nil,
  user_scrolled = false,

  -- Loop state
  loop_state = nil,
  message_count = 0,

  -- Tools
  inline_tools = {},
  tool_id_counter = 0,
  tool_sections = {},
  tools_expanded = false,

  -- Thinking
  thinking_start_line = nil,
  thinking_end_line = nil,
  thinking_content = {},
  thinking_expanded = false,
  thinking_summary_line = nil,
  thinking_start_time = nil,
  thinking_duration = nil,

  -- Timers & Debouncing
  refresh_timer = nil,
  refresh_pending = false,
  refresh_debounce_ms = 50,
  done_timer = nil,
  spinner_timer = nil,
  spinner_frame = 1,
}

---Get the entire state (read-only access)
---@return UIState
function M.get()
  return state
end

---Set mode
---@param mode "ask"|"plan"|"agent"|"debug"
function M.set_mode(mode)
  state.current_mode = mode
end

---Get current mode
---@return string
function M.get_mode()
  return state.current_mode
end

---Set busy status
---@param busy boolean
---@param activity? string
function M.set_busy(busy, activity)
  state.is_busy = busy
  state.activity = activity
  if busy then
    state.busy_start_time = uv.now()
  else
    state.busy_start_time = nil
  end
end

---Check if busy
---@return boolean
function M.is_busy()
  return state.is_busy
end

---Get elapsed time since busy started (in seconds)
---@return number?
function M.get_elapsed_time()
  if not state.busy_start_time then
    return nil
  end
  return (uv.now() - state.busy_start_time) / 1000
end

---Set done status (with auto-clear timer)
---@param done boolean
---@param duration_ms? number
function M.set_done(done, duration_ms)
  state.is_done = done
  state.thinking_duration = duration_ms

  if done then
    -- Clear done indicator after 5 seconds
    if state.done_timer then
      state.done_timer:stop()
      state.done_timer:close()
    end
    state.done_timer = uv.new_timer()
    state.done_timer:start(5000, 0, function()
      state.is_done = false
      state.done_timer:close()
      state.done_timer = nil
    end)
  end
end

---Clear output
function M.clear_output()
  state.output_lines = {}
  state.is_thinking = false
  state.thinking_start_line = nil
  state.thinking_end_line = nil
  state.thinking_content = {}
  state.thinking_expanded = false
  state.thinking_summary_line = nil
  state.thinking_start_time = nil
  state.thinking_duration = nil
  state.tool_sections = {}
  state.tools_expanded = false
  state.inline_tools = {}
  state.tool_id_counter = 0
end

---Append line to output
---@param line string
function M.append_line(line)
  local lines = vim.split(line, "\n", { plain = true })
  for _, l in ipairs(lines) do
    table.insert(state.output_lines, l)
  end

  -- Trim if exceeding max
  if #state.output_lines > state.max_output_lines then
    local start_idx = #state.output_lines - state.max_output_lines + 1
    state.output_lines = vim.list_slice(state.output_lines, start_idx)
  end
end

---Append text to last line (for streaming)
---@param text string
function M.append_text(text)
  if #state.output_lines == 0 then
    table.insert(state.output_lines, "")
  end

  local lines = vim.split(text, "\n", { plain = true })
  for i, line in ipairs(lines) do
    if i == 1 then
      state.output_lines[#state.output_lines] = state.output_lines[#state.output_lines] .. line
    else
      table.insert(state.output_lines, line)
    end
  end

  -- Trim if exceeding max
  if #state.output_lines > state.max_output_lines then
    local start_idx = #state.output_lines - state.max_output_lines + 1
    state.output_lines = vim.list_slice(state.output_lines, start_idx)
  end
end

---Get output lines
---@return string[]
function M.get_output_lines()
  return state.output_lines
end

---Set thinking state
---@param thinking boolean
function M.set_thinking(thinking)
  state.is_thinking = thinking
  if thinking then
    state.thinking_start_time = uv.now()
  end
end

---Check if thinking
---@return boolean
function M.is_thinking()
  return state.is_thinking
end

---Set context
---@param ctx table?
function M.set_context(ctx)
  state.current_context = ctx
end

---Get context
---@return table?
function M.get_context()
  return state.current_context
end

---Set message count
---@param count number
function M.set_message_count(count)
  state.message_count = count
end

---Increment message count
function M.increment_message_count()
  state.message_count = state.message_count + 1
end

---Reset message count
function M.reset_message_count()
  state.message_count = 0
end

---Get message count
---@return number
function M.get_message_count()
  return state.message_count
end

---Set user scrolled flag
---@param scrolled boolean
function M.set_user_scrolled(scrolled)
  state.user_scrolled = scrolled
end

---Check if user scrolled
---@return boolean
function M.has_user_scrolled()
  return state.user_scrolled
end

---Set loop state
---@param loop_state AideLoopStateDisplay?
function M.set_loop_state(loop_state)
  state.loop_state = loop_state
end

---Get loop state
---@return AideLoopStateDisplay?
function M.get_loop_state()
  return state.loop_state
end

return M
