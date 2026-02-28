---Token estimation utilities
---Uses a character-based heuristic: 1 token ≈ 4 characters (GPT-style average).
---This is intentionally rough — the goal is a useful ballpark, not precision.
---@module aide.tokens

local M = {}

---Estimated characters per token (GPT-4 average for English + code mix)
local CHARS_PER_TOKEN = 4

---Estimate the number of tokens in a string
---@param text string
---@return number tokens Estimated token count (integer)
function M.estimate(text)
  if not text or text == "" then
    return 0
  end
  return math.ceil(#text / CHARS_PER_TOKEN)
end

---Format a token count for display
---@param count number
---@return string  e.g. "~320 tok", "~1.2k tok", "~2.4M tok"
function M.format(count)
  if count < 1000 then
    return string.format("~%d tok", count)
  elseif count < 1000000 then
    return string.format("~%.1fk tok", count / 1000)
  else
    return string.format("~%.1fM tok", count / 1000000)
  end
end

---Check whether a token count exceeds the configured budget
---@param count number
---@return boolean over_budget
---@return number budget The configured limit
function M.over_budget(count)
  local cfg = require("aide.config").get()
  local budget = (cfg.context_budget or 100000)
  return count > budget, budget
end

---Estimate tokens for the full prompt that will be sent (text + repo map header)
---@param prompt string User-visible prompt text
---@param context_prefix? string Extra context prepended by the pipeline (repo map, agents, etc.)
---@return number
function M.estimate_prompt(prompt, context_prefix)
  return M.estimate((context_prefix or "") .. (prompt or ""))
end

return M
