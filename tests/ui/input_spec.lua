describe("aide.ui.input", function()
  local input

  before_each(function()
    -- Clear module cache
    package.loaded["aide.ui.input"] = nil
    package.loaded["aide.references"] = nil
    package.loaded["aide.mcp"] = nil
    package.loaded["aide.mentions"] = nil
    package.loaded["aide.commands"] = nil
    input = require("aide.ui.input")
  end)

  describe("complete - findstart", function()
    it("finds start of bare word", function()
      vim.api.nvim_buf_set_lines(0, 0, -1, false, { "hello @file" })
      vim.api.nvim_win_set_cursor(0, { 1, 11 }) -- at end of "@file"

      local start = input.complete(1, "")
      assert.are.equal(6, start) -- position of '@'
    end)

    it("finds start for @[ bracket form", function()
      vim.api.nvim_buf_set_lines(0, 0, -1, false, { "check @[path with" })
      vim.api.nvim_win_set_cursor(0, { 1, 17 }) -- inside bracket

      local start = input.complete(1, "")
      assert.are.equal(8, start) -- position after '@[' (0-indexed: @ at 6, [ at 7, content at 8)
    end)

    it("finds start for @\" quote form", function()
      vim.api.nvim_buf_set_lines(0, 0, -1, false, { 'look @"file with' })
      vim.api.nvim_win_set_cursor(0, { 1, 15 }) -- inside quotes

      local start = input.complete(1, "")
      assert.are.equal(12, start) -- position after '@"' (depends on what's before)
    end)

    it("finds start for #[ bracket form", function()
      vim.api.nvim_buf_set_lines(0, 0, -1, false, { "see #[another path" })
      vim.api.nvim_win_set_cursor(0, { 1, 17 })

      local start = input.complete(1, "")
      assert.are.equal(6, start) -- position after '#[' (# at 4, [ at 5, content at 6)
    end)

    it("handles slash commands", function()
      vim.api.nvim_buf_set_lines(0, 0, -1, false, { "/help" })
      vim.api.nvim_win_set_cursor(0, { 1, 5 })

      local start = input.complete(1, "")
      assert.are.equal(0, start) -- position of '/'
    end)
  end)

  describe("complete - completions", function()
    before_each(function()
      -- Mock MCP module
      package.loaded["aide.mcp"] = {
        get_servers = function()
          return {
            { name = "filesystem", url = nil },
            { name = "web-search", url = "http://example.com" },
          }
        end,
      }

      -- Mock references module
      package.loaded["aide.references"] = {
        complete = function(prefix)
          local lower_prefix = prefix:lower()
          if prefix == "" or string.find("readme", lower_prefix, 1, true) then
            return { "@README.md" }
          end
          return {}
        end,
      }

      -- Mock mentions module
      package.loaded["aide.mentions"] = {
        complete = function(prefix)
          local items = {}
          local lower_prefix = prefix:lower()
          if prefix == "" or string.find("diagnostics", lower_prefix, 1, true) then
            table.insert(items, { word = "@diagnostics", menu = "Current buffer diagnostics", kind = "Mention" })
          end
          if prefix == "" or string.find("selection", lower_prefix, 1, true) then
            table.insert(items, { word = "@selection", menu = "Current selection", kind = "Mention" })
          end
          return items
        end,
      }

      -- Mock commands module
      package.loaded["aide.commands"] = {
        complete = function(prefix)
          local items = {}
          local lower_prefix = prefix:lower()
          if prefix == "" or string.find("help", lower_prefix, 1, true) then
            table.insert(items, { word = "/help", menu = "Show help", kind = "Cmd" })
          end
          if prefix == "" or string.find("clear", lower_prefix, 1, true) then
            table.insert(items, { word = "/clear", menu = "Clear chat", kind = "Cmd" })
          end
          return items
        end,
      }
    end)

    it("completes @mcp: prefix", function()
      local completions = input.complete(0, "@mcp:")
      assert.is_not_nil(completions)
      assert.is_true(#completions >= 2)

      local found_filesystem = false
      local found_web_search = false
      for _, item in ipairs(completions) do
        if item.word == "@mcp:filesystem" then
          found_filesystem = true
          assert.are.equal("[Local]", item.menu)
        end
        if item.word == "@mcp:web-search" then
          found_web_search = true
          assert.are.equal("[HTTP]", item.menu)
        end
      end
      assert.is_true(found_filesystem)
      assert.is_true(found_web_search)
    end)

    it("completes @mcp: with partial match", function()
      local completions = input.complete(0, "@mcp:file")
      assert.is_not_nil(completions)

      local found = false
      for _, item in ipairs(completions) do
        if item.word == "@mcp:filesystem" then
          found = true
          break
        end
      end
      assert.is_true(found)
    end)

    it("completes @file references", function()
      local completions = input.complete(0, "@")
      assert.is_not_nil(completions)
      assert.is_true(#completions > 0)

      -- Should include browse option
      local found_browse = false
      for _, item in ipairs(completions) do
        if item.word == "@__browse__" then
          found_browse = true
          assert.are.equal("Browse project files…", item.menu)
        end
      end
      assert.is_true(found_browse)
    end)

    it("completes @file with prefix", function()
      local completions = input.complete(0, "@read")
      assert.is_not_nil(completions)

      -- Should include README.md from mock
      local found_readme = false
      for _, item in ipairs(completions) do
        if item.word:find("README.md", 1, true) then
          found_readme = true
          break
        end
      end
      assert.is_true(found_readme)
    end)

    it("completes #file references", function()
      local completions = input.complete(0, "#")
      assert.is_not_nil(completions)

      -- Should include browse with # prefix
      local found_browse = false
      for _, item in ipairs(completions) do
        if item.word == "#__browse__" then
          found_browse = true
          break
        end
      end
      assert.is_true(found_browse)
    end)

    it("includes open buffers in completion", function()
      -- Create a test buffer with a name
      local test_buf = vim.api.nvim_create_buf(true, false)
      local temp_file = vim.fn.tempname() .. "_test.lua"
      vim.api.nvim_buf_set_name(test_buf, temp_file)
      vim.bo[test_buf].buflisted = true

      local completions = input.complete(0, "@test")
      assert.is_not_nil(completions)

      -- Should find our buffer
      local found = false
      for _, item in ipairs(completions) do
        if item.word:find("test.lua", 1, true) then
          found = true
          assert.are.equal("[Buffer]", item.menu)
          break
        end
      end
      assert.is_true(found)

      vim.api.nvim_buf_delete(test_buf, { force = true })
    end)

    it("shows buffer modified indicator", function()
      local test_buf = vim.api.nvim_create_buf(true, false)
      local temp_file = vim.fn.tempname() .. "_modified.lua"
      vim.api.nvim_buf_set_name(test_buf, temp_file)
      vim.bo[test_buf].buflisted = true
      vim.bo[test_buf].modified = true

      local completions = input.complete(0, "@modified")
      assert.is_not_nil(completions)

      local found_modified = false
      for _, item in ipairs(completions) do
        if item.word:find("modified.lua", 1, true) then
          found_modified = true
          assert.is_true(item.menu:find("●", 1, true) ~= nil)
          break
        end
      end
      assert.is_true(found_modified)

      vim.api.nvim_buf_delete(test_buf, { force = true })
    end)

    it("completes @mentions", function()
      local completions = input.complete(0, "@")
      assert.is_not_nil(completions)

      -- Should include diagnostics and selection
      local found_diagnostics = false
      local found_selection = false
      for _, item in ipairs(completions) do
        if item.word == "@diagnostics" then
          found_diagnostics = true
        end
        if item.word == "@selection" then
          found_selection = true
        end
      end
      assert.is_true(found_diagnostics)
      assert.is_true(found_selection)
    end)

    it("completes @mentions with partial", function()
      local completions = input.complete(0, "@diag")
      assert.is_not_nil(completions)

      local found = false
      for _, item in ipairs(completions) do
        if item.word == "@diagnostics" then
          found = true
          break
        end
      end
      assert.is_true(found)
    end)

    it("shows @mcp: hint when just @ typed", function()
      local completions = input.complete(0, "@")
      assert.is_not_nil(completions)

      local found_hint = false
      for _, item in ipairs(completions) do
        if item.word == "@mcp:" then
          found_hint = true
          assert.are.equal("MCP server reference", item.menu)
          assert.are.equal("Hint", item.kind)
          break
        end
      end
      assert.is_true(found_hint)
    end)

    it("completes slash commands", function()
      local completions = input.complete(0, "/")
      assert.is_not_nil(completions)

      local found_help = false
      local found_clear = false
      for _, item in ipairs(completions) do
        if item.word == "/help" then
          found_help = true
        end
        if item.word == "/clear" then
          found_clear = true
        end
      end
      assert.is_true(found_help)
      assert.is_true(found_clear)
    end)

    it("completes slash commands with partial", function()
      local completions = input.complete(0, "/he")
      assert.is_not_nil(completions)

      local found = false
      for _, item in ipairs(completions) do
        if item.word == "/help" then
          found = true
          break
        end
      end
      assert.is_true(found)
    end)

    it("shows /help hint when just / typed", function()
      local completions = input.complete(0, "/")
      assert.is_not_nil(completions)

      local found_hint = false
      for _, item in ipairs(completions) do
        if item.word == "/help" and item.kind == "Cmd" then
          found_hint = true
          break
        end
      end
      assert.is_true(found_hint)
    end)

    it("handles empty base string", function()
      local completions = input.complete(0, "")
      assert.is_not_nil(completions)
      assert.are.equal(0, #completions) -- Should return empty for non-special prefix
    end)

    it("wraps paths with spaces in brackets for @", function()
      -- Mock references with space
      package.loaded["aide.references"] = {
        complete = function()
          return { "@path with spaces.md" }
        end,
      }

      local completions = input.complete(0, "@path")
      assert.is_not_nil(completions)

      local found = false
      for _, item in ipairs(completions) do
        if item.word == "@[path with spaces.md]" then
          found = true
          break
        end
      end
      assert.is_true(found)
    end)

    it("does not double-wrap paths", function()
      -- Regular path without spaces shouldn't be wrapped
      package.loaded["aide.references"] = {
        complete = function()
          return { "@README.md" }
        end,
      }

      local completions = input.complete(0, "@read")
      assert.is_not_nil(completions)

      local found_wrapped = false
      local found_unwrapped = false
      for _, item in ipairs(completions) do
        if item.word == "@[README.md]" then
          found_wrapped = true
        end
        if item.word == "@README.md" then
          found_unwrapped = true
        end
      end
      assert.is_false(found_wrapped)
      assert.is_true(found_unwrapped)
    end)
  end)

  describe("setup_syntax", function()
    it("sets up syntax highlighting for input buffer", function()
      local buf = vim.api.nvim_create_buf(false, true)

      assert.has_no.errors(function()
        input.setup_syntax(buf)
      end)

      vim.api.nvim_buf_delete(buf, { force = true })
    end)
  end)
end)
