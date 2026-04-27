---Mock backend for testing
---Allows tests to control backend responses without actually calling the CLI

local M = {}

---@class MockBackendConfig
---@field responses table[] List of responses to return in order
---@field delay_ms? number Optional delay before responding

---Create a new mock backend
---@param config MockBackendConfig
---@return table
function M.new(config)
  local mock = {
    _responses = config.responses or {},
    _response_index = 1,
    _delay_ms = config.delay_ms or 0,
    _calls = {}, -- Track all calls made
  }

  ---Mock run function
  ---@param request AideRequest
  ---@param callbacks table
  ---@param session_id? string
  function mock.run(request, callbacks, session_id)
    -- Record the call
    table.insert(mock._calls, {
      request = request,
      session_id = session_id,
      timestamp = os.time(),
    })

    -- Get next response
    local response = mock._responses[mock._response_index]
    mock._response_index = mock._response_index + 1

    if not response then
      callbacks.on_error("No more mock responses configured")
      return {
        handle = nil,
        cancelled = false,
        on_chunk = callbacks.on_chunk,
        on_complete = callbacks.on_complete,
        on_error = callbacks.on_error,
      }
    end

    -- Simulate async response
    vim.defer_fn(function()
      if response.error then
        callbacks.on_error(response.error)
      else
        -- Send chunks
        if response.chunks then
          for _, chunk in ipairs(response.chunks) do
            callbacks.on_chunk(chunk)
          end
        end

        -- Send completion
        callbacks.on_complete({
          success = true,
          mode = request.mode,
          chunks = response.chunks or {},
          file_edits = response.file_edits or {},
        })
      end
    end, mock._delay_ms)

    return {
      handle = nil,
      cancelled = false,
      on_chunk = callbacks.on_chunk,
      on_complete = callbacks.on_complete,
      on_error = callbacks.on_error,
    }
  end

  function mock.cancel()
    -- Mock cancel does nothing
  end

  function mock.is_running()
    return false
  end

  function mock.check_cli()
    return true, nil
  end

  ---Get all calls made to this mock
  function mock.get_calls()
    return mock._calls
  end

  ---Reset the mock state
  function mock.reset()
    mock._calls = {}
    mock._response_index = 1
  end

  return mock
end

---Create a simple success response
---@param text string Response text
---@return table
function M.success_response(text)
  return {
    chunks = {
      { type = "text", content = text },
    },
    file_edits = {},
  }
end

---Create a file edit response
---@param path string File path
---@param original string Original content
---@param modified string Modified content
---@return table
function M.file_edit_response(path, original, modified)
  return {
    chunks = {
      { type = "text", content = "Editing " .. path },
    },
    file_edits = {
      {
        file_path = path,
        original = original,
        modified = modified,
        diff = "mock diff",
        status = "pending",
      },
    },
  }
end

---Create an error response
---@param error_msg string
---@return table
function M.error_response(error_msg)
  return {
    error = error_msg,
  }
end

return M
