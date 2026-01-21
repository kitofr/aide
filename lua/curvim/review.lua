---Review UI for Curvim
---Handles diff display, file-by-file review, and apply/reject actions

local config = require("curvim.config")

local M = {}

---@class ReviewState
---@field file_edits CurvimFileEdit[]
---@field current_index number
---@field original_win? number
---@field modified_win? number
---@field list_buf? number
---@field list_win? number

---@type ReviewState
M.state = {
  file_edits = {},
  current_index = 1,
  original_win = nil,
  modified_win = nil,
  list_buf = nil,
  list_win = nil,
}

---Setup highlights for review UI (uses semantic groups for colorscheme compatibility)
local function setup_highlights()
  local function hl(name, opts)
    if vim.fn.hlexists(name) == 0 or vim.tbl_isempty(vim.api.nvim_get_hl(0, { name = name })) then
      vim.api.nvim_set_hl(0, name, opts)
    end
  end

  hl("CurvimReviewPending", { link = "DiagnosticWarn" })
  hl("CurvimReviewApplied", { link = "DiagnosticOk" })
  hl("CurvimReviewRejected", { link = "DiagnosticError" })
  hl("CurvimReviewFile", { link = "Directory" })
  hl("CurvimReviewHeader", { link = "Title" })
  hl("CurvimReviewHelp", { link = "Comment" })
end

---Create the file list buffer
---@return number
local function create_list_buffer()
  local buf = vim.api.nvim_create_buf(false, true)

  vim.bo[buf].buftype = "nofile"
  vim.bo[buf].bufhidden = "wipe"
  vim.bo[buf].swapfile = false
  vim.bo[buf].filetype = "curvim_review"

  vim.api.nvim_buf_set_name(buf, "curvim://review")

  return buf
end

---Get status icon for a file edit
---@param status string
---@return string
local function get_status_icon(status)
  local cfg = config.get()

  if status == "applied" then
    return cfg.ui.icons.success
  elseif status == "rejected" then
    return cfg.ui.icons.error
  else
    return cfg.ui.icons.pending
  end
end

---Refresh the file list display
local function refresh_list()
  if not M.state.list_buf or not vim.api.nvim_buf_is_valid(M.state.list_buf) then
    return
  end

  vim.bo[M.state.list_buf].modifiable = true

  local lines = {
    "╭─────────────────────────────────────────────╮",
    "│           Curvim - Review Changes          │",
    "├─────────────────────────────────────────────┤",
    "│  a: apply  x: reject  A: all  X: reject all│",
    "│  j/k: navigate   q: close   <CR>: view diff│",
    "╰─────────────────────────────────────────────╯",
    "",
  }

  local pending = 0
  local applied = 0
  local rejected = 0

  for i, edit in ipairs(M.state.file_edits) do
    local icon = get_status_icon(edit.status)
    local marker = i == M.state.current_index and "▶ " or "  "
    local short_path = vim.fn.fnamemodify(edit.file_path, ":~:.")

    table.insert(lines, marker .. icon .. " " .. short_path)

    if edit.status == "pending" then
      pending = pending + 1
    elseif edit.status == "applied" then
      applied = applied + 1
    else
      rejected = rejected + 1
    end
  end

  table.insert(lines, "")
  table.insert(lines, string.format("Pending: %d  Applied: %d  Rejected: %d", pending, applied, rejected))

  vim.api.nvim_buf_set_lines(M.state.list_buf, 0, -1, false, lines)
  vim.bo[M.state.list_buf].modifiable = false

  -- Apply highlights
  local ns = vim.api.nvim_create_namespace("curvim_review")
  vim.api.nvim_buf_clear_namespace(M.state.list_buf, ns, 0, -1)

  for i, line in ipairs(lines) do
    if line:match("^[╭╰│├]") then
      vim.api.nvim_buf_add_highlight(M.state.list_buf, ns, "CurvimBorder", i - 1, 0, -1)
    elseif line:match("Curvim %- Review") then
      vim.api.nvim_buf_add_highlight(M.state.list_buf, ns, "CurvimReviewHeader", i - 1, 0, -1)
    elseif line:match("^%s*[▶ ]") then
      -- File entry
      local cfg = config.get()
      if line:match(cfg.ui.icons.success) then
        vim.api.nvim_buf_add_highlight(M.state.list_buf, ns, "CurvimReviewApplied", i - 1, 0, -1)
      elseif line:match(cfg.ui.icons.error) then
        vim.api.nvim_buf_add_highlight(M.state.list_buf, ns, "CurvimReviewRejected", i - 1, 0, -1)
      elseif line:match(cfg.ui.icons.pending) then
        vim.api.nvim_buf_add_highlight(M.state.list_buf, ns, "CurvimReviewPending", i - 1, 0, -1)
      end
    elseif line:match("Pending:") then
      vim.api.nvim_buf_add_highlight(M.state.list_buf, ns, "CurvimReviewHelp", i - 1, 0, -1)
    end
  end
end

---Create a temporary buffer with content
---@param content string
---@param file_path string
---@param suffix string
---@return number
local function create_temp_buffer(content, file_path, suffix)
  local buf = vim.api.nvim_create_buf(false, true)

  vim.bo[buf].buftype = "nofile"
  vim.bo[buf].bufhidden = "wipe"
  vim.bo[buf].swapfile = false

  -- Try to set filetype based on extension
  local ext = vim.fn.fnamemodify(file_path, ":e")
  if ext and ext ~= "" then
    local ft = vim.filetype.match({ filename = file_path })
    if ft then
      vim.bo[buf].filetype = ft
    end
  end

  vim.api.nvim_buf_set_name(buf, string.format("curvim://%s/%s", suffix, file_path))

  local lines = vim.split(content, "\n", { plain = true })
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, lines)

  vim.bo[buf].modifiable = false

  return buf
end

---Show diff for current file
local function show_diff()
  if #M.state.file_edits == 0 then
    return
  end

  local edit = M.state.file_edits[M.state.current_index]
  if not edit then
    return
  end

  -- Close existing diff windows
  if M.state.original_win and vim.api.nvim_win_is_valid(M.state.original_win) then
    vim.api.nvim_win_close(M.state.original_win, true)
  end
  if M.state.modified_win and vim.api.nvim_win_is_valid(M.state.modified_win) then
    vim.api.nvim_win_close(M.state.modified_win, true)
  end

  -- Create buffers for original and modified
  local original_buf = create_temp_buffer(edit.original, edit.file_path, "original")
  local modified_buf = create_temp_buffer(edit.modified, edit.file_path, "modified")

  -- Get window dimensions
  local list_width = 50
  local available_width = vim.o.columns - list_width - 4
  local diff_width = math.floor(available_width / 2)
  local height = vim.o.lines - 6

  -- Create split windows for diff
  vim.cmd("topleft vnew")
  M.state.original_win = vim.api.nvim_get_current_win()
  vim.api.nvim_win_set_buf(M.state.original_win, original_buf)
  vim.api.nvim_win_set_width(M.state.original_win, diff_width)

  vim.cmd("belowright vnew")
  M.state.modified_win = vim.api.nvim_get_current_win()
  vim.api.nvim_win_set_buf(M.state.modified_win, modified_buf)
  vim.api.nvim_win_set_width(M.state.modified_win, diff_width)

  -- Enable diff mode
  vim.api.nvim_win_call(M.state.original_win, function()
    vim.cmd("diffthis")
  end)
  vim.api.nvim_win_call(M.state.modified_win, function()
    vim.cmd("diffthis")
  end)

  -- Focus list window
  if M.state.list_win and vim.api.nvim_win_is_valid(M.state.list_win) then
    vim.api.nvim_set_current_win(M.state.list_win)
  end
end

---Apply the current file edit
---@param index? number Optional specific index
function M.apply(index)
  index = index or M.state.current_index
  local edit = M.state.file_edits[index]

  if not edit then
    return
  end

  if edit.status ~= "pending" then
    vim.notify("File already " .. edit.status, vim.log.levels.INFO)
    return
  end

  -- Push to undo stack before applying
  local undo = require("curvim.undo")
  undo.push(edit.file_path, edit.original, edit.modified, "Agent edit")

  -- Write the modified content to file
  local lines = vim.split(edit.modified, "\n", { plain = true })

  local ok, err = pcall(function()
    vim.fn.writefile(lines, edit.file_path)
  end)

  if ok then
    edit.status = "applied"
    vim.notify("Applied: " .. vim.fn.fnamemodify(edit.file_path, ":~:."), vim.log.levels.INFO)

    -- Reload buffer if it's open
    for _, buf in ipairs(vim.api.nvim_list_bufs()) do
      if vim.api.nvim_buf_get_name(buf) == edit.file_path then
        vim.api.nvim_buf_call(buf, function()
          vim.cmd("checktime")
        end)
        break
      end
    end
  else
    vim.notify("Failed to apply: " .. (err or "unknown error"), vim.log.levels.ERROR)
  end

  refresh_list()
end

---Reject the current file edit
---@param index? number Optional specific index
function M.reject(index)
  index = index or M.state.current_index
  local edit = M.state.file_edits[index]

  if not edit then
    return
  end

  edit.status = "rejected"
  vim.notify("Rejected: " .. vim.fn.fnamemodify(edit.file_path, ":~:."), vim.log.levels.INFO)
  refresh_list()
end

---Apply all pending edits
function M.apply_all()
  for i, edit in ipairs(M.state.file_edits) do
    if edit.status == "pending" then
      M.apply(i)
    end
  end
end

---Reject all pending edits
function M.reject_all()
  for i, edit in ipairs(M.state.file_edits) do
    if edit.status == "pending" then
      M.reject(i)
    end
  end
end

---Navigate to next file
function M.next_file()
  if M.state.current_index < #M.state.file_edits then
    M.state.current_index = M.state.current_index + 1
    refresh_list()
    show_diff()
  end
end

---Navigate to previous file
function M.prev_file()
  if M.state.current_index > 1 then
    M.state.current_index = M.state.current_index - 1
    refresh_list()
    show_diff()
  end
end

---Setup keymaps for the review window
---@param buf number
local function setup_keymaps(buf)
  local cfg = config.get()
  local opts = { buffer = buf, noremap = true, silent = true }

  -- Apply/reject
  vim.keymap.set("n", cfg.keymaps.apply, function()
    M.apply()
  end, opts)

  vim.keymap.set("n", cfg.keymaps.reject, function()
    M.reject()
  end, opts)

  vim.keymap.set("n", cfg.keymaps.apply_all, function()
    M.apply_all()
  end, opts)

  vim.keymap.set("n", cfg.keymaps.reject_all, function()
    M.reject_all()
  end, opts)

  -- Navigation
  vim.keymap.set("n", "j", function()
    M.next_file()
  end, opts)

  vim.keymap.set("n", "k", function()
    M.prev_file()
  end, opts)

  vim.keymap.set("n", "<CR>", function()
    show_diff()
  end, opts)

  -- Close
  vim.keymap.set("n", "q", function()
    M.close()
  end, opts)

  vim.keymap.set("n", "<Esc>", function()
    M.close()
  end, opts)
end

---Open the review UI with file edits
---@param file_edits CurvimFileEdit[]
function M.open(file_edits)
  if #file_edits == 0 then
    vim.notify("No file changes to review", vim.log.levels.INFO)
    return
  end

  setup_highlights()

  -- Store edits
  M.state.file_edits = file_edits
  M.state.current_index = 1

  -- Create list buffer
  M.state.list_buf = create_list_buffer()
  setup_keymaps(M.state.list_buf)

  -- Open list window on the right
  vim.cmd("botright vnew")
  M.state.list_win = vim.api.nvim_get_current_win()
  vim.api.nvim_win_set_buf(M.state.list_win, M.state.list_buf)
  vim.api.nvim_win_set_width(M.state.list_win, 50)

  vim.wo[M.state.list_win].number = false
  vim.wo[M.state.list_win].relativenumber = false
  vim.wo[M.state.list_win].signcolumn = "no"
  vim.wo[M.state.list_win].wrap = true
  vim.wo[M.state.list_win].cursorline = true
  vim.wo[M.state.list_win].winfixwidth = true

  refresh_list()
  show_diff()

  vim.notify(string.format("Reviewing %d file(s). Use a/x to apply/reject.", #file_edits), vim.log.levels.INFO)
end

---Close the review UI
function M.close()
  -- Turn off diff mode
  if M.state.original_win and vim.api.nvim_win_is_valid(M.state.original_win) then
    vim.api.nvim_win_call(M.state.original_win, function()
      vim.cmd("diffoff")
    end)
    vim.api.nvim_win_close(M.state.original_win, true)
  end

  if M.state.modified_win and vim.api.nvim_win_is_valid(M.state.modified_win) then
    vim.api.nvim_win_call(M.state.modified_win, function()
      vim.cmd("diffoff")
    end)
    vim.api.nvim_win_close(M.state.modified_win, true)
  end

  if M.state.list_win and vim.api.nvim_win_is_valid(M.state.list_win) then
    vim.api.nvim_win_close(M.state.list_win, true)
  end

  M.state = {
    file_edits = {},
    current_index = 1,
    original_win = nil,
    modified_win = nil,
    list_buf = nil,
    list_win = nil,
  }
end

---Check if review UI is open
---@return boolean
function M.is_open()
  return M.state.list_win ~= nil and vim.api.nvim_win_is_valid(M.state.list_win)
end

---Get pending edits count
---@return number
function M.pending_count()
  local count = 0
  for _, edit in ipairs(M.state.file_edits) do
    if edit.status == "pending" then
      count = count + 1
    end
  end
  return count
end

return M
