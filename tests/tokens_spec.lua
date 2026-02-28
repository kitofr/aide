---Tests for aide.tokens (Phase 4 — Token awareness)
local tokens = require("aide.tokens")

describe("tokens.estimate", function()
  it("returns 0 for empty string", function()
    assert.equals(0, tokens.estimate(""))
  end)

  it("returns 0 for nil", function()
    assert.equals(0, tokens.estimate(nil))
  end)

  it("estimates based on character count / 4", function()
    -- 8 chars → ceil(8/4) = 2
    assert.equals(2, tokens.estimate("abcdefgh"))
  end)

  it("rounds up fractional tokens", function()
    -- 5 chars → ceil(5/4) = 2
    assert.equals(2, tokens.estimate("hello"))
  end)

  it("returns positive value for real text", function()
    local count = tokens.estimate("Fix the authentication bug in auth.ts")
    assert.is_true(count > 0)
  end)
end)

describe("tokens.format", function()
  it("formats small counts without suffix", function()
    assert.equals("~42 tok", tokens.format(42))
  end)

  it("formats exactly 999 without k suffix", function()
    assert.equals("~999 tok", tokens.format(999))
  end)

  it("formats thousands with k suffix", function()
    local result = tokens.format(1200)
    assert.is_true(result:find("k tok") ~= nil)
  end)

  it("formats 1000 as 1.0k tok", function()
    assert.equals("~1.0k tok", tokens.format(1000))
  end)

  it("formats millions with M suffix", function()
    local result = tokens.format(1500000)
    assert.is_true(result:find("M tok") ~= nil)
  end)
end)

describe("tokens.over_budget", function()
  before_each(function()
    -- Reset config to defaults
    package.loaded["aide.config"] = nil
    package.loaded["aide.config"] = require("aide.config")
    require("aide.config").setup({})
  end)

  it("returns false when under default budget (100k)", function()
    local over, _ = tokens.over_budget(50000)
    assert.is_false(over)
  end)

  it("returns false at exactly the budget", function()
    local over, _ = tokens.over_budget(100000)
    assert.is_false(over)
  end)

  it("returns true when over budget", function()
    local over, _ = tokens.over_budget(100001)
    assert.is_true(over)
  end)

  it("returns the budget as second value", function()
    local _, budget = tokens.over_budget(1)
    assert.equals(100000, budget)
  end)
end)

describe("tokens.estimate_prompt", function()
  it("adds context prefix to estimate", function()
    local base = tokens.estimate("hello world")
    local with_prefix = tokens.estimate_prompt("hello world", "extra context here:")
    assert.is_true(with_prefix > base)
  end)

  it("handles nil prefix gracefully", function()
    local count = tokens.estimate_prompt("hello", nil)
    assert.equals(tokens.estimate("hello"), count)
  end)
end)
