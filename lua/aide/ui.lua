---Chat panel UI for Aide
---Handles the right-side split panel with mode indicator, input, and streaming output

local config = require("aide.config")

-- Use vim.uv (0.10+) with fallback to vim.loop (0.9.x)
local uv = vim.uv or vim.loop

local M = {}

---@type any? Timer handle for debounced refresh
M._refresh_timer = nil

---@type boolean Whether a refresh is pending (debounced)
M._refresh_pending = false

---@type number Debounce interval in ms for refresh during streaming
M._refresh_debounce_ms = 50

---@type number?
M.panel_buf = nil

---@type number?
M.panel_win = nil

---@type number?
M.input_buf = nil

---@type number?
M.input_win = nil

---@type number? Last real editor buffer (non-Aide)
M.last_editor_buf = nil

---@type number? Last real editor window (non-Aide)
M.last_editor_win = nil

---@type "ask"|"plan"|"agent"
M.current_mode = "agent"

---@type string?
M.current_model = nil

---@type string[]
M.available_models = {}

---@type string[]
M.output_lines = {}

---@type number Maximum output lines to prevent memory leak
M.max_output_lines = 2000

---@type boolean
M.is_thinking = false

---@type boolean Whether the agent is currently busy (running a job)
M.is_busy = false

---@type string? Current activity description
M.activity = nil

---@type boolean Whether the agent just finished (shows done indicator briefly)
M.is_done = false

---@type any? Timer to clear the done indicator after a few seconds
M._done_timer = nil

---@type number? Timestamp (ms) when the current busy session started
M._busy_start = nil

---@type table? Current context info for display
M.current_context = nil

---@type boolean True when the user has manually scrolled up in the panel.
---While true, refresh() will not auto-scroll to the bottom so the user can
---read earlier output. Resets to false when the user presses G or moves to
---the last line.
M._user_scrolled = false

---Check if a window is an Aide window (panel or input)
---@param win number Window handle
---@return boolean
local function is_aide_window(win)
  return win == M.panel_win or win == M.input_win
end

---@class AideLoopStateDisplay
---@field current number Current task number (1-based among pending)
---@field total number Total pending task count
---@field task string Short task description

---@type AideLoopStateDisplay? Active loop state for statusline display
M.loop_state = nil

---@type number Current conversation message count
M.message_count = 0

---@class InlineTool
---@field id number Unique ID for this tool call
---@field name string Tool name
---@field action string Human-readable action
---@field target? string Primary target (file, pattern, etc.)
---@field category string Category for icon
---@field input? table Raw input parameters
---@field details? string[] Additional details
---@field state "running"|"completed"|"failed" Current state
---@field start_time number Timestamp when started
---@field duration? number Duration in seconds when completed
---@field expanded boolean Whether this tool is expanded
---@field output_line number Line index in output_lines where this tool is rendered
---@field result? string Result or error message

---@type InlineTool[] Inline tool calls
M.inline_tools = {}

---@type number Counter for tool IDs
M.tool_id_counter = 0

---@type table[] Tool call entries for collapsible display (legacy, kept for compatibility)
M.tool_sections = {}

---@type boolean Whether tool sections are expanded (legacy)
M.tools_expanded = false

---@type number? Line where thinking started
M.thinking_start_line = nil

---@type number? Line where thinking ended
M.thinking_end_line = nil

---@type string[] Stored thinking content for expand/collapse
M.thinking_content = {}

---@type boolean Whether thinking section is expanded
M.thinking_expanded = false

---@type number? Line index where collapsed thinking summary is shown
M.thinking_summary_line = nil

---@type number? Timestamp when thinking started (for duration)
M.thinking_start_time = nil

---@type number? Duration of thinking in seconds
M.thinking_duration = nil

---Spinner state
---@type number
M.spinner_frame = 1

---Progress bar state
---@type number
M.progress_frame = 1

---@type any? Timer handle for spinner animation
M.spinner_timer = nil

---Spinner frames for animation
local SPINNER_FRAMES = { "⠋", "⠙", "⠹", "⠸", "⠼", "⠴", "⠦", "⠧", "⠇", "⠏" }

---Progress bar animation frames
local PROGRESS_FRAMES = {
  "▰▱▱▱▱▱▱▱▱▱",
  "▰▰▱▱▱▱▱▱▱▱",
  "▰▰▰▱▱▱▱▱▱▱",
  "▰▰▰▰▱▱▱▱▱▱",
  "▰▰▰▰▰▱▱▱▱▱",
  "▰▰▰▰▰▰▱▱▱▱",
  "▰▰▰▰▰▰▰▱▱▱",
  "▰▰▰▰▰▰▰▰▱▱",
  "▰▰▰▰▰▰▰▰▰▱",
  "▰▰▰▰▰▰▰▰▰▰",
  "▱▰▰▰▰▰▰▰▰▰",
  "▱▱▰▰▰▰▰▰▰▰",
  "▱▱▱▰▰▰▰▰▰▰",
  "▱▱▱▱▰▰▰▰▰▰",
  "▱▱▱▱▱▰▰▰▰▰",
  "▱▱▱▱▱▱▰▰▰▰",
  "▱▱▱▱▱▱▱▰▰▰",
  "▱▱▱▱▱▱▱▱▰▰",
  "▱▱▱▱▱▱▱▱▱▰",
  "▱▱▱▱▱▱▱▱▱▱",
}

---Category icons for tool types (minimal, Cursor-style)
local CATEGORY_ICONS = {
  read = "📖",
  write = "✏️",
  search = "🔍",
  shell = "💻",
  lsp = "🔗",
  git = "📊",
  web = "🌐",
  mcp = "🔌",
  other = "⚙️",
}

---@type boolean Whether tool summary bar is expanded
M.tools_summary_expanded = false

---Render a single tool in expanded view (inside the summary box)
---@param tool InlineTool
---@param index number
---@return string[]
local function render_single_tool_expanded(tool, index)
  local lines = {}

  -- State indicator
  local state_icon = "⠋"
  if tool.state == "completed" then
    state_icon = "✓"
  elseif tool.state == "failed" then
    state_icon = "✗"
  end

  -- Duration
  local duration_str = ""
  if tool.duration and tool.duration > 0 then
    duration_str = string.format("%.1fs", tool.duration)
  end

  -- Main line: "✓ Read: config.lua                              0.1s"
  -- Strip newlines from action (defensive — tool names should never have them)
  local action_target = (tool.action or ""):gsub("\n", " ")
  if tool.target then
    local target = (tostring(tool.target):match("([^\n]+)") or "")
    local short_target = vim.fn.fnamemodify(target, ":t")
    if short_target == "" then
      short_target = target
    end
    if #short_target > 25 then
      short_target = short_target:sub(1, 22) .. "..."
    end
    action_target = action_target .. ": " .. short_target
  end

  local main_line = string.format("  %s %s", state_icon, action_target)
  local main_padding = math.max(1, 48 - vim.fn.strdisplaywidth(main_line) - #duration_str)
  table.insert(lines, main_line .. string.rep(" ", main_padding) .. duration_str)

  -- Command line if available (like Cursor shows: "$ npx tsc...")
  if tool.target and tool.category == "shell" then
    -- Take only the first line of the target (shell commands can span lines)
    local first_line = tostring(tool.target):match("([^\n]+)") or ""
    local cmd = "  │ $ " .. first_line
    if #cmd > 52 then
      cmd = cmd:sub(1, 49) .. "..."
    end
    table.insert(lines, cmd)
  end

  -- Result line if available (result may be multi-line; show first line only)
  if tool.result then
    local first_line = tostring(tool.result):match("([^\n]+)") or ""
    local result = "  │ " .. first_line
    if #result > 52 then
      result = result:sub(1, 49) .. "..."
    end
    table.insert(lines, result)
  end

  return lines
end

---Render tool summary bar (Cursor-style: "Ran: Read, Grep, Shell [3] ✓ 2.1s")
---@return string[]
local function render_tool_summary_bar()
  if #M.inline_tools == 0 then
    return {}
  end

  local lines = {}

  -- Count states
  local running = 0
  local completed = 0
  local failed = 0
  local total_duration = 0
  local tool_names = {}

  for _, tool in ipairs(M.inline_tools) do
    if tool.state == "running" then
      running = running + 1
    elseif tool.state == "completed" then
      completed = completed + 1
    else
      failed = failed + 1
    end
    if tool.duration then
      total_duration = total_duration + tool.duration
    end
    -- Collect unique short names
    local short_name = tool.action:match("^(%w+)") or tool.name
    if not vim.tbl_contains(tool_names, short_name) then
      table.insert(tool_names, short_name)
    end
  end

  -- Build summary line (Cursor-style)
  local status_icon = "⠋"
  if running == 0 then
    status_icon = failed > 0 and "✗" or "✓"
  end

  -- Limit tool names shown
  local names_str = table.concat(tool_names, ", ")
  if #names_str > 35 then
    names_str = names_str:sub(1, 32) .. "..."
  end

  local duration_str = ""
  if total_duration > 0 then
    if total_duration < 60 then
      duration_str = string.format("%.1fs", total_duration)
    else
      duration_str = string.format("%dm%ds", math.floor(total_duration / 60), total_duration % 60)
    end
  elseif running > 0 then
    duration_str = "..."
  end

  local expand_icon = M.tools_summary_expanded and "▼" or "▶"

  -- Main summary bar
  local header = string.format("⚡ Ran: %s", names_str)
  local suffix =
    string.format("[%d] %s %s  %s", #M.inline_tools, status_icon, duration_str, expand_icon)

  -- Calculate padding
  local total_width = 52
  local content_len = vim.fn.strdisplaywidth(header) + vim.fn.strdisplaywidth(suffix)
  local padding = math.max(1, total_width - content_len)

  table.insert(lines, header .. string.rep(" ", padding) .. suffix)

  -- If expanded, show individual tools
  if M.tools_summary_expanded then
    table.insert(lines, "")

    for i, tool in ipairs(M.inline_tools) do
      local tool_lines = render_single_tool_expanded(tool, i)
      for _, line in ipairs(tool_lines) do
        table.insert(lines, line)
      end
    end
  end

  return lines
end

---Start spinner animation
local function start_spinner()
  if M.spinner_timer then
    return -- Already running
  end

  M.spinner_frame = 1
  M.progress_frame = 1
  M.spinner_timer = uv.new_timer()
  M.spinner_timer:start(
    0,
    100,
    vim.schedule_wrap(function()
      -- Keep spinning while busy OR thinking
      if not M.is_busy and not M.is_thinking then
        return
      end

      M.spinner_frame = (M.spinner_frame % #SPINNER_FRAMES) + 1
      M.progress_frame = (M.progress_frame % #PROGRESS_FRAMES) + 1

      -- Update winbars
      M.update_winbar()
      M.update_input_winbar()

      -- Refresh panel to show animated progress (but not too often)
      if M.spinner_frame % 2 == 0 then
        M.refresh()
      end
    end)
  )
end

---Stop spinner animation
local function stop_spinner()
  if M.spinner_timer then
    M.spinner_timer:stop()
    M.spinner_timer:close()
    M.spinner_timer = nil
  end
  M.spinner_frame = 1
  M.progress_frame = 1
end

---Mode display names and order for cycling
local MODES = { "agent", "plan", "ask", "debug" }
local MODE_LABELS = {
  agent = "Agent",
  plan = "Plan",
  ask = "Ask",
  debug = "Debug",
}

---Get the mode icon from config
---@param mode string
---@return string
local function get_mode_icon(mode)
  local cfg = config.get()
  return cfg.ui.icons[mode] or ""
end

---Create the header lines for the panel
---@return string[]
local function create_header()
  local header = {}

  -- Show thinking banner when agent is thinking (has thinking content)
  if M.is_thinking and #M.thinking_content > 0 then
    local spinner = SPINNER_FRAMES[M.spinner_frame] or SPINNER_FRAMES[1]
    local progress = PROGRESS_FRAMES[M.progress_frame] or PROGRESS_FRAMES[1]

    table.insert(
      header,
      "╭──────────────────────────────────────────────╮"
    )
    table.insert(header, "│ " .. spinner .. " THINKING" .. string.rep(" ", 35) .. "│")
    table.insert(header, "│    " .. progress .. string.rep(" ", 32) .. "│")
    table.insert(
      header,
      "╰──────────────────────────────────────────────╯"
    )
    table.insert(header, "")

    -- Advance progress frame
    M.progress_frame = (M.progress_frame % #PROGRESS_FRAMES) + 1
  end

  return header
end

---Schedule a debounced refresh (used during streaming to avoid excessive redraws)
---Falls back to immediate refresh if no timer is available
function M.schedule_refresh()
  -- If already pending, skip
  if M._refresh_pending then
    return
  end

  M._refresh_pending = true

  -- Create a one-shot timer for debounced refresh
  if not M._refresh_timer then
    M._refresh_timer = uv.new_timer()
  end

  M._refresh_timer:start(
    M._refresh_debounce_ms,
    0,
    vim.schedule_wrap(function()
      M._refresh_pending = false
      M.refresh()
    end)
  )
end

---Refresh the panel display
function M.refresh()
  if not M.panel_buf or not vim.api.nvim_buf_is_valid(M.panel_buf) then
    return
  end

  vim.bo[M.panel_buf].modifiable = true

  local lines = create_header()

  -- Add output lines (skip thinking lines if they're in the thinking section)
  for _, line in ipairs(M.output_lines) do
    -- Skip 💭 prefixed lines when we have stored thinking content
    -- (they'll be shown in the dedicated thinking section instead)
    if #M.thinking_content > 0 and line:match("^💭") then -- luacheck: ignore 542
      -- Skip - will be shown in render_thinking_section()
    else
      table.insert(lines, line)
    end
  end

  -- Add tool summary bar (Cursor-style collapsed view)
  if #M.inline_tools > 0 then
    -- Add separator before tools if there's content
    if #M.output_lines > 0 then
      table.insert(lines, "")
    end
    for _, tool_line in ipairs(render_tool_summary_bar()) do
      table.insert(lines, tool_line)
    end
  end

  -- Add thinking section if there's stored thinking content
  if #M.thinking_content > 0 then
    for _, line in ipairs(M.render_thinking_section()) do
      table.insert(lines, line)
    end
  end

  -- Note: Old tool_sections at bottom removed - now using inline_tools above

  -- Track where actual content ends (before padding)
  local content_end_line = #lines

  -- Add empty lines to fill space
  local panel_height = 30
  if M.panel_win and vim.api.nvim_win_is_valid(M.panel_win) then
    panel_height = vim.api.nvim_win_get_height(M.panel_win)
  end

  while #lines < panel_height - 5 do
    table.insert(lines, "")
  end

  -- Flatten any lines that still contain embedded newlines (defensive guard)
  local flat = {}
  for _, l in ipairs(lines) do
    if l:find("\n") then
      for _, sub in ipairs(vim.split(l, "\n", { plain = true })) do
        table.insert(flat, sub)
      end
    else
      table.insert(flat, l)
    end
  end

  vim.api.nvim_buf_set_lines(M.panel_buf, 0, -1, false, flat)
  vim.bo[M.panel_buf].modifiable = false

  -- Apply highlights
  M.apply_highlights()

  -- Auto-scroll to bottom only when the user has not manually scrolled up.
  -- If M._user_scrolled is true the cursor stays where the user left it.
  if not M._user_scrolled and M.panel_win and vim.api.nvim_win_is_valid(M.panel_win) and content_end_line > 0 then
    local win_height = vim.api.nvim_win_get_height(M.panel_win)

    if content_end_line <= win_height - 2 then
      vim.api.nvim_win_set_cursor(M.panel_win, { 1, 0 })
    else
      vim.api.nvim_win_set_cursor(M.panel_win, { content_end_line, 0 })
      vim.api.nvim_win_call(M.panel_win, function()
        vim.cmd("normal! zb")
      end)
    end
  end
end

---Apply syntax highlights to the panel
function M.apply_highlights()
  if not M.panel_buf or not vim.api.nvim_buf_is_valid(M.panel_buf) then
    return
  end

  local ns = vim.api.nvim_create_namespace("aide")
  vim.api.nvim_buf_clear_namespace(M.panel_buf, ns, 0, -1)

  local lines = vim.api.nvim_buf_get_lines(M.panel_buf, 0, -1, false)

  for i, line in ipairs(lines) do
    -- Busy status banner (high priority - check first)
    if
      line:match(
        "^╭──────────────────────────────────────────────╮$"
      )
      or line:match(
        "^╰──────────────────────────────────────────────╯$"
      )
    then
      vim.api.nvim_buf_add_highlight(M.panel_buf, ns, "AideBusyBorder", i - 1, 0, -1)
    elseif line:match("^│ [⠋⠙⠹⠸⠼⠴⠦⠧⠇⠏]") then
      -- Status line with spinner and activity
      vim.api.nvim_buf_add_highlight(M.panel_buf, ns, "AideBusy", i - 1, 0, -1)
    elseif line:match("^│%s+[▰▱]+") then
      -- Progress bar line
      vim.api.nvim_buf_add_highlight(M.panel_buf, ns, "AideProgress", i - 1, 0, -1)
    -- Header box (lower priority)
    elseif line:match("^[╭╰│]") then
      vim.api.nvim_buf_add_highlight(M.panel_buf, ns, "AideBorder", i - 1, 0, -1)
    end

    -- Mode label in header
    if line:match(MODE_LABELS[M.current_mode]) then
      local mode_hl = "AideMode" .. MODE_LABELS[M.current_mode]
      vim.api.nvim_buf_add_highlight(M.panel_buf, ns, mode_hl, i - 1, 0, -1)
    end

    -- Thinking lines (💭 prefix) - styled as comments
    if line:match("^💭") then
      -- Highlight the icon
      vim.api.nvim_buf_add_highlight(M.panel_buf, ns, "AideThinkingIcon", i - 1, 0, 4)
      -- Highlight the rest as comment
      vim.api.nvim_buf_add_highlight(M.panel_buf, ns, "AideThinking", i - 1, 4, -1)
    end

    -- Separator line
    if line:match("^─+$") then
      vim.api.nvim_buf_add_highlight(M.panel_buf, ns, "AideSeparator", i - 1, 0, -1)
    end

    -- Error messages
    if line:match("^Error:") or line:match("^%s*Error:") or line:match(" Error:") then
      vim.api.nvim_buf_add_highlight(M.panel_buf, ns, "AideError", i - 1, 0, -1)
    end

    -- File paths in output
    if line:match("^%s*File:") or line:match("^📝") then
      vim.api.nvim_buf_add_highlight(M.panel_buf, ns, "AideFilePath", i - 1, 0, -1)
    end

    -- Tool section (Cursor-style summary bar)
    if line:match("^⚡ Ran:") then
      vim.api.nvim_buf_add_highlight(M.panel_buf, ns, "AideToolSummary", i - 1, 0, -1)
    elseif line:match("^  [✓✗⠋]") then
      -- Expanded tool item
      vim.api.nvim_buf_add_highlight(M.panel_buf, ns, "AideToolItem", i - 1, 0, -1)
    elseif line:match("^  │") then
      -- Tool detail line
      vim.api.nvim_buf_add_highlight(M.panel_buf, ns, "AideToolDetail", i - 1, 0, -1)
    elseif line:match("^🔧 Tools") then
      vim.api.nvim_buf_add_highlight(M.panel_buf, ns, "AideToolHeader", i - 1, 0, -1)
    elseif line:match("^[├└]") then
      vim.api.nvim_buf_add_highlight(M.panel_buf, ns, "AideToolItem", i - 1, 0, -1)
    elseif line:match("^├─") then
      vim.api.nvim_buf_add_highlight(M.panel_buf, ns, "AideToolBorder", i - 1, 0, -1)
    end

    -- Success indicator
    if line:match("Done$") or line:match("✓") then
      vim.api.nvim_buf_add_highlight(M.panel_buf, ns, "AideSuccess", i - 1, 0, -1)
    end
  end
end

---Setup highlights (uses semantic groups for colorscheme compatibility)
function M.setup_highlights()
  local function hl(name, opts)
    -- Only set if not already defined by user/colorscheme
    if vim.fn.hlexists(name) == 0 or vim.tbl_isempty(vim.api.nvim_get_hl(0, { name = name })) then
      vim.api.nvim_set_hl(0, name, opts)
    end
  end

  -- Use semantic highlight groups that work with any colorscheme
  hl("AideBorder", { link = "FloatBorder" })
  hl("AideModeAsk", { link = "DiagnosticInfo" })
  hl("AideModePlan", { link = "DiagnosticHint" })
  hl("AideModeAgent", { link = "DiagnosticWarn" })
  hl("AideModeDebug", { link = "DiagnosticError" })
  hl("AideThinking", { link = "Comment" })
  hl("AideThinkingIcon", { link = "DiagnosticWarn" })
  hl("AideError", { link = "DiagnosticError" })
  hl("AideFilePath", { link = "Directory" })
  hl("AideSuccess", { link = "DiagnosticOk" })
  hl("AideSeparator", { link = "NonText" })
  hl("AideToolHeader", { link = "Function" })
  hl("AideToolSummary", { link = "DiagnosticHint" })
  hl("AideToolItem", { link = "Comment" })
  hl("AideToolDetail", { link = "NonText" })
  hl("AideToolBorder", { link = "NonText" })

  -- Panel statusline (airline-style bar)
  hl("AideStlModel", { link = "StatusLine" })
  hl("AideStlConv", { link = "StatusLine" })
  hl("AideStlDim", { link = "StatusLineNC" })
  hl("AideStlTools", { link = "DiagnosticHint" })
  hl("AideStlThinking", { link = "DiagnosticWarn" })
  hl("AideStlHints", { link = "StatusLineNC" })
  hl("AideStlSep", { link = "StatusLineNC" })

  -- Input syntax highlights
  hl("AideFileRef", { link = "Directory" })
  hl("AideMcpRef", { link = "Special" })
  hl("AideSlashCmd", { link = "Keyword" })

  -- Status banner highlights
  hl("AideBusy", { link = "DiagnosticWarn" })
  hl("AideBusyBorder", { link = "DiagnosticWarn" })
  hl("AideProgress", { link = "DiagnosticInfo" })
end

---Setup syntax highlighting for input buffer
---@param buf number
local function setup_input_syntax(buf)
  -- Create a namespace for input highlights
  local ns = vim.api.nvim_create_namespace("aide_input_hl")

  -- Set up autocmd to highlight on text change and refresh token count in winbar
  vim.api.nvim_create_autocmd({ "TextChanged", "TextChangedI" }, {
    buffer = buf,
    callback = function()
      M.update_input_winbar()
      vim.api.nvim_buf_clear_namespace(buf, ns, 0, -1)

      local lines = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
      for lnum, line in ipairs(lines) do
        -- Highlight @file and #file references
        local start = 1
        while true do
          local s, e = line:find("[@#][%w%.%-%_/]+", start)
          if not s then
            break
          end
          local ref = line:sub(s, e)
          local hl_group = ref:match("^@mcp:") and "AideMcpRef" or "AideFileRef"
          vim.api.nvim_buf_add_highlight(buf, ns, hl_group, lnum - 1, s - 1, e)
          start = e + 1
        end

        -- Highlight /commands at start of line
        local cmd_s, cmd_e = line:find("^/[%w_%-]+")
        if cmd_s then
          vim.api.nvim_buf_add_highlight(buf, ns, "AideSlashCmd", lnum - 1, cmd_s - 1, cmd_e)
        end
      end
    end,
  })
end

---Find existing buffer by name pattern
---@param pattern string
---@return number?
local function find_buffer_by_name(pattern)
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
---@param buf number
---@return number?
local function find_window_for_buffer(buf)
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
---@return number
local function create_panel_buffer()
  -- Reuse existing buffer if found
  local existing = find_buffer_by_name("aide://chat")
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
---@return number
---Omnifunc completion for @mcp: and @file: references
---@param findstart number
---@param base string
---@return number|table
local function aide_complete(findstart, base)
  if findstart == 1 then
    -- Find the start of the word
    local line = vim.api.nvim_get_current_line()
    local col = vim.api.nvim_win_get_cursor(0)[2]
    local start = col

    while start > 0 and line:sub(start, start):match("[%w@:_%-/.]") do
      start = start - 1
    end

    -- Widen for bracketed or quoted references: @[ or #[ or @" or #"
    local line_to_cursor = line:sub(1, col)

    -- Check for @[ or #[
    local last_at_bracket = line_to_cursor:match(".*()[@#]%[")
    if last_at_bracket then
      local after_bracket = line_to_cursor:sub(last_at_bracket)
      if not after_bracket:find("]", 1, true) then
        -- No closing ] between [ and cursor, set start to [ position
        start = last_at_bracket + 1  -- +1 because () returns position before match
      end
    end

    -- Check for @" or #"
    local last_at_quote = line_to_cursor:match('.*()[@#]"')
    if last_at_quote then
      local after_quote = line_to_cursor:sub(last_at_quote)
      if not after_quote:find('"', 2, true) then
        -- No closing " between opening " and cursor
        start = last_at_quote + 1
      end
    end

    return start
  else
    local completions = {}

    -- @mcp: completions
    if base:match("^@mcp:") or base:match("^@m") then
      local mcp = require("aide.mcp")
      local prefix = base:gsub("^@mcp:", "")
      for _, server in ipairs(mcp.get_servers()) do
        if server.name:lower():find(prefix:lower(), 1, true) or prefix == "" then
          table.insert(completions, {
            word = "@mcp:" .. server.name,
            menu = server.url and "[HTTP]" or "[Local]",
            kind = "MCP",
          })
        end
      end
    end

    -- @file or #file: completions - include open buffers first, then other files
    -- Support both @ and # as prefix for buffer references
    if (base:match("^@") or base:match("^#")) and not base:match("^@mcp") then
      -- Keep the original prefix (@ or #)
      local ref_prefix = base:sub(1, 1)
      local prefix = base:gsub("^[@#]", ""):lower()
      local seen = {}

      -- First: Open buffers (highest priority)
      local bufs = vim.api.nvim_list_bufs()
      for _, bufnr in ipairs(bufs) do
        local is_loaded = vim.api.nvim_buf_is_loaded(bufnr)
        local is_listed = vim.bo[bufnr].buflisted

        if is_loaded and is_listed then
          local name = vim.api.nvim_buf_get_name(bufnr)
          if name and name ~= "" and not name:match("aide://") then
            -- Get relative path
            local rel_path = vim.fn.fnamemodify(name, ":~:.")
            local filename = vim.fn.fnamemodify(name, ":t")

            -- Match if no prefix or prefix matches path/filename
            local matches = prefix == ""
              or (rel_path and rel_path:lower():find(prefix, 1, true))
              or (filename and filename:lower():find(prefix, 1, true))

            if matches and not seen[rel_path] then
              seen[rel_path] = true
              -- Check if buffer has unsaved changes
              local modified = vim.bo[bufnr].modified and " ●" or ""
              -- Wrap in brackets if path contains spaces
              local value = rel_path:find(" ", 1, true) and ("[" .. rel_path .. "]") or rel_path
              table.insert(completions, {
                word = ref_prefix .. value,
                menu = "[Buffer" .. modified .. "]",
                kind = "Buf",
              })
            end
          end
        end
      end

      -- Second: Files from references module (if available)
      local ok, references = pcall(require, "aide.references")
      if ok and references.complete then
        local refs = references.complete(prefix) or {}
        for _, ref in ipairs(refs) do
          local ref_path = ref:gsub("^[@#]", "")
          if not seen[ref_path] then
            -- Wrap in brackets if path contains spaces
            local value = ref_path:find(" ", 1, true) and ("[" .. ref_path .. "]") or ref_path
            table.insert(completions, {
              word = ref_prefix .. value,
              menu = "[File]",
              kind = "Ref",
            })
          end
        end
      end

      -- Always offer a "Browse files…" picker entry at the end
      table.insert(completions, {
        word = ref_prefix .. "__browse__",
        menu = "Browse project files…",
        kind = "Pick",
      })
    end

    -- @mentions completions (@diagnostics, @buffers, @quickfix, @git, @selection)
    if base:match("^@") and not base:match("^@mcp") then
      local ok_mentions, mentions = pcall(require, "aide.mentions")
      if ok_mentions then
        local mention_prefix = base:gsub("^@", "")
        for _, item in ipairs(mentions.complete(mention_prefix)) do
          table.insert(completions, item)
        end
      end
    end

    -- Show MCP hint if just @ typed
    if base == "@" then
      table.insert(completions, { word = "@mcp:", menu = "MCP server reference", kind = "Hint" })
    end

    -- Slash command completions
    if base:match("^/") then
      local commands = require("aide.commands")
      local prefix = base:gsub("^/", "")
      for _, cmd in ipairs(commands.complete(prefix)) do
        table.insert(completions, cmd)
      end
    end

    -- Show hint if just / typed
    if base == "/" then
      table.insert(completions, { word = "/help", menu = "Show all commands", kind = "Cmd" })
    end

    return completions
  end
end

local function create_input_buffer()
  -- Reuse existing buffer if found
  local existing = find_buffer_by_name("aide://input")
  if existing and vim.api.nvim_buf_is_valid(existing) then
    return existing
  end

  local buf = vim.api.nvim_create_buf(false, true)

  vim.bo[buf].buftype = "nofile"
  vim.bo[buf].bufhidden = "hide"
  vim.bo[buf].swapfile = false
  vim.bo[buf].filetype = "aide_input"
  vim.bo[buf].omnifunc = "v:lua.require'aide.ui'.complete"

  pcall(vim.api.nvim_buf_set_name, buf, "aide://input")

  -- Setup syntax highlighting for file references
  setup_input_syntax(buf)

  return buf
end

---Setup keymaps for the panel
---@param buf number
local function setup_panel_keymaps(buf)
  local cfg = config.get()

  local opts = { buffer = buf, noremap = true, silent = true }

  -- Mode cycling
  vim.keymap.set("n", cfg.keymaps.cycle_mode, function()
    M.cycle_mode()
  end, opts)

  vim.keymap.set("i", cfg.keymaps.cycle_mode, function()
    M.cycle_mode()
  end, opts)

  -- Cancel running job
  vim.keymap.set("n", cfg.keymaps.cancel, function()
    local aide = require("aide")
    aide.cancel()
  end, opts)

  -- Close panel with q
  vim.keymap.set("n", "q", function()
    M.close()
  end, opts)

  -- Toggle all tools with t
  vim.keymap.set("n", "t", function()
    M.toggle_all_inline_tools()
  end, { buffer = buf, noremap = true, silent = true, desc = "Toggle all tool details" })

  -- Toggle thinking section expansion with T
  vim.keymap.set("n", "T", function()
    M.toggle_thinking()
  end, { buffer = buf, noremap = true, silent = true, desc = "Toggle thinking details" })

  -- Number keys 1-9 to toggle specific tools
  for i = 1, 9 do
    vim.keymap.set("n", tostring(i), function()
      if M.inline_tools[i] then
        M.toggle_inline_tool(M.inline_tools[i].id)
      end
    end, { buffer = buf, noremap = true, silent = true, desc = "Toggle tool " .. i })
  end

  -- Continue after timeout/interruption with 'gc' (go continue)
  vim.keymap.set("n", "gc", function()
    M.continue_task()
  end, { buffer = buf, noremap = true, silent = true, desc = "Continue previous task" })

  -- Stop and revert with 'gs' (go stop)
  vim.keymap.set("n", "gs", function()
    local aide = require("aide")
    aide.stop()
  end, { buffer = buf, noremap = true, silent = true, desc = "Stop and revert current task" })

  -- Revert last task with 'gu' (go undo)
  vim.keymap.set("n", "gu", function()
    local aide = require("aide")
    aide.revert()
  end, { buffer = buf, noremap = true, silent = true, desc = "Revert last task" })

  -- Build/Execute plan with 'b'
  vim.keymap.set("n", "b", function()
    M.build_plan()
  end, { buffer = buf, noremap = true, silent = true, desc = "Build plan (switch to agent)" })

  -- Execute plan immediately with 'B'
  vim.keymap.set("n", "B", function()
    M.execute_plan()
  end, { buffer = buf, noremap = true, silent = true, desc = "Execute plan immediately" })

  -- Export to buffer with 'e'
  vim.keymap.set("n", "e", function()
    M.export_to_buffer()
  end, { buffer = buf, noremap = true, silent = true, desc = "Export to editable buffer" })

  -- Yank response to clipboard with 'y'
  vim.keymap.set("n", "y", function()
    local response = M.get_last_response()
    vim.fn.setreg("+", response)
    vim.fn.setreg('"', response)
    vim.notify("Aide: Response copied to clipboard", vim.log.levels.INFO)
  end, { buffer = buf, noremap = true, silent = true, desc = "Yank response" })

  -- Review changes with 'r'
  vim.keymap.set("n", "r", function()
    local review = require("aide.review")
    review.review_git_changes()
  end, { buffer = buf, noremap = true, silent = true, desc = "Review git changes" })

  -- Quick diff with 'd'
  vim.keymap.set("n", "d", function()
    local review = require("aide.review")
    review.quick_diff()
  end, { buffer = buf, noremap = true, silent = true, desc = "Quick git diff" })

  -- Model picker with 'm'
  vim.keymap.set("n", "m", function()
    M.pick_model()
  end, { buffer = buf, noremap = true, silent = true, desc = "Change model" })

  -- Continue interrupted response with 'C'
  vim.keymap.set("n", "C", function()
    M.handle_continue()
  end, { buffer = buf, noremap = true, silent = true, desc = "Continue interrupted response" })

  -- Search/browse output with 'o' (Telescope) or '/' (built-in search)
  vim.keymap.set("n", "o", function()
    local tel = require("aide.telescope")
    tel.output()
  end, { buffer = buf, noremap = true, silent = true, desc = "Browse output with Telescope" })

  -- Help popup with '?'
  vim.keymap.set("n", "?", function()
    M.show_help()
  end, { buffer = buf, noremap = true, silent = true, desc = "Show help" })

  -- Jump to input window with 'gi'
  vim.keymap.set("n", "gi", function()
    if M.input_win and vim.api.nvim_win_is_valid(M.input_win) then
      vim.api.nvim_set_current_win(M.input_win)
      vim.cmd("startinsert")
    end
  end, { buffer = buf, noremap = true, silent = true, desc = "Go to input" })

  -- G — jump to bottom AND resume auto-scroll
  vim.keymap.set("n", "G", function()
    M._user_scrolled = false
    local line_count = vim.api.nvim_buf_line_count(buf)
    pcall(vim.api.nvim_win_set_cursor, 0, { line_count, 0 })
    vim.cmd("normal! zb")
  end, { buffer = buf, noremap = true, silent = true, desc = "Go to bottom / resume auto-scroll" })

  -- Detect when user scrolls up manually — pause auto-scroll
  vim.api.nvim_create_autocmd("CursorMoved", {
    buffer = buf,
    callback = function()
      if not M.panel_win or not vim.api.nvim_win_is_valid(M.panel_win) then
        return
      end
      local cursor = vim.api.nvim_win_get_cursor(M.panel_win)
      local line_count = vim.api.nvim_buf_line_count(buf)
      -- Consider "at bottom" if within 3 lines of the last content line
      local content_end = math.max(1, line_count - 5) -- account for padding
      if cursor[1] < content_end - 3 then
        M._user_scrolled = true
      end
    end,
    desc = "Detect manual scroll in Aide panel",
  })
end

---Setup keymaps for the input buffer
---@param buf number
local function setup_input_keymaps(buf)
  local cfg = config.get()
  local opts = { buffer = buf, noremap = true, silent = true }

  -- Send prompt with Enter
  vim.keymap.set("n", cfg.keymaps.send, function()
    M.send_prompt()
  end, opts)

  vim.keymap.set("i", "<C-CR>", function()
    M.send_prompt()
  end, opts)

  -- Continue interrupted response with Shift-Enter
  vim.keymap.set("n", "<S-CR>", function()
    M.handle_continue()
  end, vim.tbl_extend("force", opts, { desc = "Continue interrupted response" }))

  vim.keymap.set("i", "<S-CR>", function()
    M.handle_continue()
  end, vim.tbl_extend("force", opts, { desc = "Continue interrupted response" }))

  -- Ctrl+Space to trigger omni-completion (doesn't interfere with Copilot)
  vim.keymap.set("i", "<C-Space>", "<C-x><C-o><C-p>", { buffer = buf, noremap = true })

  -- Check if Telescope is available
  local has_telescope = pcall(require, "telescope")

  -- Double-tap detection for @ and #
  -- Single tap: insert character
  -- Double tap: open Telescope file picker
  local last_tap = { char = nil, time = 0 }
  local DOUBLE_TAP_MS = 300

  local function handle_file_trigger(char)
    return function()
      local now = uv.now()

      if last_tap.char == char and (now - last_tap.time) < DOUBLE_TAP_MS then
        -- Double tap detected! Delete the first character and open Telescope
        last_tap.char = nil
        last_tap.time = 0

        -- Delete the previously inserted character
        local keys = vim.api.nvim_replace_termcodes("<BS>", true, false, true)
        vim.api.nvim_feedkeys(keys, "n", false)

        if has_telescope then
          vim.schedule(function()
            vim.cmd("stopinsert")
            local telescope = require("aide.telescope")
            telescope.pick_file_for_input(char)
          end)
        else
          -- Fallback: trigger omni-completion
          vim.schedule(function()
            local omni_keys =
              vim.api.nvim_replace_termcodes(char .. "<C-x><C-o><C-p>", true, false, true)
            vim.api.nvim_feedkeys(omni_keys, "n", false)
          end)
        end
      else
        -- Single tap: just insert the character and record timing
        last_tap.char = char
        last_tap.time = now
        local keys = vim.api.nvim_replace_termcodes(char, true, false, true)
        vim.api.nvim_feedkeys(keys, "n", false)
      end
    end
  end

  -- @ and # - single tap inserts, double tap opens file picker
  vim.keymap.set("i", "#", handle_file_trigger("#"), { buffer = buf, noremap = true })
  vim.keymap.set("i", "@", handle_file_trigger("@"), { buffer = buf, noremap = true })

  -- / triggers slash command completion (only at start of line)
  vim.keymap.set("i", "/", function()
    local col = vim.api.nvim_win_get_cursor(0)[2]
    local line = vim.api.nvim_get_current_line()
    if col == 0 or line:sub(1, col):match("^%s*$") then
      -- <C-x><C-o> opens omni completion; <C-p> deselects the auto-chosen first item
      local keys = vim.api.nvim_replace_termcodes("/<C-x><C-o><C-p>", true, false, true)
      vim.api.nvim_feedkeys(keys, "n", false)
    else
      local keys = vim.api.nvim_replace_termcodes("/", true, false, true)
      vim.api.nvim_feedkeys(keys, "n", false)
    end
  end, { buffer = buf, noremap = true })

  -- Close completion menu with Escape
  vim.keymap.set("i", "<Esc>", function()
    if vim.fn.pumvisible() == 1 then
      return "<C-e>"
    else
      return "<Esc>"
    end
  end, { buffer = buf, expr = true, noremap = true })

  -- Mode cycling
  vim.keymap.set("n", cfg.keymaps.cycle_mode, function()
    M.cycle_mode()
  end, opts)

  vim.keymap.set("i", cfg.keymaps.cycle_mode, function()
    M.cycle_mode()
  end, opts)

  -- Cancel
  vim.keymap.set("n", cfg.keymaps.cancel, function()
    local aide = require("aide")
    aide.cancel()
  end, opts)

  -- File picker via completion: detect __browse__ sentinel inserted by omnifunc
  vim.api.nvim_create_autocmd("CompleteDone", {
    buffer = buf,
    callback = function()
      local completed = vim.v.completed_item
      if not completed or not completed.word then
        return
      end
      local word = completed.word
      if not word:match("__browse__$") then
        return
      end

      -- Extract the prefix character (@ or #)
      local ref_prefix = word:sub(1, 1)

      -- Remove the sentinel text from the buffer
      vim.schedule(function()
        local line = vim.api.nvim_get_current_line()
        local cleaned = line:gsub(vim.pesc(word), "")
        vim.api.nvim_set_current_line(cleaned)

        -- Open file picker
        local telescope_available = pcall(require, "telescope")
        if telescope_available then
          vim.cmd("stopinsert")
          local telescope = require("aide.telescope")
          telescope.pick_file_for_input(ref_prefix)
        else
          -- Fallback: vim.ui.select with project files
          M.pick_file_fallback(ref_prefix)
        end
      end)
    end,
  })
end

---Setup autocmd to track the last real editor buffer/window
local function setup_editor_tracking()
  vim.api.nvim_create_autocmd({ "BufLeave", "BufEnter" }, {
    group = vim.api.nvim_create_augroup("AideLastEditor", { clear = true }),
    callback = function(args)
      local buf = args.buf
      local win = vim.api.nvim_get_current_win()
      local name = vim.api.nvim_buf_get_name(buf)

      -- Skip empty buffers
      if name == "" then
        return
      end

      -- Skip aide:// buffers
      if name:match("^aide://") then
        return
      end

      -- Skip special buffer types
      if vim.bo[buf].buftype ~= "" then
        return
      end

      -- Skip if current window is an Aide window
      if is_aide_window(win) then
        return
      end

      -- Record this buffer/window pair
      M.last_editor_buf = buf
      M.last_editor_win = win
    end,
  })
end

---Get the active editor buffer (last real editor buffer that's still valid)
---@return number? Buffer number or nil if no valid editor buffer
function M.get_active_editor_buf()
  if not M.last_editor_buf then
    return nil
  end

  -- Check if buffer is still valid
  if not vim.api.nvim_buf_is_valid(M.last_editor_buf) then
    return nil
  end

  -- Check if buffer is loaded
  if not vim.api.nvim_buf_is_loaded(M.last_editor_buf) then
    return nil
  end

  -- Re-check that it's not an Aide buffer
  local name = vim.api.nvim_buf_get_name(M.last_editor_buf)
  if name:match("^aide://") then
    return nil
  end

  return M.last_editor_buf
end

---Open the chat panel
---@param mode? "ask"|"plan"|"agent"
function M.open(mode)
  if mode then
    M.current_mode = mode
  end

  -- Setup editor tracking (idempotent due to clear = true)
  setup_editor_tracking()

  -- Capture current buffer/window if it's a valid editor buffer
  local current_buf = vim.api.nvim_get_current_buf()
  local current_win = vim.api.nvim_get_current_win()
  local current_name = vim.api.nvim_buf_get_name(current_buf)
  if
    current_name ~= ""
    and not current_name:match("^aide://")
    and vim.bo[current_buf].buftype == ""
    and not is_aide_window(current_win)
  then
    M.last_editor_buf = current_buf
    M.last_editor_win = current_win
  end

  -- Fetch available models (async, non-blocking)
  M.fetch_models()

  -- Setup highlights
  M.setup_highlights()

  local cfg = config.get()

  -- Sync state with existing windows/buffers (handles reload case)
  local existing_panel_buf = find_buffer_by_name("aide://chat")
  local existing_input_buf = find_buffer_by_name("aide://input")

  if existing_panel_buf and vim.api.nvim_buf_is_valid(existing_panel_buf) then
    M.panel_buf = existing_panel_buf
    M.panel_win = find_window_for_buffer(existing_panel_buf)
  end

  if existing_input_buf and vim.api.nvim_buf_is_valid(existing_input_buf) then
    M.input_buf = existing_input_buf
    M.input_win = find_window_for_buffer(existing_input_buf)
  end

  -- Check if panel is already open
  if M.panel_win and vim.api.nvim_win_is_valid(M.panel_win) then
    vim.api.nvim_set_current_win(M.input_win or M.panel_win)
    M.refresh()
    M.update_winbar()
    M.update_input_winbar()
    return
  end

  -- Create buffers if needed
  if not M.panel_buf or not vim.api.nvim_buf_is_valid(M.panel_buf) then
    M.panel_buf = create_panel_buffer()
  end
  setup_panel_keymaps(M.panel_buf)

  if not M.input_buf or not vim.api.nvim_buf_is_valid(M.input_buf) then
    M.input_buf = create_input_buffer()
  end
  setup_input_keymaps(M.input_buf)

  if cfg.ui.layout == "float" then
    M.open_float()
  else
    M.open_split()
  end

  -- Load message count from session history
  local context_mod = require("aide.context")
  local session = require("aide.session")
  local project_root = context_mod.get_project_root()
  local history = session.get_history(project_root)
  M.message_count = #history

  -- Show welcome message on first open (if no history)
  if M.message_count == 0 then
    M.show_welcome()
  end

  M.refresh()
end

---Get the statusline text for the panel window (single consolidated bar)
---Layout: [mode] | [spinner] | [model]                          [? help]
---@return string
local function get_panel_statusline()
  local left = {}
  local right = {}

  -- Left: mode badge (always first)
  local icon = get_mode_icon(M.current_mode)
  local label = MODE_LABELS[M.current_mode] or M.current_mode
  table.insert(left, "%#AideMode" .. label .. "#  " .. icon .. label .. "  %*")

  -- Left: loop progress (takes priority over generic busy indicator)
  if M.loop_state then
    local ls = M.loop_state
    local short = ls.task:sub(1, 30) .. (ls.task:len() > 30 and "…" or "")
    local spinner = SPINNER_FRAMES[M.spinner_frame] or SPINNER_FRAMES[1]
    table.insert(
      left,
      "%#DiagnosticInfo# "
        .. spinner
        .. string.format(" task %d/%d: %s ", ls.current, ls.total, short)
        .. "%*"
    )
  -- Left: status indicator (done / busy / thinking)
  elseif M.is_done and not M.is_busy then
    local activity = M.activity or "done"
    table.insert(left, "%#DiagnosticOk# ✓ " .. activity .. " %*")
  elseif M.is_busy or M.is_thinking then
    local spinner = SPINNER_FRAMES[M.spinner_frame] or SPINNER_FRAMES[1]
    local activity = M.activity or "working"
    table.insert(left, "%#DiagnosticInfo# " .. spinner .. " " .. activity .. " %*")
  end

  -- Left: model
  if M.current_model then
    local model_display = M.get_model_display()
    table.insert(left, "%#AideStlModel# " .. model_display .. " %*")
  end

  -- Right: compact help hint
  table.insert(right, "%#AideStlHints# ? help %*")

  return table.concat(left, "%#AideStlSep#│%*") .. "%=" .. table.concat(right, "")
end

---Update the panel statusline (the single consolidated bar at the bottom of the output window)
function M.update_winbar()
  if M.panel_win and vim.api.nvim_win_is_valid(M.panel_win) then
    vim.wo[M.panel_win].statusline = get_panel_statusline()
  end
end

---Set the current context for display
---@param ctx? AideContext
function M.set_context(ctx)
  M.current_context = ctx
  M.update_winbar()
end

---Increment message count
function M.increment_message_count()
  M.message_count = M.message_count + 1
  M.update_winbar()
end

---Set message count (e.g., from loaded history)
---@param count number
function M.set_message_count(count)
  M.message_count = count
  M.update_winbar()
end

---Reset message count (new conversation)
function M.reset_message_count()
  M.message_count = 0
  M.update_winbar()
end

---@class ToolDescription
---@field action string What the tool is doing (verb)
---@field target? string Primary target (file, pattern, etc.)
---@field details? string[] Additional details to show
---@field category string Category for grouping

---Known tool mappings for common AI tools
local KNOWN_TOOLS = {
  -- Cursor CLI tools (capitalized, extracted from tool_call keys)
  ["Read"] = { action = "Reading file", category = "read" },
  ["Grep"] = { action = "Searching code", category = "search" },
  ["Glob"] = { action = "Finding files", category = "search" },
  ["Write"] = { action = "Writing file", category = "write" },
  ["Edit"] = { action = "Editing file", category = "write" },
  ["StrReplace"] = { action = "Replacing text", category = "write" },
  ["Delete"] = { action = "Deleting", category = "write" },
  ["Shell"] = { action = "Running command", category = "shell" },
  ["Bash"] = { action = "Running bash", category = "shell" },
  ["ListDir"] = { action = "Listing directory", category = "read" },
  ["Ls"] = { action = "Listing directory", category = "read" },
  ["WebFetch"] = { action = "Fetching URL", category = "web" },
  ["SemanticSearch"] = { action = "Semantic search", category = "search" },
  ["TodoWrite"] = { action = "Writing todos", category = "other" },
  ["EditNotebook"] = { action = "Editing notebook", category = "write" },
  ["FetchMcpResource"] = { action = "Fetching MCP resource", category = "mcp" },
  ["ListMcpResources"] = { action = "Listing MCP resources", category = "mcp" },

  -- File operations (lowercase variants)
  ["read_file"] = { action = "Reading file", category = "read" },
  ["read"] = { action = "Reading file", category = "read" },
  ["view_file"] = { action = "Viewing file", category = "read" },
  ["write_file"] = { action = "Writing file", category = "write" },
  ["write"] = { action = "Writing file", category = "write" },
  ["create_file"] = { action = "Creating file", category = "write" },
  ["edit_file"] = { action = "Editing file", category = "write" },
  ["str_replace"] = { action = "Replacing text", category = "write" },
  ["strreplace"] = { action = "Replacing text", category = "write" },
  ["delete_file"] = { action = "Deleting file", category = "write" },
  ["delete"] = { action = "Deleting", category = "write" },

  -- Search operations
  ["grep"] = { action = "Searching code", category = "search" },
  ["ripgrep"] = { action = "Searching code", category = "search" },
  ["search"] = { action = "Searching", category = "search" },
  ["find_files"] = { action = "Finding files", category = "search" },
  ["glob"] = { action = "Finding files", category = "search" },
  ["list_dir"] = { action = "Listing directory", category = "read" },
  ["ls"] = { action = "Listing directory", category = "read" },

  -- Shell operations
  ["shell"] = { action = "Running command", category = "shell" },
  ["bash"] = { action = "Running bash", category = "shell" },
  ["run_command"] = { action = "Running command", category = "shell" },
  ["terminal"] = { action = "Running terminal", category = "shell" },
  ["exec"] = { action = "Executing", category = "shell" },

  -- Git operations
  ["git_diff"] = { action = "Getting diff", category = "git" },
  ["git_status"] = { action = "Git status", category = "git" },
  ["git_log"] = { action = "Git log", category = "git" },
  ["git_blame"] = { action = "Git blame", category = "git" },

  -- Web operations
  ["fetch"] = { action = "Fetching URL", category = "web" },
  ["webfetch"] = { action = "Fetching URL", category = "web" },
  ["http"] = { action = "HTTP request", category = "web" },

  -- LSP operations
  ["get_definition"] = { action = "Getting definition", category = "lsp" },
  ["find_references"] = { action = "Finding references", category = "lsp" },
  ["hover"] = { action = "Getting hover info", category = "lsp" },

  -- Cursor/Claude specific
  ["todowrite"] = { action = "Writing todos", category = "other" },
  ["todo_write"] = { action = "Writing todos", category = "other" },
}

---Get a human-readable description of a tool action
---@param tool_name string
---@param tool_input? table
---@return ToolDescription
local function describe_tool(tool_name, tool_input)
  tool_input = tool_input or {}

  -- Debug log when we get a generic tool name
  local cfg = require("aide.config")
  if cfg.is_debug() then
    cfg.debug(
      "describe_tool: name=%s, input_keys=%s",
      tool_name or "nil",
      tool_input and table.concat(vim.tbl_keys(tool_input), ",") or "nil"
    )
  end

  -- If we got "tool" as the name, try to infer from input
  if tool_name == "tool" or tool_name == nil or tool_name == "" then
    -- Try to guess from common input field patterns
    if tool_input.path or tool_input.file_path then
      tool_name = "read_file"
    elseif tool_input.command or tool_input.cmd then
      tool_name = "shell"
    elseif tool_input.pattern or tool_input.regex then
      tool_name = "grep"
    elseif tool_input.glob_pattern then
      tool_name = "glob"
    elseif tool_input.url then
      tool_name = "fetch"
    elseif tool_input.old_string and tool_input.new_string then
      tool_name = "str_replace"
    else
      tool_name = "tool"
    end
  end

  local result = {
    action = "Using",
    target = nil,
    details = {},
    category = "other",
  }

  local name_lower = tool_name:lower()

  -- First check for known tools by exact name and variations
  local known = KNOWN_TOOLS[name_lower]
    or KNOWN_TOOLS[name_lower:gsub("-", "_")]
    or KNOWN_TOOLS[name_lower:gsub("_", "-")]
    or KNOWN_TOOLS[tool_name] -- Try original case
  if known then
    result.action = known.action
    result.category = known.category
    -- Try to extract target from common input fields
    result.target = tool_input.path
      or tool_input.file
      or tool_input.file_path
      or tool_input.pattern
      or tool_input.query
      or tool_input.command
      or tool_input.url
      or tool_input.directory
      or tool_input.glob_pattern
      or tool_input.target_directory
      or tool_input.search_phrase
      or tool_input.libraryId
      or tool_input.libraryName

    -- Add details from input based on category
    if result.category == "search" then
      if tool_input.pattern then
        table.insert(result.details, "Pattern: " .. tostring(tool_input.pattern):sub(1, 40))
      end
      if tool_input.glob then
        table.insert(result.details, "Files: " .. tostring(tool_input.glob):sub(1, 40))
      end
    end
    if result.category == "shell" and tool_input.command then
      table.insert(result.details, "Command: " .. tostring(tool_input.command):sub(1, 40))
    end
    if result.category == "mcp" then
      -- Extract useful info for MCP tools
      if tool_input.search_phrase then
        result.target = tool_input.search_phrase
      end
      if tool_input.libraryName then
        result.target = tool_input.libraryName
      end
      if tool_input.url then
        result.target = tool_input.url:match("([^/]+/[^/]+)$") or tool_input.url
      end
    end

    return result
  end

  -- File reading operations
  if name_lower:match("read") or name_lower == "cat" or name_lower == "view" then
    result.action = "Reading file"
    result.target = tool_input.path or tool_input.file_path or tool_input.file
    result.category = "read"
    if tool_input.start_line or tool_input.end_line then
      table.insert(
        result.details,
        string.format("Lines %s-%s", tool_input.start_line or "1", tool_input.end_line or "end")
      )
    end

  -- File writing/editing operations
  elseif
    name_lower:match("write")
    or name_lower:match("edit")
    or name_lower:match("str_replace")
    or name_lower:match("patch")
  then
    result.action = "Editing file"
    result.target = tool_input.path or tool_input.file_path or tool_input.file
    result.category = "write"
    if tool_input.old_string then
      local old = tool_input.old_string:sub(1, 30):gsub("\n", "↵")
      if #tool_input.old_string > 30 then
        old = old .. "..."
      end
      table.insert(result.details, 'Replacing: "' .. old .. '"')
    end
    if tool_input.new_string then
      local new = tool_input.new_string:sub(1, 30):gsub("\n", "↵")
      if #tool_input.new_string > 30 then
        new = new .. "..."
      end
      table.insert(result.details, 'With: "' .. new .. '"')
    end

  -- File creation
  elseif
    name_lower:match("create")
    or name_lower:match("touch")
    or name_lower:match("new_file")
  then
    result.action = "Creating file"
    result.target = tool_input.path or tool_input.file_path
    result.category = "write"

  -- File deletion
  elseif name_lower:match("delete") or name_lower:match("remove") or name_lower == "rm" then
    result.action = "Deleting"
    result.target = tool_input.path or tool_input.file_path
    result.category = "write"

  -- Search operations
  elseif
    name_lower:match("search")
    or name_lower:match("grep")
    or name_lower:match("ripgrep")
    or name_lower == "rg"
  then
    result.action = "Searching"
    result.target = tool_input.pattern or tool_input.query or tool_input.regex
    result.category = "search"
    if tool_input.path or tool_input.directory then
      table.insert(result.details, "In: " .. (tool_input.path or tool_input.directory))
    end
    if tool_input.include or tool_input.glob then
      table.insert(result.details, "Files: " .. (tool_input.include or tool_input.glob))
    end

  -- File finding
  elseif name_lower:match("find") or name_lower:match("glob") or name_lower:match("locate") then
    result.action = "Finding files"
    result.target = tool_input.pattern or tool_input.glob or tool_input.name
    result.category = "search"
    if tool_input.path or tool_input.directory then
      table.insert(result.details, "In: " .. (tool_input.path or tool_input.directory))
    end

  -- Shell/command operations
  elseif
    name_lower:match("run")
    or name_lower:match("exec")
    or name_lower:match("shell")
    or name_lower:match("bash")
    or name_lower:match("command")
    or name_lower:match("terminal")
  then
    result.action = "Running command"
    result.target = tool_input.command or tool_input.cmd
    result.category = "shell"
    if tool_input.working_directory or tool_input.cwd then
      table.insert(result.details, "In: " .. (tool_input.working_directory or tool_input.cwd))
    end

  -- Directory listing
  elseif name_lower:match("list") or name_lower == "ls" or name_lower:match("dir") then
    result.action = "Listing directory"
    result.target = tool_input.path or tool_input.directory or "."
    result.category = "read"

  -- LSP operations
  elseif name_lower:match("definition") then
    result.action = "Getting definition"
    result.target = tool_input.symbol or tool_input.word
    result.category = "lsp"
  elseif name_lower:match("reference") then
    result.action = "Finding references"
    result.target = tool_input.symbol or tool_input.word
    result.category = "lsp"
  elseif name_lower:match("hover") or name_lower:match("info") then
    result.action = "Getting info"
    result.target = tool_input.symbol or tool_input.word
    result.category = "lsp"

  -- Git operations
  elseif name_lower:match("git") then
    if name_lower:match("diff") then
      result.action = "Git diff"
      result.target = tool_input.file or tool_input.path
    elseif name_lower:match("status") then
      result.action = "Git status"
    elseif name_lower:match("log") then
      result.action = "Git log"
      if tool_input.n or tool_input.count then
        table.insert(result.details, "Last " .. (tool_input.n or tool_input.count) .. " commits")
      end
    elseif name_lower:match("blame") then
      result.action = "Git blame"
      result.target = tool_input.file or tool_input.path
    else
      result.action = "Git " .. name_lower:gsub("git_?", "")
    end
    result.category = "git"

  -- Web/fetch operations
  elseif
    name_lower:match("fetch")
    or name_lower:match("http")
    or name_lower:match("curl")
    or name_lower:match("request")
  then
    result.action = "Fetching URL"
    result.target = tool_input.url or tool_input.uri
    result.category = "web"

  -- MCP operations
  elseif name_lower:match("mcp") then
    result.action = "MCP: " .. tool_name:gsub("mcp_?", "")
    result.category = "mcp"

  -- Default: try to extract something useful from tool name patterns
  else
    -- Try to identify category from tool name
    if name_lower:match("mcp") or name_lower:match("%-") then
      result.category = "mcp"
      -- Clean up MCP tool names
      local clean_name = tool_name:gsub("^[%w_]+-", ""):gsub("_", " ")
      result.action = "MCP: " .. clean_name
    elseif
      name_lower:match("read")
      or name_lower:match("get")
      or name_lower:match("fetch")
      or name_lower:match("list")
    then
      result.category = "read"
      result.action = tool_name:gsub("_", " "):gsub("^%l", string.upper)
    elseif
      name_lower:match("write")
      or name_lower:match("create")
      or name_lower:match("edit")
      or name_lower:match("update")
    then
      result.category = "write"
      result.action = tool_name:gsub("_", " "):gsub("^%l", string.upper)
    elseif name_lower:match("search") or name_lower:match("find") or name_lower:match("query") then
      result.category = "search"
      result.action = tool_name:gsub("_", " "):gsub("^%l", string.upper)
    elseif
      name_lower:match("run")
      or name_lower:match("exec")
      or name_lower:match("shell")
      or name_lower:match("command")
    then
      result.category = "shell"
      result.action = tool_name:gsub("_", " "):gsub("^%l", string.upper)
    elseif name_lower:match("git") then
      result.category = "git"
      result.action = tool_name:gsub("_", " "):gsub("^%l", string.upper)
    else
      result.action = tool_name:gsub("_", " "):gsub("^%l", string.upper)
    end

    -- Try common parameter names for target
    result.target = tool_input.path
      or tool_input.file
      or tool_input.file_path
      or tool_input.query
      or tool_input.pattern
      or tool_input.command
      or tool_input.url
      or tool_input.directory
      or tool_input.glob_pattern
      or tool_input.target_directory
      or tool_input.libraryId
      or tool_input.libraryName

    -- Add any useful details from input
    for key, value in pairs(tool_input) do
      if type(value) == "string" and #value > 0 and #value < 100 then
        if key ~= "path" and key ~= "file" and key ~= "query" and key ~= "command" then
          local detail = key:gsub("_", " ") .. ": " .. tostring(value):sub(1, 50)
          table.insert(result.details, detail)
          if #result.details >= 2 then
            break
          end
        end
      end
    end
  end

  return result
end

---Add a tool call to the current section
---@param tool_name string
---@param tool_input? table
function M.add_tool_call(tool_name, tool_input)
  local desc = describe_tool(tool_name, tool_input)

  local entry = {
    name = tool_name,
    action = desc.action,
    target = desc.target,
    details = desc.details,
    category = desc.category,
    input = tool_input,
    timestamp = os.time(),
  }

  table.insert(M.tool_sections, entry)
end

---Clear tool sections
function M.clear_tool_sections()
  M.tool_sections = {}
end

---Clear inline tools
function M.clear_inline_tools()
  M.inline_tools = {}
  M.tool_id_counter = 0
  M.tools_summary_expanded = false
end

---Add an inline tool call (starts in "running" state)
---@param tool_name string
---@param tool_input? table
---@return number tool_id The ID of the created tool
function M.add_inline_tool(tool_name, tool_input)
  local desc = describe_tool(tool_name, tool_input)

  M.tool_id_counter = M.tool_id_counter + 1
  local tool_id = M.tool_id_counter

  local tool = {
    id = tool_id,
    name = tool_name,
    action = desc.action,
    target = desc.target,
    category = desc.category,
    input = tool_input,
    details = desc.details,
    state = "running",
    start_time = uv.now(),
    duration = nil,
    expanded = false,
    output_line = #M.output_lines + 1, -- Will be rendered at this position
    result = nil,
  }

  table.insert(M.inline_tools, tool)

  -- Also add to legacy tool_sections for compatibility
  M.add_tool_call(tool_name, tool_input)

  -- Trigger refresh to show the tool inline
  M.refresh()

  return tool_id
end

---Complete an inline tool
---@param tool_id number
---@param result? string Optional result message
function M.complete_inline_tool(tool_id, result)
  for _, tool in ipairs(M.inline_tools) do
    if tool.id == tool_id then
      tool.state = "completed"
      tool.duration = (uv.now() - tool.start_time) / 1000
      tool.result = result
      M.refresh()
      return
    end
  end
end

---Fail an inline tool
---@param tool_id number
---@param error_msg? string
function M.fail_inline_tool(tool_id, error_msg)
  for _, tool in ipairs(M.inline_tools) do
    if tool.id == tool_id then
      tool.state = "failed"
      tool.duration = (uv.now() - tool.start_time) / 1000
      tool.result = error_msg or "Failed"
      M.refresh()
      return
    end
  end
end

---Toggle expansion of an inline tool
---@param tool_id number
function M.toggle_inline_tool(tool_id)
  for _, tool in ipairs(M.inline_tools) do
    if tool.id == tool_id then
      tool.expanded = not tool.expanded
      M.refresh()
      return
    end
  end
end

---Toggle tool summary bar expansion (Cursor-style)
function M.toggle_all_inline_tools()
  if #M.inline_tools == 0 then
    vim.notify("No tools to toggle", vim.log.levels.INFO)
    return
  end

  M.tools_summary_expanded = not M.tools_summary_expanded
  M.refresh()

  local state = M.tools_summary_expanded and "expanded" or "collapsed"
  vim.notify("Tools " .. state, vim.log.levels.INFO)
end

---Render tool section summary (collapsed view)
---@return string[]
local function render_tools_collapsed()
  if #M.tool_sections == 0 then
    return {}
  end

  local lines = {}

  -- Get recent tools for summary
  local recent = {}
  local start_idx = math.max(1, #M.tool_sections - 2)
  for i = start_idx, #M.tool_sections do
    local tool = M.tool_sections[i]
    local icon = CATEGORY_ICONS[tool.category] or "⚙️"
    table.insert(recent, icon .. " " .. tool.action)
  end

  table.insert(lines, "")
  table.insert(
    lines,
    "╭─ Ran "
      .. #M.tool_sections
      .. " tool"
      .. (#M.tool_sections > 1 and "s" or "")
      .. " ─────────────────────────────╮"
  )
  table.insert(
    lines,
    "│ "
      .. table.concat(recent, " → ")
      .. string.rep(" ", math.max(0, 42 - #table.concat(recent, " → ")))
      .. " │"
  )
  table.insert(
    lines,
    "╰─────────────────────────── [t to expand] ─╯"
  )

  return lines
end

---Render tool section expanded (Cursor-style)
---@return string[]
local function render_tools_expanded()
  if #M.tool_sections == 0 then
    return {}
  end

  local lines = {}
  table.insert(lines, "")

  for i, tool in ipairs(M.tool_sections) do
    -- Header like Cursor: "Ran command: xxx" or "Read file: xxx"
    local icon = CATEGORY_ICONS[tool.category] or "⚙️"
    local header = icon .. " " .. tool.action
    if tool.name and tool.name ~= "tool" and tool.name ~= tool.action then
      header = header .. ": " .. tool.name
    end

    table.insert(
      lines,
      "╭─ " .. header .. " " .. string.rep("─", math.max(1, 43 - #header)) .. "╮"
    )

    -- Show the actual command/path with highlighting
    if tool.target then
      local target = tostring(tool.target)
      if #target > 50 then
        target = target:sub(1, 47) .. "..."
      end
      -- Show as code-like block
      table.insert(
        lines,
        "│ $ " .. target .. string.rep(" ", math.max(0, 43 - #target)) .. " │"
      )
    end

    -- Show details as output
    if tool.details and #tool.details > 0 then
      for _, detail in ipairs(tool.details) do
        local d = tostring(detail)
        if #d > 46 then
          d = d:sub(1, 43) .. "..."
        end
        table.insert(lines, "│   " .. d .. string.rep(" ", math.max(0, 43 - #d)) .. " │")
      end
    end

    table.insert(
      lines,
      "╰──────────────────────────────────────────────╯"
    )

    -- Add spacing between tools (except for last)
    if i < #M.tool_sections then
      table.insert(lines, "")
    end
  end

  table.insert(lines, "")
  table.insert(lines, "                            [t to collapse]")

  return lines
end

---Get rendered tool section
---@return string[]
function M.render_tool_section()
  if M.tools_expanded then
    return render_tools_expanded()
  else
    return render_tools_collapsed()
  end
end

---Toggle tool section expansion
function M.toggle_tools()
  M.tools_expanded = not M.tools_expanded
  M.refresh()

  local state = M.tools_expanded and "expanded" or "collapsed"
  vim.notify("Tools " .. state, vim.log.levels.INFO)
end

---Show welcome message with suggestions
---Shows on first open and on reopen when there's no conversation content
function M.show_welcome()
  -- Skip if there's real conversation content (non-empty, non-welcome lines)
  local has_content = false
  for _, line in ipairs(M.output_lines) do
    if
      line ~= ""
      and not line:match("^╭")
      and not line:match("^│")
      and not line:match("^╰")
      and not line:match("^󰚩 Welcome")
      and not line:match("^Type your")
      and not line:match("^Press %?")
    then
      has_content = true
      break
    end
  end
  if has_content then
    return
  end

  M.output_lines = {
    "󰚩 Welcome to Aide!",
    "",
    "╭─ Modes ──────────────────────────────────╮",
    "│ 󰚩 Agent    AI proposes code changes     │",
    "│ 󰙅 Plan     See what AI would do         │",
    "│ 󰘥 Ask      Q&A without edits            │",
    "│  Debug    Ask with diagnostics          │",
    "│                                          │",
    "│ Cycle modes: <S-Tab>                     │",
    "╰──────────────────────────────────────────╯",
    "",
    "╭─ Slash Commands ─────────────────────────╮",
    "│ /fix       Fix bugs in the code         │",
    "│ /explain   Explain selected code        │",
    "│ /test      Generate unit tests          │",
    "│ /refactor  Improve code quality         │",
    "│ /docs      Add documentation            │",
    "│ /review    Code review plan (b:build)   │",
    "│ /optimize  Improve performance          │",
    "│ /help      Show all commands            │",
    "╰──────────────────────────────────────────╯",
    "",
    "╭─ Quick Actions ──────────────────────────╮",
    "│ :AideFix      Fix error under cursor  │",
    "│ :AideAction   Browse all actions      │",
    "│ :AideStop     Stop & revert task (gs) │",
    "│ :AideRevert   Revert last task (gu)   │",
    "│ :h aide       Full documentation      │",
    "╰──────────────────────────────────────────╯",
    "",
    "Type your prompt below and press Enter!",
    "Shift-Enter to continue interrupted tasks.",
    "Press ? for all keyboard shortcuts.",
    "",
  }

  M.refresh()
end

---Show a floating help popup with all panel keybindings
function M.show_help()
  local lines = {
    " Aide — Keyboard Shortcuts",
    "",
    " Modes",
    "  <S-Tab>    Cycle mode (Agent → Plan → Ask)",
    "",
    " Prompt",
    "  <CR>       Send prompt",
    "  <C-CR>     Send prompt (insert mode)",
    "  <S-CR>     Continue interrupted response",
    "  <C-c>      Cancel running request",
    "",
    " Navigation",
    "  t          Toggle tool details",
    "  T          Toggle thinking details",
    "  m          Change model",
    "  y          Copy response to clipboard",
    "  e          Export to editable buffer",
    "",
    " Review",
    "  r          Review git changes",
    "  d          Quick diff",
    "",
    " Tasks",
    "  C / gc     Continue interrupted task",
    "  gs         Stop & revert current task",
    "  gu         Revert last task",
    "  b          Build plan (→ agent)",
    "  B          Execute plan immediately",
    "",
    " Input",
    "  ## / @@    Open file picker (Telescope)",
    "  /          Slash commands (at line start)",
    "  <C-Space>  Manual completion",
    "",
    " General",
    "  q          Close panel",
    "  ?          This help",
    "",
    " Press q or <Esc> to close",
  }

  local width = 48
  local height = #lines

  local buf = vim.api.nvim_create_buf(false, true)
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, lines)
  vim.bo[buf].modifiable = false
  vim.bo[buf].bufhidden = "wipe"

  local win = vim.api.nvim_open_win(buf, true, {
    relative = "editor",
    width = width,
    height = height,
    col = math.floor((vim.o.columns - width) / 2),
    row = math.floor((vim.o.lines - height) / 2),
    style = "minimal",
    border = "rounded",
    title = " Help ",
    title_pos = "center",
  })

  vim.wo[win].cursorline = true
  vim.wo[win].winhl = "Normal:NormalFloat,FloatBorder:FloatBorder,CursorLine:Visual"

  -- Apply highlights for section headers
  local ns = vim.api.nvim_create_namespace("aide_help")
  for i, line in ipairs(lines) do
    if line:match("^  ") and not line:match("^  [< ]") and line:match("%S") then
      -- Section headers (lines starting with an icon)
      vim.api.nvim_buf_add_highlight(buf, ns, "Title", i - 1, 0, -1)
    elseif line:match("^ Aide") then
      vim.api.nvim_buf_add_highlight(buf, ns, "DiagnosticInfo", i - 1, 0, -1)
    elseif line:match("Press q") then
      vim.api.nvim_buf_add_highlight(buf, ns, "Comment", i - 1, 0, -1)
    end
  end

  -- Close on q, <Esc>, or ?
  local close = function()
    if vim.api.nvim_win_is_valid(win) then
      vim.api.nvim_win_close(win, true)
    end
  end
  for _, key in ipairs({ "q", "<Esc>", "?" }) do
    vim.keymap.set("n", key, close, { buffer = buf, nowait = true })
  end
end

---Apply shared padding/visual options to an aide window
---Suppress linter-triggering autocmds while running fn(), then restore.
---Prevents markdown LSPs/linters from attaching to Aide's nofile buffers.
---@param fn fun()
local function noautocmd(fn)
  local saved = vim.o.eventignore
  vim.o.eventignore = "BufEnter,BufWinEnter,BufLeave,BufRead,BufReadPost,FileType"
  local ok, err = pcall(fn)
  vim.o.eventignore = saved
  if not ok then
    error(err, 2)
  end
end

---Set a buffer into a window without firing BufEnter autocmds.
---@param win number
---@param buf number
local function set_buf_noautocmd(win, buf)
  noautocmd(function()
    vim.api.nvim_win_set_buf(win, buf)
  end)
end

---Open a floating window without firing BufEnter autocmds.
---@param buf number
---@param enter boolean
---@param win_config table
---@return number win
local function open_win_noautocmd(buf, enter, win_config)
  local win
  noautocmd(function()
    win = vim.api.nvim_open_win(buf, enter, win_config)
  end)
  return win
end

---Uses foldcolumn for left margin and sets fillchars for a clean look
---@param win number Window handle
local function apply_window_padding(win)
  vim.wo[win].foldcolumn = "1"
  vim.wo[win].foldenable = false
  -- Use a space fill so the foldcolumn acts as a clean left margin
  vim.api.nvim_set_option_value(
    "fillchars",
    "fold: ,foldopen: ,foldclose: ,foldsep: ,eob: ",
    { win = win }
  )
end

---Lock an Aide window so Neovim won't reuse it for other buffers.
---Sets winfixbuf (Neovim 0.10+) and winfixwidth for splits.
---@param win number Window handle
local function lock_aide_window(win)
  vim.wo[win].winfixwidth = true
  -- winfixbuf prevents :edit, :buffer, etc. from reusing this window (0.10+)
  if vim.fn.has("nvim-0.10") == 1 then
    vim.wo[win].winfixbuf = true
  end
end

---Focus a non-Aide editor window, creating one if none exist.
---Call this before opening buffers (vsplit, edit, etc.) so they
---never land inside the Aide panel.
local function focus_main_editor()
  -- Already in a normal editor window — nothing to do
  local cur = vim.api.nvim_get_current_win()
  if not is_aide_window(cur) then
    return
  end

  -- Walk all windows in the current tab and pick the first non-Aide one
  for _, win in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
    if not is_aide_window(win) and vim.api.nvim_win_is_valid(win) then
      local win_cfg = vim.api.nvim_win_get_config(win)
      -- Skip floating windows
      if win_cfg.relative == "" then
        -- Use noautocmd so switching focus doesn't fire BufEnter on the
        -- editor buffer, which can trigger markdownlint on whatever is there
        noautocmd(function()
          vim.api.nvim_set_current_win(win)
        end)
        return
      end
    end
  end

  -- No suitable window found — create one to the left of the Aide panel
  vim.cmd("noautocmd topleft vnew")
end

---@type number? Autocmd group for window-link cleanup
M._win_link_group = nil

---Set up autocmds so closing either aide window closes both
---Called after both panel_win and input_win are created
local function setup_window_link()
  -- Clean up previous group if any
  if M._win_link_group then
    pcall(vim.api.nvim_del_augroup_by_id, M._win_link_group)
  end
  M._win_link_group = vim.api.nvim_create_augroup("AideWindowLink", { clear = true })

  vim.api.nvim_create_autocmd("WinClosed", {
    group = M._win_link_group,
    callback = function(ev)
      local closed_win = tonumber(ev.match)
      if not closed_win then
        return
      end

      -- Only react to our aide windows
      local panel = M.panel_win
      local input = M.input_win
      if closed_win ~= panel and closed_win ~= input then
        return
      end

      -- Remove the autocmd group immediately (synchronously) so no
      -- further WinClosed events from our cleanup can re-enter
      pcall(vim.api.nvim_del_augroup_by_id, M._win_link_group)
      M._win_link_group = nil

      -- Defer the actual window-close + state cleanup
      vim.schedule(function()
        local other = (closed_win == panel) and input or panel
        if other and vim.api.nvim_win_is_valid(other) then
          vim.api.nvim_win_close(other, true)
        end

        M.panel_win = nil
        M.input_win = nil
        stop_spinner()
        M.is_thinking = false
        M.is_busy = false
        M.is_done = false
        M.activity = nil
        M._busy_start = nil
        if M._done_timer then
          M._done_timer:stop()
          M._done_timer:close()
          M._done_timer = nil
        end
        if M._refresh_timer then
          M._refresh_timer:stop()
          M._refresh_timer:close()
          M._refresh_timer = nil
          M._refresh_pending = false
        end
      end)
    end,
  })
end

---Open as a split
function M.open_split()
  local cfg = config.get()

  -- Create split
  local cmd = cfg.ui.split_position == "right" and "botright vnew" or "topleft vnew"
  vim.cmd(cmd)

  M.panel_win = vim.api.nvim_get_current_win()
  set_buf_noautocmd(M.panel_win, M.panel_buf)
  vim.api.nvim_win_set_width(M.panel_win, cfg.ui.split_width)

  -- Window options
  vim.wo[M.panel_win].number = false
  vim.wo[M.panel_win].relativenumber = false
  vim.wo[M.panel_win].signcolumn = "no"
  vim.wo[M.panel_win].wrap = true
  vim.wo[M.panel_win].linebreak = true
  vim.wo[M.panel_win].cursorline = false
  vim.wo[M.panel_win].winbar = ""
  vim.wo[M.panel_win].statusline = get_panel_statusline()
  lock_aide_window(M.panel_win)
  apply_window_padding(M.panel_win)

  -- Create input window at bottom of panel
  vim.cmd("belowright split")
  M.input_win = vim.api.nvim_get_current_win()
  set_buf_noautocmd(M.input_win, M.input_buf)
  vim.api.nvim_win_set_height(M.input_win, cfg.ui.input_height)

  vim.wo[M.input_win].number = false
  vim.wo[M.input_win].relativenumber = false
  vim.wo[M.input_win].signcolumn = "no"
  vim.wo[M.input_win].winfixheight = true
  vim.wo[M.input_win].winbar = M.get_input_winbar()
  lock_aide_window(M.input_win)
  apply_window_padding(M.input_win)

  -- Focus input window and enter insert mode
  vim.api.nvim_set_current_win(M.input_win)
  vim.cmd("startinsert")

  -- Auto-close both windows when either one is closed
  setup_window_link()
end

---Get the winbar content for the input window
---@return string
function M.get_input_winbar()
  -- Show live token estimate when input buffer has content
  local tok_hint = ""
  if M.input_buf and vim.api.nvim_buf_is_valid(M.input_buf) then
    local lines = vim.api.nvim_buf_get_lines(M.input_buf, 0, -1, false)
    local text = table.concat(lines, "\n")
    if text ~= "" and not text:match("^%s*$") then
      local tokens = require("aide.tokens")
      local count = tokens.estimate(text)
      local over, _ = tokens.over_budget(count)
      local hl = over and "%#DiagnosticWarn#" or "%#Comment#"
      tok_hint = hl .. " " .. tokens.format(count) .. " %*"
    end
  end
  return "%#Comment# ## @@ → files  / → cmds  <S-Tab> → mode  ? → help %*" .. tok_hint
end

---Update the input window winbar
function M.update_input_winbar()
  if M.input_win and vim.api.nvim_win_is_valid(M.input_win) then
    vim.wo[M.input_win].winbar = M.get_input_winbar()
  end
end

---Open as a floating window
function M.open_float()
  local cfg = config.get()

  local width = math.floor(vim.o.columns * cfg.ui.float_width)
  local height = math.floor(vim.o.lines * cfg.ui.float_height)
  local col = vim.o.columns - width - 2
  local row = 2

  -- Panel window
  M.panel_win = open_win_noautocmd(M.panel_buf, true, {
    relative = "editor",
    width = width,
    height = height - cfg.ui.input_height - 2,
    col = col,
    row = row,
    style = "minimal",
    border = cfg.ui.border,
    title = " Aide ",
    title_pos = "center",
  })

  vim.wo[M.panel_win].wrap = true
  vim.wo[M.panel_win].linebreak = true
  vim.wo[M.panel_win].winbar = ""
  vim.wo[M.panel_win].statusline = get_panel_statusline()
  apply_window_padding(M.panel_win)

  -- Input window below panel
  local input_h = cfg.ui.input_height
  M.input_win = open_win_noautocmd(M.input_buf, true, {
    relative = "editor",
    width = width,
    height = input_h,
    col = col,
    row = row + height - input_h - 1,
    style = "minimal",
    border = cfg.ui.border,
    title = " " .. get_mode_icon(M.current_mode) .. MODE_LABELS[M.current_mode] .. " ",
    title_pos = "center",
  })

  apply_window_padding(M.input_win)
  vim.cmd("startinsert")

  -- Auto-close both windows when either one is closed
  setup_window_link()
end

---@type number? Tab page number used by zen mode
M._zen_tab = nil

---Open Aide in a dedicated full-screen tab (Zen mode).
---The chat panel fills the whole tab; the input sits at the bottom as a small
---horizontal split — identical to the split layout but without any code windows.
---Closing the tab (`:tabclose`) exits zen mode.
---@param mode? string Initial mode ("ask"|"plan"|"agent"|"debug")
function M.open_zen(mode)
  if mode then
    M.current_mode = mode
  end

  M.fetch_models()
  M.setup_highlights()

  -- Create buffers if needed (same pattern as M.open)
  if not M.panel_buf or not vim.api.nvim_buf_is_valid(M.panel_buf) then
    M.panel_buf = create_panel_buffer()
  end
  setup_panel_keymaps(M.panel_buf)
  if not M.input_buf or not vim.api.nvim_buf_is_valid(M.input_buf) then
    M.input_buf = create_input_buffer()
  end
  setup_input_keymaps(M.input_buf)

  -- Reuse an existing zen tab if still open
  if M._zen_tab and vim.fn.tabpagenr("$") >= M._zen_tab then
    local tab_wins = vim.fn.tabpagebuflist(M._zen_tab)
    if tab_wins and #tab_wins > 0 then
      vim.cmd("tabnext " .. M._zen_tab)
      vim.api.nvim_set_current_win(M.input_win or M.panel_win)
      return
    end
  end

  -- Open a brand new tab
  vim.cmd("tabnew")
  M._zen_tab = vim.fn.tabpagenr()

  local cfg = config.get()

  -- Panel fills the whole tab
  M.panel_win = vim.api.nvim_get_current_win()
  set_buf_noautocmd(M.panel_win, M.panel_buf)

  vim.wo[M.panel_win].number = false
  vim.wo[M.panel_win].relativenumber = false
  vim.wo[M.panel_win].signcolumn = "no"
  vim.wo[M.panel_win].wrap = true
  vim.wo[M.panel_win].linebreak = true
  vim.wo[M.panel_win].cursorline = false
  vim.wo[M.panel_win].winbar = ""
  vim.wo[M.panel_win].statusline = get_panel_statusline()
  lock_aide_window(M.panel_win)
  apply_window_padding(M.panel_win)

  -- Input at the bottom
  vim.cmd("belowright split")
  M.input_win = vim.api.nvim_get_current_win()
  set_buf_noautocmd(M.input_win, M.input_buf)
  vim.api.nvim_win_set_height(M.input_win, cfg.ui.input_height)

  vim.wo[M.input_win].number = false
  vim.wo[M.input_win].relativenumber = false
  vim.wo[M.input_win].signcolumn = "no"
  vim.wo[M.input_win].winfixheight = true
  vim.wo[M.input_win].winbar = M.get_input_winbar()
  lock_aide_window(M.input_win)
  apply_window_padding(M.input_win)

  -- Close the tab when either window is closed
  vim.api.nvim_create_autocmd("WinClosed", {
    group = vim.api.nvim_create_augroup("AideZenClose", { clear = true }),
    callback = function(ev)
      local closed = tonumber(ev.match)
      if closed == M.panel_win or closed == M.input_win then
        M._zen_tab = nil
        -- Close the other window; the tab will auto-close when empty
        vim.schedule(function()
          local other = (closed == M.panel_win) and M.input_win or M.panel_win
          if other and vim.api.nvim_win_is_valid(other) then
            pcall(vim.api.nvim_win_close, other, true)
          end
          M.panel_win = nil
          M.input_win = nil
          stop_spinner()
        end)
      end
    end,
  })

  if #M.output_lines == 0 then
    M.show_welcome()
  else
    M.refresh()
    if M.panel_win and vim.api.nvim_win_is_valid(M.panel_win) then
      local line_count = vim.api.nvim_buf_line_count(M.panel_buf)
      pcall(vim.api.nvim_win_set_cursor, M.panel_win, { line_count, 0 })
    end
  end

  vim.api.nvim_set_current_win(M.input_win)
  vim.cmd("startinsert")

  M.update_winbar()
  M.update_input_winbar()
end

---Toggle Zen mode — opens if not in a zen tab, closes (tabclose) if already there
---@param mode? string
function M.toggle_zen(mode)
  if M._zen_tab and vim.fn.tabpagenr() == M._zen_tab then
    vim.cmd("tabclose")
    M._zen_tab = nil
    M.panel_win = nil
    M.input_win = nil
  else
    M.open_zen(mode)
  end
end

---Close the chat panel
function M.close()
  -- Remove window-link autocmds first to prevent recursive close
  if M._win_link_group then
    pcall(vim.api.nvim_del_augroup_by_id, M._win_link_group)
    M._win_link_group = nil
  end

  -- Stop any running spinner
  stop_spinner()
  M.is_thinking = false
  M.is_busy = false
  M.is_done = false
  M.activity = nil
  M._busy_start = nil
  if M._done_timer then
    M._done_timer:stop()
    M._done_timer:close()
    M._done_timer = nil
  end

  -- Clean up debounce timer
  if M._refresh_timer then
    M._refresh_timer:stop()
    M._refresh_timer:close()
    M._refresh_timer = nil
    M._refresh_pending = false
  end

  -- Sync state first (handles reload case)
  local existing_panel_buf = find_buffer_by_name("aide://chat")
  local existing_input_buf = find_buffer_by_name("aide://input")

  if existing_panel_buf then
    M.panel_buf = existing_panel_buf
    M.panel_win = find_window_for_buffer(existing_panel_buf)
  end

  if existing_input_buf then
    M.input_buf = existing_input_buf
    M.input_win = find_window_for_buffer(existing_input_buf)
  end

  -- Close windows
  if M.input_win and vim.api.nvim_win_is_valid(M.input_win) then
    vim.api.nvim_win_close(M.input_win, true)
    M.input_win = nil
  end

  if M.panel_win and vim.api.nvim_win_is_valid(M.panel_win) then
    vim.api.nvim_win_close(M.panel_win, true)
    M.panel_win = nil
  end
end

---Toggle the chat panel
---@param mode? "ask"|"plan"|"agent"
function M.toggle(mode)
  if M.is_open() then
    M.close()
  else
    -- Clean up any orphaned input window before opening fresh
    local orphan_input = find_buffer_by_name("aide://input")
    if orphan_input then
      local orphan_win = find_window_for_buffer(orphan_input)
      if orphan_win and vim.api.nvim_win_is_valid(orphan_win) then
        pcall(vim.api.nvim_win_close, orphan_win, true)
      end
    end
    M.open(mode)
  end
end

---Check if panel is open
---@return boolean
function M.is_open()
  -- Sync state first (handles reload case)
  local existing_panel_buf = find_buffer_by_name("aide://chat")
  if existing_panel_buf then
    M.panel_buf = existing_panel_buf
    M.panel_win = find_window_for_buffer(existing_panel_buf)
  end

  local existing_input_buf = find_buffer_by_name("aide://input")
  if existing_input_buf then
    M.input_buf = existing_input_buf
    M.input_win = find_window_for_buffer(existing_input_buf)
  end

  local panel_open = M.panel_win ~= nil and vim.api.nvim_win_is_valid(M.panel_win)
  local input_open = M.input_win ~= nil and vim.api.nvim_win_is_valid(M.input_win)
  return panel_open or input_open
end

---Cycle through modes
function M.cycle_mode()
  local current_idx = 1
  for i, mode in ipairs(MODES) do
    if mode == M.current_mode then
      current_idx = i
      break
    end
  end

  local next_idx = (current_idx % #MODES) + 1
  M.current_mode = MODES[next_idx]

  M.refresh()
  M.update_winbar()

  -- Update floating window title if using float layout
  local cfg = config.get()
  if cfg.ui.layout == "float" and M.input_win and vim.api.nvim_win_is_valid(M.input_win) then
    vim.api.nvim_win_set_config(M.input_win, {
      title = " " .. get_mode_icon(M.current_mode) .. MODE_LABELS[M.current_mode] .. " ",
    })
  end

  vim.notify("Aide: " .. MODE_LABELS[M.current_mode] .. " mode", vim.log.levels.INFO)
end

---Set the current mode
---@param mode "ask"|"plan"|"agent"
function M.set_mode(mode)
  if vim.tbl_contains(MODES, mode) then
    M.current_mode = mode
    M.refresh()
    M.update_winbar()
    M.update_input_winbar()
  end
end

---Clear the output
function M.clear()
  M.output_lines = {}
  M.is_thinking = false
  M.thinking_start_line = nil
  M.thinking_end_line = nil
  M.thinking_content = {}
  M.thinking_expanded = false
  M.thinking_summary_line = nil
  M.thinking_start_time = nil
  M.thinking_duration = nil
  M.tool_sections = {}
  M.tools_expanded = false
  M.inline_tools = {}
  M.tool_id_counter = 0
  -- Note: Don't reset is_busy here - a new request may be starting
  M.refresh()
end

---Trim output lines if exceeding max
local function trim_output_lines()
  if #M.output_lines > M.max_output_lines then
    -- Keep the last max_output_lines
    local start_idx = #M.output_lines - M.max_output_lines + 1
    M.output_lines = vim.list_slice(M.output_lines, start_idx)
  end
end

---Append a line to the output
---@param line string
function M.append_line(line)
  -- Split on newlines to avoid nvim_buf_set_lines error
  local lines = vim.split(line, "\n", { plain = true })
  for _, l in ipairs(lines) do
    table.insert(M.output_lines, l)
  end
  trim_output_lines()
  M.schedule_refresh()
end

---Append text to the last line (for streaming)
---@param text string
function M.append_text(text)
  if #M.output_lines == 0 then
    table.insert(M.output_lines, "")
  end

  -- Handle newlines in text
  local lines = vim.split(text, "\n", { plain = true })

  for i, line in ipairs(lines) do
    if i == 1 then
      M.output_lines[#M.output_lines] = M.output_lines[#M.output_lines] .. line
    else
      table.insert(M.output_lines, line)
    end
  end

  trim_output_lines()
  M.schedule_refresh()
end

---Set thinking state
---@param thinking boolean
function M.set_thinking(thinking)
  local was_thinking = M.is_thinking
  M.is_thinking = thinking

  if thinking and not was_thinking then
    M.activity = "thinking"
    start_spinner()
  elseif not thinking and was_thinking then
    -- Don't stop spinner if still busy - just update activity
    if M.is_busy then
      M.activity = "generating"
    else
      stop_spinner()
      M.activity = nil
    end
  end

  M.update_winbar()
end

---Set busy state (agent is running)
---@param busy boolean
---@param activity? string Description of current activity
function M.set_busy(busy, activity)
  local was_busy = M.is_busy
  M.is_busy = busy
  M.activity = activity or (busy and "working" or nil)

  if busy and not was_busy then
    -- Starting a new task — reset scroll lock so new output auto-scrolls
    M._user_scrolled = false
    -- Record start time, clear any previous done indicator
    M._busy_start = uv.now()
    M.is_done = false
    if M._done_timer then
      M._done_timer:stop()
    end
    start_spinner()
    M.refresh() -- Show busy banner immediately
  elseif not busy and was_busy then
    -- Task completed — calculate duration and show done indicator
    local elapsed = ""
    if M._busy_start then
      local ms = uv.now() - M._busy_start
      if ms < 1000 then
        elapsed = string.format("%dms", ms)
      else
        elapsed = string.format("%.1fs", ms / 1000)
      end
      M._busy_start = nil
    end
    M.is_done = true
    M.activity = "done" .. (elapsed ~= "" and (" " .. elapsed) or "")

    -- Only stop if also not thinking
    if not M.is_thinking then
      stop_spinner()
    end
    M.refresh() -- Remove busy banner

    -- Auto-clear the done indicator after 5 seconds
    if not M._done_timer then
      M._done_timer = uv.new_timer()
    end
    M._done_timer:start(
      5000,
      0,
      vim.schedule_wrap(function()
        M.is_done = false
        M.activity = nil
        M.update_winbar()
        M.update_input_winbar()
      end)
    )
  end

  M.update_winbar()
  M.update_input_winbar()
end

---Set the Wiggum loop progress indicator in the statusline
---@param current number Current task index (among pending)
---@param total number Total pending tasks
---@param task_text string Short description of the active task
function M.set_loop_state(current, total, task_text)
  M.loop_state = { current = current, total = total, task = task_text }
  M.update_winbar()
end

---Clear the Wiggum loop progress indicator
function M.clear_loop_state()
  M.loop_state = nil
  M.update_winbar()
end

---Update activity description
---@param activity string
function M.set_activity(activity)
  M.activity = activity
  M.update_winbar()
  M.update_input_winbar()
end

---Mark the start of thinking output
function M.start_thinking()
  M.thinking_start_line = #M.output_lines + 1
  M.thinking_end_line = nil
  M.thinking_start_time = uv.now()
  M.thinking_duration = nil
end

---Mark the end of thinking and collapse it
function M.end_thinking()
  if M.thinking_start_line then
    M.thinking_end_line = #M.output_lines
    -- Calculate duration
    if M.thinking_start_time then
      M.thinking_duration = (uv.now() - M.thinking_start_time) / 1000
    end
    M.collapse_thinking()
  end
end

---Collapse the thinking section into a single summary line
function M.collapse_thinking()
  if not M.thinking_start_line or not M.thinking_end_line then
    return
  end
  if M.thinking_end_line <= M.thinking_start_line then
    return
  end

  -- Store thinking content for later expansion
  M.thinking_content = {}
  for i = M.thinking_start_line, M.thinking_end_line do
    if M.output_lines[i] then
      table.insert(M.thinking_content, M.output_lines[i])
    end
  end

  -- Remove thinking lines and replace with summary
  local new_output = {}
  for i, line in ipairs(M.output_lines) do
    if i < M.thinking_start_line then
      table.insert(new_output, line)
    elseif i == M.thinking_start_line then
      -- Store where the summary line is
      M.thinking_summary_line = #new_output + 1
      -- Don't add summary yet - it will be rendered via render_thinking_section
    elseif i > M.thinking_end_line then
      table.insert(new_output, line)
    end
    -- Skip lines between start and end
  end

  M.output_lines = new_output
  M.thinking_start_line = nil
  M.thinking_end_line = nil
  M.thinking_expanded = false
  M.refresh()
end

---Render thinking section (collapsed or expanded) - Cursor-style
---@return string[]
function M.render_thinking_section()
  if #M.thinking_content == 0 then
    return {}
  end

  local lines = {}
  local line_count = #M.thinking_content

  -- Format duration like Cursor: "Thought for 6s"
  local duration_str = ""
  if M.thinking_duration then
    if M.thinking_duration < 60 then
      duration_str = string.format(" for %.1fs", M.thinking_duration)
    else
      duration_str =
        string.format(" for %dm%ds", math.floor(M.thinking_duration / 60), M.thinking_duration % 60)
    end
  end

  if M.thinking_expanded then
    -- Expanded view - clean inline display
    table.insert(lines, "")
    table.insert(lines, "💭 Thought" .. duration_str .. "                              ▼")
    table.insert(lines, "")
    for _, thinking_line in ipairs(M.thinking_content) do
      -- Remove the 💭 prefix if present
      local content = thinking_line:gsub("^💭%s*", "")
      -- Indent slightly for visual hierarchy
      table.insert(lines, "  " .. content)
    end
    table.insert(lines, "")
  else
    -- Collapsed view - Cursor-style "Thought for Xs"
    table.insert(lines, "")
    local expand_hint = line_count > 3 and "  ▶" or ""
    table.insert(lines, "💭 Thought" .. duration_str .. expand_hint)
  end

  return lines
end

---Toggle thinking section expansion
function M.toggle_thinking()
  if #M.thinking_content == 0 then
    vim.notify("No thinking content to show", vim.log.levels.INFO)
    return
  end

  M.thinking_expanded = not M.thinking_expanded
  M.refresh()

  local state = M.thinking_expanded and "expanded" or "collapsed"
  vim.notify("Thinking " .. state, vim.log.levels.INFO)
end

---Append thinking text (styled as comment)
---@param text string
function M.append_thinking(text)
  -- Mark line as thinking for highlighting
  local lines = vim.split(text, "\n", { plain = true })
  for i, line in ipairs(lines) do
    if i == 1 and #M.output_lines > 0 then
      -- Append to last line if continuing
      local last_idx = #M.output_lines
      if M.output_lines[last_idx]:match("^💭") then
        M.output_lines[last_idx] = M.output_lines[last_idx] .. line
      else
        table.insert(M.output_lines, "💭 " .. line)
      end
    else
      table.insert(M.output_lines, "💭 " .. line)
    end
  end
  M.schedule_refresh()
end

---Get the current input text
---@return string
function M.get_input()
  if not M.input_buf or not vim.api.nvim_buf_is_valid(M.input_buf) then
    return ""
  end

  local lines = vim.api.nvim_buf_get_lines(M.input_buf, 0, -1, false)
  return table.concat(lines, "\n")
end

---Clear the input buffer
function M.clear_input()
  if not M.input_buf or not vim.api.nvim_buf_is_valid(M.input_buf) then
    return
  end

  vim.api.nvim_buf_set_lines(M.input_buf, 0, -1, false, { "" })
end

---Handle /continue command — resume an interrupted response
---Grabs the tail of the last response and asks the AI to continue from there
function M.handle_continue()
  local last_response = M.get_last_response()

  if last_response == "" then
    vim.notify("Aide: No previous response to continue", vim.log.levels.WARN)
    return
  end

  -- Take the last ~60 lines as context so the AI knows where it stopped
  local lines = vim.split(last_response, "\n", { plain = true })
  local tail_start = math.max(1, #lines - 60)
  local tail = table.concat(vim.list_slice(lines, tail_start), "\n")

  local continue_prompt = "Your previous response was interrupted and ended with:\n\n"
    .. "```\n"
    .. tail
    .. "\n```\n\n"
    .. "Continue exactly where you left off. Do not repeat what you already wrote — "
    .. "pick up from the very next word/line after the cutoff above."

  M.append_line("› /continue")
  M.append_line("")

  local aide = require("aide")
  aide.run(M.current_mode, continue_prompt)
end

---Handle /compact command — compress conversation history
function M.handle_compact()
  local context_mod = require("aide.context")
  local session = require("aide.session")
  local project_root = context_mod.get_project_root()
  local history = session.get_history(project_root)

  if #history == 0 then
    vim.notify("Aide: No conversation history to compact", vim.log.levels.WARN)
    return
  end

  -- Build the summary prompt from history
  local compact_prompt = session.build_compact_prompt(project_root)

  M.append_line("⚡ Compacting " .. #history .. " messages...")
  M.append_line("")

  -- Run in ask mode — the response will be used as the compacted summary
  local aide = require("aide")
  local original_count = #history

  -- Override on_complete temporarily by running via aide.run
  -- After the AI responds, we'll compact the history with the summary
  -- For simplicity, we run it as a normal ask and let the user see the summary
  -- Then compact the history
  aide.run("ask", compact_prompt)

  -- After a short delay, compact the history
  vim.defer_fn(function()
    -- Get the last response as the summary
    local summary = M.get_last_response()
    if summary and summary ~= "" then
      session.compact(project_root, summary)
      M.set_message_count(1)
      vim.notify(
        string.format("Aide: Compacted %d messages into summary", original_count),
        vim.log.levels.INFO
      )
    end
  end, 2000) -- Wait for AI to respond
end

---Handle /commit command — generate git commit message from diff
function M.handle_commit()
  local aide = require("aide")

  -- Try staged changes first, fall back to unstaged
  local diff = vim.fn.system("git diff --staged")
  local diff_type = "staged"

  if diff == "" or diff:match("^%s*$") then
    diff = vim.fn.system("git diff")
    diff_type = "unstaged"
  end

  if diff == "" or diff:match("^%s*$") then
    vim.notify("Aide: No git changes found (staged or unstaged)", vim.log.levels.WARN)
    return
  end

  -- Truncate very long diffs
  if #diff > 8000 then
    diff = diff:sub(1, 8000) .. "\n...[truncated — " .. #diff .. " total chars]"
  end

  local prompt = "Generate a concise, conventional commit message for the following "
    .. diff_type
    .. " changes.\n"
    .. "Use the format: <type>(<scope>): <description>\n"
    .. "Where type is one of: feat, fix, refactor, docs, test, chore, style, perf.\n"
    .. "Return ONLY the commit message, nothing else.\n\n"
    .. "```diff\n"
    .. diff
    .. "\n```"

  M.append_line("⚡ Generating commit message from " .. diff_type .. " changes...")
  M.append_line("")

  aide.run("ask", prompt)
end

---Handle /init-agents — scaffold .agents/ directory for the current project
function M.handle_init_agents()
  local agents = require("aide.agents")
  local context = require("aide.context")
  local root = context.get_project_root()

  M.append_line("› /init-agents")
  M.append_line("")

  local ok, created = agents.init(root, { force = false })
  if ok then
    if #created > 0 then
      M.append_line(string.format("Created %d file(s) in .agents/:", #created))
      for _, path in ipairs(created) do
        M.append_line("  • " .. vim.fn.fnamemodify(path, ":~:."))
      end
      M.append_line("")
      M.append_line("Edit .agents/context/00-project.md to add persistent context.")
      M.append_line("Edit .agents/skills/ to describe your project conventions.")
    else
      M.append_line(".agents/ already exists. Use :AideInitAgents! to overwrite existing files.")
    end
  else
    M.append_line("Failed to initialize .agents/ directory.")
  end
end

---Handle /agents-context — show what .agents/context/ files are loaded
function M.handle_agents_context()
  local agents = require("aide.agents")
  local context = require("aide.context")
  local root = context.get_project_root()

  M.append_line("› /agents-context")
  M.append_line("")
  M.append_line(agents.describe_context(root))
  M.append_line("")
end

---Handle the /loop [file] slash command
---@param file_arg? string Optional file path
function M.handle_loop(file_arg)
  local loop = require("aide.loop")
  local file = (file_arg and file_arg ~= "") and vim.trim(file_arg) or nil

  M.append_line("› /loop" .. (file and (" " .. file) or ""))
  M.append_line("")

  local ok, err = loop.start(file)
  if not ok then
    M.append_line("✗ " .. (err or "unknown error"))
    M.append_line("")
  end
end

---Handle the /loop-stop slash command
function M.handle_loop_stop()
  local loop = require("aide.loop")
  M.append_line("› /loop-stop")
  M.append_line("")
  if not loop.is_running() then
    M.append_line("No loop is currently running.")
  else
    loop.stop()
  end
  M.append_line("")
end

---Send the current input as a prompt
function M.send_prompt()
  local prompt = M.get_input()

  if prompt == "" or prompt:match("^%s*$") then
    vim.notify("Aide: Please enter a prompt", vim.log.levels.WARN)
    return
  end

  M.clear_input()

  local aide = require("aide")
  local commands = require("aide.commands")

  -- Note: file context is provided automatically via context.get_context() in init.run().
  -- Users can explicitly reference files with ## or @@ when needed.

  -- Check for slash commands
  if commands.is_command(prompt) then
    local cmd_name, cmd_args = commands.parse(prompt)

    -- /compact — compress conversation history
    if cmd_name == "compact" then
      M.handle_compact()
      return
    end

    -- /commit — generate git commit message
    if cmd_name == "commit" then
      M.handle_commit()
      return
    end

    -- /continue — resume an interrupted response
    if cmd_name == "continue" then
      M.handle_continue()
      return
    end

    -- /context — show what context the AI will receive
    if cmd_name == "context" then
      M.handle_context()
      return
    end

    -- /clear — clear conversation and start fresh
    if cmd_name == "clear" then
      aide.clear_history()
      M.clear()
      M.show_welcome()
      return
    end

    -- /init-agents — scaffold .agents/ directory
    if cmd_name == "init-agents" then
      M.handle_init_agents()
      return
    end

    -- /agents-context — show loaded .agents/context/ files
    if cmd_name == "agents-context" then
      M.handle_agents_context()
      return
    end

    -- /loop [file] — start Wiggum loop
    if cmd_name == "loop" then
      M.handle_loop(cmd_args)
      return
    end

    -- /loop-stop — stop running loop
    if cmd_name == "loop-stop" then
      M.handle_loop_stop()
      return
    end

    local context_mod = require("aide.context")
    local ctx = context_mod.get_context()

    local expanded, mode, err = commands.expand(prompt, ctx)
    if err then
      vim.notify("Aide: " .. err, vim.log.levels.ERROR)
      return
    end

    if expanded then
      -- Switch mode if command specifies one
      if mode then
        M.current_mode = mode
        M.update_winbar()
      end
      aide.run(M.current_mode, expanded)
      return
    end
  end

  -- Token budget warning before sending
  local tokens = require("aide.tokens")
  local est = tokens.estimate(prompt)
  local over, budget = tokens.over_budget(est)
  if over then
    local ok = vim.fn.confirm(
      string.format(
        "Estimated prompt size (%s) exceeds your context_budget (%s).\nSend anyway?",
        tokens.format(est),
        tokens.format(budget)
      ),
      "&Yes\n&No",
      2
    )
    if ok ~= 1 then
      return
    end
  end

  -- Regular prompt
  aide.run(M.current_mode, prompt)
end

---Omnifunc completion wrapper (exposed for vim.bo.omnifunc)
---@param findstart number
---@param base string
---@return number|table
function M.complete(findstart, base)
  return aide_complete(findstart, base)
end

---Export current output to a new editable buffer
---@param filename? string Optional filename to use
---@return number? buf Buffer number if created
function M.export_to_buffer(filename)
  if #M.output_lines == 0 then
    vim.notify("Aide: No output to export", vim.log.levels.WARN)
    return nil
  end

  -- Create a new buffer
  local buf = vim.api.nvim_create_buf(true, false) -- listed, not scratch

  -- Set buffer content
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, M.output_lines)

  -- Set filename if provided, otherwise use an absolute path in the project root
  local name
  if filename then
    name = filename
  else
    local ok, ctx = pcall(require, "aide.context")
    local root = ok and ctx.get_project_root() or vim.fn.getcwd()
    name = root .. "/aide-plan-" .. os.date("%Y%m%d-%H%M%S") .. ".md"
  end
  pcall(vim.api.nvim_buf_set_name, buf, name)

  -- Set filetype for syntax highlighting
  vim.bo[buf].filetype = "markdown"
  vim.b[buf].markdownlint_disable = true
  vim.b[buf].disable_markdownlint = true

  -- Focus the main editor so the split opens to the left of Aide
  focus_main_editor()

  -- Open in a new split
  vim.cmd("vsplit")
  vim.api.nvim_win_set_buf(0, buf)

  vim.notify("Aide: Exported to buffer - edit and save as needed", vim.log.levels.INFO)

  return buf
end

---Get the last response text (for execute plan)
---@return string
function M.get_last_response()
  local response_lines = {}
  local in_response = false

  for _, line in ipairs(M.output_lines) do
    -- Skip user prompts and system lines
    if line:match("^[🤔💡🔧] You:") then
      in_response = false
      response_lines = {}
    elseif line:match("^───") or line:match("^💭") then -- luacheck: ignore 542
      -- Skip separators and thinking
    elseif line:match("^✓ Done") or line:match("^✗ Error") then -- luacheck: ignore 542
      -- Skip status lines
    elseif line ~= "" or in_response then
      in_response = true
      table.insert(response_lines, line)
    end
  end

  return table.concat(response_lines, "\n")
end

---Execute the current plan (switch to agent mode and run)
function M.execute_plan()
  local plan_text = M.get_last_response()

  if plan_text == "" then
    vim.notify("Aide: No plan to execute", vim.log.levels.WARN)
    return
  end

  -- Switch to agent mode
  M.current_mode = "agent"
  M.update_winbar()

  -- Create execution prompt
  local prompt = "Execute the following plan:\n\n" .. plan_text

  -- Clear and run
  M.clear()

  local aide = require("aide")
  aide.run("agent", prompt)
end

---Parse model list output lines into structured data
---@param lines string[]
---@return table[] models, string? current_model_id
local function parse_model_lines(lines)
  local models = {}
  local current = nil

  for _, line in ipairs(lines) do
    -- Parse lines like "opus-4.5-thinking - Claude 4.5 Opus (Thinking)  (current, default)"
    local id, name = line:match("^([%w%-%.]+)%s+%-%s+(.+)$")
    if id and name then
      local is_current = name:match("%(current") ~= nil
      name = name:gsub("%s*%(current[^)]*%)", ""):gsub("%s*%(default[^)]*%)", "")
      name = vim.trim(name)

      table.insert(models, { id = id, name = name, current = is_current })

      if is_current then
        current = id
      end
    end
  end

  return models, current
end

---Fetch available models from CLI (async, non-blocking)
---@param callback? fun(models: table[]) Optional callback when models are loaded
function M.fetch_models(callback)
  local stdout_data = {}

  vim.fn.jobstart({ "agent", "--list-models" }, {
    stdout_buffered = true,
    on_stdout = function(_, data)
      if data then
        for _, line in ipairs(data) do
          if line ~= "" then
            table.insert(stdout_data, line)
          end
        end
      end
    end,
    on_exit = function(_, exit_code)
      vim.schedule(function()
        if exit_code ~= 0 then
          if callback then
            callback({})
          end
          return
        end

        local models, current = parse_model_lines(stdout_data)
        M.available_models = models
        if current and not M.current_model then
          M.current_model = current
        end
        M.update_winbar()

        if callback then
          callback(models)
        end
      end)
    end,
  })
end

---Get current model display name
---@return string
function M.get_model_display()
  if not M.current_model then
    return "auto"
  end

  -- Try to find display name
  for _, model in ipairs(M.available_models) do
    if model.id == M.current_model then
      -- Return short version
      local short = model.name:gsub("%(Thinking%)", ""):gsub("Claude ", ""):gsub("GPT%-", "")
      return vim.trim(short)
    end
  end

  return M.current_model
end

---Set the current model
---@param model_id string
function M.set_model(model_id)
  M.current_model = model_id

  -- Update config
  local cfg = require("aide.config")
  cfg.get().model = model_id

  M.update_winbar()
  vim.notify("Aide: Model set to " .. model_id, vim.log.levels.INFO)
end

---Show model picker (fetches models asynchronously, then shows picker)
---Fallback file picker using vim.ui.select (when Telescope is not available)
---Lists project files and inserts the selected path into the input buffer
---@param prefix string The reference prefix (@ or #)
function M.pick_file_fallback(prefix)
  local context = require("aide.context")
  local root = context.get_project_root()

  -- Collect files using git ls-files (fast, respects .gitignore)
  local files = vim.fn.systemlist({ "git", "-C", root, "ls-files" })
  if vim.v.shell_error ~= 0 or #files == 0 then
    -- Fallback to open buffers
    files = {}
    for _, bufnr in ipairs(vim.api.nvim_list_bufs()) do
      if vim.api.nvim_buf_is_loaded(bufnr) and vim.bo[bufnr].buflisted then
        local name = vim.api.nvim_buf_get_name(bufnr)
        if name and name ~= "" and not name:match("aide://") then
          table.insert(files, vim.fn.fnamemodify(name, ":~:."))
        end
      end
    end
  end

  if #files == 0 then
    vim.notify("Aide: No project files found", vim.log.levels.WARN)
    return
  end

  vim.ui.select(files, { prompt = "Select file to reference:" }, function(choice)
    if not choice then
      return
    end
    -- Insert the reference into the input buffer
    if M.input_buf and vim.api.nvim_buf_is_valid(M.input_buf) then
      local line = vim.api.nvim_buf_get_lines(M.input_buf, 0, 1, false)[1] or ""
      vim.api.nvim_buf_set_lines(M.input_buf, 0, 1, false, { line .. prefix .. choice .. " " })
      -- Focus input and move cursor to end
      if M.input_win and vim.api.nvim_win_is_valid(M.input_win) then
        vim.api.nvim_set_current_win(M.input_win)
        vim.cmd("startinsert!")
      end
    end
  end)
end

function M.pick_model()
  vim.notify("Aide: Fetching models...", vim.log.levels.INFO)

  M.fetch_models(function(models)
    if #models == 0 then
      vim.notify("Aide: Could not fetch models", vim.log.levels.WARN)
      return
    end

    local items = {}
    local lookup = {}

    for _, model in ipairs(models) do
      local display = model.name
      if model.current then
        display = display .. " (current)"
      end
      table.insert(items, display)
      lookup[display] = model.id
    end

    vim.ui.select(items, {
      prompt = "Select Model:",
    }, function(choice)
      if choice then
        local id = lookup[choice]
        M.set_model(id)
      end
    end)
  end)
end

---Continue after timeout or interruption
function M.continue_task()
  -- Set input to continue prompt
  if M.input_buf and vim.api.nvim_buf_is_valid(M.input_buf) then
    vim.api.nvim_buf_set_lines(M.input_buf, 0, -1, false, { "Continue where you left off" })

    -- Focus input
    if M.input_win and vim.api.nvim_win_is_valid(M.input_win) then
      vim.api.nvim_set_current_win(M.input_win)
      vim.cmd("startinsert!")
    end
  end

  vim.notify("Aide: Press Enter to continue the task", vim.log.levels.INFO)
end

---Accept plan and switch to agent mode with custom prompt
---@param custom_instruction? string Optional custom instruction
function M.build_plan(custom_instruction)
  local plan_text = M.get_last_response()

  if plan_text == "" then
    vim.notify("Aide: No plan to build", vim.log.levels.WARN)
    return
  end

  -- Open plan in editable buffer
  M.open_plan_editor(plan_text, custom_instruction)
end

---Open plan in an editable buffer (Cursor-style)
---@param plan_text string The plan content
---@param instruction? string Optional instruction to prepend
function M.open_plan_editor(plan_text, instruction)
  -- Suppress BufEnter/FileType events for the entire setup sequence.
  -- focus_main_editor() switches windows which fires BufEnter on whatever .md
  -- file is in that window, causing markdownlint to run and error on virtual paths.
  local saved_ei = vim.o.eventignore
  vim.o.eventignore = "BufEnter,BufWinEnter,BufRead,BufReadPost,BufLeave,FileType,WinEnter"

  -- Create a new buffer
  local buf = vim.api.nvim_create_buf(true, false) -- listed, not scratch

  -- Set buffer name — absolute path in project root so linters can find their config
  local timestamp = os.date("%Y%m%d-%H%M%S")
  local ok_ctx, ctx = pcall(require, "aide.context")
  local plan_root = ok_ctx and ctx.get_project_root() or vim.fn.getcwd()
  local name = plan_root .. "/aide-plan-" .. timestamp .. ".md"
  pcall(vim.api.nvim_buf_set_name, buf, name)

  -- Build content with header
  local lines = {
    "# Aide Plan",
    "",
    "Edit this plan, then execute it:",
    "",
    "  `<leader>x` or `:AideExecutePlan` - Execute this plan",
    "  `:w` - Save plan to file",
    "  `q` - Close without executing",
    "",
    "---",
    "",
  }

  -- Add the plan content
  for line in plan_text:gmatch("[^\n]+") do
    table.insert(lines, line)
  end

  -- Set buffer content
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, lines)

  -- Set filetype for syntax highlighting
  vim.bo[buf].filetype = "markdown"
  vim.bo[buf].buftype = "" -- Make it a normal buffer (saveable)
  vim.bo[buf].modified = false

  -- Signal linters to skip this buffer
  vim.b[buf].markdownlint_disable = true
  vim.b[buf].disable_markdownlint = true

  -- Focus the main editor so the split opens to the left of Aide
  focus_main_editor()

  -- Open in a vertical split
  vim.cmd("noautocmd vsplit")
  local win = vim.api.nvim_get_current_win()
  vim.cmd("noautocmd buffer " .. buf)

  -- Restore event processing now that the buffer is placed
  vim.o.eventignore = saved_ei

  -- Set window options
  vim.wo[win].wrap = true
  vim.wo[win].linebreak = true
  vim.wo[win].conceallevel = 2

  -- Add keymaps for this buffer
  local opts = { buffer = buf, noremap = true, silent = true }

  -- Execute plan with <leader>x
  vim.keymap.set("n", "<leader>x", function()
    M.execute_plan_from_buffer(buf, win)
  end, vim.tbl_extend("force", opts, { desc = "Execute this plan" }))

  -- Also map gx for convenience
  vim.keymap.set("n", "gx", function()
    M.execute_plan_from_buffer(buf, win)
  end, vim.tbl_extend("force", opts, { desc = "Execute this plan" }))

  -- Close with q (if not modified)
  vim.keymap.set("n", "q", function()
    if vim.bo[buf].modified then
      vim.ui.select({ "Yes", "No" }, {
        prompt = "Discard changes?",
      }, function(choice)
        if choice == "Yes" then
          vim.api.nvim_win_close(win, true)
        end
      end)
    else
      vim.api.nvim_win_close(win, true)
    end
  end, opts)

  -- Set winbar with instructions
  vim.wo[win].winbar = "%#DiagnosticHint#  Plan Editor %*%=%#Comment#<leader>x to execute%*"

  vim.notify(
    "Aide: Plan opened in editor - edit and press <leader>x to execute",
    vim.log.levels.INFO
  )
end

---Execute plan from the plan editor buffer
---@param buf number Buffer containing the plan
---@param win number Window to close after execution
function M.execute_plan_from_buffer(buf, win)
  if not buf or not vim.api.nvim_buf_is_valid(buf) then
    vim.notify("Aide: Invalid plan buffer", vim.log.levels.ERROR)
    return
  end

  -- Get buffer content (skip the header)
  local lines = vim.api.nvim_buf_get_lines(buf, 0, -1, false)

  -- Find where the actual plan starts (after ---)
  local plan_start = 1
  for i, line in ipairs(lines) do
    if line:match("^%-%-%-$") then
      plan_start = i + 1
      break
    end
  end

  -- Extract plan content
  local plan_lines = {}
  for i = plan_start, #lines do
    -- Skip empty lines at the start
    if #plan_lines > 0 or lines[i] ~= "" then
      table.insert(plan_lines, lines[i])
    end
  end

  local plan_text = table.concat(plan_lines, "\n")

  if plan_text == "" or plan_text:match("^%s*$") then
    vim.notify("Aide: Plan is empty", vim.log.levels.WARN)
    return
  end

  -- Close the plan editor window
  if win and vim.api.nvim_win_is_valid(win) then
    vim.api.nvim_win_close(win, true)
  end

  -- Switch to agent mode in aide
  M.current_mode = "agent"
  M.update_winbar()

  -- Clear previous output
  M.clear()

  -- Create execution prompt
  local prompt = "Execute the following plan exactly as specified:\n\n" .. plan_text

  -- Run the plan
  local aide = require("aide")
  aide.run("agent", prompt)

  vim.notify("Aide: Executing plan in Agent mode", vim.log.levels.INFO)
end

return M
