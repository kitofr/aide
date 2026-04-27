describe("aide.ui.statusline", function()
  local statusline

  before_each(function()
    package.loaded["aide.ui.statusline"] = nil
    statusline = require("aide.ui.statusline")
  end)

  describe("get_panel_statusline", function()
    it("includes mode badge", function()
      local result = statusline.get_panel_statusline({
        mode = "ask",
        is_done = false,
        is_busy = false,
        is_thinking = false,
        spinner_frame = 1,
      })
      assert.is_string(result)
      assert.is_true(result:find("Ask") ~= nil)
      assert.is_true(result:find("💬") ~= nil)
    end)

    it("shows done status when not busy", function()
      local result = statusline.get_panel_statusline({
        mode = "agent",
        is_done = true,
        is_busy = false,
        is_thinking = false,
        activity = "completed",
        spinner_frame = 1,
      })
      assert.is_true(result:find("✓") ~= nil)
      assert.is_true(result:find("completed") ~= nil)
    end)

    it("shows spinner when busy", function()
      local result = statusline.get_panel_statusline({
        mode = "agent",
        is_done = false,
        is_busy = true,
        is_thinking = false,
        activity = "processing",
        spinner_frame = 1,
      })
      assert.is_true(result:find("⠋") ~= nil)
      assert.is_true(result:find("processing") ~= nil)
    end)

    it("shows spinner when thinking", function()
      local result = statusline.get_panel_statusline({
        mode = "agent",
        is_done = false,
        is_busy = false,
        is_thinking = true,
        activity = "thinking",
        spinner_frame = 2,
      })
      assert.is_true(result:find("⠙") ~= nil)
    end)

    it("includes model display when provided", function()
      local result = statusline.get_panel_statusline({
        mode = "ask",
        is_done = false,
        is_busy = false,
        is_thinking = false,
        model_display = "gpt-4",
        spinner_frame = 1,
      })
      assert.is_true(result:find("gpt%-4") ~= nil)
    end)

    it("shows loop progress when loop_state provided", function()
      local result = statusline.get_panel_statusline({
        mode = "agent",
        is_done = false,
        is_busy = true,
        is_thinking = false,
        loop_state = {
          current = 2,
          total = 5,
          task = "processing files",
        },
        spinner_frame = 1,
      })
      assert.is_true(result:find("task 2/5") ~= nil)
      assert.is_true(result:find("processing files") ~= nil)
    end)

    it("truncates long task names in loop progress", function()
      local result = statusline.get_panel_statusline({
        mode = "agent",
        is_done = false,
        is_busy = true,
        is_thinking = false,
        loop_state = {
          current = 1,
          total = 3,
          task = "this is a very long task name that should be truncated to fit",
        },
        spinner_frame = 1,
      })
      assert.is_true(result:find("…") ~= nil)
    end)

    it("includes help hint on right side", function()
      local result = statusline.get_panel_statusline({
        mode = "ask",
        is_done = false,
        is_busy = false,
        is_thinking = false,
        spinner_frame = 1,
      })
      assert.is_true(result:find("? help") ~= nil)
      assert.is_true(result:find("%%=") ~= nil) -- Right-aligned
    end)

    it("handles all mode types", function()
      for _, mode in ipairs({ "ask", "plan", "agent", "debug" }) do
        local result = statusline.get_panel_statusline({
          mode = mode,
          is_done = false,
          is_busy = false,
          is_thinking = false,
          spinner_frame = 1,
        })
        assert.is_string(result)
        assert.is_true(#result > 0)
      end
    end)

    it("uses default activity text when not provided", function()
      local result = statusline.get_panel_statusline({
        mode = "ask",
        is_done = true,
        is_busy = false,
        is_thinking = false,
        spinner_frame = 1,
      })
      assert.is_true(result:find("done") ~= nil)
    end)
  end)

  describe("get_input_winbar", function()
    it("shows token count for short prompt", function()
      local result = statusline.get_input_winbar("hello world")
      assert.is_string(result)
      assert.is_true(result:find("tokens") ~= nil)
      assert.is_true(result:find("%d+") ~= nil)
    end)

    it("shows token count for longer prompt", function()
      local long_text = string.rep("word ", 100)
      local result = statusline.get_input_winbar(long_text)
      assert.is_string(result)
      assert.is_true(result:find("tokens") ~= nil)
    end)

    it("handles empty prompt", function()
      local result = statusline.get_input_winbar("")
      assert.is_string(result)
      assert.is_true(result:find("tokens") ~= nil)
    end)

    it("includes tilde prefix", function()
      local result = statusline.get_input_winbar("test")
      assert.is_true(result:find("~") ~= nil)
    end)
  end)
end)
