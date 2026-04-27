describe("aide.ui.render", function()
  local render

  before_each(function()
    -- Clear module cache
    package.loaded["aide.ui.render"] = nil
    render = require("aide.ui.render")
  end)

  describe("create_header", function()
    it("creates header with mode", function()
      local lines = render.create_header("ask", nil, 0)
      assert.is_not_nil(lines)
      assert.is_true(#lines >= 2)
      assert.is_true(lines[1]:find("Ask Mode") ~= nil)
    end)

    it("includes model id when provided", function()
      local lines = render.create_header("agent", "gpt-4", 0)
      local header = lines[1]
      assert.is_true(header:find("gpt%-4") ~= nil)
    end)

    it("includes message count when greater than zero", function()
      local lines = render.create_header("plan", "claude-3", 5)
      local header = lines[1]
      assert.is_true(header:find("5 messages") ~= nil)
    end)

    it("handles all mode types", function()
      for _, mode in ipairs({ "ask", "plan", "agent", "debug" }) do
        local lines = render.create_header(mode, nil, 0)
        assert.is_not_nil(lines)
        assert.is_true(#lines >= 2)
      end
    end)
  end)

  describe("setup_highlights", function()
    it("sets up highlights without errors", function()
      assert.has_no.errors(function()
        render.setup_highlights()
      end)
    end)

    it("defines all required highlight groups", function()
      render.setup_highlights()

      local groups = {
        "AideCodeBlock",
        "AideH1",
        "AideH2",
        "AideFileRef",
        "AideThinking",
        "AideToolName",
      }

      for _, group in ipairs(groups) do
        local hl = vim.api.nvim_get_hl(0, { name = group })
        assert.is_not_nil(hl)
      end
    end)
  end)

  describe("apply_highlights", function()
    it("applies highlights to buffer", function()
      local buf = vim.api.nvim_create_buf(false, true)
      local lines = {
        "# Header",
        "**bold text**",
        "@file.lua",
        "💭 thinking",
      }
      vim.api.nvim_buf_set_lines(buf, 0, -1, false, lines)

      assert.has_no.errors(function()
        render.apply_highlights(buf, lines)
      end)

      vim.api.nvim_buf_delete(buf, { force = true })
    end)

    it("handles empty buffer", function()
      local buf = vim.api.nvim_create_buf(false, true)
      assert.has_no.errors(function()
        render.apply_highlights(buf, {})
      end)
      vim.api.nvim_buf_delete(buf, { force = true })
    end)

    it("handles invalid buffer gracefully", function()
      local buf = 99999
      assert.has_no.errors(function()
        render.apply_highlights(buf, { "test" })
      end)
    end)
  end)

  describe("render_tool_summary_bar", function()
    it("returns empty for no tools", function()
      local lines = render.render_tool_summary_bar({})
      assert.are.equal(0, #lines)
    end)

    it("returns empty for nil tools", function()
      local lines = render.render_tool_summary_bar(nil)
      assert.are.equal(0, #lines)
    end)

    it("renders single tool", function()
      local tools = {
        { name = "read_file", output = "content" },
      }
      local lines = render.render_tool_summary_bar(tools)
      assert.is_true(#lines > 0)
      local summary = table.concat(lines, "\n")
      assert.is_true(summary:find("read_file") ~= nil)
      assert.is_true(summary:find("1 tool") ~= nil)
    end)

    it("renders multiple tools", function()
      local tools = {
        { name = "read_file" },
        { name = "write_file" },
        { name = "bash" },
      }
      local lines = render.render_tool_summary_bar(tools)
      local summary = table.concat(lines, "\n")
      assert.is_true(summary:find("3 tools") ~= nil)
      assert.is_true(summary:find("read_file") ~= nil)
      assert.is_true(summary:find("write_file") ~= nil)
      assert.is_true(summary:find("bash") ~= nil)
    end)

    it("shows error indicator when tool has error", function()
      local tools = {
        { name = "read_file", error = "File not found" },
      }
      local lines = render.render_tool_summary_bar(tools)
      local summary = table.concat(lines, "\n")
      assert.is_true(summary:find("❌") ~= nil)
    end)

    it("shows success indicator when no errors", function()
      local tools = {
        { name = "read_file", output = "ok" },
      }
      local lines = render.render_tool_summary_bar(tools)
      local summary = table.concat(lines, "\n")
      assert.is_true(summary:find("✓") ~= nil)
    end)
  end)

  describe("render_single_tool_expanded", function()
    it("renders tool with input and output", function()
      local tool = {
        name = "read_file",
        input = "test.txt",
        output = "file contents",
      }
      local lines = render.render_single_tool_expanded(tool, 1)
      assert.is_true(#lines > 0)

      local text = table.concat(lines, "\n")
      assert.is_true(text:find("read_file") ~= nil)
      assert.is_true(text:find("Input") ~= nil)
      assert.is_true(text:find("test.txt") ~= nil)
      assert.is_true(text:find("Output") ~= nil)
      assert.is_true(text:find("file contents") ~= nil)
    end)

    it("renders tool with error", function()
      local tool = {
        name = "bash",
        input = "rm -rf /",
        error = "Permission denied",
      }
      local lines = render.render_single_tool_expanded(tool, 1)
      local text = table.concat(lines, "\n")
      assert.is_true(text:find("Error") ~= nil)
      assert.is_true(text:find("Permission denied") ~= nil)
      assert.is_true(text:find("❌") ~= nil)
    end)

    it("handles multi-line output", function()
      local tool = {
        name = "bash",
        output = "line1\nline2\nline3",
      }
      local lines = render.render_single_tool_expanded(tool, 1)
      local text = table.concat(lines, "\n")
      assert.is_true(text:find("line1") ~= nil)
      assert.is_true(text:find("line2") ~= nil)
      assert.is_true(text:find("line3") ~= nil)
    end)

    it("handles missing output", function()
      local tool = {
        name = "read_file",
        input = "test.txt",
      }
      local lines = render.render_single_tool_expanded(tool, 1)
      assert.is_true(#lines > 0)
      local text = table.concat(lines, "\n")
      assert.is_true(text:find("read_file") ~= nil)
    end)
  end)

  describe("render_tools_expanded", function()
    it("returns empty for no tools", function()
      local lines = render.render_tools_expanded({})
      assert.are.equal(0, #lines)
    end)

    it("renders multiple tools", function()
      local tools = {
        { name = "read_file", output = "content1" },
        { name = "write_file", input = "data" },
      }
      local lines = render.render_tools_expanded(tools)
      assert.is_true(#lines > 0)
      local text = table.concat(lines, "\n")
      assert.is_true(text:find("read_file") ~= nil)
      assert.is_true(text:find("write_file") ~= nil)
    end)

    it("includes tools header", function()
      local tools = {
        { name = "test" },
      }
      local lines = render.render_tools_expanded(tools)
      local text = table.concat(lines, "\n")
      assert.is_true(text:find("Tools") ~= nil)
    end)
  end)

  describe("render_thinking_section", function()
    it("returns empty for no thinking", function()
      local lines = render.render_thinking_section({}, false)
      assert.are.equal(0, #lines)
    end)

    it("returns empty for nil thinking", function()
      local lines = render.render_thinking_section(nil, false)
      assert.are.equal(0, #lines)
    end)

    it("renders collapsed thinking", function()
      local thinking = { "thought 1", "thought 2" }
      local lines = render.render_thinking_section(thinking, true)
      assert.is_true(#lines > 0)
      local text = table.concat(lines, "\n")
      assert.is_true(text:find("Thinking collapsed") ~= nil)
      assert.is_true(text:find("💭") ~= nil)
    end)

    it("renders expanded thinking with content", function()
      local thinking = { "analyzing problem", "considering options" }
      local lines = render.render_thinking_section(thinking, false)
      assert.is_true(#lines > 0)
      local text = table.concat(lines, "\n")
      assert.is_true(text:find("analyzing problem") ~= nil)
      assert.is_true(text:find("considering options") ~= nil)
      assert.is_true(text:find("Thinking") ~= nil)
    end)

    it("includes thinking icon in expanded view", function()
      local thinking = { "test" }
      local lines = render.render_thinking_section(thinking, false)
      local text = table.concat(lines, "\n")
      assert.is_true(text:find("💭") ~= nil)
    end)
  end)
end)
