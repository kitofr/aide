local project = require("curvim.project")

describe("curvim.project", function()
  before_each(function()
    -- Clear cache before each test
    project.clear_cache()
  end)

  describe("cache", function()
    it("starts empty", function()
      assert.equals(0, vim.tbl_count(project.cache))
    end)

    it("can be cleared", function()
      project.cache["/some/path"] = { instructions = "test" }
      project.clear_cache()
      assert.equals(0, vim.tbl_count(project.cache))
    end)
  end)

  describe("load", function()
    it("returns nil for non-existent project", function()
      local config = project.load("/non/existent/path")
      assert.is_nil(config)
    end)

    it("caches results", function()
      -- First call
      project.load("/some/path")
      -- Should be cached (even if nil)
      assert.is_not_nil(project.cache["/some/path"])
    end)
  end)

  describe("has_config", function()
    it("returns false for projects without config", function()
      local has, filepath = project.has_config("/non/existent/path")
      assert.is_false(has)
      assert.is_nil(filepath)
    end)
  end)
end)
