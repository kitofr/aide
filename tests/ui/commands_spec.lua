describe("aide.ui.commands", function()
  local commands

  before_each(function()
    package.loaded["aide.ui.commands"] = nil
    commands = require("aide.ui.commands")
  end)

  describe("clear_conversation", function()
    it("clears output via state module", function()
      local cleared_output = false
      local set_thinking_called = false
      local thinking_value

      local mock_state = {
        clear_output = function()
          cleared_output = true
        end,
        set_thinking = function(val)
          set_thinking_called = true
          thinking_value = val
        end,
      }

      commands.clear_conversation(mock_state)

      assert.is_true(cleared_output)
      assert.is_true(set_thinking_called)
      assert.is_false(thinking_value)
    end)
  end)

  describe("handle_continue", function()
    it("returns nil for empty output", function()
      local result = commands.handle_continue({})
      assert.is_nil(result)
    end)

    it("generates continue prompt with tail", function()
      local output = {}
      for i = 1, 100 do
        table.insert(output, "Line " .. i)
      end

      local result = commands.handle_continue(output)

      assert.is_not_nil(result)
      assert.is_true(result:find("interrupted") ~= nil)
      assert.is_true(result:find("Continue exactly") ~= nil)
      assert.is_true(result:find("Line 41") ~= nil) -- Should include last 60 lines
      assert.is_true(result:find("Line 100") ~= nil)
    end)

    it("includes all lines when less than 60", function()
      local output = { "Line 1", "Line 2", "Line 3" }

      local result = commands.handle_continue(output)

      assert.is_not_nil(result)
      assert.is_true(result:find("Line 1") ~= nil)
      assert.is_true(result:find("Line 2") ~= nil)
      assert.is_true(result:find("Line 3") ~= nil)
    end)

    it("wraps tail in code block", function()
      local output = { "Some output" }
      local result = commands.handle_continue(output)

      assert.is_true(result:find("```") ~= nil)
    end)
  end)

  describe("get_help_lines", function()
    it("returns array of strings", function()
      local lines = commands.get_help_lines()

      assert.is_table(lines)
      assert.is_true(#lines > 0)

      for _, line in ipairs(lines) do
        assert.is_string(line)
      end
    end)

    it("includes title", function()
      local lines = commands.get_help_lines()
      local text = table.concat(lines, "\n")

      assert.is_true(text:find("Aide") ~= nil)
      assert.is_true(text:find("Keyboard Shortcuts") ~= nil)
    end)

    it("includes mode section", function()
      local lines = commands.get_help_lines()
      local text = table.concat(lines, "\n")

      assert.is_true(text:find("Modes") ~= nil)
      assert.is_true(text:find("Cycle mode") ~= nil)
    end)

    it("includes prompt section", function()
      local lines = commands.get_help_lines()
      local text = table.concat(lines, "\n")

      assert.is_true(text:find("Prompt") ~= nil)
      assert.is_true(text:find("Send prompt") ~= nil)
    end)

    it("includes close instructions", function()
      local lines = commands.get_help_lines()
      local text = table.concat(lines, "\n")

      assert.is_true(text:find("Press q") ~= nil)
    end)
  end)

  describe("show_help", function()
    it("creates floating window", function()
      -- Get initial window count
      local initial_wins = #vim.api.nvim_list_wins()

      commands.show_help()

      -- Should have created a new window
      local current_wins = #vim.api.nvim_list_wins()
      assert.is_true(current_wins > initial_wins)

      -- Close the help window
      vim.cmd("close")
    end)

    it("creates buffer with help content", function()
      commands.show_help()

      local buf = vim.api.nvim_get_current_buf()
      local lines = vim.api.nvim_buf_get_lines(buf, 0, -1, false)

      assert.is_true(#lines > 0)
      local text = table.concat(lines, "\n")
      assert.is_true(text:find("Aide") ~= nil)

      vim.cmd("close")
    end)
  end)

  describe("handle_compact", function()
    before_each(function()
      -- Mock session module
      package.loaded["aide.session"] = {
        get_history = function(root)
          if root == "/empty" then
            return {}
          else
            return { { role = "user" }, { role = "assistant" } }
          end
        end,
        build_compact_prompt = function()
          return "Compact this conversation"
        end,
      }
    end)

    it("returns nil for empty history", function()
      local prompt, err = commands.handle_compact("/empty", function() end)

      assert.is_nil(prompt)
      assert.is_string(err)
      assert.is_true(err:find("No conversation") ~= nil)
    end)

    it("returns prompt for non-empty history", function()
      local prompt, count = commands.handle_compact("/project", function() end)

      assert.is_string(prompt)
      assert.are.equal(2, count)
      assert.are.equal("Compact this conversation", prompt)
    end)
  end)
end)
