---Cursor Agent Backend for Curvim
---Implements the backend interface for Cursor's agent CLI

local interface = require("curvim.backends.interface")

local M = {}

M.name = "Cursor Agent"
M.supports_streaming = true
M.supports_resume = true

---Check if Cursor CLI is available
---@return boolean, string?
function M.check()
  local result = vim.fn.executable("agent")
  if result == 0 then
    return false, "CLI command 'agent' not found in PATH. Install Cursor and ensure 'agent' is available."
  end
  return true, nil
end

---Get Cursor CLI version
---@return string?
function M.get_version()
  local result = vim.fn.system("agent --version 2>/dev/null")
  if vim.v.shell_error == 0 then
    return vim.trim(result)
  end
  return nil
end

---Build command and arguments for a request
---@param config CurvimConfig
---@param request CurvimRequest
---@param session_id? string
---@return string, string[]
function M.build_command(config, request, session_id)
  local cfg = require("curvim.config")
  local command = config.cli.command or "agent"
  local args = {}

  -- Print mode for headless/script usage
  table.insert(args, "--print")

  -- Auto-approve MCP servers (configurable)
  if config.cli.auto_approve_mcp then
    table.insert(args, "--approve-mcps")
  end

  -- Force allow tools without confirmation (configurable)
  if config.cli.force_tools then
    table.insert(args, "--force")
  end

  -- Output format (text | json | stream-json)
  table.insert(args, "--output-format")
  table.insert(args, config.cli.output_format)

  -- Resume session if we have one (for conversation continuity)
  if session_id then
    table.insert(args, "--resume")
    table.insert(args, session_id)
    cfg.debug("Resuming session: %s", session_id:sub(1, 8))
  end

  -- Mode flag: only "ask" and "plan" are valid CLI modes
  -- "agent" is the default when no --mode is passed
  -- "debug" uses "ask" mode with extra context
  if request.mode == "ask" or request.mode == "plan" then
    table.insert(args, "--mode")
    table.insert(args, request.mode)
  elseif request.mode == "debug" then
    table.insert(args, "--mode")
    table.insert(args, "ask")
  end
  -- For "agent" mode, we don't pass --mode (it's the default)

  -- Model if specified
  if config.model then
    table.insert(args, "--model")
    table.insert(args, config.model)
  end

  -- Workspace (project root)
  if request.context.project_root then
    table.insert(args, "--workspace")
    table.insert(args, request.context.project_root)
  end

  -- Additional user args
  for _, arg in ipairs(config.cli.args) do
    table.insert(args, arg)
  end

  -- Build prompt with context
  local prompt = request.prompt

  -- Include file context in prompt if available (only for first message in session)
  if not session_id and request.context.file_path then
    prompt = string.format("File: %s\n\n%s", request.context.file_path, prompt)
  end

  -- Include selection in prompt if available
  if request.context.selection and request.context.selection.text then
    prompt = string.format(
      "%s\n\nSelected code (lines %d-%d):\n```\n%s\n```",
      prompt,
      request.context.selection.start_line,
      request.context.selection.end_line,
      request.context.selection.text
    )
  end

  -- Prompt as positional arg
  table.insert(args, "--")
  table.insert(args, prompt)

  return command, args
end

---Parse a line of stream-json output
---@param line string
---@return CurvimChunk?
function M.parse_line(line)
  if line == "" or line:match("^%s*$") then
    return nil
  end

  local ok, data = pcall(vim.json.decode, line)
  if not ok then
    -- Not JSON, might be plain text
    return nil
  end

  local msg_type = data.type
  
  -- Debug log all messages when debug mode is enabled
  local cfg = require("curvim.config")
  if cfg.is_debug() and msg_type then
    cfg.debug("CLI message type=%s, keys=%s", 
      msg_type or "nil", 
      table.concat(vim.tbl_keys(data), ","))
  end

  -- Handle system/init messages - extract session_id
  if msg_type == "system" then
    if data.session_id then
      return { type = "session", session_id = data.session_id }
    end
    return nil
  end

  -- Skip user echo
  if msg_type == "user" then
    return nil
  end

  -- Handle assistant message (the main response)
  if msg_type == "assistant" then
    local content = ""
    if data.message and data.message.content then
      for _, block in ipairs(data.message.content) do
        if block.type == "text" and block.text then
          content = content .. block.text
        end
      end
    end
    if content ~= "" then
      return { type = "text", content = content }
    end
    return nil
  end

  -- Handle result (final summary)
  if msg_type == "result" then
    if data.is_error then
      return { type = "error", content = data.result or "Unknown error" }
    end
    -- Result contains the same text as assistant, skip to avoid duplication
    return { type = "done" }
  end

  -- Handle thinking/streaming chunks
  if msg_type == "thinking" then
    local content = data.content or data.text or ""
    if content ~= "" then
      return { type = "thinking", content = content }
    end
    return nil
  end

  -- Handle text delta (streaming partial content)
  if msg_type == "text" or msg_type == "content" or msg_type == "delta" then
    local content = data.content or data.text or data.delta or ""
    if content ~= "" then
      return { type = "text", content = content }
    end
    return nil
  end

  -- Handle tool calls
  if msg_type == "tool_use" or msg_type == "tool_call" or msg_type == "tool" then
    local tool_name = data.name or data.tool_name or data.tool or "tool"
    local tool_input = nil
    
    -- Try to extract from nested structure
    if type(data.tool) == "table" then
      tool_name = data.tool.name or tool_name
      tool_input = data.tool.input or data.tool.arguments or data.tool.params
    end
    if type(data.message) == "table" then
      if data.message.name then
        tool_name = data.message.name
      end
      if data.message.input or data.message.arguments then
        tool_input = data.message.input or data.message.arguments
      end
    end
    
    -- Try direct fields
    tool_input = tool_input or data.input or data.arguments or data.params or data.parameters
    
    -- Try content array (Claude format)
    if not tool_input and data.content and type(data.content) == "table" then
      for _, block in ipairs(data.content) do
        if block.type == "tool_use" then
          tool_name = block.name or tool_name
          tool_input = block.input
          break
        end
      end
    end
    
    -- Debug log the raw data if debug mode is enabled
    local cfg = require("curvim.config")
    if cfg.is_debug() then
      cfg.debug("Tool call: %s, input: %s", tool_name, vim.inspect(tool_input or {}):sub(1, 200))
    end
    
    return {
      type = "tool_call",
      tool_name = tool_name,
      tool_input = tool_input,
    }
  end

  -- Handle tool results
  if msg_type == "tool_result" then
    return {
      type = "tool_result",
      tool_output = data.output or data.result,
    }
  end

  -- Handle file edits
  if msg_type == "file_edit" or msg_type == "edit" then
    return {
      type = "file_edit",
      file_path = data.file_path or data.path,
      diff = data.diff,
      original = data.original,
      modified = data.modified or data.new_content,
    }
  end

  -- Handle errors
  if msg_type == "error" then
    return { type = "error", content = data.message or data.error or "Unknown error" }
  end

  -- Ignore other message types
  return nil
end

---Parse full JSON response (non-streaming)
---@param output string
---@return CurvimChunk[], CurvimFileEdit[], string?
function M.parse_json_response(output)
  local ok, data = pcall(vim.json.decode, output)
  if not ok then
    return {}, {}, "Failed to parse JSON response"
  end

  local chunks = {}
  local file_edits = {}

  -- Extract text content
  if data.content or data.text or data.response then
    table.insert(chunks, {
      type = "text",
      content = data.content or data.text or data.response,
    })
  end

  -- Extract file edits
  if data.edits or data.file_edits then
    for _, edit in ipairs(data.edits or data.file_edits) do
      table.insert(file_edits, {
        file_path = edit.file_path or edit.path,
        original = edit.original or "",
        modified = edit.modified or edit.new_content or "",
        diff = edit.diff or "",
        status = "pending",
      })
    end
  end

  return chunks, file_edits, nil
end

---Extract session ID from a chunk
---@param chunk CurvimChunk
---@return string?
function M.get_session_id(chunk)
  if chunk.type == "session" then
    return chunk.session_id
  end
  return nil
end

-- Register this backend
interface.register("cursor", M)

return M


