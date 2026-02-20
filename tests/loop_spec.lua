---Tests for aide.loop (Phase 8 — Wiggum loop)
local loop = require("aide.loop")

describe("loop.parse_tasks", function()
  it("returns empty list for no task lines", function()
    local tasks = loop.parse_tasks({ "# Title", "", "Some paragraph." })
    assert.equals(0, #tasks)
  end)

  it("parses unchecked tasks", function()
    local tasks = loop.parse_tasks({
      "- [ ] First task",
      "- [ ] Second task",
    })
    assert.equals(2, #tasks)
    assert.equals("First task", tasks[1].text)
    assert.equals(false, tasks[1].done)
    assert.equals(0, tasks[1].line)
  end)

  it("parses checked tasks as done", function()
    local tasks = loop.parse_tasks({
      "- [x] Already done",
      "- [X] Also done (uppercase)",
    })
    assert.equals(2, #tasks)
    assert.is_true(tasks[1].done)
    assert.is_true(tasks[2].done)
  end)

  it("parses mixed list correctly", function()
    local tasks = loop.parse_tasks({
      "- [x] Done task",
      "- [ ] Pending task",
      "- [ ] Another pending",
    })
    assert.equals(3, #tasks)
    assert.is_true(tasks[1].done)
    assert.is_false(tasks[2].done)
    assert.is_false(tasks[3].done)
  end)

  it("supports asterisk bullets", function()
    local tasks = loop.parse_tasks({
      "* [ ] Asterisk bullet",
    })
    assert.equals(1, #tasks)
    assert.equals("Asterisk bullet", tasks[1].text)
  end)

  it("ignores non-checkbox lines", function()
    local tasks = loop.parse_tasks({
      "# Header",
      "- Not a checkbox",
      "  plain indent",
      "- [ ] Real task",
    })
    assert.equals(1, #tasks)
  end)

  it("records correct 0-based line index", function()
    local tasks = loop.parse_tasks({
      "# Title",
      "- [ ] First",
      "- [ ] Second",
    })
    -- "First" is at line index 1 (0-based = index 1 in the array)
    assert.equals(1, tasks[1].line)
    assert.equals(2, tasks[2].line)
  end)

  it("preserves the raw source line", function()
    local line = "- [ ] Do the thing"
    local tasks = loop.parse_tasks({ line })
    assert.equals(line, tasks[1].raw)
  end)

  it("strips spec-kit task IDs (T001)", function()
    local tasks = loop.parse_tasks({ "- [ ] T001 Implement feature X" })
    assert.equals("Implement feature X", tasks[1].text)
  end)

  it("strips [P] parallel markers", function()
    local tasks = loop.parse_tasks({ "- [ ] [P] Parallel task" })
    assert.equals("Parallel task", tasks[1].text)
  end)

  it("strips story IDs like [US1]", function()
    local tasks = loop.parse_tasks({ "- [ ] [US1] User story task" })
    assert.equals("User story task", tasks[1].text)
  end)
end)

describe("loop.pending_tasks", function()
  it("returns only undone tasks", function()
    local tasks = loop.parse_tasks({
      "- [x] Done",
      "- [ ] Pending 1",
      "- [ ] Pending 2",
    })
    local pending = loop.pending_tasks(tasks)
    assert.equals(2, #pending)
    assert.equals("Pending 1", pending[1].text)
    assert.equals("Pending 2", pending[2].text)
  end)

  it("returns empty list when all tasks are done", function()
    local tasks = loop.parse_tasks({
      "- [x] Done 1",
      "- [x] Done 2",
    })
    assert.equals(0, #loop.pending_tasks(tasks))
  end)

  it("returns all tasks when none are done", function()
    local tasks = loop.parse_tasks({
      "- [ ] Task A",
      "- [ ] Task B",
    })
    assert.equals(2, #loop.pending_tasks(tasks))
  end)
end)

describe("loop state", function()
  before_each(function()
    -- ensure no residual state between tests
    loop._state = nil
  end)

  it("is_running returns false when idle", function()
    assert.is_false(loop.is_running())
  end)

  it("pending_count returns 0 when idle", function()
    assert.equals(0, loop.pending_count())
  end)

  it("stop() is safe when no loop is running", function()
    assert.has_no.errors(function()
      loop.stop()
    end)
  end)
end)

describe("loop.resolve_source", function()
  it("returns error when no source is found and no args given", function()
    -- Stub context module to return a temp dir with no task files
    local tmpdir = vim.fn.tempname()
    vim.fn.mkdir(tmpdir, "p")
    package.loaded["aide.context"] = {
      get_project_root = function()
        return tmpdir
      end,
    }
    local _, _, _, err = loop.resolve_source(nil)
    assert.is_not_nil(err)
    package.loaded["aide.context"] = nil
  end)

  it("reads an explicit file path", function()
    local tmpfile = vim.fn.tempname() .. ".md"
    vim.fn.writefile({ "- [ ] Task from file" }, tmpfile)
    local _, file, lines, err = loop.resolve_source(tmpfile)
    assert.is_nil(err)
    assert.equals(tmpfile, file)
    assert.equals(1, #lines)
    vim.fn.delete(tmpfile)
  end)

  it("returns error for non-existent explicit file", function()
    local bad_path = "/tmp/aide_nonexistent_xyz_loop.md"
    vim.fn.delete(bad_path)
    local _, _, _, err = loop.resolve_source(bad_path)
    assert.is_not_nil(err)
    assert.is_true(err:find("Cannot read file") ~= nil)
  end)
end)
