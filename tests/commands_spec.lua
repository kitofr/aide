local commands = require("aide.commands")

describe("aide.commands", function()
  describe("is_command", function()
    it("returns true for slash commands", function()
      assert.is_true(commands.is_command("/explain"))
      assert.is_true(commands.is_command("/fix"))
      assert.is_true(commands.is_command("/test something"))
    end)

    it("returns false for regular text", function()
      assert.is_false(commands.is_command("explain this"))
      assert.is_false(commands.is_command("what is this?"))
      assert.is_false(commands.is_command(""))
    end)
  end)

  describe("parse", function()
    it("extracts command name", function()
      local cmd, rest = commands.parse("/explain")
      assert.equals("explain", cmd)
      assert.equals("", rest)
    end)

    it("extracts command with extra text", function()
      local cmd, rest = commands.parse("/fix make it better")
      assert.equals("fix", cmd)
      assert.equals("make it better", rest)
    end)

    it("returns nil for invalid input", function()
      local cmd, rest = commands.parse("no slash")
      assert.is_nil(cmd)
      assert.is_nil(rest)
    end)

    it("lowercases command name", function()
      local cmd, _ = commands.parse("/EXPLAIN")
      assert.equals("explain", cmd)
    end)
  end)

  describe("get", function()
    it("returns command definition", function()
      local cmd = commands.get("explain")
      assert.is_not_nil(cmd)
      assert.equals("explain", cmd.name)
      assert.equals("ask", cmd.mode)
    end)

    it("returns nil for unknown command", function()
      local cmd = commands.get("nonexistent")
      assert.is_nil(cmd)
    end)

    it("is case insensitive", function()
      local cmd = commands.get("EXPLAIN")
      assert.is_not_nil(cmd)
    end)
  end)

  describe("commands", function()
    it("has explain command", function()
      assert.is_not_nil(commands.commands.explain)
      assert.equals("ask", commands.commands.explain.mode)
    end)

    it("has fix command", function()
      assert.is_not_nil(commands.commands.fix)
      assert.equals("agent", commands.commands.fix.mode)
    end)

    it("has test command", function()
      assert.is_not_nil(commands.commands.test)
      assert.equals("agent", commands.commands.test.mode)
    end)

    it("has refactor command", function()
      assert.is_not_nil(commands.commands.refactor)
      assert.equals("agent", commands.commands.refactor.mode)
    end)

    it("has docs command", function()
      assert.is_not_nil(commands.commands.docs)
      assert.equals("agent", commands.commands.docs.mode)
    end)

    it("has help command", function()
      assert.is_not_nil(commands.commands.help)
    end)
  end)

  describe("compact command", function()
    it("has compact command", function()
      assert.is_not_nil(commands.commands.compact)
    end)

    it("compact is in ask mode", function()
      assert.equals("ask", commands.commands.compact.mode)
    end)

    it("compact does not require selection", function()
      assert.is_false(commands.commands.compact.requires_selection or false)
    end)

    it("is_command recognises /compact", function()
      assert.is_true(commands.is_command("/compact"))
    end)

    it("parses /compact", function()
      local cmd, rest = commands.parse("/compact")
      assert.equals("compact", cmd)
      assert.equals("", rest)
    end)
  end)

  describe("commit command", function()
    it("has commit command", function()
      assert.is_not_nil(commands.commands.commit)
    end)

    it("commit is in ask mode", function()
      assert.equals("ask", commands.commands.commit.mode)
    end)

    it("commit does not require selection", function()
      assert.is_false(commands.commands.commit.requires_selection or false)
    end)

    it("is_command recognises /commit", function()
      assert.is_true(commands.is_command("/commit"))
    end)

    it("parses /commit", function()
      local cmd, rest = commands.parse("/commit")
      assert.equals("commit", cmd)
      assert.equals("", rest)
    end)
  end)

  describe("continue command", function()
    it("has continue command", function()
      assert.is_not_nil(commands.commands.continue)
    end)

    it("continue is in ask mode", function()
      assert.equals("ask", commands.commands.continue.mode)
    end)

    it("continue does not require selection", function()
      assert.is_false(commands.commands.continue.requires_selection or false)
    end)

    it("is_command recognises /continue", function()
      assert.is_true(commands.is_command("/continue"))
    end)

    it("parses /continue", function()
      local cmd, rest = commands.parse("/continue")
      assert.equals("continue", cmd)
      assert.equals("", rest)
    end)
  end)

  describe("context command", function()
    it("has context command", function()
      assert.is_not_nil(commands.commands.context)
    end)

    it("is_command recognises /context", function()
      assert.is_true(commands.is_command("/context"))
    end)
  end)

  describe("clear command", function()
    it("has clear command", function()
      assert.is_not_nil(commands.commands.clear)
    end)

    it("is_command recognises /clear", function()
      assert.is_true(commands.is_command("/clear"))
    end)
  end)

  describe("get_suggestions", function()
    it("returns matching commands", function()
      local suggestions = commands.get_suggestions("ex")
      assert.is_true(vim.tbl_contains(suggestions, "/explain"))
    end)

    it("returns empty for no matches", function()
      local suggestions = commands.get_suggestions("xyz")
      assert.equals(0, #suggestions)
    end)
  end)

  describe("get_help_text", function()
    it("returns non-empty help text", function()
      local help = commands.get_help_text()
      assert.is_true(#help > 0)
      assert.is_true(help:find("explain") ~= nil)
      assert.is_true(help:find("fix") ~= nil)
    end)

    it("includes compact, commit, continue, context, clear in help", function()
      local help = commands.get_help_text()
      assert.is_true(help:find("compact") ~= nil)
      assert.is_true(help:find("commit") ~= nil)
      assert.is_true(help:find("continue") ~= nil)
      assert.is_true(help:find("context") ~= nil)
      assert.is_true(help:find("clear") ~= nil)
    end)
  end)

  describe("register", function()
    it("registers custom command", function()
      commands.register("custom", {
        name = "custom",
        description = "Custom command",
        prompt = "Do something custom",
        mode = "ask",
      })

      local cmd = commands.get("custom")
      assert.is_not_nil(cmd)
      assert.equals("custom", cmd.name)
    end)
  end)
end)
