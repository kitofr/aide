describe("aide.mentions", function()
  local mentions

  before_each(function()
    mentions = require("aide.mentions")
  end)

  describe("is_mention", function()
    it("returns true for known mentions", function()
      assert.is_true(mentions.is_mention("diagnostics"))
      assert.is_true(mentions.is_mention("buffers"))
      assert.is_true(mentions.is_mention("quickfix"))
      assert.is_true(mentions.is_mention("git"))
      assert.is_true(mentions.is_mention("selection"))
    end)

    it("returns false for unknown mentions", function()
      assert.is_false(mentions.is_mention("foobar"))
      assert.is_false(mentions.is_mention(""))
      assert.is_false(mentions.is_mention("codebase"))
    end)

    it("is case insensitive", function()
      assert.is_true(mentions.is_mention("Diagnostics"))
      assert.is_true(mentions.is_mention("BUFFERS"))
    end)
  end)

  describe("list", function()
    it("returns all mention names", function()
      local names = mentions.list()
      assert.is_true(#names >= 5)
      assert.truthy(vim.tbl_contains(names, "diagnostics"))
      assert.truthy(vim.tbl_contains(names, "buffers"))
      assert.truthy(vim.tbl_contains(names, "quickfix"))
      assert.truthy(vim.tbl_contains(names, "git"))
      assert.truthy(vim.tbl_contains(names, "selection"))
    end)

    it("returns sorted names", function()
      local names = mentions.list()
      for i = 2, #names do
        assert.is_true(names[i - 1] <= names[i], "list should be sorted")
      end
    end)
  end)

  describe("complete", function()
    it("returns all mentions for empty prefix", function()
      local items = mentions.complete("")
      assert.is_true(#items >= 5)
    end)

    it("filters by prefix", function()
      local items = mentions.complete("diag")
      assert.equals(1, #items)
      assert.equals("@diagnostics", items[1].word)
    end)

    it("returns empty for no match", function()
      local items = mentions.complete("zzzzz")
      assert.equals(0, #items)
    end)

    it("returns items with expected fields", function()
      local items = mentions.complete("buf")
      assert.is_true(#items >= 1)
      assert.truthy(items[1].word)
      assert.truthy(items[1].menu)
      assert.truthy(items[1].kind)
    end)
  end)

  describe("expand", function()
    it("removes @mentions from prompt", function()
      local cleaned = mentions.expand("fix this @diagnostics please")
      assert.equals("fix this please", cleaned)
    end)

    it("handles multiple mentions", function()
      local cleaned, blocks = mentions.expand("@buffers look at @quickfix too")
      assert.equals("look at too", cleaned)
      -- blocks may be empty if no buffers/quickfix, but cleaning still works
      assert.is_table(blocks)
    end)

    it("returns empty blocks when mention has no data", function()
      -- @quickfix with empty quickfix list should produce no block
      vim.fn.setqflist({})
      local _, blocks = mentions.expand("@quickfix help")
      -- quickfix is empty, so no block should be added
      local has_qf = false
      for _, b in ipairs(blocks) do
        if b:match("Quickfix") then
          has_qf = true
        end
      end
      assert.is_false(has_qf)
    end)

    it("leaves prompt unchanged when no mentions present", function()
      local cleaned, blocks = mentions.expand("just a normal prompt")
      assert.equals("just a normal prompt", cleaned)
      assert.equals(0, #blocks)
    end)

    it("does not match @file paths as mentions", function()
      local cleaned, blocks = mentions.expand("look at @src/utils.lua")
      assert.equals("look at @src/utils.lua", cleaned)
      assert.equals(0, #blocks)
    end)

    it("expands @selection with context", function()
      local ctx = {
        file_path = "/tmp/test.lua",
        file_type = "lua",
        selection = {
          text = "local x = 1",
          start_line = 10,
          end_line = 10,
        },
      }
      local _, blocks = mentions.expand("explain @selection", ctx)
      assert.is_true(#blocks >= 1)
      assert.truthy(blocks[1]:match("Selection"))
      assert.truthy(blocks[1]:match("local x = 1"))
    end)
  end)

  describe("register", function()
    it("allows registering custom mentions", function()
      mentions.register("custom_test", {
        name = "custom_test",
        description = "Test mention",
        expand = function()
          return "custom context"
        end,
      })
      assert.is_true(mentions.is_mention("custom_test"))

      local _, blocks = mentions.expand("@custom_test help")
      assert.equals(1, #blocks)
      assert.equals("custom context", blocks[1])

      -- Clean up
      mentions.mentions["custom_test"] = nil
    end)
  end)
end)
