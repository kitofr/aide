describe("aide.ui.state", function()
  local state

  before_each(function()
    -- Clear module cache to get fresh state
    package.loaded["aide.ui.state"] = nil
    state = require("aide.ui.state")
  end)

  describe("mode", function()
    it("defaults to agent mode", function()
      assert.are.equal("agent", state.get_mode())
    end)

    it("can set and get mode", function()
      state.set_mode("ask")
      assert.are.equal("ask", state.get_mode())

      state.set_mode("plan")
      assert.are.equal("plan", state.get_mode())
    end)
  end)

  describe("busy status", function()
    it("defaults to not busy", function()
      assert.is_false(state.is_busy())
    end)

    it("can set busy with activity", function()
      state.set_busy(true, "thinking")
      assert.is_true(state.is_busy())
      assert.is_not_nil(state.get_elapsed_time())
    end)

    it("tracks elapsed time when busy", function()
      state.set_busy(true, "working")
      vim.wait(100)
      local elapsed = state.get_elapsed_time()
      assert.is_not_nil(elapsed)
      assert.is_true(elapsed >= 0.1) -- At least 100ms
    end)

    it("clears elapsed time when not busy", function()
      state.set_busy(true, "working")
      state.set_busy(false)
      assert.is_nil(state.get_elapsed_time())
    end)
  end)

  describe("output", function()
    it("starts with empty output", function()
      local lines = state.get_output_lines()
      assert.are.equal(0, #lines)
    end)

    it("can append lines", function()
      state.append_line("Hello")
      state.append_line("World")
      local lines = state.get_output_lines()
      assert.are.equal(2, #lines)
      assert.are.equal("Hello", lines[1])
      assert.are.equal("World", lines[2])
    end)

    it("handles multi-line text in append_line", function()
      state.append_line("Line 1\nLine 2\nLine 3")
      local lines = state.get_output_lines()
      assert.are.equal(3, #lines)
      assert.are.equal("Line 1", lines[1])
      assert.are.equal("Line 2", lines[2])
      assert.are.equal("Line 3", lines[3])
    end)

    it("can append text to last line", function()
      state.append_line("Hello")
      state.append_text(" World")
      local lines = state.get_output_lines()
      assert.are.equal(1, #lines)
      assert.are.equal("Hello World", lines[1])
    end)

    it("handles newlines in append_text", function()
      state.append_line("First")
      state.append_text(" line\nSecond line")
      local lines = state.get_output_lines()
      assert.are.equal(2, #lines)
      assert.are.equal("First line", lines[1])
      assert.are.equal("Second line", lines[2])
    end)

    it("creates initial line if empty when appending text", function()
      state.append_text("Hello")
      local lines = state.get_output_lines()
      assert.are.equal(1, #lines)
      assert.are.equal("Hello", lines[1])
    end)

    it("trims output when exceeding max lines", function()
      local initial_state = state.get()
      local max = initial_state.max_output_lines

      -- Add more than max lines
      for i = 1, max + 100 do
        state.append_line("Line " .. i)
      end

      local lines = state.get_output_lines()
      assert.are.equal(max, #lines)
      -- Should keep the most recent lines
      assert.are.equal("Line " .. (101), lines[1]) -- First line after trimming
    end)

    it("clears output", function()
      state.append_line("Line 1")
      state.append_line("Line 2")
      state.clear_output()
      local lines = state.get_output_lines()
      assert.are.equal(0, #lines)
    end)
  end)

  describe("thinking", function()
    it("defaults to not thinking", function()
      assert.is_false(state.is_thinking())
    end)

    it("can set thinking state", function()
      state.set_thinking(true)
      assert.is_true(state.is_thinking())

      state.set_thinking(false)
      assert.is_false(state.is_thinking())
    end)

    it("tracks thinking start time", function()
      state.set_thinking(true)
      local initial_state = state.get()
      assert.is_not_nil(initial_state.thinking_start_time)
    end)
  end)

  describe("context", function()
    it("defaults to nil context", function()
      assert.is_nil(state.get_context())
    end)

    it("can set and get context", function()
      local ctx = { file_path = "/tmp/test.lua", project_root = "/tmp" }
      state.set_context(ctx)
      local retrieved = state.get_context()
      assert.are.same(ctx, retrieved)
    end)
  end)

  describe("message count", function()
    it("defaults to zero", function()
      assert.are.equal(0, state.get_message_count())
    end)

    it("can increment", function()
      state.increment_message_count()
      assert.are.equal(1, state.get_message_count())

      state.increment_message_count()
      assert.are.equal(2, state.get_message_count())
    end)

    it("can set directly", function()
      state.set_message_count(10)
      assert.are.equal(10, state.get_message_count())
    end)

    it("can reset", function()
      state.set_message_count(10)
      state.reset_message_count()
      assert.are.equal(0, state.get_message_count())
    end)
  end)

  describe("user scroll", function()
    it("defaults to not scrolled", function()
      assert.is_false(state.has_user_scrolled())
    end)

    it("can set user scrolled flag", function()
      state.set_user_scrolled(true)
      assert.is_true(state.has_user_scrolled())

      state.set_user_scrolled(false)
      assert.is_false(state.has_user_scrolled())
    end)
  end)

  describe("loop state", function()
    it("defaults to nil", function()
      assert.is_nil(state.get_loop_state())
    end)

    it("can set and get loop state", function()
      local loop_state = {
        current = 2,
        total = 5,
        task = "test task",
      }
      state.set_loop_state(loop_state)
      local retrieved = state.get_loop_state()
      assert.are.same(loop_state, retrieved)
    end)
  end)
end)
