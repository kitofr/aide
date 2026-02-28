---Inline conflict-marker diff for small agent edits
---
---When the agent produces ≤ N file edits (configurable via `ui.inline_diff_threshold`),
---Aide can insert git-merge-style conflict markers directly into the buffer instead
---of opening the full review UI. The user resolves each hunk with:
---
---  `co`  — keep ours   (reject AI change)
---  `ct`  — keep theirs (accept AI change)
---  `cb`  — keep both   (append both versions)
---  `]c`  — next conflict
---  `[c`  — prev conflict
---  `dX`  — dismiss all (close inline mode, hand off to review UI)
---
---@module aide.diff

local M = {}

-- ---------------------------------------------------------------------------
-- Marker constants
-- ---------------------------------------------------------------------------

local OURS_START = "<<<<<<< HEAD (current)"
local SEP = "======= (Aide suggestion below)"
local THEIRS_END = ">>>>>>> aide"

-- ---------------------------------------------------------------------------
-- State
-- ---------------------------------------------------------------------------

---@class AideInlineDiffState
---@field buf number          Buffer being edited
---@field file_path string    Absolute path
---@field original string     Content before AI change
---@field modified string     Content proposed by AI
---@field ns number           Highlight namespace
---@field augroup number      Autocmd group for keymaps/cleanup

---@type table<number, AideInlineDiffState>  keyed by buf
M._active = {}

-- ---------------------------------------------------------------------------
-- Helpers
-- ---------------------------------------------------------------------------

---Split a string into lines (keeps empty trailing line if text ends with \n)
---@param text string
---@return string[]
local function split_lines(text)
  local lines = {}
  for line in (text .. "\n"):gmatch("([^\n]*)\n") do
    table.insert(lines, line)
  end
  -- trim a single spurious trailing empty entry added by the pattern
  if lines[#lines] == "" and text:sub(-1) ~= "\n" then
    table.remove(lines)
  end
  return lines
end

---Apply highlight groups to conflict marker lines in the buffer
---@param buf number
---@param ns number
local function highlight_markers(buf, ns)
  vim.api.nvim_buf_clear_namespace(buf, ns, 0, -1)
  local lines = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
  for i, line in ipairs(lines) do
    local lnum = i - 1
    if line:find("^<<<<<<< HEAD") then
      vim.api.nvim_buf_add_highlight(buf, ns, "DiffAdd", lnum, 0, -1)
    elseif line:find("^======= %(Aide") then
      vim.api.nvim_buf_add_highlight(buf, ns, "DiffText", lnum, 0, -1)
    elseif line:find("^>>>>>>> aide") then
      vim.api.nvim_buf_add_highlight(buf, ns, "DiffDelete", lnum, 0, -1)
    end
  end
end

---Find the next/prev conflict block from a cursor position
---Returns {ours_start, sep, theirs_end} as 0-based line numbers, or nil
---@param buf number
---@param from_line number 0-based cursor line
---@param direction "next"|"prev"
---@return number?, number?, number?
local function find_conflict(buf, from_line, direction)
  local lines = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
  local total = #lines

  local function scan(start, step, stop)
    local i = start
    while i ~= stop do
      if lines[i + 1] and lines[i + 1]:find("^<<<<<<< HEAD") then
        -- find separator and end
        for j = i + 1, total - 1 do
          if lines[j + 1] and lines[j + 1]:find("^======= %(Aide") then
            for k = j + 1, total - 1 do
              if lines[k + 1] and lines[k + 1]:find("^>>>>>>> aide") then
                return i, j, k
              end
            end
          end
        end
      end
      i = i + step
    end
    return nil, nil, nil
  end

  if direction == "next" then
    return scan(from_line + 1, 1, total)
  else
    return scan(from_line - 1, -1, -1)
  end
end

-- ---------------------------------------------------------------------------
-- Resolution actions
-- ---------------------------------------------------------------------------

---Replace a conflict block with the chosen content
---@param buf number
---@param ours_line number 0-based start of <<<
---@param sep_line number 0-based ===
---@param theirs_line number 0-based end >>>
---@param choice "ours"|"theirs"|"both"
local function resolve_conflict(buf, ours_line, sep_line, theirs_line, choice)
  local lines = vim.api.nvim_buf_get_lines(buf, 0, -1, false)

  local ours_lines = {}
  for i = ours_line + 1, sep_line - 1 do
    table.insert(ours_lines, lines[i + 1])
  end

  local theirs_lines = {}
  for i = sep_line + 1, theirs_line - 1 do
    table.insert(theirs_lines, lines[i + 1])
  end

  local replacement
  if choice == "ours" then
    replacement = ours_lines
  elseif choice == "theirs" then
    replacement = theirs_lines
  else -- both
    replacement = vim.list_extend(vim.list_extend({}, ours_lines), theirs_lines)
  end

  vim.api.nvim_buf_set_lines(buf, ours_line, theirs_line + 1, false, replacement)

  local state = M._active[buf]
  if state then
    highlight_markers(buf, state.ns)
  end
end

---@param buf number
---@param choice "ours"|"theirs"|"both"
local function resolve_at_cursor(buf, choice)
  local cursor = vim.api.nvim_win_get_cursor(0)
  local line = cursor[1] - 1 -- 0-based

  -- Find which block the cursor is in (or just below the <<< line)
  local lines = vim.api.nvim_buf_get_lines(buf, 0, -1, false)

  -- Walk backward to find the <<< line
  local ours_line
  for i = line, 0, -1 do
    if lines[i + 1] and lines[i + 1]:find("^<<<<<<< HEAD") then
      ours_line = i
      break
    end
    if lines[i + 1] and lines[i + 1]:find("^>>>>>>> aide") then
      break -- cursor is past a block, use forward search
    end
  end

  if not ours_line then
    -- Try forward
    local nl, sl, tl = find_conflict(buf, line - 1, "next")
    if nl then
      ours_line = nl
      resolve_conflict(buf, nl, sl, tl, choice)
      return
    end
    vim.notify("Aide: no conflict block at cursor", vim.log.levels.WARN)
    return
  end

  -- Find sep and end from ours_line
  local sep_line, theirs_line
  for i = ours_line + 1, #lines - 1 do
    if lines[i + 1]:find("^======= %(Aide") then
      sep_line = i
    elseif lines[i + 1]:find("^>>>>>>> aide") and sep_line then
      theirs_line = i
      break
    end
  end

  if sep_line and theirs_line then
    resolve_conflict(buf, ours_line, sep_line, theirs_line, choice)
  end
end

-- ---------------------------------------------------------------------------
-- Keymap setup / teardown
-- ---------------------------------------------------------------------------

local function setup_keymaps(buf, augroup)
  local opts = { buffer = buf, silent = true, nowait = true }

  vim.keymap.set("n", "co", function()
    resolve_at_cursor(buf, "ours")
  end, vim.tbl_extend("force", opts, { desc = "Aide: keep ours (reject change)" }))

  vim.keymap.set("n", "ct", function()
    resolve_at_cursor(buf, "theirs")
  end, vim.tbl_extend("force", opts, { desc = "Aide: keep theirs (accept change)" }))

  vim.keymap.set("n", "cb", function()
    resolve_at_cursor(buf, "both")
  end, vim.tbl_extend("force", opts, { desc = "Aide: keep both versions" }))

  vim.keymap.set("n", "]c", function()
    local cursor = vim.api.nvim_win_get_cursor(0)
    local nl, _, _ = find_conflict(buf, cursor[1] - 1, "next")
    if nl then
      vim.api.nvim_win_set_cursor(0, { nl + 1, 0 })
    else
      vim.notify("Aide: no more conflicts below", vim.log.levels.INFO)
    end
  end, vim.tbl_extend("force", opts, { desc = "Aide: next conflict" }))

  vim.keymap.set("n", "[c", function()
    local cursor = vim.api.nvim_win_get_cursor(0)
    local nl, _, _ = find_conflict(buf, cursor[1] - 1, "prev")
    if nl then
      vim.api.nvim_win_set_cursor(0, { nl + 1, 0 })
    else
      vim.notify("Aide: no more conflicts above", vim.log.levels.INFO)
    end
  end, vim.tbl_extend("force", opts, { desc = "Aide: prev conflict" }))

  vim.keymap.set("n", "dX", function()
    M.dismiss(buf)
  end, vim.tbl_extend("force", opts, { desc = "Aide: dismiss inline diff, open review UI" }))
end

local function teardown_keymaps(buf)
  for _, lhs in ipairs({ "co", "ct", "cb", "]c", "[c", "dX" }) do
    pcall(vim.keymap.del, "n", lhs, { buffer = buf })
  end
end

-- ---------------------------------------------------------------------------
-- Public API
-- ---------------------------------------------------------------------------

---Check whether inline diff is active for a buffer
---@param buf number
---@return boolean
function M.is_active(buf)
  return M._active[buf] ~= nil
end

---Check whether a set of edits qualifies for inline diff mode
---@param file_edits AideFileEdit[]
---@return boolean
function M.should_use_inline(file_edits)
  local cfg = require("aide.config").get()
  local threshold = (cfg.ui and cfg.ui.inline_diff_threshold) or 1
  return #file_edits <= threshold
end

---Apply conflict markers for one file edit into the live buffer.
---Opens the file if it is not already loaded.
---@param edit AideFileEdit
---@return boolean success
function M.apply(edit)
  -- Load / find the buffer
  local buf = vim.fn.bufadd(edit.file_path)
  vim.fn.bufload(buf)

  local original_lines = split_lines(edit.original)
  local modified_lines = split_lines(edit.modified)

  -- Build merged content with conflict markers
  local merged = {}
  table.insert(merged, OURS_START)
  for _, l in ipairs(original_lines) do
    table.insert(merged, l)
  end
  table.insert(merged, SEP)
  for _, l in ipairs(modified_lines) do
    table.insert(merged, l)
  end
  table.insert(merged, THEIRS_END)

  vim.api.nvim_buf_set_lines(buf, 0, -1, false, merged)

  local ns = vim.api.nvim_create_namespace("aide_inline_diff_" .. buf)
  local augroup = vim.api.nvim_create_augroup("AideInlineDiff_" .. buf, { clear = true })

  M._active[buf] = {
    buf = buf,
    file_path = edit.file_path,
    original = edit.original,
    modified = edit.modified,
    ns = ns,
    augroup = augroup,
  }

  highlight_markers(buf, ns)
  setup_keymaps(buf, augroup)

  -- Jump to the file in the current window
  vim.api.nvim_set_current_buf(buf)
  vim.api.nvim_win_set_cursor(0, { 1, 0 })

  -- Show a compact hint in the cmdline
  vim.notify(
    "Aide inline diff: co=keep ours  ct=accept  cb=both  ]c/[c=navigate  dX=review UI",
    vim.log.levels.INFO
  )

  return true
end

---Apply inline diffs for all edits (one per file, opened in splits)
---@param file_edits AideFileEdit[]
function M.apply_all(file_edits)
  for i, edit in ipairs(file_edits) do
    if i == 1 then
      M.apply(edit)
    else
      vim.cmd("vsplit")
      M.apply(edit)
    end
  end
end

---Dismiss inline diff for a buffer — restore original and hand off to review UI
---@param buf number
function M.dismiss(buf)
  local state = M._active[buf]
  if not state then
    return
  end

  -- Restore original content
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, split_lines(state.original))
  vim.api.nvim_buf_clear_namespace(buf, state.ns, 0, -1)

  teardown_keymaps(buf)
  pcall(vim.api.nvim_del_augroup_by_id, state.augroup)
  M._active[buf] = nil

  -- Re-open the review UI for this file
  local review = require("aide.review")
  review.open({
    {
      file_path = state.file_path,
      original = state.original,
      modified = state.modified,
      diff = "",
      status = "pending",
    },
  })
end

---Dismiss all active inline diffs
function M.dismiss_all()
  for buf, _ in pairs(M._active) do
    M.dismiss(buf)
  end
end

return M
