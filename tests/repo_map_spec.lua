describe("aide.repo_map", function()
  local repo_map

  before_each(function()
    repo_map = require("aide.repo_map")
    repo_map.clear()
  end)

  describe("build", function()
    it("returns a string", function()
      local result = repo_map.build(vim.fn.getcwd())
      assert.is_string(result)
    end)

    it("returns empty string for non-existent directory", function()
      local result = repo_map.build("/tmp/aide-test-nonexistent-" .. os.time())
      assert.equals("", result)
    end)

    it("includes 'Project structure:' header when files exist", function()
      local result = repo_map.build(vim.fn.getcwd())
      -- Our own project has Lua files with definitions
      if result ~= "" then
        assert.truthy(result:match("^Project structure:"))
      end
    end)

    it("extracts Lua definitions from our own codebase", function()
      local result = repo_map.build(vim.fn.getcwd())
      -- The aide codebase has many M.xxx functions
      if result ~= "" then
        -- Should find at least one of our module files
        assert.truthy(
          result:match("lua/aide/") or result:match("init.lua"),
          "should include lua/aide/ files"
        )
      end
    end)
  end)

  describe("get (caching)", function()
    it("returns same result on second call (cached)", function()
      local root = vim.fn.getcwd()
      local first = repo_map.get(root)
      local second = repo_map.get(root)
      assert.equals(first, second)
    end)

    it("returns fresh result after invalidate", function()
      local root = vim.fn.getcwd()
      repo_map.get(root) -- populate cache
      repo_map.invalidate(root)
      -- Cache should be empty now
      assert.is_nil(repo_map._cache[root])
    end)
  end)

  describe("clear", function()
    it("removes all cached data", function()
      local root = vim.fn.getcwd()
      repo_map.get(root)
      assert.truthy(repo_map._cache[root])

      repo_map.clear()
      assert.is_nil(repo_map._cache[root])
      assert.is_nil(repo_map._cache_time[root])
    end)
  end)

  describe("limits", function()
    it("respects max_chars limit", function()
      local result = repo_map.build(vim.fn.getcwd())
      if result ~= "" then
        assert.is_true(#result <= repo_map._max_chars + 200) -- header + some slack
      end
    end)
  end)
end)
