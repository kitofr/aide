---@mentions system for Aide
---Expands @diagnostics, @buffers, @quickfix, @git, @selection into prompt context

local M = {}

---@class AideMention
---@field name string Mention name (without @)
---@field description string Short description for completion menu
---@field expand fun(context?: AideContext): string? Expands to prompt context text

---@type table<string, AideMention>
M.mentions = {}

---Register a mention type
---@param name string
---@param mention AideMention
function M.register(name, mention)
  M.mentions[name] = mention
end

-- ──────────────────────────────────────────────
-- Built-in mentions
-- ──────────────────────────────────────────────

M.register("diagnostics", {
  name = "diagnostics",
  description = "LSP diagnostics for current buffer",
  ---@param context? AideContext
  ---@return string?
  expand = function(context)
    local buf = 0
    if context and context.file_path then
      local nr = vim.fn.bufnr(context.file_path)
      if nr ~= -1 then
        buf = nr
      end
    end

    local diagnostics = vim.diagnostic.get(buf)
    if #diagnostics == 0 then
      return nil
    end

    local severity_labels = { "ERROR", "WARN", "INFO", "HINT" }
    local lines = { "Diagnostics (" .. #diagnostics .. "):" }
    local limit = math.min(#diagnostics, 30)

    for i = 1, limit do
      local d = diagnostics[i]
      local sev = severity_labels[d.severity] or "?"
      local source = d.source and (" [" .. d.source .. "]") or ""
      table.insert(lines, string.format("  Line %d [%s]%s: %s", d.lnum + 1, sev, source, d.message))
    end

    if #diagnostics > limit then
      table.insert(lines, string.format("  ... and %d more", #diagnostics - limit))
    end

    return table.concat(lines, "\n")
  end,
})

M.register("buffers", {
  name = "buffers",
  description = "Open buffer paths and first lines",
  ---@return string?
  expand = function()
    local bufs = vim.api.nvim_list_bufs()
    local entries = {}

    for _, bufnr in ipairs(bufs) do
      if vim.api.nvim_buf_is_loaded(bufnr) and vim.bo[bufnr].buflisted then
        local name = vim.api.nvim_buf_get_name(bufnr)
        if name and name ~= "" and not name:match("aide://") then
          local rel = vim.fn.fnamemodify(name, ":~:.")
          local line_count = vim.api.nvim_buf_line_count(bufnr)
          local ft = vim.bo[bufnr].filetype or ""
          local modified = vim.bo[bufnr].modified and " (modified)" or ""
          table.insert(
            entries,
            string.format("  %s  [%s, %d lines%s]", rel, ft, line_count, modified)
          )
        end
      end
    end

    if #entries == 0 then
      return nil
    end

    table.insert(entries, 1, "Open buffers (" .. #entries .. "):")
    return table.concat(entries, "\n")
  end,
})

M.register("quickfix", {
  name = "quickfix",
  description = "Current quickfix list",
  ---@return string?
  expand = function()
    local qflist = vim.fn.getqflist()
    if #qflist == 0 then
      return nil
    end

    local lines = { "Quickfix list (" .. #qflist .. " items):" }
    local limit = math.min(#qflist, 30)

    for i = 1, limit do
      local item = qflist[i]
      local fname = ""
      if item.bufnr and item.bufnr > 0 then
        local name = vim.api.nvim_buf_get_name(item.bufnr)
        fname = vim.fn.fnamemodify(name, ":~:.")
      end
      local type_label = item.type ~= "" and ("[" .. item.type .. "]") or ""
      table.insert(
        lines,
        string.format("  %s:%d %s %s", fname, item.lnum or 0, type_label, item.text or "")
      )
    end

    if #qflist > limit then
      table.insert(lines, string.format("  ... and %d more", #qflist - limit))
    end

    return table.concat(lines, "\n")
  end,
})

M.register("git", {
  name = "git",
  description = "Unstaged git diff",
  ---@param context? AideContext
  ---@return string?
  expand = function(context)
    local cwd = context and context.project_root or vim.fn.getcwd()
    local result = vim.fn.systemlist({ "git", "-C", cwd, "diff" })

    if vim.v.shell_error ~= 0 or #result == 0 then
      -- Try staged diff as fallback
      result = vim.fn.systemlist({ "git", "-C", cwd, "diff", "--staged" })
    end

    if vim.v.shell_error ~= 0 or #result == 0 then
      return nil
    end

    -- Truncate large diffs
    local max_lines = 200
    local truncated = false
    if #result > max_lines then
      result = vim.list_slice(result, 1, max_lines)
      truncated = true
    end

    local text = "Git diff:\n```diff\n" .. table.concat(result, "\n") .. "\n```"
    if truncated then
      text = text .. "\n(truncated — showing first " .. max_lines .. " lines)"
    end

    return text
  end,
})

M.register("selection", {
  name = "selection",
  description = "Current visual selection",
  ---@param context? AideContext
  ---@return string?
  expand = function(context)
    if
      not context
      or not context.selection
      or not context.selection.text
      or context.selection.text == ""
    then
      return nil
    end

    local sel = context.selection
    local file = context.file_path and vim.fn.fnamemodify(context.file_path, ":~:.") or "unknown"
    local lang = context.file_type or ""

    return string.format(
      "Selection from %s (lines %d-%d):\n```%s\n%s\n```",
      file,
      sel.start_line,
      sel.end_line,
      lang,
      sel.text
    )
  end,
})

-- ──────────────────────────────────────────────
-- Expansion and completion
-- ──────────────────────────────────────────────

---Pattern to match @mention_name in prompt text
---Only matches known mention names, not file paths
local MENTION_PREFIX = "@"

---Check if a word is a known mention
---@param word string Word without the @ prefix
---@return boolean
function M.is_mention(word)
  return M.mentions[word:lower()] ~= nil
end

---Expand all @mentions in a prompt, returning the context text and a cleaned prompt
---@param prompt string
---@param context? AideContext
---@return string prompt The prompt with @mentions removed
---@return string[] expanded List of expanded context blocks
function M.expand(prompt, context)
  local expanded = {}
  local cleaned = prompt

  for name, mention in pairs(M.mentions) do
    local pattern = MENTION_PREFIX .. name .. "%f[%W]"
    if cleaned:match(pattern) then
      -- Remove the mention from the prompt
      cleaned = cleaned:gsub(pattern, "")

      -- Expand it
      local text = mention.expand(context)
      if text then
        table.insert(expanded, text)
      end
    end
  end

  -- Clean up extra whitespace left by removed mentions
  cleaned = cleaned:gsub("%s+", " "):gsub("^%s+", ""):gsub("%s+$", "")

  return cleaned, expanded
end

---Get completion candidates for @mentions
---@param prefix string Text after @, e.g. "diag" or ""
---@return table[] Completion items with word, menu, kind fields
function M.complete(prefix)
  local candidates = {}
  prefix = prefix:lower()

  for name, mention in pairs(M.mentions) do
    if prefix == "" or name:sub(1, #prefix) == prefix or name:find(prefix, 1, true) then
      table.insert(candidates, {
        word = "@" .. name,
        menu = mention.description,
        kind = "Ctx",
      })
    end
  end

  table.sort(candidates, function(a, b)
    return a.word < b.word
  end)

  return candidates
end

---List all available mention names
---@return string[]
function M.list()
  local names = {}
  for name, _ in pairs(M.mentions) do
    table.insert(names, name)
  end
  table.sort(names)
  return names
end

return M
