describe("aide.ui.model_picker", function()
  local picker

  before_each(function()
    package.loaded["aide.ui.model_picker"] = nil
    picker = require("aide.ui.model_picker")
  end)

  describe("parse_model_lines", function()
    it("parses simple model line", function()
      local lines = { "gpt-4 - GPT-4" }
      local models, current = picker.parse_model_lines(lines)

      assert.are.equal(1, #models)
      assert.are.equal("gpt-4", models[1].id)
      assert.are.equal("GPT-4", models[1].name)
      assert.is_false(models[1].current)
      assert.is_nil(current)
    end)

    it("parses model with current marker", function()
      local lines = { "opus-4.5 - Claude 4.5 Opus  (current)" }
      local models, current = picker.parse_model_lines(lines)

      assert.are.equal(1, #models)
      assert.are.equal("opus-4.5", models[1].id)
      assert.are.equal("Claude 4.5 Opus", models[1].name)
      assert.is_true(models[1].current)
      assert.are.equal("opus-4.5", current)
    end)

    it("parses model with default marker", function()
      local lines = { "sonnet-4.5 - Claude 4.5 Sonnet  (default)" }
      local models = picker.parse_model_lines(lines)

      assert.are.equal(1, #models)
      assert.are.equal("Claude 4.5 Sonnet", models[1].name)
    end)

    it("parses model with both current and default", function()
      local lines = { "opus-4.5 - Claude 4.5 Opus  (current, default)" }
      local models, current = picker.parse_model_lines(lines)

      assert.are.equal(1, #models)
      assert.are.equal("Claude 4.5 Opus", models[1].name)
      assert.is_true(models[1].current)
      assert.are.equal("opus-4.5", current)
    end)

    it("parses multiple models", function()
      local lines = {
        "gpt-4 - GPT-4",
        "opus-4.5 - Claude 4.5 Opus  (current)",
        "sonnet-4.5 - Claude 4.5 Sonnet",
      }
      local models, current = picker.parse_model_lines(lines)

      assert.are.equal(3, #models)
      assert.are.equal("gpt-4", models[1].id)
      assert.are.equal("opus-4.5", models[2].id)
      assert.are.equal("sonnet-4.5", models[3].id)
      assert.are.equal("opus-4.5", current)
    end)

    it("handles empty lines", function()
      local lines = { "", "gpt-4 - GPT-4", "" }
      local models = picker.parse_model_lines(lines)

      assert.are.equal(1, #models)
      assert.are.equal("gpt-4", models[1].id)
    end)

    it("ignores malformed lines", function()
      local lines = {
        "gpt-4 - GPT-4",
        "invalid line",
        "opus-4.5 - Claude 4.5 Opus",
      }
      local models = picker.parse_model_lines(lines)

      assert.are.equal(2, #models)
    end)

    it("handles empty input", function()
      local models, current = picker.parse_model_lines({})

      assert.are.equal(0, #models)
      assert.is_nil(current)
    end)
  end)

  describe("format_display_name", function()
    it("removes Thinking suffix", function()
      local result = picker.format_display_name("Claude 4.5 Opus (Thinking)")
      assert.are.equal("4.5 Opus", result)
    end)

    it("removes Claude prefix", function()
      local result = picker.format_display_name("Claude 4.5 Sonnet")
      assert.are.equal("4.5 Sonnet", result)
    end)

    it("removes GPT- prefix", function()
      local result = picker.format_display_name("GPT-4")
      assert.are.equal("4", result)
    end)

    it("handles multiple patterns", function()
      local result = picker.format_display_name("Claude GPT-4 (Thinking)")
      assert.are.equal("4", result) -- Claude removed first, then GPT- removed
    end)

    it("trims whitespace", function()
      local result = picker.format_display_name("  Claude 4.5  ")
      assert.are.equal("4.5", result)
    end)

    it("handles plain names", function()
      local result = picker.format_display_name("Simple Model")
      assert.are.equal("Simple Model", result)
    end)
  end)

  describe("get_display_name", function()
    it("finds model by ID and formats name", function()
      local models = {
        { id = "gpt-4", name = "GPT-4" },
        { id = "opus", name = "Claude 4.5 Opus (Thinking)" },
      }
      local result = picker.get_display_name("opus", models)
      assert.are.equal("4.5 Opus", result)
    end)

    it("returns ID if model not found", function()
      local models = {
        { id = "gpt-4", name = "GPT-4" },
      }
      local result = picker.get_display_name("unknown", models)
      assert.are.equal("unknown", result)
    end)

    it("handles empty model list", function()
      local result = picker.get_display_name("gpt-4", {})
      assert.are.equal("gpt-4", result)
    end)
  end)

  describe("show_picker", function()
    it("shows warning for empty models", function()
      local called = false
      local old_notify = vim.notify
      vim.notify = function(msg, level)
        called = true
        assert.is_true(msg:find("No models") ~= nil)
        assert.are.equal(vim.log.levels.WARN, level)
      end

      picker.show_picker({}, function() end)
      assert.is_true(called)

      vim.notify = old_notify
    end)
  end)
end)
