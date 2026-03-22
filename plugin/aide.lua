---Aide plugin entrypoint
---Creates user commands and initializes the plugin

if vim.g.loaded_aide then
  return
end
vim.g.loaded_aide = 1

-- Register custom filetypes so Neovim (and other plugins) don't try to
-- detect or override them for aide:// virtual buffers.
if vim.filetype and vim.filetype.add then
  vim.filetype.add({
    pattern = {
      ["aide://.*"] = "aide",
    },
  })
end

-- Check Neovim version
if vim.fn.has("nvim-0.9.0") ~= 1 then
  vim.notify("Aide requires Neovim >= 0.9.0", vim.log.levels.ERROR)
  return
end

-- Create user commands

---Get the prompt from command args or selection
---@param opts table Command options
---@return string?
local function get_prompt(opts)
  if opts.args and opts.args ~= "" then
    return opts.args
  end
  return nil
end

-- :AideAsk [prompt] - Ask a question, no edits
vim.api.nvim_create_user_command("AideAsk", function(opts)
  local aide = require("aide")
  aide.ask(get_prompt(opts))
end, {
  nargs = "*",
  range = true,
  desc = "Ask Aide a question (no edits)",
})

-- :AidePlan [prompt] - Plan changes, no edits
vim.api.nvim_create_user_command("AidePlan", function(opts)
  local aide = require("aide")
  aide.plan(get_prompt(opts))
end, {
  nargs = "*",
  range = true,
  desc = "Ask Aide to plan changes (no edits)",
})

-- :AideAgent [prompt] - Agent mode, proposes edits with review
vim.api.nvim_create_user_command("AideAgent", function(opts)
  local aide = require("aide")
  aide.agent(get_prompt(opts))
end, {
  nargs = "*",
  range = true,
  desc = "Run Aide agent (proposes edits with review)",
})

-- :AideToggle - Toggle the chat panel
vim.api.nvim_create_user_command("AideToggle", function()
  local aide = require("aide")
  aide.toggle()
end, {
  desc = "Toggle Aide chat panel",
})

-- :AideCancel - Cancel running request
vim.api.nvim_create_user_command("AideCancel", function()
  local aide = require("aide")
  aide.cancel()
end, {
  desc = "Cancel running Aide request",
})

-- :AideStop - Stop and revert all changes from current/last task
vim.api.nvim_create_user_command("AideStop", function()
  local aide = require("aide")
  local count = aide.stop()
  if count > 0 then
    vim.notify(string.format("Aide: Stopped and reverted %d file(s)", count), vim.log.levels.INFO)
  else
    vim.notify("Aide: Stopped. No changes to revert.", vim.log.levels.INFO)
  end
end, {
  desc = "Stop Aide and revert all changes from current task",
})

-- :AideRevert - Revert all changes from the last task
vim.api.nvim_create_user_command("AideRevert", function()
  local aide = require("aide")
  aide.revert()
end, {
  desc = "Revert all changes from the last Aide task",
})

-- :AideClear - Clear conversation history
vim.api.nvim_create_user_command("AideClear", function()
  local aide = require("aide")
  aide.clear_history()
end, {
  desc = "Clear Aide conversation history",
})

-- :AideHealth - Show health status
vim.api.nvim_create_user_command("AideHealth", function()
  local aide = require("aide")
  local health = aide.health()
  local cfg = require("aide.config").get()

  local lines = {
    "Aide Health Check",
    "==================",
    "",
    "Initialized: " .. tostring(aide._initialized),
    "CLI available: " .. tostring(health.cli_available),
    "Backend: " .. (health.backend_name or "unknown"),
  }

  if health.backend_version then
    table.insert(lines, "Backend version: " .. health.backend_version)
  end

  table.insert(lines, "Active sessions: " .. tostring(health.active_sessions or 0))
  table.insert(lines, "")
  table.insert(lines, "Config:")
  table.insert(lines, "  CLI command: " .. cfg.cli.command)
  table.insert(lines, "  Output format: " .. cfg.cli.output_format)
  table.insert(lines, "  UI layout: " .. cfg.ui.layout)

  if cfg.model then
    table.insert(lines, "  Model: " .. cfg.model)
  end

  vim.notify(table.concat(lines, "\n"), vim.log.levels.INFO)
end, {
  desc = "Show Aide health status",
})

-- :AideReview - Open review UI for changes
vim.api.nvim_create_user_command("AideReview", function(opts)
  local review = require("aide.review")

  if review.is_open() then
    review.close()
    return
  end

  if opts.bang then
    -- Quick diff view
    review.quick_diff()
  else
    -- Full review of git changes
    review.review_git_changes()
  end
end, {
  bang = true,
  desc = "Review changes (! for quick diff)",
})

-- :AideDiff - Quick git diff view
vim.api.nvim_create_user_command("AideDiff", function()
  local review = require("aide.review")
  review.quick_diff()
end, {
  desc = "Show quick git diff",
})

-- :AideAction [name] - Run a quick action
vim.api.nvim_create_user_command("AideAction", function(opts)
  local actions = require("aide.actions")
  if opts.args and opts.args ~= "" then
    actions.run(opts.args)
  else
    actions.pick()
  end
end, {
  nargs = "?",
  desc = "Run a Aide quick action",
  complete = function()
    local actions = require("aide.actions")
    local list = actions.list()
    local completions = {}
    for _, action in ipairs(list) do
      table.insert(completions, action.key)
    end
    return completions
  end,
})

-- :AideFix - Fix the error under cursor
vim.api.nvim_create_user_command("AideFix", function()
  local actions = require("aide.actions")
  actions.fix_error_under_cursor()
end, {
  desc = "Fix the diagnostic error under cursor with AI",
})

-- :AideUndo - Undo applied changes (picker)
vim.api.nvim_create_user_command("AideUndo", function()
  local undo = require("aide.undo")
  undo.pick()
end, {
  desc = "Undo Aide applied changes (picker)",
})

-- :AideUndoLast - Undo the most recent change
vim.api.nvim_create_user_command("AideUndoLast", function()
  local undo = require("aide.undo")
  local ok, err = undo.undo_last()
  if ok then
    vim.notify("Aide: Last change undone", vim.log.levels.INFO)
  else
    vim.notify("Aide: " .. (err or "Nothing to undo"), vim.log.levels.WARN)
  end
end, {
  desc = "Undo the most recent Aide change",
})

-- :AideContext - Manage multi-file context
vim.api.nvim_create_user_command("AideContext", function(opts)
  local multifile = require("aide.multifile")
  local subcmd = opts.args

  if subcmd == "show" or subcmd == "" then
    multifile.show()
  elseif subcmd == "clear" then
    multifile.clear()
    vim.notify("Aide: Context cleared", vim.log.levels.INFO)
  elseif subcmd == "buffers" then
    local count = multifile.add_open_buffers()
    vim.notify("Aide: Added " .. count .. " buffers to context", vim.log.levels.INFO)
  elseif subcmd:match("^add ") then
    local path = subcmd:gsub("^add ", "")
    local ok, err = multifile.add(path)
    if ok then
      vim.notify("Aide: Added " .. path, vim.log.levels.INFO)
    else
      vim.notify("Aide: " .. (err or "Failed"), vim.log.levels.ERROR)
    end
  else
    vim.notify("Usage: :AideContext [show|clear|buffers|add <path>]", vim.log.levels.INFO)
  end
end, {
  nargs = "*",
  desc = "Manage Aide multi-file context",
  complete = function(_, cmdline)
    local args = vim.split(cmdline, "%s+")
    if #args <= 2 then
      return { "show", "clear", "buffers", "add" }
    end
    return {}
  end,
})

-- :AideSessions - List/manage sessions (requires Telescope)
vim.api.nvim_create_user_command("AideSessions", function()
  local telescope = require("aide.telescope")
  telescope.sessions()
end, {
  desc = "Browse Aide sessions (requires Telescope)",
})

-- :AideHistory - Browse conversation history (requires Telescope)
vim.api.nvim_create_user_command("AideHistory", function()
  local telescope = require("aide.telescope")
  telescope.history()
end, {
  desc = "Browse conversation history (requires Telescope)",
})

-- :AideReferences - File reference picker (requires Telescope)
vim.api.nvim_create_user_command("AideReferences", function()
  local telescope = require("aide.telescope")
  telescope.references()
end, {
  desc = "Pick file to reference (requires Telescope)",
})

-- :AideActions - Browse quick actions (requires Telescope)
vim.api.nvim_create_user_command("AideActions", function()
  local telescope = require("aide.telescope")
  telescope.actions()
end, {
  desc = "Browse quick actions (requires Telescope)",
})

-- :AideModel - Show or change the current model
vim.api.nvim_create_user_command("AideModel", function(opts)
  local ui = require("aide.ui")

  if opts.args and opts.args ~= "" then
    -- Set model directly
    ui.set_model(opts.args)
  else
    -- Show picker
    ui.pick_model()
  end
end, {
  nargs = "?",
  desc = "Show or change AI model",
  complete = function()
    local ui = require("aide.ui")
    -- Use cached models (fetch_models is async, can't block here)
    local completions = {}
    for _, model in ipairs(ui.available_models or {}) do
      table.insert(completions, model.id)
    end
    return completions
  end,
})

-- :AideContinue - Continue after timeout/interruption
vim.api.nvim_create_user_command("AideContinue", function()
  local ui = require("aide.ui")
  if not ui.is_open() then
    ui.open()
  end
  ui.continue_task()
end, {
  desc = "Continue previous task after timeout",
})

-- :AideBuild - Execute the current plan
vim.api.nvim_create_user_command("AideBuild", function(opts)
  local ui = require("aide.ui")
  if opts.bang then
    ui.execute_plan()
  else
    ui.build_plan(opts.args ~= "" and opts.args or nil)
  end
end, {
  nargs = "?",
  bang = true,
  desc = "Build/execute plan (! for immediate execution)",
})

-- :AideExecutePlan - Execute plan from current buffer (plan editor)
vim.api.nvim_create_user_command("AideExecutePlan", function()
  local ui = require("aide.ui")
  local buf = vim.api.nvim_get_current_buf()
  local win = vim.api.nvim_get_current_win()
  ui.execute_plan_from_buffer(buf, win)
end, {
  desc = "Execute plan from current buffer",
})

-- :AideExport - Export output to editable buffer
vim.api.nvim_create_user_command("AideExport", function(opts)
  local ui = require("aide.ui")
  ui.export_to_buffer(opts.args ~= "" and opts.args or nil)
end, {
  nargs = "?",
  desc = "Export output to editable buffer",
})

-- :AideDebugLog - Toggle debug logging
vim.api.nvim_create_user_command("AideDebugLog", function()
  local config = require("aide.config")
  local cfg = config.get()
  cfg.debug = not cfg.debug
  vim.notify("Aide debug logging: " .. (cfg.debug and "ON" or "OFF"), vim.log.levels.INFO)
  if cfg.debug then
    vim.notify("Debug messages will appear in :messages", vim.log.levels.INFO)
  end
end, {
  desc = "Toggle Aide debug logging",
})

-- :AideTestNotify - Send a test desktop notification
vim.api.nvim_create_user_command("AideTestNotify", function()
  local notify = require("aide.notify")
  local context = require("aide.context")
  local project = vim.fn.fnamemodify(context.get_project_root(), ":t")

  notify.send("Aide Test", "✓ Notifications are working!", {
    force = true,
    subtitle = project .. " • Agent mode",
    action = "This is where action hints appear",
  })
  vim.notify("Test notification sent (check your desktop)", vim.log.levels.INFO)
end, {
  desc = "Send a test desktop notification",
})

-- :AideDebug - Debug session state
vim.api.nvim_create_user_command("AideDebug", function()
  local context = require("aide.context")
  local session = require("aide.session")
  local storage = require("aide.storage")

  local root = context.get_project_root()
  local session_id = session.get(root)
  local stored = storage.load_session(root)

  local lines = {
    "Aide Debug Info",
    "=================",
    "",
    "Project Root: " .. root,
    "Session ID (memory): " .. (session_id or "nil"),
    "Session ID (disk): " .. (stored and stored.session_id or "nil"),
    "",
    "Storage Dir: " .. storage.get_sessions_dir(),
    "Dir exists: " .. tostring(vim.fn.isdirectory(storage.get_sessions_dir()) == 1),
    "",
    "In-memory sessions:",
  }

  for k, v in pairs(session.sessions or {}) do
    table.insert(lines, "  " .. k:sub(-30) .. " => " .. v:sub(1, 12))
  end

  vim.notify(table.concat(lines, "\n"), vim.log.levels.INFO)
end, {
  desc = "Debug Aide session state",
})

-- :AideProject - Show project config info
vim.api.nvim_create_user_command("AideProject", function()
  local project = require("aide.project")
  project.show()
end, {
  desc = "Show Aide project configuration",
})

-- :AideInitProject - Create project config file
vim.api.nvim_create_user_command("AideInitProject", function(opts)
  local project = require("aide.project")
  local format = opts.args == "text" and "text" or "json"

  local has = project.has_config()
  if has then
    vim.notify(
      "Aide: Project config already exists. Use :AideProject to view.",
      vim.log.levels.WARN
    )
    return
  end

  local ok, filepath = project.create_default(nil, format)
  if ok then
    vim.notify("Aide: Created " .. vim.fn.fnamemodify(filepath, ":t"), vim.log.levels.INFO)
    vim.cmd("edit " .. filepath)
  else
    vim.notify("Aide: " .. (filepath or "Failed to create config"), vim.log.levels.ERROR)
  end
end, {
  nargs = "?",
  desc = "Create Aide project config file",
  complete = function()
    return { "json", "text" }
  end,
})

-- :AideInitAgents - Scaffold .agents/ directory for current project
vim.api.nvim_create_user_command("AideInitAgents", function(opts)
  local agents = require("aide.agents")
  local context = require("aide.context")
  local root = context.get_project_root()
  local force = opts.bang

  local ok, created = agents.init(root, { force = force })
  if ok then
    if #created > 0 then
      local rel = vim.tbl_map(function(p)
        return vim.fn.fnamemodify(p, ":~:.")
      end, created)
      vim.notify(
        "Aide: Created " .. #created .. " file(s):\n  " .. table.concat(rel, "\n  "),
        vim.log.levels.INFO
      )
      -- Open the main skill file for editing
      local skill_file = created[1]
      if vim.fn.filereadable(skill_file) == 1 then
        vim.cmd("edit " .. vim.fn.fnameescape(skill_file))
      end
    else
      vim.notify(
        "Aide: .agents/ already exists. Use :AideInitAgents! to overwrite.",
        vim.log.levels.INFO
      )
    end
  else
    vim.notify("Aide: Failed to initialize .agents/ directory", vim.log.levels.ERROR)
  end
end, {
  bang = true,
  desc = "Initialize .agents/ scaffold for current project (use ! to overwrite)",
})

-- :AideMCP - List MCP servers
vim.api.nvim_create_user_command("AideMCP", function(opts)
  local mcp = require("aide.mcp")
  if opts.args == "reload" then
    mcp.load()
    vim.notify("Aide: MCP config reloaded", vim.log.levels.INFO)
  elseif opts.args == "picker" or opts.bang then
    mcp.picker()
  else
    mcp.show()
  end
end, {
  nargs = "?",
  bang = true,
  desc = "Show MCP servers (use ! or 'picker' for Telescope)",
  complete = function()
    return { "reload", "picker" }
  end,
})

-- :AideResources - Browse MCP resources with Telescope
vim.api.nvim_create_user_command("AideResources", function()
  local mcp = require("aide.mcp")
  mcp.picker()
end, {
  desc = "Browse MCP servers (requires Telescope)",
})

-- Autocommand group
local group = vim.api.nvim_create_augroup("Aide", { clear = true })

-- Cleanup on VimLeave
vim.api.nvim_create_autocmd("VimLeavePre", {
  group = group,
  callback = function()
    local backend = require("aide.backend")
    backend.cancel()
    -- Flush any pending debounced undo stack writes
    local ok, undo = pcall(require, "aide.undo")
    if ok then
      undo.save_now()
    end
    -- Flush any pending debounced conversation history writes
    local ok2, session = pcall(require, "aide.session")
    if ok2 and session.flush then
      session.flush()
    end
  end,
  desc = "Cancel running Aide requests and flush undo stack on exit",
})

-- :AideLoop [file] - Run a Wiggum loop on a Markdown task list
-- Without argument: auto-detects aide-plan buffer or PRD.md / TASKS.md.
-- With argument: runs tasks from the given Markdown file.
-- :AideLoopStop - Abort the loop after the current task.
vim.api.nvim_create_user_command("AideLoop", function(opts)
  local loop = require("aide.loop")
  local file_arg = opts.args ~= "" and opts.args or nil

  local ok, err = loop.start(file_arg)
  if not ok then
    vim.notify("Aide Loop: " .. (err or "unknown error"), vim.log.levels.ERROR)
  end
end, {
  nargs = "?",
  complete = "file",
  desc = "Start a Wiggum loop on a Markdown task list",
})

vim.api.nvim_create_user_command("AideLoopStop", function()
  local loop = require("aide.loop")
  if not loop.is_running() then
    vim.notify("Aide Loop: no loop is running", vim.log.levels.WARN)
    return
  end
  loop.stop()
end, {
  desc = "Stop the active Wiggum loop after the current task",
})

-- :AideZen [mode] - Open Aide in a full-screen tab (Zen mode)
vim.api.nvim_create_user_command("AideZen", function(opts)
  local ui = require("aide.ui")
  local mode = opts.args ~= "" and opts.args or nil
  ui.open_zen(mode)
end, {
  nargs = "?",
  complete = function()
    return { "ask", "plan", "agent", "debug" }
  end,
  desc = "Open Aide in a full-screen Zen tab",
})

-- :AideZenToggle [mode] - Toggle Aide Zen mode
vim.api.nvim_create_user_command("AideZenToggle", function(opts)
  local ui = require("aide.ui")
  local mode = opts.args ~= "" and opts.args or nil
  ui.toggle_zen(mode)
end, {
  nargs = "?",
  complete = function()
    return { "ask", "plan", "agent", "debug" }
  end,
  desc = "Toggle Aide Zen mode",
})

-- :AideOutput - Fuzzy-search the current panel output with Telescope
vim.api.nvim_create_user_command("AideOutput", function()
  local tel = require("aide.telescope")
  tel.output()
end, { desc = "Browse Aide panel output with Telescope" })

-- Suppress LSP and linters on aide-plan-*.md files.
-- These buffers are temporary plans — they shouldn't get markdown tooling attached.
vim.api.nvim_create_autocmd({ "BufNewFile", "BufReadPost", "BufWinEnter", "BufEnter" }, {
  group = group,
  pattern = "*/aide-plan-*.md",
  callback = function(ev)
    local buf = ev.buf
    -- Signal used by nvim-lint, none-ls, conform
    vim.b[buf].markdownlint_disable = true
    vim.b[buf].disable_markdownlint = true

    -- Stop any LSP clients that attached (markdownlint, ltex, etc.)
    vim.schedule(function()
      if not vim.api.nvim_buf_is_valid(buf) then
        return
      end
      for _, client in ipairs(vim.lsp.get_clients({ bufnr = buf })) do
        if client.name:find("markdownlint") or client.name:find("ltex") or client.name:find("markdown") then
          vim.lsp.buf_detach_client(buf, client.id)
        end
      end
    end)
  end,
  desc = "Suppress markdownlint LSP/linters on aide plan buffers",
})

-- Setup filetype for aide buffers.
-- Using a custom filetype ("aide" / "aide_input") prevents markdown LSPs and
-- linters (markdownlint, etc.) from attaching to virtual nofile buffers while
-- still providing markdown-compatible syntax highlighting.
vim.api.nvim_create_autocmd("FileType", {
  group = group,
  pattern = { "aide", "aide_input", "aide_review" },
  callback = function()
    vim.opt_local.wrap = true
    vim.opt_local.linebreak = true
    vim.opt_local.spell = false
    vim.opt_local.number = false
    vim.opt_local.relativenumber = false
    vim.opt_local.signcolumn = "no"
    -- Link syntax to markdown so code fences and headings are highlighted,
    -- but without triggering markdown-specific LSP / linter tooling.
    if vim.fn.exists("b:current_syntax") == 0 or vim.b.current_syntax ~= "markdown" then
      pcall(vim.cmd, "runtime! syntax/markdown.vim")
      vim.b.current_syntax = "markdown"
    end
  end,
  desc = "Configure Aide buffer options",
})
