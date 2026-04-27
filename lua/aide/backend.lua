---Backend Orchestrator for Aide
---Handles job spawning and delegates to configured backend for command building and parsing

-- Use vim.uv (0.10+) with fallback to vim.loop (0.9.x)
local uv = vim.uv or vim.loop

local config = require("aide.config")
local interface = require("aide.backends.interface")

-- Load available backends (they self-register)
require("aide.backends.cursor")

local M = {}

---@alias AideMode "ask"|"plan"|"agent"|"debug"

---@class AideRequest
---@field mode AideMode
---@field prompt string
---@field context AideContext

---@class AideChunk
---@field type "text"|"thinking"|"tool_call"|"tool_result"|"file_edit"|"error"|"session"|"done"
---@field content? string
---@field file_path? string
---@field diff? string
---@field original? string
---@field modified? string
---@field tool_name? string
---@field tool_input? table
---@field tool_output? string
---@field session_id? string

---@class AideResponse
---@field success boolean
---@field mode AideMode
---@field chunks AideChunk[]
---@field file_edits AideFileEdit[]
---@field error? string
---@field raw_output? string

---@class AideFileEdit
---@field file_path string
---@field original string
---@field modified string
---@field diff string
---@field status "pending"|"applied"|"rejected"

---@class AideJob
---@field handle? userdata
---@field on_chunk fun(chunk: AideChunk)
---@field on_complete fun(response: AideResponse)
---@field on_error fun(error: string)
---@field cancelled boolean

---@type AideJob?
M.current_job = nil

---Get the current backend module
---@return AideBackendModule?
local function get_backend()
  local cfg = config.get()
  local backend_name = cfg.backend or "cursor"
  return interface.get(backend_name)
end

---Check if the configured backend is available
---@return boolean, string?
function M.check_cli()
  local backend = get_backend()
  if not backend then
    local cfg = config.get()
    return false, string.format("Backend '%s' not found", cfg.backend or "cursor")
  end
  return backend.check()
end

---Get backend version
---@return string?
function M.get_version()
  local backend = get_backend()
  if backend and backend.get_version then
    return backend.get_version()
  end
  return nil
end

---Get backend name
---@return string
function M.get_backend_name()
  local backend = get_backend()
  return backend and backend.name or "Unknown"
end

---Run the CLI with streaming output
---@param request AideRequest
---@param callbacks table
---@param session_id? string
---@return AideJob
function M.run(request, callbacks, session_id)
  local cfg = config.get()
  local backend = get_backend()

  if not backend then
    local job = {
      handle = nil,
      on_chunk = callbacks.on_chunk or function() end,
      on_complete = callbacks.on_complete or function() end,
      on_error = callbacks.on_error or function() end,
      cancelled = false,
    }
    vim.schedule(function()
      job.on_error("Backend not found: " .. (cfg.backend or "cursor"))
    end)
    return job
  end

  local command, args = backend.build_command(cfg, request, session_id)

  local job = {
    handle = nil,
    on_chunk = callbacks.on_chunk or function() end,
    on_complete = callbacks.on_complete or function() end,
    on_error = callbacks.on_error or function() end,
    cancelled = false,
  }

  M.current_job = job

  local stdout_buffer = ""
  local stderr_buffer = ""
  local all_chunks = {}
  local file_edits = {}

  ---@param err string?
  ---@param data string?
  local function on_stdout(err, data)
    if err then
      return
    end
    if data and not job.cancelled then
      stdout_buffer = stdout_buffer .. data

      -- Process complete lines for streaming
      if cfg.cli.output_format == "stream-json" and backend.supports_streaming then
        while true do
          local newline_pos = stdout_buffer:find("\n")
          if not newline_pos then
            break
          end

          local line = stdout_buffer:sub(1, newline_pos - 1)
          stdout_buffer = stdout_buffer:sub(newline_pos + 1)

          local chunk = backend.parse_line(line)
          if chunk then
            table.insert(all_chunks, chunk)

            -- Collect file edits
            if chunk.type == "file_edit" then
              table.insert(file_edits, {
                file_path = chunk.file_path,
                original = chunk.original or "",
                modified = chunk.modified or "",
                diff = chunk.diff or "",
                status = "pending",
              })
            end

            -- Schedule callback on main thread
            vim.schedule(function()
              if not job.cancelled then
                job.on_chunk(chunk)
              end
            end)
          end
        end
      end
    end
  end

  ---@param err string?
  ---@param data string?
  local function on_stderr(err, data)
    if err then
      return
    end
    if data then
      stderr_buffer = stderr_buffer .. data
    end
  end

  ---@param result table
  local function on_exit(result)
    if job.cancelled then
      return
    end

    M.current_job = nil

    vim.schedule(function()
      -- Handle non-streaming JSON response
      if cfg.cli.output_format == "json" and backend.parse_json_response then
        local chunks, edits, parse_error = backend.parse_json_response(stdout_buffer)
        if parse_error then
          job.on_error(parse_error)
          return
        end
        all_chunks = chunks
        file_edits = edits

        -- Send chunks
        for _, chunk in ipairs(chunks) do
          job.on_chunk(chunk)
        end
      end

      -- Check for errors
      if result.code ~= 0 then
        local error_msg = stderr_buffer ~= "" and stderr_buffer
          or "CLI exited with code " .. result.code

        -- Provide helpful hints for common error codes
        if result.code == 143 then
          error_msg =
            "Timeout - task took too long. Press <S-CR> (Shift-Enter) or type /continue to resume, or break into smaller steps."
        elseif result.code == 137 then
          error_msg = "Out of memory - try a smaller task or increase system resources."
        elseif result.code == 130 then
          error_msg = "Cancelled by user."
        end

        job.on_error(error_msg)
        return
      end

      -- Complete
      local response = {
        success = true,
        mode = request.mode,
        chunks = all_chunks,
        file_edits = file_edits,
        raw_output = stdout_buffer,
      }

      job.on_complete(response)
    end)
  end

  -- Check CLI availability first
  local cli_ok, cli_error = M.check_cli()
  if not cli_ok then
    vim.schedule(function()
      job.on_error(cli_error)
    end)
    return job
  end

  -- Use vim.system for async execution (Neovim 0.10+)
  local has_vim_system = vim.system ~= nil

  if has_vim_system then
    local cmd = vim.list_extend({ command }, args)

    job.handle = vim.system(cmd, {
      stdout = on_stdout,
      stderr = on_stderr,
      text = true,
      timeout = cfg.cli.timeout,
    }, on_exit)
  else
    -- Fallback to uv.spawn for older Neovim
    local stdout = uv.new_pipe(false)
    local stderr = uv.new_pipe(false)

    local handle
    local timeout_timer = nil

    handle = uv.spawn(command, {
      args = args,
      stdio = { nil, stdout, stderr },
    }, function(code, signal)
      if timeout_timer then
        timeout_timer:stop()
        timeout_timer:close()
        timeout_timer = nil
      end
      stdout:close()
      stderr:close()
      handle:close()
      on_exit({ code = code, signal = signal })
    end)

    if not handle then
      vim.schedule(function()
        job.on_error("Failed to spawn CLI process")
      end)
      return job
    end

    -- Apply timeout (same as vim.system path uses cfg.cli.timeout)
    local timeout_ms = cfg.cli.timeout
    if timeout_ms and timeout_ms > 0 then
      timeout_timer = uv.new_timer()
      timeout_timer:start(timeout_ms, 0, function()
        timeout_timer:close()
        timeout_timer = nil
        if handle and not handle:is_closing() then
          handle:kill("sigterm")
          vim.schedule(function()
            job.on_error("CLI process timed out after " .. timeout_ms .. "ms")
          end)
        end
      end)
    end

    stdout:read_start(function(err, data)
      on_stdout(err, data)
    end)

    stderr:read_start(function(err, data)
      on_stderr(err, data)
    end)

    job.handle = handle
  end

  return job
end

---Cancel the current running job
function M.cancel()
  if M.current_job then
    M.current_job.cancelled = true

    if M.current_job.handle then
      if type(M.current_job.handle.kill) == "function" then
        -- vim.system handle
        M.current_job.handle:kill("sigterm")
      elseif type(M.current_job.handle.close) == "function" then
        -- uv handle
        M.current_job.handle:close()
      end
    end

    M.current_job = nil
  end
end

---Check if a job is currently running
---@return boolean
function M.is_running()
  return M.current_job ~= nil and not M.current_job.cancelled
end

---List available backends
---@return string[]
function M.list_backends()
  return interface.list()
end

return M
