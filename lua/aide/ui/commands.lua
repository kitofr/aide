---Command Handlers
---Handles slash commands and special actions
---
---Responsibilities:
--- - /clear command (reset conversation)
--- - /continue command (resume interrupted response)
--- - /help command (show help popup)
--- - Command execution logic
---
---Does NOT handle:
--- - State storage (uses state module)
--- - UI rendering (uses render module)
--- - Window management (uses window module)
---
---@module aide.ui.commands

local M = {}

---Clear conversation state
---Resets output, thinking, and tool sections
---@param state_module table State module reference
function M.clear_conversation(state_module)
  state_module.clear_output()
  state_module.set_thinking(false)
  -- Note: Caller should refresh UI after clearing
end

---Handle /continue command
---Creates prompt to resume interrupted response
---@param output_lines string[] Current output lines
---@return string continue_prompt The prompt to send
function M.handle_continue(output_lines)
  if #output_lines == 0 then
    return nil
  end

  -- Take the last ~60 lines as context
  local tail_start = math.max(1, #output_lines - 60)
  local tail_lines = vim.list_slice(output_lines, tail_start)
  local tail = table.concat(tail_lines, "\n")

  local continue_prompt = "Your previous response was interrupted and ended with:\n\n"
    .. "```\n"
    .. tail
    .. "\n```\n\n"
    .. "Continue exactly where you left off. Do not repeat what you already wrote — "
    .. "pick up from the very next word/line after the cutoff above."

  return continue_prompt
end

---Generate help content
---@return string[] lines Help text lines
function M.get_help_lines()
  return {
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
end

---Show help in a floating window
function M.show_help()
  local lines = M.get_help_lines()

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
      -- Section headers
      vim.api.nvim_buf_add_highlight(buf, ns, "Title", i - 1, 0, -1)
    elseif line:match("^ Aide") then
      vim.api.nvim_buf_add_highlight(buf, ns, "DiagnosticInfo", i - 1, 0, -1)
    elseif line:match("Press q") then
      vim.api.nvim_buf_add_highlight(buf, ns, "Comment", i - 1, 0, -1)
    end
  end

  -- Close on q, <Esc>, or ?
  local close_keys = { "q", "<Esc>", "?" }
  for _, key in ipairs(close_keys) do
    vim.keymap.set("n", key, function()
      if vim.api.nvim_win_is_valid(win) then
        vim.api.nvim_win_close(win, true)
      end
    end, { buffer = buf, nowait = true })
  end
end

---Handle /compact command
---@param project_root string Project root path
---@param on_complete fun(summary: string) Callback with compacted summary
function M.handle_compact(project_root, on_complete)
  local session = require("aide.session")
  local history = session.get_history(project_root)

  if #history == 0 then
    return nil, "No conversation history to compact"
  end

  -- Build the summary prompt from history
  local compact_prompt = session.build_compact_prompt(project_root)
  return compact_prompt, #history
end

return M
