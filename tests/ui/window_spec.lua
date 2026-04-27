describe("aide.ui.window", function()
  local window

  before_each(function()
    -- Clear module cache
    package.loaded["aide.ui.window"] = nil
    package.loaded["aide.ui.state"] = nil
    window = require("aide.ui.window")
  end)

  after_each(function()
    -- Clean up any windows/buffers created
    window.close_windows()
  end)

  describe("buffer management", function()
    it("creates panel buffer", function()
      local buf = window.create_panel_buffer()
      assert.is_not_nil(buf)
      assert.is_true(vim.api.nvim_buf_is_valid(buf))
      assert.are.equal("aide", vim.bo[buf].filetype)
      assert.are.equal("nofile", vim.bo[buf].buftype)
    end)

    it("reuses existing panel buffer", function()
      local buf1 = window.create_panel_buffer()
      local buf2 = window.create_panel_buffer()
      assert.are.equal(buf1, buf2)
    end)

    it("creates input buffer", function()
      local buf = window.create_input_buffer()
      assert.is_not_nil(buf)
      assert.is_true(vim.api.nvim_buf_is_valid(buf))
      assert.are.equal("aide-input", vim.bo[buf].filetype)
      assert.are.equal("nofile", vim.bo[buf].buftype)
    end)

    it("reuses existing input buffer", function()
      local buf1 = window.create_input_buffer()
      local buf2 = window.create_input_buffer()
      assert.are.equal(buf1, buf2)
    end)

    it("finds buffer by name pattern", function()
      local buf = window.create_panel_buffer()
      local found = window.find_buffer_by_name("aide://chat")
      assert.are.equal(buf, found)
    end)

    it("returns nil when buffer not found", function()
      local found = window.find_buffer_by_name("nonexistent")
      assert.is_nil(found)
    end)
  end)

  describe("window management", function()
    it("finds window for buffer", function()
      local buf = vim.api.nvim_create_buf(false, true)
      local win = vim.api.nvim_open_win(buf, false, {
        relative = "editor",
        width = 10,
        height = 10,
        col = 0,
        row = 0,
      })

      local found = window.find_window_for_buffer(buf)
      assert.are.equal(win, found)

      vim.api.nvim_win_close(win, true)
    end)

    it("returns nil when window not found", function()
      local buf = vim.api.nvim_create_buf(false, true)
      local found = window.find_window_for_buffer(buf)
      assert.is_nil(found)
    end)

    it("identifies aide windows", function()
      local state = require("aide.ui.state")
      local s = state.get()

      local buf = vim.api.nvim_create_buf(false, true)
      local win = vim.api.nvim_open_win(buf, false, {
        relative = "editor",
        width = 10,
        height = 10,
        col = 0,
        row = 0,
      })

      s.panel_win = win
      assert.is_true(window.is_aide_window(win))

      s.panel_win = nil
      assert.is_false(window.is_aide_window(win))

      vim.api.nvim_win_close(win, true)
    end)
  end)

  describe("layout creation", function()
    it("creates split layout", function()
      local panel_buf = window.create_panel_buffer()
      local input_buf = window.create_input_buffer()

      local panel_win, input_win = window.create_split_layout(panel_buf, input_buf)

      assert.is_not_nil(panel_win)
      assert.is_not_nil(input_win)
      assert.is_true(vim.api.nvim_win_is_valid(panel_win))
      assert.is_true(vim.api.nvim_win_is_valid(input_win))
      assert.are.equal(panel_buf, vim.api.nvim_win_get_buf(panel_win))
      assert.are.equal(input_buf, vim.api.nvim_win_get_buf(input_win))
    end)

    it("creates float layout", function()
      local panel_buf = window.create_panel_buffer()
      local input_buf = window.create_input_buffer()

      local panel_win, input_win = window.create_float_layout(panel_buf, input_buf)

      assert.is_not_nil(panel_win)
      assert.is_not_nil(input_win)
      assert.is_true(vim.api.nvim_win_is_valid(panel_win))
      assert.is_true(vim.api.nvim_win_is_valid(input_win))
      assert.are.equal(panel_buf, vim.api.nvim_win_get_buf(panel_win))
      assert.are.equal(input_buf, vim.api.nvim_win_get_buf(input_win))
    end)
  end)

  describe("window lifecycle", function()
    it("reports not open initially", function()
      assert.is_false(window.is_open())
    end)

    it("reports open after creating layout", function()
      local panel_buf = window.create_panel_buffer()
      local input_buf = window.create_input_buffer()
      window.create_split_layout(panel_buf, input_buf)

      assert.is_true(window.is_open())
    end)

    it("reports not open after closing", function()
      local panel_buf = window.create_panel_buffer()
      local input_buf = window.create_input_buffer()
      window.create_split_layout(panel_buf, input_buf)

      window.close_windows()
      assert.is_false(window.is_open())
    end)

    it("handles closing non-existent windows gracefully", function()
      assert.has_no.errors(function()
        window.close_windows()
      end)
    end)
  end)
end)
