local agents = require("aide.agents")

---Create a temporary directory for tests
---@return string path
local function tmpdir()
  local path = vim.fn.tempname()
  vim.fn.mkdir(path, "p")
  return path
end

---Read a file's contents
---@param path string
---@return string?
local function read_file(path)
  local f = io.open(path, "r")
  if not f then
    return nil
  end
  local content = f:read("*a")
  f:close()
  return content
end

describe("aide.agents", function()
  describe("agents_dir", function()
    it("appends /.agents to project root", function()
      assert.equals("/my/project/.agents", agents.agents_dir("/my/project"))
    end)
  end)

  describe("has_agents_dir", function()
    it("returns false for a directory without .agents/", function()
      local root = tmpdir()
      assert.is_false(agents.has_agents_dir(root))
    end)

    it("returns true when .agents/ exists", function()
      local root = tmpdir()
      vim.fn.mkdir(root .. "/.agents", "p")
      assert.is_true(agents.has_agents_dir(root))
    end)
  end)

  describe("init", function()
    it("creates the expected directory structure", function()
      local root = tmpdir()
      local ok, created = agents.init(root)
      assert.is_true(ok)
      assert.is_true(#created > 0)

      -- sessions/ and context/ must exist
      assert.equals(1, vim.fn.isdirectory(root .. "/.agents/sessions"))
      assert.equals(1, vim.fn.isdirectory(root .. "/.agents/context"))
    end)

    it("creates SKILL.md, WORKFLOW.md, TESTING.md, PREREQUISITES.md", function()
      local root = tmpdir()
      agents.init(root)

      -- Find the skill dir (language-specific)
      local skill_dirs = vim.fn.glob(root .. "/.agents/skills/*", false, true)
      assert.is_true(#skill_dirs > 0)
      local skill_dir = skill_dirs[1]

      assert.equals(1, vim.fn.filereadable(skill_dir .. "/SKILL.md"))
      assert.equals(1, vim.fn.filereadable(skill_dir .. "/WORKFLOW.md"))
      assert.equals(1, vim.fn.filereadable(skill_dir .. "/TESTING.md"))
      assert.equals(1, vim.fn.filereadable(skill_dir .. "/PREREQUISITES.md"))
    end)

    it("creates a context starter file", function()
      local root = tmpdir()
      agents.init(root)
      assert.equals(1, vim.fn.filereadable(root .. "/.agents/context/00-project.md"))
    end)

    it("is idempotent — does not overwrite existing files by default", function()
      local root = tmpdir()
      agents.init(root)

      -- Write a sentinel value into one of the files
      local ctx_file = root .. "/.agents/context/00-project.md"
      local f = io.open(ctx_file, "w")
      assert.is_not_nil(f)
      f:write("SENTINEL")
      f:close()

      -- Second init should not overwrite
      agents.init(root)
      local content = read_file(ctx_file)
      assert.equals("SENTINEL", content)
    end)

    it("overwrites existing files when force = true", function()
      local root = tmpdir()
      agents.init(root)

      local ctx_file = root .. "/.agents/context/00-project.md"
      local f = io.open(ctx_file, "w")
      assert.is_not_nil(f)
      f:write("SENTINEL")
      f:close()

      agents.init(root, { force = true })
      local content = read_file(ctx_file)
      assert.is_not_nil(content)
      assert.not_equals("SENTINEL", content)
    end)

    it("adds .agents/sessions/ to .gitignore", function()
      local root = tmpdir()
      agents.init(root)
      local gi = read_file(root .. "/.gitignore") or ""
      assert.is_truthy(gi:match("%.agents/sessions"))
    end)

    it("does not duplicate .gitignore entry on repeated init", function()
      local root = tmpdir()
      agents.init(root)
      agents.init(root, { force = true })
      local gi = read_file(root .. "/.gitignore") or ""
      local count = select(2, gi:gsub("%.agents/sessions", ""))
      assert.equals(1, count)
    end)
  end)

  describe("get_context", function()
    it("returns empty string when .agents/context/ does not exist", function()
      local root = tmpdir()
      assert.equals("", agents.get_context(root))
    end)

    it("returns empty string when context dir has no .md files", function()
      local root = tmpdir()
      vim.fn.mkdir(root .. "/.agents/context", "p")
      assert.equals("", agents.get_context(root))
    end)

    it("returns combined content of .md files", function()
      local root = tmpdir()
      vim.fn.mkdir(root .. "/.agents/context", "p")

      local f1 = io.open(root .. "/.agents/context/00-a.md", "w")
      assert.is_not_nil(f1)
      f1:write("Hello from A")
      f1:close()

      local f2 = io.open(root .. "/.agents/context/01-b.md", "w")
      assert.is_not_nil(f2)
      f2:write("Hello from B")
      f2:close()

      local result = agents.get_context(root)
      assert.is_truthy(result:match("Hello from A"))
      assert.is_truthy(result:match("Hello from B"))
    end)

    it("skips files with only whitespace", function()
      local root = tmpdir()
      vim.fn.mkdir(root .. "/.agents/context", "p")

      local f = io.open(root .. "/.agents/context/00-empty.md", "w")
      assert.is_not_nil(f)
      f:write("   \n  \n")
      f:close()

      assert.equals("", agents.get_context(root))
    end)

    it("loads files in sorted (deterministic) order", function()
      local root = tmpdir()
      vim.fn.mkdir(root .. "/.agents/context", "p")

      for _, name in ipairs({ "02-c.md", "00-a.md", "01-b.md" }) do
        local f = io.open(root .. "/.agents/context/" .. name, "w")
        assert.is_not_nil(f)
        f:write("content-" .. name)
        f:close()
      end

      local result = agents.get_context(root)
      local pos_a = result:find("00%-a")
      local pos_b = result:find("01%-b")
      local pos_c = result:find("02%-c")
      assert.is_truthy(pos_a < pos_b and pos_b < pos_c)
    end)
  end)

  describe("log_session", function()
    it("does nothing when .agents/ does not exist", function()
      local root = tmpdir()
      -- Should not error
      assert.has_no.errors(function()
        agents.log_session({
          mode = "ask",
          prompt = "test prompt",
          project_root = root,
          duration = 5,
          success = true,
        })
      end)
      -- sessions dir should not be created
      assert.equals(0, vim.fn.isdirectory(root .. "/.agents/sessions"))
    end)

    it("creates a dated log file when .agents/ exists", function()
      local root = tmpdir()
      agents.init(root)

      agents.log_session({
        mode = "agent",
        prompt = "refactor the auth module",
        project_root = root,
        duration = 42,
        success = true,
        files_changed = { "src/auth.ts" },
      })

      local date = os.date("%Y-%m-%d")
      local log_path = root .. "/.agents/sessions/" .. date .. ".md"
      assert.equals(1, vim.fn.filereadable(log_path))

      local content = read_file(log_path) or ""
      assert.is_truthy(content:match("Agent"))
      assert.is_truthy(content:match("refactor the auth module"))
      assert.is_truthy(content:match("src/auth.ts"))
      assert.is_truthy(content:match("complete"))
    end)

    it("marks failed sessions as failed", function()
      local root = tmpdir()
      agents.init(root)

      agents.log_session({
        mode = "ask",
        prompt = "broken prompt",
        project_root = root,
        duration = 2,
        success = false,
      })

      local date = os.date("%Y-%m-%d")
      local log_path = root .. "/.agents/sessions/" .. date .. ".md"
      local content = read_file(log_path) or ""
      assert.is_truthy(content:match("failed"))
    end)

    it("appends multiple entries to the same day file", function()
      local root = tmpdir()
      agents.init(root)

      for i = 1, 3 do
        agents.log_session({
          mode = "ask",
          prompt = "prompt " .. i,
          project_root = root,
          success = true,
        })
      end

      local date = os.date("%Y-%m-%d")
      local log_path = root .. "/.agents/sessions/" .. date .. ".md"
      local content = read_file(log_path) or ""
      local count = select(2, content:gsub("## ", ""))
      assert.equals(3, count)
    end)
  end)

  describe("describe_context", function()
    it("returns a helpful message when no context dir exists", function()
      local root = tmpdir()
      local msg = agents.describe_context(root)
      assert.is_truthy(msg:match("No .agents/context/"))
    end)

    it("lists files when context dir has content", function()
      local root = tmpdir()
      vim.fn.mkdir(root .. "/.agents/context", "p")

      local f = io.open(root .. "/.agents/context/00-project.md", "w")
      assert.is_not_nil(f)
      f:write("Some project context here")
      f:close()

      local msg = agents.describe_context(root)
      assert.is_truthy(msg:match("00%-project%.md"))
    end)
  end)
end)
