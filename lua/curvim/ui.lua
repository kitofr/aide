---Chat panel UI for Curvim
---Handles the right-side split panel with mode indicator, input, and streaming output

local config = require("curvim.config")

-- Use vim.uv (0.10+) with fallback to vim.loop (0.9.x)
local uv = vim.uv or vim.loop

local M = {}

---@type number?
M.panel_buf = nil

---@type number?
M.panel_win = nil

---@type number?
M.input_buf = nil

---@type number?
M.input_win = nil

---@type "ask"|"plan"|"agent"
M.current_mode = "ask"

---@type string[]
M.output_lines = {}

---@type number Maximum output lines to prevent memory leak
M.max_output_lines = 2000

---@type boolean
M.is_thinking = false

---@type number? Line where thinking started
M.thinking_start_line = nil

---@type number? Line where thinking ended
M.thinking_end_line = nil

---Spinner state
---@type number
M.spinner_frame = 1

---@type any? Timer handle for spinner animation
M.spinner_timer = nil

---Spinner frames for animation
local SPINNER_FRAMES = { "⠋", "⠙", "⠹", "⠸", "⠼", "⠴", "⠦", "⠧", "⠇", "⠏" }

---Start spinner animation
local function start_spinner()
  if M.spinner_timer then
    return -- Already running
  end
  
  M.spinner_frame = 1
  M.spinner_timer = uv.new_timer()
  M.spinner_timer:start(0, 80, vim.schedule_wrap(function()
    if not M.is_thinking then
      return
    end
    
    M.spinner_frame = (M.spinner_frame % #SPINNER_FRAMES) + 1
    M.update_winbar()
  end))
end

---Stop spinner animation
local function stop_spinner()
  if M.spinner_timer then
    M.spinner_timer:stop()
    M.spinner_timer:close()
    M.spinner_timer = nil
  end
  M.spinner_frame = 1
end

---Mode display names and order for cycling
local MODES = { "ask", "plan", "agent" }
local MODE_LABELS = {
  ask = "Ask",
  plan = "Plan",
  agent = "Agent",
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
  local cfg = config.get()

  local header = {}

  -- Add status indicator if thinking
  if M.is_thinking then
    table.insert(header, cfg.ui.icons.thinking .. " Thinking...")
    table.insert(header, "")
  end

  return header
end

---Refresh the panel display
function M.refresh()
  if not M.panel_buf or not vim.api.nvim_buf_is_valid(M.panel_buf) then
    return
  end

  vim.bo[M.panel_buf].modifiable = true

  local lines = create_header()

  -- Add output lines
  for _, line in ipairs(M.output_lines) do
    table.insert(lines, line)
  end

  -- Add empty lines to fill space
  local panel_height = 30
  if M.panel_win and vim.api.nvim_win_is_valid(M.panel_win) then
    panel_height = vim.api.nvim_win_get_height(M.panel_win)
  end

  while #lines < panel_height - 5 do
    table.insert(lines, "")
  end

  vim.api.nvim_buf_set_lines(M.panel_buf, 0, -1, false, lines)
  vim.bo[M.panel_buf].modifiable = false

  -- Apply highlights
  M.apply_highlights()

  -- Scroll to bottom if there's content
  if M.panel_win and vim.api.nvim_win_is_valid(M.panel_win) then
    local line_count = vim.api.nvim_buf_line_count(M.panel_buf)
    vim.api.nvim_win_set_cursor(M.panel_win, { line_count, 0 })
  end
end

---Apply syntax highlights to the panel
function M.apply_highlights()
  if not M.panel_buf or not vim.api.nvim_buf_is_valid(M.panel_buf) then
    return
  end

  local ns = vim.api.nvim_create_namespace("curvim")
  vim.api.nvim_buf_clear_namespace(M.panel_buf, ns, 0, -1)

  local lines = vim.api.nvim_buf_get_lines(M.panel_buf, 0, -1, false)

  for i, line in ipairs(lines) do
    -- Header box
    if line:match("^[╭╰│]") then
      vim.api.nvim_buf_add_highlight(M.panel_buf, ns, "CurvimBorder", i - 1, 0, -1)
    end

    -- Mode label in header
    if line:match(MODE_LABELS[M.current_mode]) then
      local mode_hl = "CurvimMode" .. MODE_LABELS[M.current_mode]
      vim.api.nvim_buf_add_highlight(M.panel_buf, ns, mode_hl, i - 1, 0, -1)
    end

    -- Thinking lines (💭 prefix) - styled as comments
    if line:match("^💭") then
      -- Highlight the icon
      vim.api.nvim_buf_add_highlight(M.panel_buf, ns, "CurvimThinkingIcon", i - 1, 0, 4)
      -- Highlight the rest as comment
      vim.api.nvim_buf_add_highlight(M.panel_buf, ns, "CurvimThinking", i - 1, 4, -1)
    end

    -- Separator line
    if line:match("^─+$") then
      vim.api.nvim_buf_add_highlight(M.panel_buf, ns, "CurvimSeparator", i - 1, 0, -1)
    end

    -- Error messages
    if line:match("^Error:") or line:match("^%s*Error:") or line:match(" Error:") then
      vim.api.nvim_buf_add_highlight(M.panel_buf, ns, "CurvimError", i - 1, 0, -1)
    end

    -- File paths in output
    if line:match("^%s*File:") or line:match("^📝") then
      vim.api.nvim_buf_add_highlight(M.panel_buf, ns, "CurvimFilePath", i - 1, 0, -1)
    end

    -- Success indicator
    if line:match("Done$") or line:match("✓") then
      vim.api.nvim_buf_add_highlight(M.panel_buf, ns, "CurvimSuccess", i - 1, 0, -1)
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
  hl("CurvimBorder", { link = "FloatBorder" })
  hl("CurvimModeAsk", { link = "DiagnosticInfo" })
  hl("CurvimModePlan", { link = "DiagnosticHint" })
  hl("CurvimModeAgent", { link = "DiagnosticWarn" })
  hl("CurvimThinking", { link = "Comment" })
  hl("CurvimThinkingIcon", { link = "DiagnosticWarn" })
  hl("CurvimError", { link = "DiagnosticError" })
  hl("CurvimFilePath", { link = "Directory" })
  hl("CurvimSuccess", { link = "DiagnosticOk" })
  hl("CurvimSeparator", { link = "NonText" })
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

---Close any existing curvim windows (cleanup after reload)
local function cleanup_existing_windows()
  local panel_buf = find_buffer_by_name("curvim://chat")
  local input_buf = find_buffer_by_name("curvim://input")

  if panel_buf then
    local win = find_window_for_buffer(panel_buf)
    if win and vim.api.nvim_win_is_valid(win) then
      vim.api.nvim_win_close(win, true)
    end
  end

  if input_buf then
    local win = find_window_for_buffer(input_buf)
    if win and vim.api.nvim_win_is_valid(win) then
      vim.api.nvim_win_close(win, true)
    end
  end
end

---Create the chat panel buffer
---@return number
local function create_panel_buffer()
  -- Reuse existing buffer if found
  local existing = find_buffer_by_name("curvim://chat")
  if existing and vim.api.nvim_buf_is_valid(existing) then
    vim.bo[existing].modifiable = false
    return existing
  end

  local buf = vim.api.nvim_create_buf(false, true)

  vim.bo[buf].buftype = "nofile"
  vim.bo[buf].bufhidden = "hide"
  vim.bo[buf].swapfile = false
  vim.bo[buf].filetype = "markdown"  -- Use markdown for code block highlighting
  vim.bo[buf].modifiable = false

  pcall(vim.api.nvim_buf_set_name, buf, "curvim://chat")

  return buf
end

---Create the input buffer
---@return number
---Omnifunc completion for @mcp: and @file: references
---@param findstart number
---@param base string
---@return number|table
local function curvim_complete(findstart, base)
  if findstart == 1 then
    -- Find the start of the word
    local line = vim.api.nvim_get_current_line()
    local col = vim.api.nvim_win_get_cursor(0)[2]
    local start = col

    while start > 0 and line:sub(start, start):match("[%w@:_%-/.]") do
      start = start - 1
    end

    return start
  else
    local completions = {}

    -- @mcp: completions
    if base:match("^@mcp:") or base:match("^@m") then
      local mcp = require("curvim.mcp")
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

    -- @file: completions
    if base:match("^@") and not base:match("^@mcp") then
      local references = require("curvim.references")
      local prefix = base:gsub("^@", "")
      for _, ref in ipairs(references.complete(prefix)) do
        table.insert(completions, {
          word = ref,
          menu = "[File]",
          kind = "Ref",
        })
      end
    end

    -- Show hint if just @ typed
    if base == "@" then
      table.insert(completions, { word = "@mcp:", menu = "MCP server reference", kind = "Hint" })
      table.insert(completions, { word = "@", menu = "File reference", kind = "Hint" })
    end

    return completions
  end
end

local function create_input_buffer()
  -- Reuse existing buffer if found
  local existing = find_buffer_by_name("curvim://input")
  if existing and vim.api.nvim_buf_is_valid(existing) then
    return existing
  end

  local buf = vim.api.nvim_create_buf(false, true)

  vim.bo[buf].buftype = "nofile"
  vim.bo[buf].bufhidden = "hide"
  vim.bo[buf].swapfile = false
  vim.bo[buf].filetype = "curvim_input"
  vim.bo[buf].omnifunc = "v:lua.require'curvim.ui'.complete"

  pcall(vim.api.nvim_buf_set_name, buf, "curvim://input")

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
    local curvim = require("curvim")
    curvim.cancel()
  end, opts)

  -- Close panel with q
  vim.keymap.set("n", "q", function()
    M.close()
  end, opts)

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
    vim.notify("Curvim: Response copied to clipboard", vim.log.levels.INFO)
  end, { buffer = buf, noremap = true, silent = true, desc = "Yank response" })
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

  -- Mode cycling
  vim.keymap.set("n", cfg.keymaps.cycle_mode, function()
    M.cycle_mode()
  end, opts)

  vim.keymap.set("i", cfg.keymaps.cycle_mode, function()
    M.cycle_mode()
  end, opts)

  -- Cancel
  vim.keymap.set("n", cfg.keymaps.cancel, function()
    local curvim = require("curvim")
    curvim.cancel()
  end, opts)
end

---Open the chat panel
---@param mode? "ask"|"plan"|"agent"
function M.open(mode)
  if mode then
    M.current_mode = mode
  end

  -- Setup highlights
  M.setup_highlights()

  local cfg = config.get()

  -- Sync state with existing windows/buffers (handles reload case)
  local existing_panel_buf = find_buffer_by_name("curvim://chat")
  local existing_input_buf = find_buffer_by_name("curvim://input")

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

  M.refresh()
end

---Get the winbar text for current mode
---@return string
local function get_winbar()
  local icon = get_mode_icon(M.current_mode)
  local label = MODE_LABELS[M.current_mode] or M.current_mode
  local mode_part = "%#CurvimMode" .. label .. "#  " .. icon .. label .. "  %*"
  
  -- Add spinner when thinking
  local status_part = ""
  if M.is_thinking then
    local spinner = SPINNER_FRAMES[M.spinner_frame] or SPINNER_FRAMES[1]
    status_part = "%#DiagnosticInfo# " .. spinner .. " working... %*"
  end
  
  -- Show build hint in plan mode
  local action_hint = ""
  if M.current_mode == "plan" and #M.output_lines > 5 then
    action_hint = "%#DiagnosticHint# b:build %*"
  end

  return mode_part .. "%#CurvimBorder#│%*" .. status_part .. action_hint .. "%=%#Comment#<S-Tab> switch  e:export  y:yank%*"
end

---Update winbar on panel window
function M.update_winbar()
  if M.panel_win and vim.api.nvim_win_is_valid(M.panel_win) then
    vim.wo[M.panel_win].winbar = get_winbar()
  end
end

---Open as a split
function M.open_split()
  local cfg = config.get()

  -- Create split
  local cmd = cfg.ui.split_position == "right" and "botright vnew" or "topleft vnew"
  vim.cmd(cmd)

  M.panel_win = vim.api.nvim_get_current_win()
  vim.api.nvim_win_set_buf(M.panel_win, M.panel_buf)
  vim.api.nvim_win_set_width(M.panel_win, cfg.ui.split_width)

  -- Window options
  vim.wo[M.panel_win].number = false
  vim.wo[M.panel_win].relativenumber = false
  vim.wo[M.panel_win].signcolumn = "no"
  vim.wo[M.panel_win].wrap = true
  vim.wo[M.panel_win].linebreak = true
  vim.wo[M.panel_win].cursorline = false
  vim.wo[M.panel_win].winfixwidth = true
  vim.wo[M.panel_win].foldenable = false
  vim.wo[M.panel_win].winbar = get_winbar()

  -- Create input window at bottom of panel
  vim.cmd("belowright split")
  M.input_win = vim.api.nvim_get_current_win()
  vim.api.nvim_win_set_buf(M.input_win, M.input_buf)
  vim.api.nvim_win_set_height(M.input_win, 3)

  vim.wo[M.input_win].number = false
  vim.wo[M.input_win].relativenumber = false
  vim.wo[M.input_win].signcolumn = "no"
  vim.wo[M.input_win].winfixheight = true

  -- Focus input window and enter insert mode
  vim.api.nvim_set_current_win(M.input_win)
  vim.cmd("startinsert")
end

---Open as a floating window
function M.open_float()
  local cfg = config.get()

  local width = math.floor(vim.o.columns * cfg.ui.float_width)
  local height = math.floor(vim.o.lines * cfg.ui.float_height)
  local col = vim.o.columns - width - 2
  local row = 2

  -- Panel window
  M.panel_win = vim.api.nvim_open_win(M.panel_buf, true, {
    relative = "editor",
    width = width,
    height = height - 5,
    col = col,
    row = row,
    style = "minimal",
    border = cfg.ui.border,
    title = " Curvim ",
    title_pos = "center",
  })

  vim.wo[M.panel_win].wrap = true
  vim.wo[M.panel_win].linebreak = true
  vim.wo[M.panel_win].foldenable = false

  -- Input window below panel
  M.input_win = vim.api.nvim_open_win(M.input_buf, true, {
    relative = "editor",
    width = width,
    height = 3,
    col = col,
    row = row + height - 4,
    style = "minimal",
    border = cfg.ui.border,
    title = " " .. get_mode_icon(M.current_mode) .. MODE_LABELS[M.current_mode] .. " ",
    title_pos = "center",
  })

  vim.cmd("startinsert")
end

---Close the chat panel
function M.close()
  -- Stop any running spinner
  stop_spinner()
  M.is_thinking = false
  
  -- Sync state first (handles reload case)
  local existing_panel_buf = find_buffer_by_name("curvim://chat")
  local existing_input_buf = find_buffer_by_name("curvim://input")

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
  if M.panel_win and vim.api.nvim_win_is_valid(M.panel_win) then
    M.close()
  else
    M.open(mode)
  end
end

---Check if panel is open
---@return boolean
function M.is_open()
  -- Sync state first (handles reload case)
  local existing_panel_buf = find_buffer_by_name("curvim://chat")
  if existing_panel_buf then
    M.panel_buf = existing_panel_buf
    M.panel_win = find_window_for_buffer(existing_panel_buf)
  end

  return M.panel_win ~= nil and vim.api.nvim_win_is_valid(M.panel_win)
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

  vim.notify("Curvim: " .. MODE_LABELS[M.current_mode] .. " mode", vim.log.levels.INFO)
end

---Set the current mode
---@param mode "ask"|"plan"|"agent"
function M.set_mode(mode)
  if vim.tbl_contains(MODES, mode) then
    M.current_mode = mode
    M.refresh()
  end
end

---Clear the output
function M.clear()
  M.output_lines = {}
  M.is_thinking = false
  M.thinking_start_line = nil
  M.thinking_end_line = nil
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
  M.refresh()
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
  M.refresh()
end

---Set thinking state
---@param thinking boolean
function M.set_thinking(thinking)
  local was_thinking = M.is_thinking
  M.is_thinking = thinking
  
  if thinking and not was_thinking then
    start_spinner()
  elseif not thinking and was_thinking then
    stop_spinner()
  end
  
  M.update_winbar()
end

---Mark the start of thinking output
function M.start_thinking()
  M.thinking_start_line = #M.output_lines + 1
  M.thinking_end_line = nil
end

---Mark the end of thinking and collapse it
function M.end_thinking()
  if M.thinking_start_line then
    M.thinking_end_line = #M.output_lines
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

  -- Count thinking lines
  local thinking_lines = M.thinking_end_line - M.thinking_start_line + 1
  
  -- Remove thinking lines and replace with summary
  local new_output = {}
  for i, line in ipairs(M.output_lines) do
    if i < M.thinking_start_line then
      table.insert(new_output, line)
    elseif i == M.thinking_start_line then
      -- Replace with collapsed summary
      table.insert(new_output, "💭 (" .. thinking_lines .. " lines of reasoning)")
    elseif i > M.thinking_end_line then
      table.insert(new_output, line)
    end
    -- Skip lines between start and end
  end
  
  M.output_lines = new_output
  M.thinking_start_line = nil
  M.thinking_end_line = nil
  M.refresh()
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
  M.refresh()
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

---Send the current input as a prompt
function M.send_prompt()
  local prompt = M.get_input()

  if prompt == "" or prompt:match("^%s*$") then
    vim.notify("Curvim: Please enter a prompt", vim.log.levels.WARN)
    return
  end

  M.clear_input()

  -- Trigger the appropriate command
  local curvim = require("curvim")
  curvim.run(M.current_mode, prompt)
end

---Omnifunc completion wrapper (exposed for vim.bo.omnifunc)
---@param findstart number
---@param base string
---@return number|table
function M.complete(findstart, base)
  return curvim_complete(findstart, base)
end

---Export current output to a new editable buffer
---@param filename? string Optional filename to use
---@return number? buf Buffer number if created
function M.export_to_buffer(filename)
  if #M.output_lines == 0 then
    vim.notify("Curvim: No output to export", vim.log.levels.WARN)
    return nil
  end

  -- Create a new buffer
  local buf = vim.api.nvim_create_buf(true, false) -- listed, not scratch

  -- Set buffer content
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, M.output_lines)

  -- Set filename if provided, otherwise use a temp name
  local name = filename or ("curvim-plan-" .. os.date("%Y%m%d-%H%M%S") .. ".md")
  pcall(vim.api.nvim_buf_set_name, buf, name)

  -- Set filetype for syntax highlighting
  vim.bo[buf].filetype = "markdown"

  -- Open in a new split
  vim.cmd("vsplit")
  vim.api.nvim_win_set_buf(0, buf)

  vim.notify("Curvim: Exported to buffer - edit and save as needed", vim.log.levels.INFO)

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
    elseif line:match("^───") or line:match("^💭") then
      -- Skip separators and thinking
    elseif line:match("^✓ Done") or line:match("^✗ Error") then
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
    vim.notify("Curvim: No plan to execute", vim.log.levels.WARN)
    return
  end

  -- Switch to agent mode
  M.current_mode = "agent"
  M.update_winbar()

  -- Create execution prompt
  local prompt = "Execute the following plan:\n\n" .. plan_text

  -- Clear and run
  M.clear()

  local curvim = require("curvim")
  curvim.run("agent", prompt)
end

---Accept plan and switch to agent mode with custom prompt
---@param custom_instruction? string Optional custom instruction
function M.build_plan(custom_instruction)
  local plan_text = M.get_last_response()

  if plan_text == "" then
    vim.notify("Curvim: No plan to build", vim.log.levels.WARN)
    return
  end

  -- Switch to agent mode
  M.current_mode = "agent"
  M.update_winbar()

  -- Set the input buffer with the build instruction
  if M.input_buf and vim.api.nvim_buf_is_valid(M.input_buf) then
    local instruction = custom_instruction or "Implement this plan step by step"
    vim.api.nvim_buf_set_lines(M.input_buf, 0, -1, false, { instruction })

    -- Focus input
    if M.input_win and vim.api.nvim_win_is_valid(M.input_win) then
      vim.api.nvim_set_current_win(M.input_win)
      vim.cmd("startinsert!")
    end
  end

  vim.notify("Curvim: Switched to Agent mode - press Enter to execute", vim.log.levels.INFO)
end

return M
