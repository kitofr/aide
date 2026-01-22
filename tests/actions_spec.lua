local actions = require("curvim.actions")

describe("curvim.actions", function()
  describe("builtin", function()
    it("has explain action", function()
      assert.is_not_nil(actions.builtin.explain)
      assert.equals("ask", actions.builtin.explain.mode)
    end)

    it("has refactor action", function()
      assert.is_not_nil(actions.builtin.refactor)
      assert.equals("agent", actions.builtin.refactor.mode)
    end)

    it("has tests action", function()
      assert.is_not_nil(actions.builtin.tests)
      assert.equals("agent", actions.builtin.tests.mode)
    end)

    it("has docs action", function()
      assert.is_not_nil(actions.builtin.docs)
      assert.equals("agent", actions.builtin.docs.mode)
    end)

    it("has fix action", function()
      assert.is_not_nil(actions.builtin.fix)
      assert.equals("agent", actions.builtin.fix.mode)
    end)

    it("has fix_error action", function()
      assert.is_not_nil(actions.builtin.fix_error)
      assert.equals("agent", actions.builtin.fix_error.mode)
    end)
  end)

  describe("get", function()
    it("returns builtin action", function()
      local action = actions.get("explain")
      assert.is_not_nil(action)
      assert.equals("Explain", action.name)
    end)

    it("returns nil for unknown action", function()
      local action = actions.get("nonexistent")
      assert.is_nil(action)
    end)
  end)

  describe("register", function()
    it("registers custom action", function()
      actions.register("custom", {
        name = "Custom",
        prompt = "Do custom thing",
        mode = "ask",
      })

      local action = actions.get("custom")
      assert.is_not_nil(action)
      assert.equals("Custom", action.name)
    end)

    it("custom actions override builtin", function()
      actions.register("explain", {
        name = "Custom Explain",
        prompt = "Custom prompt",
        mode = "plan",
      })

      local action = actions.get("explain")
      assert.equals("Custom Explain", action.name)
      assert.equals("plan", action.mode)
    end)
  end)

  describe("all", function()
    it("includes builtin actions", function()
      local all = actions.all()
      assert.is_not_nil(all.explain)
      assert.is_not_nil(all.refactor)
    end)

    it("includes custom actions", function()
      actions.register("mycustom", {
        name = "My Custom",
        prompt = "Do it",
        mode = "ask",
      })

      local all = actions.all()
      assert.is_not_nil(all.mycustom)
    end)
  end)

  describe("list", function()
    it("returns array of actions", function()
      local list = actions.list()
      assert.is_true(#list > 0)
    end)

    it("actions have required fields", function()
      local list = actions.list()
      for _, action in ipairs(list) do
        assert.is_not_nil(action.key)
        assert.is_not_nil(action.name)
        assert.is_not_nil(action.mode)
      end
    end)

    it("is sorted alphabetically", function()
      local list = actions.list()
      for i = 2, #list do
        assert.is_true(list[i - 1].name <= list[i].name)
      end
    end)
  end)

  describe("expand_prompt", function()
    it("replaces {selection} placeholder", function()
      local result = actions.expand_prompt("Code: {selection}", { selection = "my code" })
      assert.equals("Code: my code", result)
    end)

    it("removes {selection} if no selection", function()
      local result = actions.expand_prompt("Before\n{selection}\nAfter", {})
      assert.is_true(result:find("Before") ~= nil)
      assert.is_true(result:find("After") ~= nil)
    end)

    it("trims result", function()
      local result = actions.expand_prompt("  test  ", {})
      assert.equals("test", result)
    end)
  end)
end)
