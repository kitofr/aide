---Model Selection
---Handles model fetching and selection UI
---
---Responsibilities:
--- - Fetch available models from CLI
--- - Parse model list output
--- - Show model picker UI
--- - Format model display names
---
---Does NOT handle:
--- - State storage (caller's responsibility)
--- - Configuration updates (caller's responsibility)
---
---@module aide.ui.model_picker

local M = {}

---Parse model list lines from CLI output
---Format: "model-id - Display Name (current, default)"
---@param lines string[] Raw lines from CLI
---@return table[] models List of {id, name, current} tables
---@return string? current_id Current model ID if found
function M.parse_model_lines(lines)
  local models = {}
  local current = nil

  for _, line in ipairs(lines) do
    -- Parse lines like "opus-4.5-thinking - Claude 4.5 Opus (Thinking)  (current, default)"
    local id, name = line:match("^([%w%-%.]+)%s+%-%s+(.+)$")
    if id and name then
      local is_current = name:match("%(current") ~= nil
      name = name:gsub("%s*%(current[^)]*%)", ""):gsub("%s*%(default[^)]*%)", "")
      name = vim.trim(name)

      table.insert(models, { id = id, name = name, current = is_current })

      if is_current then
        current = id
      end
    end
  end

  return models, current
end

---Fetch available models from CLI (async, non-blocking)
---@param callback fun(models: table[], current: string?) Callback with models and current ID
function M.fetch_models(callback)
  local stdout_data = {}

  vim.fn.jobstart({ "agent", "--list-models" }, {
    stdout_buffered = true,
    on_stdout = function(_, data)
      if data then
        for _, line in ipairs(data) do
          if line ~= "" then
            table.insert(stdout_data, line)
          end
        end
      end
    end,
    on_exit = function(_, exit_code)
      vim.schedule(function()
        if exit_code ~= 0 then
          callback({}, nil)
          return
        end

        local models, current = M.parse_model_lines(stdout_data)
        callback(models, current)
      end)
    end,
  })
end

---Format model display name (shorten common patterns)
---@param full_name string Full model name
---@return string short_name Shortened display name
function M.format_display_name(full_name)
  local short = full_name:gsub("%(Thinking%)", ""):gsub("Claude ", ""):gsub("GPT%-", "")
  return vim.trim(short)
end

---Get display name from model ID in list
---@param model_id string Model ID to lookup
---@param models table[] List of model objects
---@return string display_name Display name or the ID if not found
function M.get_display_name(model_id, models)
  for _, model in ipairs(models) do
    if model.id == model_id then
      return M.format_display_name(model.name)
    end
  end
  return model_id
end

---Show model picker UI (uses vim.ui.select)
---@param models table[] List of models
---@param on_select fun(model_id: string?) Callback when model is selected
function M.show_picker(models, on_select)
  if #models == 0 then
    vim.notify("Aide: No models available", vim.log.levels.WARN)
    return
  end

  local items = {}
  local lookup = {}

  for _, model in ipairs(models) do
    local display = model.name
    if model.current then
      display = display .. " (current)"
    end
    table.insert(items, display)
    lookup[display] = model.id
  end

  vim.ui.select(items, {
    prompt = "Select Model:",
  }, function(choice)
    if choice then
      on_select(lookup[choice])
    else
      on_select(nil)
    end
  end)
end

---Fetch and show model picker (convenience function)
---@param on_select fun(model_id: string?) Callback when model is selected
function M.pick_model(on_select)
  vim.notify("Aide: Fetching models...", vim.log.levels.INFO)

  M.fetch_models(function(models)
    if #models == 0 then
      vim.notify("Aide: Could not fetch models", vim.log.levels.WARN)
      return
    end

    M.show_picker(models, on_select)
  end)
end

return M
