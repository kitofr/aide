---Tests for aide.diff (Phase 5 — Inline conflict markers)
local diff = require("aide.diff")

describe("diff.should_use_inline", function()
  before_each(function()
    package.loaded["aide.config"] = nil
    package.loaded["aide.config"] = require("aide.config")
    require("aide.config").setup({})
  end)

  it("returns true when edits <= threshold (default 1)", function()
    local edits = { { file_path = "a.lua", original = "", modified = "", diff = "", status = "pending" } }
    assert.is_true(diff.should_use_inline(edits))
  end)

  it("returns false when edits > threshold", function()
    local edits = {
      { file_path = "a.lua", original = "", modified = "", diff = "", status = "pending" },
      { file_path = "b.lua", original = "", modified = "", diff = "", status = "pending" },
    }
    assert.is_false(diff.should_use_inline(edits))
  end)

  it("respects custom threshold of 2", function()
    require("aide.config").setup({ ui = { inline_diff_threshold = 2 } })
    local edits = {
      { file_path = "a.lua", original = "", modified = "", diff = "", status = "pending" },
      { file_path = "b.lua", original = "", modified = "", diff = "", status = "pending" },
    }
    assert.is_true(diff.should_use_inline(edits))
  end)

  it("returns false for empty edits list", function()
    assert.is_false(diff.should_use_inline({}))
  end)

  it("threshold of 0 always returns false", function()
    require("aide.config").setup({ ui = { inline_diff_threshold = 0 } })
    local edits = { { file_path = "a.lua", original = "", modified = "", diff = "", status = "pending" } }
    assert.is_false(diff.should_use_inline(edits))
  end)
end)

describe("diff.is_active", function()
  before_each(function()
    diff._active = {}
  end)

  it("returns false when no diff is active for a buffer", function()
    assert.is_false(diff.is_active(999))
  end)

  it("returns true when a diff is active", function()
    diff._active[42] = { buf = 42 }
    assert.is_true(diff.is_active(42))
  end)
end)
