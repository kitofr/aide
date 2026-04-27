---Aide - Cursor Agent workflows in Neovim
---@module aide

-- Use vim.uv (0.10+) with fallback to vim.loop (0.9.x)
local uv = vim.uv or vim.loop

local M = {}

M._initialized = false

---@class AideQueueItem
---@field mode "ask"|"plan"|"agent"
---@field prompt string

---@type AideQueueItem[]
M._queue = {}

---Drain the next queued request, if any
local function drain_queue()
  if #M._queue == 0 then
    return
  end

  local item = table.remove(M._queue, 1)

  local ui = require("aide.ui")
  if #M._queue > 0 then
    ui.set_activity(string.format("queued (%d remaining)", #M._queue))
  end

  vim.schedule(function()
    M.run(item.mode, item.prompt)
  end)
end

---Log a prompt and response to disk for debugging
---@param mode string The mode (ask, plan, agent)
---@param prompt string The full prompt sent to the AI
---@param response? string The AI response text
---@param metadata? table Extra metadata (duration, model, etc.)
local function log_prompt(mode, prompt, response, metadata)
  local config = require("aide.config")
  if not config.get().prompt_log and not config.is_debug() then
    return
  end

  local log_dir = vim.fn.stdpath("cache") .. "/aide/prompts"
  vim.fn.mkdir(log_dir, "p")

  local timestamp = os.date("%Y%m%d-%H%M%S")
  local filename = string.format("%s/%s-%s.md", log_dir, timestamp, mode)

  local lines = {
    "# Aide Prompt Log",
    "",
    "- **Mode:** " .. mode,
    "- **Time:** " .. os.date("%Y-%m-%d %H:%M:%S"),
  }

  if metadata then
    for k, v in pairs(metadata) do
      table.insert(lines, "- **" .. k .. ":** " .. tostring(v))
    end
  end

  table.insert(lines, "")
  table.insert(lines, "## Prompt")
  table.insert(lines, "")
  table.insert(lines, "```")
  table.insert(lines, prompt)
  table.insert(lines, "```")

  if response and response ~= "" then
    table.insert(lines, "")
    table.insert(lines, "## Response")
    table.insert(lines, "")
    table.insert(lines, response)
  end

  local content = table.concat(lines, "\n")
  local fd = io.open(filename, "w")
  if fd then
    fd:write(content)
    fd:close()
    config.debug("Prompt logged to: %s", filename)
  end
end

---Setup aide with user configuration
---@param opts? table User configuration options
function M.setup(opts)
  if M._initialized then
    return
  end

  -- Load and setup config
  local config = require("aide.config")
  config.setup(opts)

  -- Initialize session manager
  local session = require("aide.session")
  session.init()

  -- Setup highlights
  local ui = require("aide.ui")
  ui.setup_highlights()

  -- Setup inline module
  local inline = require("aide.inline")
  inline.setup()

  -- Setup desktop notifications focus tracking
  local notify = require("aide.notify")
  notify.setup_focus_tracking()

  -- Note: Telescope extension is at lua/telescope/_extensions/aide.lua
  -- After creating new files, restart Neovim for Lua loader to pick them up
  -- Or use the commands: :AideSessions, :AideActions, :AideHistory, :AideReferences

  -- Setup global keymaps
  M.setup_keymaps()

  M._initialized = true
end

---Setup global keymaps
function M.setup_keymaps()
  local config = require("aide.config")
  local cfg = config.get()

  -- Global toggle keymap
  if cfg.keymaps.toggle then
    vim.keymap.set("n", cfg.keymaps.toggle, function()
      M.toggle()
    end, { noremap = true, silent = true, desc = "Toggle Aide panel" })

    vim.keymap.set("v", cfg.keymaps.toggle, function()
      -- Exit visual mode first to set marks
      local esc = vim.api.nvim_replace_termcodes("<Esc>", true, false, true)
      vim.api.nvim_feedkeys(esc, "x", false)
      M.toggle()
    end, { noremap = true, silent = true, desc = "Toggle Aide panel with selection" })
  end
end

---Run a query in the specified mode
---@param mode "ask"|"plan"|"agent"
---@param prompt string
function M.run(mode, prompt)
  local backend = require("aide.backend")
  local ui = require("aide.ui")
  local context = require("aide.context")
  local session = require("aide.session")
  local review = require("aide.review")
  local config = require("aide.config")
  local references = require("aide.references")
  local multifile = require("aide.multifile")
  local project = require("aide.project")

  -- Check CLI availability
  local ok, err = backend.check_cli()
  if not ok then
    vim.notify("Aide: " .. err, vim.log.levels.ERROR)
    return
  end

  -- Queue if a job is already running
  if backend.is_running() then
    table.insert(M._queue, { mode = mode, prompt = prompt })
    local pos = #M._queue
    ui.append_line(string.format("⏳ Queued (#%d): %s", pos, prompt:sub(1, 50)))
    ui.set_activity(string.format("busy (queued %d)", pos))
    return
  end

  -- Get context (use last editor buffer if available)
  local active_buf = ui.get_active_editor_buf()
  local ctx = context.get_context(active_buf, mode == "agent")

  -- Expand @file references in prompt
  local file_expanded_prompt, refs = references.expand(prompt, ctx.project_root)
  if #refs > 0 then
    prompt = file_expanded_prompt
  end

  -- Expand @mentions (@diagnostics, @buffers, @quickfix, @git, @selection)
  local mentions = require("aide.mentions")
  local mention_cleaned, mention_blocks = mentions.expand(prompt, ctx)
  if #mention_blocks > 0 then
    prompt = table.concat(mention_blocks, "\n\n") .. "\n\n" .. mention_cleaned
  end

  -- Save the user-facing prompt (before prepending hidden context)
  local display_prompt = mention_cleaned ~= "" and mention_cleaned or prompt

  -- Include multi-file context if files are added
  local mf_context = multifile.build_context()
  if mf_context ~= "" then
    prompt = mf_context .. "\n\n" .. prompt
  end

  -- Include repo map for project structure awareness (sent to AI only)
  local repo_map = require("aide.repo_map")
  local map_text = repo_map.get(ctx.project_root)
  if map_text ~= "" then
    prompt = map_text .. "\n\n---\n\n" .. prompt
  end

  -- Include project-level instructions if available (sent to AI only, not displayed)
  local project_instructions = project.get_instructions(ctx.project_root)
  if project_instructions and project_instructions ~= "" then
    prompt = "Project Instructions:\n" .. project_instructions .. "\n\n---\n\n" .. prompt
  end

  -- Include .agents/context/*.md persistent context files (sent to AI only)
  local agents = require("aide.agents")
  local agents_context = agents.get_context(ctx.project_root)
  if agents_context ~= "" then
    prompt = agents_context .. "\n\n---\n\n" .. prompt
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
              table.insert(
                debug_context,
                string.format("  Line %d [%s]: %s", diag.lnum + 1, severity, diag.message)
              )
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

  -- Show user prompt in UI (compact, single line for short prompts)
  local cfg = config.get()
  local short_prompt = display_prompt:gsub("\n", " "):sub(1, 60)
  if #display_prompt > 60 then
    short_prompt = short_prompt .. "..."
  end
  ui.append_line("› " .. short_prompt)
  ui.append_line("")

  -- Expand @mcp: references
  local mcp = require("aide.mcp")
  prompt = mcp.expand_references(prompt)

  -- Create request
  ---@type AideRequest
  local request = {
    mode = mode,
    prompt = prompt,
    context = ctx,
  }

  -- Track state for streaming
  local is_thinking = false
  local has_response = false
  local tool_count = 0
  local start_time = uv.now() -- Track task duration

  -- Store original prompt for notification context (truncated)
  local original_prompt = prompt:sub(1, 100)

  -- Log the prompt to disk if prompt_log or debug is enabled
  log_prompt(mode, prompt, nil, {
    model = config.get().model or "default",
    project = ctx.project_root,
  })

  -- Start an undo session to group all changes from this task
  local undo = require("aide.undo")
  undo.start_session(string.format("%s: %s", mode, original_prompt:sub(1, 50)))

  -- Run the backend with session ID
  backend.run(request, {
    ---@param chunk AideChunk
    on_chunk = function(chunk)
      if chunk.type == "text" then
        local content = chunk.content or ""
        if content ~= "" then
          -- If we were thinking, end thinking section (no separator - cleaner)
          if is_thinking and not has_response then
            ui.end_thinking()
          end
          is_thinking = false
          has_response = true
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
          end
        end
      elseif chunk.type == "tool_result" then -- luacheck: ignore 542
        -- Skip showing tool results - too verbose
      elseif chunk.type == "file_edit" then
        if is_thinking then
          ui.end_thinking()
          is_thinking = false
        end
        ui.set_thinking(false)
        -- Don't show file paths inline - they're in the tool summary and review UI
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
      elseif chunk.type == "done" then -- luacheck: ignore 542
        -- Ignore done marker, handled in on_complete
      end
    end,

    ---@param response AideResponse
    on_complete = function(response)
      ui.set_busy(false)
      ui.set_thinking(false)
      -- Clean completion - no verbose "Done" message (status shown in winbar)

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

      -- Calculate duration once for logging and notifications
      local elapsed_secs = (uv.now() - start_time) / 1000

      -- Log the response alongside the prompt
      log_prompt(mode, original_prompt, text_content, {
        model = config.get().model or "default",
        project = ctx.project_root,
        duration = string.format("%.1fs", elapsed_secs),
        file_edits = #response.file_edits,
        status = "complete",
      })

      -- Send desktop notification if enabled
      if cfg.notifications.on_complete then
        local notify = require("aide.notify")
        notify.task_complete(mode, true, {
          project = vim.fn.fnamemodify(ctx.project_root, ":t"),
          prompt = original_prompt,
          duration = elapsed_secs,
          file_count = #response.file_edits,
        })
      end

      -- If plan mode and has content, auto-open plan editor
      if mode == "plan" and text_content ~= "" then
        vim.defer_fn(function()
          ui.open_plan_editor(text_content)
        end, 300)
      -- If agent mode and there are file edits, show inline diff or review UI
      elseif mode == "agent" and #response.file_edits > 0 then
        vim.defer_fn(function()
          local diff = require("aide.diff")
          if diff.should_use_inline(response.file_edits) then
            diff.apply_all(response.file_edits)
          else
            review.open(response.file_edits)
          end
        end, 300)
      end

      -- End the undo session
      undo.end_session()

      -- Log to .agents/sessions/ if directory exists
      agents.log_session({
        mode = mode,
        prompt = original_prompt,
        project_root = ctx.project_root,
        duration = elapsed_secs,
        file_count = #response.file_edits,
        files_changed = vim.tbl_map(function(e)
          return vim.fn.fnamemodify(e.path or "", ":~:.")
        end, response.file_edits),
        success = true,
      })

      -- Notify the Wiggum loop that this task finished successfully
      local loop = require("aide.loop")
      if loop.is_running() then
        loop.on_task_done(true)
      else
        -- Drain the normal command queue only when not in a loop
        drain_queue()
      end
    end,

    ---@param error_msg string
    on_error = function(error_msg)
      ui.set_busy(false)
      ui.set_thinking(false)
      ui.append_line("")
      ui.append_line(cfg.ui.icons.error .. " Error: " .. error_msg)

      -- Send desktop notification for errors
      if cfg.notifications.on_error then
        local notify = require("aide.notify")
        local duration = (uv.now() - start_time) / 1000
        notify.task_complete(mode, false, {
          project = vim.fn.fnamemodify(ctx.project_root, ":t"),
          prompt = original_prompt,
          duration = duration,
        })
      end

      -- Parse common errors
      if error_msg:match("not found") or error_msg:match("ENOENT") then
        ui.append_line("")
        ui.append_line("Make sure the 'agent' CLI is installed and on your PATH.")
        ui.append_line("See :help aide-setup for installation instructions.")
      elseif error_msg:match("auth") or error_msg:match("401") or error_msg:match("403") then
        ui.append_line("")
        ui.append_line("Authentication error. Please log in to Cursor.")
      end

      -- End the undo session
      undo.end_session()

      -- Log failed session to .agents/sessions/
      agents.log_session({
        mode = mode,
        prompt = original_prompt,
        project_root = ctx.project_root,
        duration = (uv.now() - start_time) / 1000,
        success = false,
      })

      -- Notify the Wiggum loop that this task failed
      local loop = require("aide.loop")
      if loop.is_running() then
        loop.on_task_done(false)
      else
        drain_queue()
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
  local ui = require("aide.ui")
  ui.toggle(mode)
end

---Open the chat panel
---@param mode? "ask"|"plan"|"agent" Optional mode to set
function M.open(mode)
  local ui = require("aide.ui")
  ui.open(mode)
end

---Close the chat panel
function M.close()
  local ui = require("aide.ui")
  ui.close()
end

---Cancel the current running request and clear the queue
function M.cancel()
  local backend = require("aide.backend")
  local ui = require("aide.ui")
  local undo = require("aide.undo")

  local dropped = #M._queue
  M._queue = {}

  backend.cancel()
  undo.end_session() -- End any active undo session
  ui.set_busy(false)
  ui.set_thinking(false)
  ui.append_line("")
  if dropped > 0 then
    ui.append_line(string.format("Cancelled. (%d queued request(s) dropped)", dropped))
  else
    ui.append_line("Cancelled.")
  end
end

---Stop the current request AND revert all changes from this task
---@return number Number of files reverted
function M.stop()
  local backend = require("aide.backend")
  local ui = require("aide.ui")
  local undo = require("aide.undo")

  -- Clear the queue — explicit stop means abort everything
  M._queue = {}

  -- First cancel the running operation
  backend.cancel()
  ui.set_busy(false)
  ui.set_thinking(false)

  -- Get the current session's changes
  local current_session = undo.get_current_session()
  local count, files

  if current_session then
    count, files = undo.undo_session(current_session)
    undo.end_session()
  else
    -- If no active session, try to revert the last completed session
    count, files = undo.undo_last_session()
  end

  ui.append_line("")
  if count > 0 then
    ui.append_line(string.format("⏹ Stopped and reverted %d file(s):", count))
    for _, file in ipairs(files) do
      ui.append_line("  ↩ " .. file)
    end
  else
    ui.append_line("⏹ Stopped. No changes to revert.")
  end

  return count
end

---Revert all changes from the last completed task
---@return number Number of files reverted
function M.revert()
  local undo = require("aide.undo")
  local ui = require("aide.ui")

  local count, files = undo.undo_last_session()

  if count > 0 then
    ui.append_line("")
    ui.append_line(string.format("↩ Reverted %d file(s):", count))
    for _, file in ipairs(files) do
      ui.append_line("  ↩ " .. file)
    end
    vim.notify(string.format("Aide: Reverted %d file(s)", count), vim.log.levels.INFO)
  else
    vim.notify("Aide: No changes to revert", vim.log.levels.INFO)
  end

  return count
end

---Get the number of queued requests
---@return number
function M.queue_size()
  return #M._queue
end

---Clear the queue without cancelling the current job
function M.clear_queue()
  local dropped = #M._queue
  M._queue = {}
  if dropped > 0 then
    vim.notify(string.format("Aide: Cleared %d queued request(s)", dropped), vim.log.levels.INFO)
  else
    vim.notify("Aide: Queue is empty", vim.log.levels.INFO)
  end
end

---Clear conversation history for current project
function M.clear_history()
  local context = require("aide.context")
  local session = require("aide.session")
  local ui = require("aide.ui")
  local root = context.get_project_root()
  session.clear(root)
  ui.reset_message_count()
  vim.notify("Aide: Conversation cleared (new session)", vim.log.levels.INFO)
end

---Get plugin health status
---@return table
function M.health()
  local health_mod = require("aide.health")
  return health_mod.summary()
end

---Get available backends
---@return string[]
function M.list_backends()
  local backend = require("aide.backend")
  return backend.list_backends()
end

---Get session info for current project
---@return table?
function M.session_info()
  local context = require("aide.context")
  local session = require("aide.session")
  local root = context.get_project_root()
  return session.info(root)
end

return M
