---Curvim - Cursor Agent workflows in Neovim
---@module curvim

local M = {}

M._initialized = false

---Setup curvim with user configuration
---@param opts? table User configuration options
function M.setup(opts)
  if M._initialized then
    return
  end

  -- Load and setup config
  local config = require("curvim.config")
  config.setup(opts)

  -- Initialize session manager
  local session = require("curvim.session")
  session.init()

  -- Setup highlights
  local ui = require("curvim.ui")
  ui.setup_highlights()

  -- Setup inline module
  local inline = require("curvim.inline")
  inline.setup()

  -- Note: Telescope extension is at lua/telescope/_extensions/curvim.lua
  -- After creating new files, restart Neovim for Lua loader to pick them up
  -- Or use the commands: :CurvimSessions, :CurvimActions, :CurvimHistory, :CurvimReferences

  -- Setup global keymaps
  M.setup_keymaps()

  M._initialized = true
end

---Setup global keymaps
function M.setup_keymaps()
  local config = require("curvim.config")
  local cfg = config.get()

  -- Global toggle keymap
  if cfg.keymaps.toggle then
    vim.keymap.set("n", cfg.keymaps.toggle, function()
      M.toggle()
    end, { noremap = true, silent = true, desc = "Toggle Curvim panel" })

    vim.keymap.set("v", cfg.keymaps.toggle, function()
      -- Exit visual mode first to set marks
      local esc = vim.api.nvim_replace_termcodes("<Esc>", true, false, true)
      vim.api.nvim_feedkeys(esc, "x", false)
      M.toggle()
    end, { noremap = true, silent = true, desc = "Toggle Curvim panel with selection" })
  end
end

---Run a query in the specified mode
---@param mode "ask"|"plan"|"agent"
---@param prompt string
function M.run(mode, prompt)
  local backend = require("curvim.backend")
  local ui = require("curvim.ui")
  local context = require("curvim.context")
  local session = require("curvim.session")
  local review = require("curvim.review")
  local config = require("curvim.config")
  local references = require("curvim.references")
  local multifile = require("curvim.multifile")
  local project = require("curvim.project")

  -- Check CLI availability
  local ok, err = backend.check_cli()
  if not ok then
    vim.notify("Curvim: " .. err, vim.log.levels.ERROR)
    return
  end

  -- Cancel any existing job
  if backend.is_running() then
    backend.cancel()
  end

  -- Get context
  local ctx = context.get_context(nil, mode == "agent")

  -- Expand @file references in prompt
  local file_expanded_prompt, refs = references.expand(prompt, ctx.project_root)
  if #refs > 0 then
    prompt = file_expanded_prompt
  end

  -- Include multi-file context if files are added
  local mf_context = multifile.build_context()
  if mf_context ~= "" then
    prompt = mf_context .. "\n\n" .. prompt
  end

  -- Include project-level instructions if available
  local project_instructions = project.get_instructions(ctx.project_root)
  if project_instructions and project_instructions ~= "" then
    prompt = "Project Instructions:\n" .. project_instructions .. "\n\n---\n\n" .. prompt
  end

  -- Include debug context if in debug mode
  if mode == "debug" then
    local debug_context = {}
    
    -- Add diagnostics for current file
    if ctx.file_path then
      local buf = vim.fn.bufnr(ctx.file_path)
      if buf ~= -1 then
        local diagnostics = vim.diagnostic.get(buf)
        if #diagnostics > 0 then
          table.insert(debug_context, "Diagnostics (" .. #diagnostics .. "):")
          for i, diag in ipairs(diagnostics) do
            if i <= 10 then -- Limit to first 10
              local severity = ({ "ERROR", "WARN", "INFO", "HINT" })[diag.severity] or "?"
              table.insert(debug_context, string.format("  Line %d [%s]: %s", diag.lnum + 1, severity, diag.message))
            end
          end
          if #diagnostics > 10 then
            table.insert(debug_context, "  ... and " .. (#diagnostics - 10) .. " more")
          end
          table.insert(debug_context, "")
        end
      end
    end
    
    -- Add buffer info
    table.insert(debug_context, "File: " .. (ctx.file_path or "unnamed"))
    table.insert(debug_context, "Filetype: " .. (ctx.file_type or "none"))
    table.insert(debug_context, "Project: " .. ctx.project_root)
    table.insert(debug_context, "")
    
    if #debug_context > 0 then
      prompt = "Debug Context:\n" .. table.concat(debug_context, "\n") .. "\n---\n\n" .. prompt
    end
  end

  -- Get existing session ID for continuity
  local session_id = session.get(ctx.project_root)

  -- Ensure UI is open
  if not ui.is_open() then
    ui.open(mode)
  else
    ui.set_mode(mode)
  end

  -- Set context for display in winbar
  ui.set_context(ctx)

  -- Clear previous output and show thinking/busy state
  ui.clear()
  ui.set_busy(true, "starting")
  ui.set_thinking(true)

  -- Add user message to history
  session.add_to_history(ctx.project_root, {
    role = "user",
    content = prompt,
    mode = mode,
  })
  ui.increment_message_count()

  -- Show user prompt in UI
  local cfg = config.get()
  ui.append_line(cfg.ui.icons[mode] .. " You:")
  ui.append_line(prompt)
  ui.append_line("")

  -- Expand @mcp: references
  local mcp = require("curvim.mcp")
  prompt = mcp.expand_references(prompt)

  -- Create request
  ---@type CurvimRequest
  local request = {
    mode = mode,
    prompt = prompt,
    context = ctx,
  }

  -- Track state for streaming
  local is_thinking = false
  local has_response = false
  local last_tool = nil
  local tool_count = 0

  -- Run the backend with session ID
  backend.run(request, {
    ---@param chunk CurvimChunk
    on_chunk = function(chunk)
      if chunk.type == "text" then
        local content = chunk.content or ""
        if content ~= "" then
          -- If we were thinking, end thinking section and add separator
          if is_thinking and not has_response then
            ui.end_thinking()
            ui.append_line("")
            ui.append_line("───────────────────────────────")
            ui.append_line("")
          end
          -- Show tool summary if we had tools
          if tool_count > 0 and not has_response then
            ui.append_line("")
          end
          is_thinking = false
          has_response = true
          last_tool = nil
          tool_count = 0
          ui.set_thinking(false)
          ui.set_activity("generating")
          ui.append_text(content)
        end
      elseif chunk.type == "thinking" then
        local content = chunk.content or ""
        if content ~= "" then
          -- Start tracking thinking if first chunk
          if not is_thinking then
            ui.set_thinking(false)
            ui.start_thinking()
            is_thinking = true
          end
          ui.set_activity("thinking")
          -- Stream thinking text with special styling
          ui.append_thinking(content)
        end
      elseif chunk.type == "tool_call" then
        if is_thinking then
          ui.end_thinking()
          is_thinking = false
        end
        ui.set_thinking(false)

        local tool_name = chunk.tool_name or "tool"
        tool_count = tool_count + 1
        
        -- Update activity to show tool usage
        ui.set_activity("using " .. tool_name)

        -- Add inline tool (starts in "running" state)
        local tool_id = ui.add_inline_tool(tool_name, chunk.tool_input)
        
        -- Mark as completed immediately (we don't have async tool results yet)
        -- In the future, we could track tool IDs and complete them on tool_result
        vim.defer_fn(function()
          ui.complete_inline_tool(tool_id)
        end, 100)
        
        last_tool = tool_name
      elseif chunk.type == "assistant_with_tools" then
        -- Handle assistant message that contains tool_use blocks
        if is_thinking then
          ui.end_thinking()
          is_thinking = false
        end
        ui.set_thinking(false)
        
        -- First append any text content
        if chunk.content and chunk.content ~= "" then
          ui.set_activity("generating")
          ui.append_text(chunk.content)
        end
        
        -- Then process each tool call as inline tools
        if chunk.tool_calls then
          for _, tool in ipairs(chunk.tool_calls) do
            tool_count = tool_count + 1
            ui.set_activity("using " .. tool.name)
            
            -- Add inline tool
            local tool_id = ui.add_inline_tool(tool.name, tool.input)
            
            -- Mark as completed (we don't track async results yet)
            vim.defer_fn(function()
              ui.complete_inline_tool(tool_id)
            end, 100)
            
            last_tool = tool.name
          end
        end
      elseif chunk.type == "tool_result" then
        -- Skip showing tool results - too verbose
      elseif chunk.type == "file_edit" then
        if is_thinking then
          ui.end_thinking()
          is_thinking = false
        end
        ui.set_thinking(false)
        ui.append_line("📝 " .. (chunk.file_path or "file"))
      elseif chunk.type == "error" then
        ui.set_thinking(false)
        ui.append_line("")
        ui.append_line(cfg.ui.icons.error .. " " .. (chunk.content or "Error"))
      elseif chunk.type == "session" then
        -- Store session ID for conversation continuity
        if chunk.session_id then
          session.set(ctx.project_root, chunk.session_id, cfg.backend)
          config.debug("Session captured: %s", chunk.session_id:sub(1, 8))
        end
      elseif chunk.type == "done" then
        -- Ignore done marker, handled in on_complete
      end
    end,

    ---@param response CurvimResponse
    on_complete = function(response)
      ui.set_busy(false)
      ui.set_thinking(false)
      ui.append_line("")
      ui.append_line(cfg.ui.icons.success .. " Done")

      -- Add assistant response to history
      local text_content = ""
      for _, chunk in ipairs(response.chunks) do
        if chunk.type == "text" and chunk.content then
          text_content = text_content .. chunk.content
        end
      end

      session.add_to_history(ctx.project_root, {
        role = "assistant",
        content = text_content,
        mode = mode,
      })
      ui.increment_message_count()

      -- If plan mode and has content, auto-open plan editor
      if mode == "plan" and text_content ~= "" then
        ui.append_line("")
        ui.append_line("📝 Plan ready. Opening editor...")

        vim.defer_fn(function()
          ui.open_plan_editor(text_content)
        end, 500)
      -- If agent mode and there are file edits, show review UI
      elseif mode == "agent" and #response.file_edits > 0 then
        ui.append_line("")
        ui.append_line(string.format("📋 %d file(s) to review. Opening review UI...", #response.file_edits))

        vim.defer_fn(function()
          review.open(response.file_edits)
        end, 500)
      end
    end,

    ---@param error_msg string
    on_error = function(error_msg)
      ui.set_busy(false)
      ui.set_thinking(false)
      ui.append_line("")
      ui.append_line(cfg.ui.icons.error .. " Error: " .. error_msg)

      -- Parse common errors
      if error_msg:match("not found") or error_msg:match("ENOENT") then
        ui.append_line("")
        ui.append_line("Make sure the 'agent' CLI is installed and on your PATH.")
        ui.append_line("See :help curvim-setup for installation instructions.")
      elseif error_msg:match("auth") or error_msg:match("401") or error_msg:match("403") then
        ui.append_line("")
        ui.append_line("Authentication error. Please log in to Cursor.")
      end
    end,
  }, session_id)
end

---Ask a question (no edits)
---@param prompt? string Optional prompt, will use input dialog if not provided
function M.ask(prompt)
  if prompt and prompt ~= "" then
    M.run("ask", prompt)
  else
    vim.ui.input({ prompt = "Ask: " }, function(input)
      if input and input ~= "" then
        M.run("ask", input)
      end
    end)
  end
end

---Plan changes (no edits)
---@param prompt? string Optional prompt
function M.plan(prompt)
  if prompt and prompt ~= "" then
    M.run("plan", prompt)
  else
    vim.ui.input({ prompt = "Plan: " }, function(input)
      if input and input ~= "" then
        M.run("plan", input)
      end
    end)
  end
end

---Agent mode (proposes edits, requires review)
---@param prompt? string Optional prompt
function M.agent(prompt)
  if prompt and prompt ~= "" then
    M.run("agent", prompt)
  else
    vim.ui.input({ prompt = "Agent: " }, function(input)
      if input and input ~= "" then
        M.run("agent", input)
      end
    end)
  end
end

---Toggle the chat panel
---@param mode? "ask"|"plan"|"agent" Optional mode to set when opening
function M.toggle(mode)
  local ui = require("curvim.ui")
  ui.toggle(mode)
end

---Open the chat panel
---@param mode? "ask"|"plan"|"agent" Optional mode to set
function M.open(mode)
  local ui = require("curvim.ui")
  ui.open(mode)
end

---Close the chat panel
function M.close()
  local ui = require("curvim.ui")
  ui.close()
end

---Cancel the current running request
function M.cancel()
  local backend = require("curvim.backend")
  local ui = require("curvim.ui")

  backend.cancel()
  ui.set_thinking(false)
  ui.append_line("")
  ui.append_line("Cancelled.")
end

---Clear conversation history for current project
function M.clear_history()
  local context = require("curvim.context")
  local session = require("curvim.session")
  local ui = require("curvim.ui")
  local root = context.get_project_root()
  session.clear(root)
  ui.reset_message_count()
  vim.notify("Curvim: Conversation cleared (new session)", vim.log.levels.INFO)
end

---Get plugin health status
---@return table
function M.health()
  local health_mod = require("curvim.health")
  return health_mod.summary()
end

---Get available backends
---@return string[]
function M.list_backends()
  local backend = require("curvim.backend")
  return backend.list_backends()
end

---Get session info for current project
---@return table?
function M.session_info()
  local context = require("curvim.context")
  local session = require("curvim.session")
  local root = context.get_project_root()
  return session.info(root)
end

return M


