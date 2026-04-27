---Rendering and Display
---Handles all visual output to the panel buffer
---
---Responsibilities:
--- - Render output lines to buffer
--- - Apply syntax highlighting
--- - Render tool sections (collapsed/expanded)
--- - Render thinking sections
--- - Markdown formatting
--- - Header/statusline generation
---
---Does NOT handle:
--- - State management (see state.lua)
--- - Window creation (see window.lua)
--- - User input (see input.lua)
---
---@module aide.ui.render

local M = {}

---Create header lines with mode indicator and model info
---@param mode string Current mode (ask/plan/agent/debug)
---@param model_id? string Model identifier
---@param message_count number Number of messages in conversation
---@return table lines Header lines
function M.create_header(mode, model_id, message_count)
  local lines = {}

  -- Mode indicator
  local mode_display = {
    ask = "💬 Ask",
    plan = "📋 Plan",
    agent = "🤖 Agent",
    debug = "🐛 Debug",
  }

  local header = string.format("─── %s Mode", mode_display[mode] or mode)
  if model_id and model_id ~= "" then
    header = header .. " │ " .. model_id
  end
  if message_count > 0 then
    header = header .. string.format(" │ %d messages", message_count)
  end
  header = header .. " ───"

  table.insert(lines, header)
  table.insert(lines, "")

  return lines
end

---Setup syntax highlighting definitions
function M.setup_highlights()
  -- Code blocks
  vim.api.nvim_set_hl(0, "AideCodeBlock", { link = "Normal" })
  vim.api.nvim_set_hl(0, "AideCodeBlockDelimiter", { link = "Comment" })

  -- Headers
  vim.api.nvim_set_hl(0, "AideH1", { link = "Title", bold = true })
  vim.api.nvim_set_hl(0, "AideH2", { link = "Title" })
  vim.api.nvim_set_hl(0, "AideH3", { link = "Keyword" })

  -- Emphasis
  vim.api.nvim_set_hl(0, "AideBold", { bold = true })
  vim.api.nvim_set_hl(0, "AideItalic", { italic = true })
  vim.api.nvim_set_hl(0, "AideStrike", { strikethrough = true })

  -- Lists
  vim.api.nvim_set_hl(0, "AideListMarker", { link = "Special" })

  -- Links
  vim.api.nvim_set_hl(0, "AideLink", { link = "Underlined" })

  -- File references
  vim.api.nvim_set_hl(0, "AideFileRef", { link = "Special" })
  vim.api.nvim_set_hl(0, "AideMcpRef", { link = "Identifier" })

  -- Commands
  vim.api.nvim_set_hl(0, "AideSlashCmd", { link = "Keyword" })

  -- Tool sections
  vim.api.nvim_set_hl(0, "AideToolName", { link = "Function" })
  vim.api.nvim_set_hl(0, "AideToolStatus", { link = "Comment" })
  vim.api.nvim_set_hl(0, "AideToolError", { link = "ErrorMsg" })

  -- Thinking
  vim.api.nvim_set_hl(0, "AideThinking", { link = "Comment" })
  vim.api.nvim_set_hl(0, "AideThinkingIcon", { link = "Special" })
end

---Apply syntax highlights to buffer
---@param buf number Buffer handle
---@param lines table Buffer lines
function M.apply_highlights(buf, lines)
  if not vim.api.nvim_buf_is_valid(buf) then
    return
  end

  -- Clear existing highlights
  local ns = vim.api.nvim_create_namespace("aide_render")
  vim.api.nvim_buf_clear_namespace(buf, ns, 0, -1)

  for lnum, line in ipairs(lines) do
    -- Headers
    if line:match("^# ") then
      vim.api.nvim_buf_add_highlight(buf, ns, "AideH1", lnum - 1, 0, -1)
    elseif line:match("^## ") then
      vim.api.nvim_buf_add_highlight(buf, ns, "AideH2", lnum - 1, 0, -1)
    elseif line:match("^### ") then
      vim.api.nvim_buf_add_highlight(buf, ns, "AideH3", lnum - 1, 0, -1)
    end

    -- Code blocks
    if line:match("^```") then
      vim.api.nvim_buf_add_highlight(buf, ns, "AideCodeBlockDelimiter", lnum - 1, 0, -1)
    end

    -- List markers
    if line:match("^%s*[%-%*%+]%s") or line:match("^%s*%d+%.%s") then
      local s = line:find("[%-%*%+%d]")
      if s then
        vim.api.nvim_buf_add_highlight(buf, ns, "AideListMarker", lnum - 1, s - 1, s + 1)
      end
    end

    -- Bold (**text**)
    for s, e in line:gmatch("()%*%*[^%*]+%*%*()") do
      vim.api.nvim_buf_add_highlight(buf, ns, "AideBold", lnum - 1, s - 1, e - 1)
    end

    -- Italic (*text* or _text_)
    for s, e in line:gmatch("()%*[^%*]+%*()") do
      vim.api.nvim_buf_add_highlight(buf, ns, "AideItalic", lnum - 1, s - 1, e - 1)
    end

    -- File references (@file or #file)
    for s, e in line:gmatch("()[@#][%w%.%-%_/]+()") do
      local ref = line:sub(s, e - 1)
      local hl_group = ref:match("^@mcp:") and "AideMcpRef" or "AideFileRef"
      vim.api.nvim_buf_add_highlight(buf, ns, hl_group, lnum - 1, s - 1, e - 1)
    end

    -- Thinking indicator
    if line:match("^💭") then
      vim.api.nvim_buf_add_highlight(buf, ns, "AideThinking", lnum - 1, 0, -1)
    end
  end
end

---Render tool summary bar (collapsed view)
---@param tools table List of tool calls
---@return table lines Tool summary lines
function M.render_tool_summary_bar(tools)
  if not tools or #tools == 0 then
    return {}
  end

  local lines = {}
  local tool_names = {}
  local has_error = false

  for _, tool in ipairs(tools) do
    table.insert(tool_names, tool.name or "unknown")
    if tool.error then
      has_error = true
    end
  end

  local status_icon = has_error and "❌" or "✓"
  local summary = string.format("%s %d tool%s: %s", status_icon, #tools, #tools > 1 and "s" or "", table.concat(tool_names, ", "))

  table.insert(lines, "╭─ Tools " .. string.rep("─", 60))
  table.insert(lines, "│ " .. summary)
  table.insert(lines, "╰" .. string.rep("─", 70))
  table.insert(lines, "")

  return lines
end

---Render single tool in expanded view
---@param tool table Tool call data
---@param index number Tool index
---@return table lines Tool output lines
function M.render_single_tool_expanded(tool, index)
  local lines = {}

  -- Header
  local status = tool.error and "❌ Error" or "✓ Complete"
  table.insert(lines, string.format("╭─ Tool %d: %s (%s) ", index, tool.name or "unknown", status) .. string.rep("─", 40))

  -- Input (if present)
  if tool.input and tool.input ~= "" then
    table.insert(lines, "│")
    table.insert(lines, "│ Input:")
    -- Handle multi-line input
    for _, input_line in ipairs(vim.split(tostring(tool.input), "\n", { plain = true })) do
      table.insert(lines, "│   " .. input_line)
    end
  end

  -- Output or error
  if tool.error then
    table.insert(lines, "│")
    table.insert(lines, "│ Error:")
    for _, err_line in ipairs(vim.split(tool.error, "\n", { plain = true })) do
      table.insert(lines, "│   " .. err_line)
    end
  elseif tool.output and tool.output ~= "" then
    table.insert(lines, "│")
    table.insert(lines, "│ Output:")
    for _, out_line in ipairs(vim.split(tostring(tool.output), "\n", { plain = true })) do
      table.insert(lines, "│   " .. out_line)
    end
  end

  table.insert(lines, "╰" .. string.rep("─", 70))
  table.insert(lines, "")

  return lines
end

---Render tools in expanded view
---@param tools table List of tool calls
---@return table lines Expanded tool lines
function M.render_tools_expanded(tools)
  local lines = {}

  if not tools or #tools == 0 then
    return lines
  end

  table.insert(lines, "")
  table.insert(lines, "═══ Tools ═══")
  table.insert(lines, "")

  for i, tool in ipairs(tools) do
    for _, line in ipairs(M.render_single_tool_expanded(tool, i)) do
      table.insert(lines, line)
    end
  end

  return lines
end

---Render thinking section
---@param thinking_content table Thinking lines
---@param is_collapsed boolean Whether thinking is collapsed
---@return table lines Thinking section lines
function M.render_thinking_section(thinking_content, is_collapsed)
  local lines = {}

  if not thinking_content or #thinking_content == 0 then
    return lines
  end

  if is_collapsed then
    -- Collapsed: just show indicator
    table.insert(lines, "")
    table.insert(lines, "💭 [Thinking collapsed - press 't' to expand]")
    table.insert(lines, "")
  else
    -- Expanded: show all thinking content
    table.insert(lines, "")
    table.insert(lines, "╭─ 💭 Thinking " .. string.rep("─", 55))
    for _, line in ipairs(thinking_content) do
      table.insert(lines, "│ " .. line)
    end
    table.insert(lines, "╰" .. string.rep("─", 70))
    table.insert(lines, "")
  end

  return lines
end

return M
