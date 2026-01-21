---Inline Code Actions for Curvim
---Provides virtual text hints and code actions in the buffer

local M = {}

---@type number Namespace for virtual text
M.ns = vim.api.nvim_create_namespace("curvim_inline")

---@type table<number, table[]> Buffer ID to virtual text data
M.virtual_texts = {}

---@type boolean Whether inline hints are enabled
M.enabled = false

---@class CurvimInlineHint
---@field line number 0-indexed line number
---@field text string Hint text
---@field hl string Highlight group
---@field action? fun() Action to run when activated

---Setup inline module
function M.setup()
  M.setup_highlights()
  M.setup_autocmds()
end

---Setup highlight groups (uses semantic groups for colorscheme compatibility)
function M.setup_highlights()
  local function hl(name, opts)
    if vim.fn.hlexists(name) == 0 or vim.tbl_isempty(vim.api.nvim_get_hl(0, { name = name })) then
      vim.api.nvim_set_hl(0, name, opts)
    end
  end

  hl("CurvimInlineHint", { link = "Comment" })
  hl("CurvimInlineAction", { link = "DiagnosticInfo" })
  hl("CurvimInlineError", { link = "DiagnosticError" })
  hl("CurvimInlineSuggestion", { link = "DiagnosticOk" })
end

---Setup autocommands
function M.setup_autocmds()
  local group = vim.api.nvim_create_augroup("CurvimInline", { clear = true })

  -- Clear virtual text when buffer is modified
  vim.api.nvim_create_autocmd({ "TextChanged", "TextChangedI" }, {
    group = group,
    callback = function(args)
      M.clear(args.buf)
    end,
  })

  -- Clear virtual text when leaving buffer
  vim.api.nvim_create_autocmd("BufLeave", {
    group = group,
    callback = function(args)
      M.clear(args.buf)
    end,
  })
end

---Add virtual text hint at a line
---@param buf number Buffer number
---@param line number 0-indexed line number
---@param text string Hint text
---@param hl? string Highlight group
---@return number Extmark ID
function M.add_hint(buf, line, text, hl)
  hl = hl or "CurvimInlineHint"

  local id = vim.api.nvim_buf_set_extmark(buf, M.ns, line, 0, {
    virt_text = { { "  " .. text, hl } },
    virt_text_pos = "eol",
    hl_mode = "combine",
  })

  -- Track for later removal
  if not M.virtual_texts[buf] then
    M.virtual_texts[buf] = {}
  end
  table.insert(M.virtual_texts[buf], { id = id, line = line, text = text })

  return id
end

---Add code action indicator at a line
---@param buf number Buffer number
---@param line number 0-indexed line number
---@param action_name string Action name/description
---@param callback fun() Action callback
function M.add_action(buf, line, action_name, callback)
  local id = vim.api.nvim_buf_set_extmark(buf, M.ns, line, 0, {
    virt_text = { { "  󰌵 " .. action_name, "CurvimInlineAction" } },
    virt_text_pos = "eol",
    hl_mode = "combine",
  })

  if not M.virtual_texts[buf] then
    M.virtual_texts[buf] = {}
  end

  table.insert(M.virtual_texts[buf], {
    id = id,
    line = line,
    text = action_name,
    action = callback,
  })

  return id
end

---Clear all virtual text from a buffer
---@param buf? number Buffer number (defaults to current)
function M.clear(buf)
  buf = buf or vim.api.nvim_get_current_buf()

  vim.api.nvim_buf_clear_namespace(buf, M.ns, 0, -1)
  M.virtual_texts[buf] = nil
end

---Run action at current line
---@param buf? number Buffer number
---@param line? number 0-indexed line number
function M.run_action(buf, line)
  buf = buf or vim.api.nvim_get_current_buf()
  line = line or (vim.api.nvim_win_get_cursor(0)[1] - 1)

  local texts = M.virtual_texts[buf]
  if not texts then
    vim.notify("Curvim: No inline actions on this line", vim.log.levels.INFO)
    return
  end

  -- Find action on this line
  for _, vt in ipairs(texts) do
    if vt.line == line and vt.action then
      vt.action()
      return
    end
  end

  vim.notify("Curvim: No inline action on this line", vim.log.levels.INFO)
end

---Show quick actions menu for current line
function M.show_actions_menu()
  local buf = vim.api.nvim_get_current_buf()
  local line = vim.api.nvim_win_get_cursor(0)[1] - 1

  -- Get selection if in visual mode
  local context = require("curvim.context")
  local selection = context.get_visual_selection()

  local actions_mod = require("curvim.actions")
  local action_list = actions_mod.list()

  local items = {}
  local lookup = {}

  for _, action in ipairs(action_list) do
    local display = string.format("%s %s", action.icon or "", action.name)
    table.insert(items, display)
    lookup[display] = action.key
  end

  vim.ui.select(items, {
    prompt = "Curvim Action:",
  }, function(choice)
    if choice then
      local key = lookup[choice]
      actions_mod.run(key, { selection = selection and selection.text })
    end
  end)
end

---Add suggestion preview (shows what AI would change)
---@param buf number
---@param start_line number 0-indexed
---@param end_line number 0-indexed
---@param suggestion string Suggested replacement text
function M.show_suggestion(buf, start_line, end_line, suggestion)
  -- Add virtual lines showing the suggestion
  local suggestion_lines = vim.split(suggestion, "\n")

  -- Mark the affected range
  for line = start_line, end_line do
    vim.api.nvim_buf_set_extmark(buf, M.ns, line, 0, {
      line_hl_group = "DiffDelete",
    })
  end

  -- Add suggestion as virtual lines after the range
  local virt_lines = {}
  for _, sline in ipairs(suggestion_lines) do
    table.insert(virt_lines, { { sline, "DiffAdd" } })
  end

  vim.api.nvim_buf_set_extmark(buf, M.ns, end_line, 0, {
    virt_lines = virt_lines,
    virt_lines_above = false,
  })

  -- Add accept/reject hints
  M.add_hint(buf, end_line, "[a]ccept [r]eject", "CurvimInlineHint")

  -- Store for accept/reject
  M.pending_suggestion = {
    buf = buf,
    start_line = start_line,
    end_line = end_line,
    suggestion = suggestion,
  }
end

---Accept pending suggestion
function M.accept_suggestion()
  if not M.pending_suggestion then
    vim.notify("Curvim: No pending suggestion", vim.log.levels.INFO)
    return
  end

  local s = M.pending_suggestion
  local lines = vim.split(s.suggestion, "\n")

  -- Store original for undo
  local undo = require("curvim.undo")
  local original = vim.api.nvim_buf_get_lines(s.buf, s.start_line, s.end_line + 1, false)
  local file_path = vim.api.nvim_buf_get_name(s.buf)

  undo.push(
    file_path,
    table.concat(original, "\n"),
    s.suggestion,
    "Inline suggestion"
  )

  -- Apply the change
  vim.api.nvim_buf_set_lines(s.buf, s.start_line, s.end_line + 1, false, lines)

  -- Clear suggestion
  M.clear(s.buf)
  M.pending_suggestion = nil

  vim.notify("Curvim: Suggestion applied", vim.log.levels.INFO)
end

---Reject pending suggestion
function M.reject_suggestion()
  if not M.pending_suggestion then
    vim.notify("Curvim: No pending suggestion", vim.log.levels.INFO)
    return
  end

  local s = M.pending_suggestion
  M.clear(s.buf)
  M.pending_suggestion = nil

  vim.notify("Curvim: Suggestion rejected", vim.log.levels.INFO)
end

---Add LSP-style code action indicators based on diagnostics
function M.add_diagnostic_hints()
  local buf = vim.api.nvim_get_current_buf()
  local diagnostics = vim.diagnostic.get(buf)

  M.clear(buf)

  for _, diag in ipairs(diagnostics) do
    if diag.severity == vim.diagnostic.severity.ERROR then
      M.add_action(buf, diag.lnum, "Fix with AI", function()
        local actions = require("curvim.actions")
        local line_text = vim.api.nvim_buf_get_lines(buf, diag.lnum, diag.lnum + 1, false)[1]
        local prompt = string.format(
          "Fix this error: %s\n\nCode:\n```\n%s\n```",
          diag.message,
          line_text
        )
        local curvim = require("curvim")
        curvim.run("agent", prompt)
      end)
    end
  end
end

---Toggle inline hints for current buffer
function M.toggle()
  M.enabled = not M.enabled

  if M.enabled then
    M.add_diagnostic_hints()
    vim.notify("Curvim: Inline hints enabled", vim.log.levels.INFO)
  else
    M.clear()
    vim.notify("Curvim: Inline hints disabled", vim.log.levels.INFO)
  end
end

---Setup keymaps for inline actions
---@param opts? table
function M.setup_keymaps(opts)
  opts = opts or {}
  local prefix = opts.prefix or "<leader>ci"

  -- Run inline action
  vim.keymap.set("n", prefix .. "a", M.show_actions_menu, {
    noremap = true,
    silent = true,
    desc = "Curvim: Inline actions menu",
  })

  vim.keymap.set("v", prefix .. "a", function()
    local esc = vim.api.nvim_replace_termcodes("<Esc>", true, false, true)
    vim.api.nvim_feedkeys(esc, "x", false)
    vim.schedule(M.show_actions_menu)
  end, {
    noremap = true,
    silent = true,
    desc = "Curvim: Inline actions menu",
  })

  -- Accept suggestion
  vim.keymap.set("n", prefix .. "y", M.accept_suggestion, {
    noremap = true,
    silent = true,
    desc = "Curvim: Accept suggestion",
  })

  -- Reject suggestion
  vim.keymap.set("n", prefix .. "n", M.reject_suggestion, {
    noremap = true,
    silent = true,
    desc = "Curvim: Reject suggestion",
  })

  -- Toggle inline hints
  vim.keymap.set("n", prefix .. "h", M.toggle, {
    noremap = true,
    silent = true,
    desc = "Curvim: Toggle inline hints",
  })
end

return M
