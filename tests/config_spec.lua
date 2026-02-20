local config = require("aide.config")

describe("aide.config", function()
  before_each(function()
    -- Reset config to defaults before each test
    config.options = vim.deepcopy(config.defaults)
  end)

  describe("defaults", function()
    it("has correct default backend", function()
      assert.equals("cursor", config.defaults.backend)
    end)

    it("has debug disabled by default", function()
      assert.equals(false, config.defaults.debug)
    end)

    it("has correct default CLI command", function()
      assert.equals("agent", config.defaults.cli.command)
    end)

    it("has correct default timeout", function()
      assert.equals(300000, config.defaults.cli.timeout)
    end)

    it("has streaming output format by default", function()
      assert.equals("stream-json", config.defaults.cli.output_format)
    end)

    it("has correct default UI layout", function()
      assert.equals("split", config.defaults.ui.layout)
    end)

    it("has correct default split position", function()
      assert.equals("right", config.defaults.ui.split_position)
    end)

    it("has correct default input height", function()
      assert.equals(5, config.defaults.ui.input_height)
    end)

    it("has prompt_log disabled by default", function()
      assert.equals(false, config.defaults.prompt_log)
    end)
  end)

  describe("setup", function()
    it("merges user config with defaults", function()
      config.setup({ debug = true })
      assert.equals(true, config.options.debug)
      -- Defaults should still be present
      assert.equals("cursor", config.options.backend)
    end)

    it("deep merges nested config", function()
      config.setup({
        cli = { timeout = 60000 },
      })
      assert.equals(60000, config.options.cli.timeout)
      -- Other CLI options should still be present
      assert.equals("agent", config.options.cli.command)
    end)

    it("validates config", function()
      -- Invalid layout should fail validation
      assert.has_error(function()
        config.setup({ ui = { layout = "invalid" } })
      end)
    end)
  end)

  describe("get", function()
    it("returns current options", function()
      config.setup({ debug = true })
      local opts = config.get()
      assert.equals(true, opts.debug)
    end)
  end)

  describe("is_debug", function()
    it("returns false when debug disabled", function()
      config.setup({ debug = false })
      assert.equals(false, config.is_debug())
    end)

    it("returns true when debug enabled", function()
      config.setup({ debug = true })
      assert.equals(true, config.is_debug())
    end)
  end)
end)
