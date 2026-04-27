---Input Buffer and Completion
---Handles input-specific behavior and omnifunc completion
---
---Responsibilities:
--- - Omnifunc completion for @file, @mcp:, @mentions, /commands
--- - Completion logic (file references, MCP servers, mentions, commands)
--- - Input buffer setup helpers
---
---Does NOT handle:
--- - Keymaps (see keymaps.lua)
--- - Window creation (see window.lua)
--- - State management (see state.lua)
---
---@module aide.ui.input

local M = {}

---Omnifunc completion for @mcp:, @file, @mentions, and /commands
---This is the main completion function called by vim when <C-x><C-o> is triggered
---@param findstart number 1 to find start of completion, 0 to return matches
---@param base string The text to complete (only used when findstart=0)
---@return number|table Either start position or list of completions
function M.complete(findstart, base)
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
        start = last_at_bracket + 1
      end
    end

    -- Check for @" or #"
    local last_at_quote = line_to_cursor:match('.*()[@#]"')
    if last_at_quote then
      local after_quote = line_to_cursor:sub(last_at_quote)
      if not after_quote:find('"', 2, true) then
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
    if (base:match("^@") or base:match("^#")) and not base:match("^@mcp") then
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
            local rel_path = vim.fn.fnamemodify(name, ":~:.")
            local filename = vim.fn.fnamemodify(name, ":t")

            local matches = prefix == ""
              or (rel_path and rel_path:lower():find(prefix, 1, true))
              or (filename and filename:lower():find(prefix, 1, true))

            if matches and not seen[rel_path] then
              seen[rel_path] = true
              local modified = vim.bo[bufnr].modified and " ●" or ""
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

      -- Second: Files from references module
      local ok, references = pcall(require, "aide.references")
      if ok and references.complete then
        local refs = references.complete(prefix) or {}
        for _, ref in ipairs(refs) do
          local ref_path = ref:gsub("^[@#]", "")
          if not seen[ref_path] then
            local value = ref_path:find(" ", 1, true) and ("[" .. ref_path .. "]") or ref_path
            table.insert(completions, {
              word = ref_prefix .. value,
              menu = "[File]",
              kind = "Ref",
            })
          end
        end
      end

      -- Always offer "Browse files…" picker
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

---Setup input-specific syntax highlighting
---@param buf number Buffer handle
function M.setup_syntax(buf)
  -- Enable wrap for better UX in narrow input windows
  vim.api.nvim_buf_call(buf, function()
    vim.cmd([[
      syntax match AidePromptPrefix /^>/
      syntax match AideFileRef /@[^ ]\+/
      syntax match AideFileRef /#[^ ]\+/
      syntax match AideCommand /\/\w\+/

      highlight link AidePromptPrefix Comment
      highlight link AideFileRef Special
      highlight link AideCommand Keyword
    ]])
  end)
end

return M
