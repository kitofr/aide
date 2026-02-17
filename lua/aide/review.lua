---Review UI for Aide
---Handles diff display, file-by-file review, and apply/reject actions

local config = require("aide.config")

local M = {}

---@class ReviewState
---@field file_edits AideFileEdit[]
---@field current_index number
---@field original_win? number
---@field modified_win? number
---@field list_buf? number
---@field list_win? number
---@field tab_page? number
---@field original_tab? number

---@type ReviewState
M.state = {
  file_edits = {},
  current_index = 1,
  original_win = nil,
  modified_win = nil,
  list_buf = nil,
  list_win = nil,
  tab_page = nil,
  original_tab = nil,
}

---Setup highlights for review UI (uses semantic groups for colorscheme compatibility)
local function setup_highlights()
  local function hl(name, opts)
    if vim.fn.hlexists(name) == 0 or vim.tbl_isempty(vim.api.nvim_get_hl(0, { name = name })) then
      vim.api.nvim_set_hl(0, name, opts)
    end
  end

  hl("AideReviewPending", { link = "DiagnosticWarn" })
  hl("AideReviewApplied", { link = "DiagnosticOk" })
  hl("AideReviewRejected", { link = "DiagnosticError" })
  hl("AideReviewFile", { link = "Directory" })
  hl("AideReviewHeader", { link = "Title" })
  hl("AideReviewHelp", { link = "Comment" })
end

---Create the file list buffer
---@return number
local function create_list_buffer()
  local buf = vim.api.nvim_create_buf(false, true)

  vim.bo[buf].buftype = "nofile"
  vim.bo[buf].bufhidden = "wipe"
  vim.bo[buf].swapfile = false
  vim.bo[buf].filetype = "aide_review"

  vim.api.nvim_buf_set_name(buf, "aide://review")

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

  local pending = 0
  local applied = 0
  local rejected = 0

  for _, edit in ipairs(M.state.file_edits) do
    if edit.status == "pending" then
      pending = pending + 1
    elseif edit.status == "applied" then
      applied = applied + 1
    else
      rejected = rejected + 1
    end
  end

  local lines = {
    " Review Changes",
    "",
    " Actions:",
    "   a  Apply current   A  Apply all",
    "   x  Reject current  X  Reject all",
    "",
    " Navigate:",
    "   j/k  ]f/[f  Next/prev file",
    "   h/l        Focus left/right diff",
    "   Tab        Cycle windows",
    "   q          Close review",
    "",
    string.format(" %d pending | %d applied | %d rejected", pending, applied, rejected),
    "",
    string.format(" Files (%d):", #M.state.file_edits),
  }

  for i, edit in ipairs(M.state.file_edits) do
    local icon = get_status_icon(edit.status)
    local marker = i == M.state.current_index and " ▶ " or "   "
    local short_path = vim.fn.fnamemodify(edit.file_path, ":~:.")

    table.insert(lines, marker .. icon .. " " .. short_path)
  end

  vim.api.nvim_buf_set_lines(M.state.list_buf, 0, -1, false, lines)
  vim.bo[M.state.list_buf].modifiable = false

  -- Apply highlights
  local ns = vim.api.nvim_create_namespace("aide_review")
  vim.api.nvim_buf_clear_namespace(M.state.list_buf, ns, 0, -1)

  local cfg = config.get()
  for i, line in ipairs(lines) do
    if line:match("Review Changes") then
      vim.api.nvim_buf_add_highlight(M.state.list_buf, ns, "AideReviewHeader", i - 1, 0, -1)
    elseif line:match("Actions:") or line:match("Navigate:") or line:match("Files %(%d") then
      vim.api.nvim_buf_add_highlight(M.state.list_buf, ns, "Title", i - 1, 0, -1)
    elseif line:match("pending") and line:match("applied") then
      vim.api.nvim_buf_add_highlight(M.state.list_buf, ns, "AideReviewHelp", i - 1, 0, -1)
    elseif line:match("^%s+[axAXjklhqT]") then
      -- Keymap help line
      vim.api.nvim_buf_add_highlight(M.state.list_buf, ns, "Comment", i - 1, 0, -1)
    elseif line:match(cfg.ui.icons.success) then
      vim.api.nvim_buf_add_highlight(M.state.list_buf, ns, "AideReviewApplied", i - 1, 0, -1)
    elseif line:match(cfg.ui.icons.error) then
      vim.api.nvim_buf_add_highlight(M.state.list_buf, ns, "AideReviewRejected", i - 1, 0, -1)
    elseif line:match(cfg.ui.icons.pending) then
      vim.api.nvim_buf_add_highlight(M.state.list_buf, ns, "AideReviewPending", i - 1, 0, -1)
    end
  end

  -- Position cursor on current item (header is 16 lines: title + actions + navigate + status + files header)
  if M.state.list_win and vim.api.nvim_win_is_valid(M.state.list_win) then
    local header_lines = 16 -- Lines before file list starts
    local target_line = header_lines + M.state.current_index
    local total_lines = vim.api.nvim_buf_line_count(M.state.list_buf)
    if target_line <= total_lines then
      pcall(vim.api.nvim_win_set_cursor, M.state.list_win, { target_line, 0 })
    end
  end
end

---Setup keymaps for diff buffers (navigation shortcuts)
---@param buf number
local function setup_diff_keymaps(buf)
  local cfg = config.get()
  local opts = { buffer = buf, noremap = true, silent = true }

  -- Apply/reject current file from anywhere
  vim.keymap.set("n", cfg.keymaps.apply, function()
    M.apply()
  end, opts)

  vim.keymap.set("n", cfg.keymaps.reject, function()
    M.reject()
  end, opts)

  -- File navigation
  vim.keymap.set("n", "]f", function()
    M.next_file()
  end, opts)

  vim.keymap.set("n", "[f", function()
    M.prev_file()
  end, opts)

  -- Window navigation
  vim.keymap.set("n", "<Tab>", function()
    M.cycle_windows()
  end, opts)

  vim.keymap.set("n", "<S-Tab>", function()
    M.cycle_windows_back()
  end, opts)

  -- Quick close
  vim.keymap.set("n", "q", function()
    M.close()
  end, opts)

  -- Go back to list
  vim.keymap.set("n", "<Esc>", function()
    M.focus_list()
  end, opts)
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

  vim.api.nvim_buf_set_name(buf, string.format("aide://%s/%s", suffix, file_path))

  local lines = vim.split(content, "\n", { plain = true })
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, lines)

  vim.bo[buf].modifiable = false

  -- Setup navigation keymaps
  setup_diff_keymaps(buf)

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

  -- Store which window had focus
  local focus_win = M.state.list_win

  -- Close existing diff windows (but not list)
  if M.state.original_win and vim.api.nvim_win_is_valid(M.state.original_win) then
    pcall(vim.api.nvim_win_call, M.state.original_win, function()
      vim.cmd("diffoff")
    end)
    vim.api.nvim_win_close(M.state.original_win, true)
    M.state.original_win = nil
  end
  if M.state.modified_win and vim.api.nvim_win_is_valid(M.state.modified_win) then
    pcall(vim.api.nvim_win_call, M.state.modified_win, function()
      vim.cmd("diffoff")
    end)
    vim.api.nvim_win_close(M.state.modified_win, true)
    M.state.modified_win = nil
  end

  -- Create buffers for original and modified
  local original_buf = create_temp_buffer(edit.original, edit.file_path, "original")
  local modified_buf = create_temp_buffer(edit.modified, edit.file_path, "modified")

  -- Calculate dimensions
  local list_width = 35
  local available_width = vim.o.columns - list_width - 3 -- -3 for separators
  local diff_width = math.floor(available_width / 2)

  -- Focus list window first to create splits relative to it
  if M.state.list_win and vim.api.nvim_win_is_valid(M.state.list_win) then
    vim.api.nvim_set_current_win(M.state.list_win)
  end

  -- Create original window (left of list, which is on the right)
  vim.cmd("leftabove vnew")
  M.state.original_win = vim.api.nvim_get_current_win()
  vim.api.nvim_win_set_buf(M.state.original_win, original_buf)
  vim.api.nvim_win_set_width(M.state.original_win, diff_width)
  vim.wo[M.state.original_win].number = true
  vim.wo[M.state.original_win].signcolumn = "no"
  vim.wo[M.state.original_win].foldcolumn = "0"
  vim.wo[M.state.original_win].wrap = false

  -- Create modified window (between original and list)
  vim.cmd("belowright vnew")
  M.state.modified_win = vim.api.nvim_get_current_win()
  vim.api.nvim_win_set_buf(M.state.modified_win, modified_buf)
  vim.api.nvim_win_set_width(M.state.modified_win, diff_width)
  vim.wo[M.state.modified_win].number = true
  vim.wo[M.state.modified_win].signcolumn = "no"
  vim.wo[M.state.modified_win].foldcolumn = "0"
  vim.wo[M.state.modified_win].wrap = false

  -- Set winbar for context
  local short_path = vim.fn.fnamemodify(edit.file_path, ":~:.")
  vim.wo[M.state.original_win].winbar = " 📄 Original: " .. short_path
  vim.wo[M.state.modified_win].winbar = " ✏️ Modified: " .. short_path

  -- Enable diff mode
  vim.api.nvim_win_call(M.state.original_win, function()
    vim.cmd("diffthis")
  end)
  vim.api.nvim_win_call(M.state.modified_win, function()
    vim.cmd("diffthis")
  end)

  -- Resize list window to consistent width
  if M.state.list_win and vim.api.nvim_win_is_valid(M.state.list_win) then
    vim.api.nvim_win_set_width(M.state.list_win, list_width)
  end

  -- Return focus to list window
  if focus_win and vim.api.nvim_win_is_valid(focus_win) then
    vim.api.nvim_set_current_win(focus_win)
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
  local undo = require("aide.undo")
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

---Cycle forward through review windows (list -> original -> modified -> list)
function M.cycle_windows()
  local wins = {}
  if M.state.list_win and vim.api.nvim_win_is_valid(M.state.list_win) then
    table.insert(wins, M.state.list_win)
  end
  if M.state.original_win and vim.api.nvim_win_is_valid(M.state.original_win) then
    table.insert(wins, M.state.original_win)
  end
  if M.state.modified_win and vim.api.nvim_win_is_valid(M.state.modified_win) then
    table.insert(wins, M.state.modified_win)
  end

  if #wins == 0 then
    return
  end

  local current_win = vim.api.nvim_get_current_win()
  for i, win in ipairs(wins) do
    if win == current_win then
      local next_win = wins[(i % #wins) + 1]
      vim.api.nvim_set_current_win(next_win)
      return
    end
  end

  -- If current win isn't one of ours, go to list
  vim.api.nvim_set_current_win(wins[1])
end

---Cycle backward through review windows
function M.cycle_windows_back()
  local wins = {}
  if M.state.list_win and vim.api.nvim_win_is_valid(M.state.list_win) then
    table.insert(wins, M.state.list_win)
  end
  if M.state.original_win and vim.api.nvim_win_is_valid(M.state.original_win) then
    table.insert(wins, M.state.original_win)
  end
  if M.state.modified_win and vim.api.nvim_win_is_valid(M.state.modified_win) then
    table.insert(wins, M.state.modified_win)
  end

  if #wins == 0 then
    return
  end

  local current_win = vim.api.nvim_get_current_win()
  for i, win in ipairs(wins) do
    if win == current_win then
      local prev_win = wins[((i - 2) % #wins) + 1]
      vim.api.nvim_set_current_win(prev_win)
      return
    end
  end

  vim.api.nvim_set_current_win(wins[1])
end

---Focus the file list window
function M.focus_list()
  if M.state.list_win and vim.api.nvim_win_is_valid(M.state.list_win) then
    vim.api.nvim_set_current_win(M.state.list_win)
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
---@param file_edits AideFileEdit[]
function M.open(file_edits)
  if #file_edits == 0 then
    vim.notify("No file changes to review", vim.log.levels.INFO)
    return
  end

  -- Close any existing review first
  if M.is_open() then
    M.close()
  end

  setup_highlights()

  -- Store edits
  M.state.file_edits = file_edits
  M.state.current_index = 1
  M.state.original_tab = vim.api.nvim_get_current_tabpage()

  -- Create a new tab for the review
  vim.cmd("tabnew")
  M.state.tab_page = vim.api.nvim_get_current_tabpage()

  -- Create list buffer
  M.state.list_buf = create_list_buffer()
  setup_keymaps(M.state.list_buf)

  -- The tabnew creates a window, use it for the list (on the right side)
  M.state.list_win = vim.api.nvim_get_current_win()
  vim.api.nvim_win_set_buf(M.state.list_win, M.state.list_buf)

  -- Configure list window
  vim.wo[M.state.list_win].number = false
  vim.wo[M.state.list_win].relativenumber = false
  vim.wo[M.state.list_win].signcolumn = "no"
  vim.wo[M.state.list_win].wrap = true
  vim.wo[M.state.list_win].cursorline = true
  vim.wo[M.state.list_win].winfixwidth = true
  vim.wo[M.state.list_win].winbar = " 📋 Review Queue"

  -- Move list window to the right
  vim.cmd("wincmd L")
  vim.api.nvim_win_set_width(M.state.list_win, 35)

  refresh_list()
  show_diff()

  -- Focus list window
  if M.state.list_win and vim.api.nvim_win_is_valid(M.state.list_win) then
    vim.api.nvim_set_current_win(M.state.list_win)
  end

  vim.notify(
    string.format("Reviewing %d file(s). Use a/x to apply/reject, q to close.", #file_edits),
    vim.log.levels.INFO
  )
end

---Close the review UI
function M.close()
  -- Turn off diff mode
  if M.state.original_win and vim.api.nvim_win_is_valid(M.state.original_win) then
    pcall(vim.api.nvim_win_call, M.state.original_win, function()
      vim.cmd("diffoff")
    end)
  end

  if M.state.modified_win and vim.api.nvim_win_is_valid(M.state.modified_win) then
    pcall(vim.api.nvim_win_call, M.state.modified_win, function()
      vim.cmd("diffoff")
    end)
  end

  -- Check if we have pending changes
  local pending = M.pending_count()
  if pending > 0 then
    local choice = vim.fn.confirm(
      string.format("You have %d pending change(s). Close anyway?", pending),
      "&Yes\n&No",
      2
    )
    if choice ~= 1 then
      return
    end
  end

  -- Return to original tab if it still exists
  local original_tab = M.state.original_tab
  local review_tab = M.state.tab_page

  -- Close the review tab
  if review_tab and vim.api.nvim_tabpage_is_valid(review_tab) then
    -- Switch to original tab first
    if original_tab and vim.api.nvim_tabpage_is_valid(original_tab) then
      vim.api.nvim_set_current_tabpage(original_tab)
    end
    -- Close review tab
    local tab_nr = vim.api.nvim_tabpage_get_number(review_tab)
    pcall(vim.cmd, "tabclose " .. tab_nr)
  end

  M.state = {
    file_edits = {},
    current_index = 1,
    original_win = nil,
    modified_win = nil,
    list_buf = nil,
    list_win = nil,
    tab_page = nil,
    original_tab = nil,
  }
end

---Check if review UI is open
---@return boolean
function M.is_open()
  return M.state.tab_page ~= nil and vim.api.nvim_tabpage_is_valid(M.state.tab_page)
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

---Open review for uncommitted git changes
function M.review_git_changes()
  local context = require("aide.context")
  local root = context.get_project_root()

  -- Get list of modified files from git
  local result =
    vim.fn.systemlist("git -C " .. vim.fn.shellescape(root) .. " diff --name-only 2>/dev/null")

  if vim.v.shell_error ~= 0 or #result == 0 then
    -- Try staged files too
    result = vim.fn.systemlist(
      "git -C " .. vim.fn.shellescape(root) .. " diff --cached --name-only 2>/dev/null"
    )
  end

  if vim.v.shell_error ~= 0 then
    vim.notify("Aide: Not a git repository", vim.log.levels.WARN)
    return
  end

  if #result == 0 then
    vim.notify("Aide: No uncommitted changes", vim.log.levels.INFO)
    return
  end

  -- Build file edits from git diff
  local file_edits = {}

  for _, file in ipairs(result) do
    if file ~= "" then
      local file_path = root .. "/" .. file

      -- Get original content (from HEAD)
      local original = vim.fn.system(
        "git -C "
          .. vim.fn.shellescape(root)
          .. " show HEAD:"
          .. vim.fn.shellescape(file)
          .. " 2>/dev/null"
      )
      if vim.v.shell_error ~= 0 then
        original = "" -- New file
      end

      -- Get current content
      local modified = ""
      local f = io.open(file_path, "r")
      if f then
        modified = f:read("*a")
        f:close()
      end

      if original ~= modified then
        table.insert(file_edits, {
          file_path = file_path,
          original = original,
          modified = modified,
          status = "pending",
        })
      end
    end
  end

  if #file_edits == 0 then
    vim.notify("Aide: No changes to review", vim.log.levels.INFO)
    return
  end

  M.open(file_edits)
end

---Show a quick git diff in a floating window
function M.quick_diff()
  local context = require("aide.context")
  local root = context.get_project_root()

  -- Get full diff
  local diff =
    vim.fn.system("git -C " .. vim.fn.shellescape(root) .. " diff --color=never 2>/dev/null")

  if vim.v.shell_error ~= 0 then
    vim.notify("Aide: Not a git repository", vim.log.levels.WARN)
    return
  end

  if diff == "" then
    diff = vim.fn.system(
      "git -C " .. vim.fn.shellescape(root) .. " diff --cached --color=never 2>/dev/null"
    )
  end

  if diff == "" then
    vim.notify("Aide: No changes to show", vim.log.levels.INFO)
    return
  end

  -- Create buffer with diff
  local buf = vim.api.nvim_create_buf(false, true)
  local lines = vim.split(diff, "\n", { plain = true })
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, lines)
  vim.bo[buf].filetype = "diff"
  vim.bo[buf].modifiable = false
  vim.bo[buf].bufhidden = "wipe"

  -- Calculate window size
  local width = math.floor(vim.o.columns * 0.8)
  local height = math.floor(vim.o.lines * 0.8)
  local row = math.floor((vim.o.lines - height) / 2)
  local col = math.floor((vim.o.columns - width) / 2)

  -- Open floating window
  local win = vim.api.nvim_open_win(buf, true, {
    relative = "editor",
    width = width,
    height = height,
    row = row,
    col = col,
    style = "minimal",
    border = "rounded",
    title = " Git Diff ",
    title_pos = "center",
  })

  -- Keymaps
  vim.keymap.set("n", "q", function()
    vim.api.nvim_win_close(win, true)
  end, { buffer = buf })

  vim.keymap.set("n", "<Esc>", function()
    vim.api.nvim_win_close(win, true)
  end, { buffer = buf })

  vim.keymap.set("n", "r", function()
    vim.api.nvim_win_close(win, true)
    M.review_git_changes()
  end, { buffer = buf, desc = "Open full review" })

  vim.notify("Press 'q' to close, 'r' for full review", vim.log.levels.INFO)
end

return M
