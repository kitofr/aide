---Cursor Agent Backend for Aide
---Implements the backend interface for Cursor's agent CLI

local interface = require("aide.backends.interface")

local M = {}

M.name = "Cursor Agent"
M.supports_streaming = true
M.supports_resume = true

---Check if Cursor CLI is available
---@return boolean, string?
function M.check()
  local result = vim.fn.executable("agent")
  if result == 0 then
    return false,
      "CLI command 'agent' not found in PATH. Install Cursor and ensure 'agent' is available."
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
---@param config AideConfig
---@param request AideRequest
---@param session_id? string
---@return string, string[]
function M.build_command(config, request, session_id)
  local cfg = require("aide.config")
  local command = config.cli.command or "agent"
  local args = {}

  -- Print mode for headless/script usage
  table.insert(args, "--print")

  -- Trust workspace (required for --print mode to work properly)
  table.insert(args, "--trust")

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
  -- When no --mode is passed, CLI has full tool access (agent/edit mode)
  -- This requires --print and --trust flags to enable file editing
  -- "debug" uses "ask" mode with extra context
  cfg.debug("Building command for mode: %s", request.mode)
  if request.mode == "ask" or request.mode == "plan" then
    table.insert(args, "--mode")
    table.insert(args, request.mode)
    cfg.debug("Using CLI mode: %s", request.mode)
  elseif request.mode == "debug" then
    table.insert(args, "--mode")
    table.insert(args, "ask")
    cfg.debug("Using CLI mode: ask (debug mode)")
  else
    -- For "agent" mode, don't pass --mode flag
    -- Combined with --print and --trust, this gives full tool access including edits
    cfg.debug("Using CLI full tool access (agent mode) for request mode: %s", request.mode)
  end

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
---@return AideChunk?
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
  local cfg = require("aide.config")

  -- Debug log when enabled
  if cfg.is_debug() then
    local keys = vim.tbl_keys(data)
    table.sort(keys)
    cfg.debug("CLI: type=%s keys=[%s]", msg_type or "nil", table.concat(keys, ","))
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
  -- This can contain both text and tool_use blocks
  if msg_type == "assistant" then
    local content = ""
    local tool_calls = {}

    if data.message and data.message.content then
      for _, block in ipairs(data.message.content) do
        if block.type == "text" and block.text then
          content = content .. block.text
        elseif block.type == "tool_use" then
          -- Extract tool call from content block
          table.insert(tool_calls, {
            name = block.name or "tool",
            input = block.input or {},
            id = block.id,
          })
        end
      end
    end

    -- If we have tool calls, return them as a batch
    if #tool_calls > 0 then
      return {
        type = "assistant_with_tools",
        content = content,
        tool_calls = tool_calls,
      }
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

  -- Handle tool calls - Cursor CLI format
  -- Format: { "type": "tool_call", "tool_call": { "readToolCall": { "args": {...} } } }
  if msg_type == "tool_call" then
    local tool_name = "tool"
    local tool_input = nil
    local subtype = data.subtype -- "started" or "completed"

    -- Extract from Cursor CLI tool_call structure
    if type(data.tool_call) == "table" then
      -- The tool name is the KEY in the tool_call object (e.g., "readToolCall", "grepToolCall")
      for key, value in pairs(data.tool_call) do
        if type(value) == "table" then
          -- Convert camelCase tool name to readable format
          -- readToolCall -> Read, grepToolCall -> Grep, etc.
          tool_name = key:gsub("ToolCall$", ""):gsub("^%l", string.upper)

          -- Extract args
          if value.args then
            tool_input = value.args
          end

          -- value.result is available for completed calls if needed in the future
          break
        end
      end
    end

    -- Fallback to other formats
    if tool_name == "tool" then
      tool_name = data.name or data.tool_name or data["function"] or "tool"
    end

    if cfg.is_debug() then
      cfg.debug(
        "Tool call parsed: name=%s, subtype=%s, has_input=%s",
        tool_name,
        subtype or "nil",
        tool_input and "yes" or "no"
      )
    end

    -- Only emit for "started" to avoid duplicates (completed has same info)
    if subtype == "completed" then
      return nil -- Skip completed, we already showed started
    end

    return {
      type = "tool_call",
      tool_name = tool_name,
      tool_input = tool_input,
    }
  end

  -- Handle tool_use format (Claude API format)
  if msg_type == "tool_use" or msg_type == "tool" then
    local tool_name = data.name or data.tool_name or "tool"
    local tool_input = data.input or data.arguments or data.params

    return {
      type = "tool_call",
      tool_name = tool_name,
      tool_input = tool_input,
    }
  end

  -- Handle tool_calls array (batch format)
  if data.tool_calls and type(data.tool_calls) == "table" and #data.tool_calls > 0 then
    local tools = {}
    for _, tc in ipairs(data.tool_calls) do
      local name = tc.name or (tc["function"] and tc["function"].name) or "tool"
      local input = tc.input or tc.arguments or (tc["function"] and tc["function"].arguments)
      -- Parse JSON string arguments
      if type(input) == "string" then
        local parse_ok, parsed = pcall(vim.json.decode, input)
        if parse_ok then
          input = parsed
        end
      end
      table.insert(tools, { name = name, input = input })
    end

    if #tools > 0 then
      return {
        type = "assistant_with_tools",
        content = data.content or "",
        tool_calls = tools,
      }
    end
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

  -- Fallback: Try to detect tool calls by looking for tool-related fields
  -- This catches cases where the type field uses an unexpected value
  local function find_tool_name(tbl, depth)
    if depth > 3 then
      return nil, nil
    end
    if type(tbl) ~= "table" then
      return nil, nil
    end

    -- Direct fields that indicate a tool name
    local name = tbl.name or tbl.tool_name or tbl.function_name
    local input = tbl.input or tbl.arguments or tbl.parameters or tbl.params

    if name and type(name) == "string" and name ~= "" then
      return name, input
    end

    -- Check nested tables
    for key, val in pairs(tbl) do
      if type(val) == "table" then
        local found_name, found_input = find_tool_name(val, depth + 1)
        if found_name then
          return found_name, found_input or input
        end
      end
    end

    return nil, nil
  end

  -- If we have any data with a name field that looks like a tool, treat it as a tool call
  local tool_name, tool_input = find_tool_name(data, 0)
  if tool_name and tool_name ~= "tool" then
    if cfg.is_debug() then
      cfg.debug("Fallback tool detection: %s", tool_name)
    end
    return {
      type = "tool_call",
      tool_name = tool_name,
      tool_input = tool_input,
    }
  end

  -- Ignore other message types
  return nil
end

---Parse full JSON response (non-streaming)
---@param output string
---@return AideChunk[], AideFileEdit[], string?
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
---@param chunk AideChunk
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
