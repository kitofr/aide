---Curvim plugin entrypoint
---Creates user commands and initializes the plugin

if vim.g.loaded_curvim then
  return
end
vim.g.loaded_curvim = 1

-- Check Neovim version
if vim.fn.has("nvim-0.9.0") ~= 1 then
  vim.notify("Curvim requires Neovim >= 0.9.0", vim.log.levels.ERROR)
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

-- :CurvimAsk [prompt] - Ask a question, no edits
vim.api.nvim_create_user_command("CurvimAsk", function(opts)
  local curvim = require("curvim")
  curvim.ask(get_prompt(opts))
end, {
  nargs = "*",
  range = true,
  desc = "Ask Curvim a question (no edits)",
})

-- :CurvimPlan [prompt] - Plan changes, no edits
vim.api.nvim_create_user_command("CurvimPlan", function(opts)
  local curvim = require("curvim")
  curvim.plan(get_prompt(opts))
end, {
  nargs = "*",
  range = true,
  desc = "Ask Curvim to plan changes (no edits)",
})

-- :CurvimAgent [prompt] - Agent mode, proposes edits with review
vim.api.nvim_create_user_command("CurvimAgent", function(opts)
  local curvim = require("curvim")
  curvim.agent(get_prompt(opts))
end, {
  nargs = "*",
  range = true,
  desc = "Run Curvim agent (proposes edits with review)",
})

-- :CurvimToggle - Toggle the chat panel
vim.api.nvim_create_user_command("CurvimToggle", function()
  local curvim = require("curvim")
  curvim.toggle()
end, {
  desc = "Toggle Curvim chat panel",
})

-- :CurvimCancel - Cancel running request
vim.api.nvim_create_user_command("CurvimCancel", function()
  local curvim = require("curvim")
  curvim.cancel()
end, {
  desc = "Cancel running Curvim request",
})

-- :CurvimClear - Clear conversation history
vim.api.nvim_create_user_command("CurvimClear", function()
  local curvim = require("curvim")
  curvim.clear_history()
end, {
  desc = "Clear Curvim conversation history",
})

-- :CurvimHealth - Show health status
vim.api.nvim_create_user_command("CurvimHealth", function()
  local curvim = require("curvim")
  local health = curvim.health()

  local lines = {
    "Curvim Health Check",
    "==================",
    "",
    "Initialized: " .. tostring(health.initialized),
    "CLI available: " .. tostring(health.cli_available),
  }

  if health.cli_error then
    table.insert(lines, "CLI error: " .. health.cli_error)
  end

  table.insert(lines, "")
  table.insert(lines, "Config:")
  table.insert(lines, "  CLI command: " .. health.config.cli.command)
  table.insert(lines, "  Output format: " .. health.config.cli.output_format)
  table.insert(lines, "  UI layout: " .. health.config.ui.layout)

  vim.notify(table.concat(lines, "\n"), vim.log.levels.INFO)
end, {
  desc = "Show Curvim health status",
})

-- :CurvimReview - Open review UI for changes
vim.api.nvim_create_user_command("CurvimReview", function(opts)
  local review = require("curvim.review")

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

-- :CurvimDiff - Quick git diff view
vim.api.nvim_create_user_command("CurvimDiff", function()
  local review = require("curvim.review")
  review.quick_diff()
end, {
  desc = "Show quick git diff",
})

-- :CurvimAction [name] - Run a quick action
vim.api.nvim_create_user_command("CurvimAction", function(opts)
  local actions = require("curvim.actions")
  if opts.args and opts.args ~= "" then
    actions.run(opts.args)
  else
    actions.pick()
  end
end, {
  nargs = "?",
  desc = "Run a Curvim quick action",
  complete = function()
    local actions = require("curvim.actions")
    local list = actions.list()
    local completions = {}
    for _, action in ipairs(list) do
      table.insert(completions, action.key)
    end
    return completions
  end,
})

-- :CurvimFix - Fix the error under cursor
vim.api.nvim_create_user_command("CurvimFix", function()
  local actions = require("curvim.actions")
  actions.fix_error_under_cursor()
end, {
  desc = "Fix the diagnostic error under cursor with AI",
})

-- :CurvimUndo - Undo applied changes (picker)
vim.api.nvim_create_user_command("CurvimUndo", function()
  local undo = require("curvim.undo")
  undo.pick()
end, {
  desc = "Undo Curvim applied changes (picker)",
})

-- :CurvimUndoLast - Undo the most recent change
vim.api.nvim_create_user_command("CurvimUndoLast", function()
  local undo = require("curvim.undo")
  local ok, err = undo.undo_last()
  if ok then
    vim.notify("Curvim: Last change undone", vim.log.levels.INFO)
  else
    vim.notify("Curvim: " .. (err or "Nothing to undo"), vim.log.levels.WARN)
  end
end, {
  desc = "Undo the most recent Curvim change",
})

-- :CurvimContext - Manage multi-file context
vim.api.nvim_create_user_command("CurvimContext", function(opts)
  local multifile = require("curvim.multifile")
  local subcmd = opts.args

  if subcmd == "show" or subcmd == "" then
    multifile.show()
  elseif subcmd == "clear" then
    multifile.clear()
    vim.notify("Curvim: Context cleared", vim.log.levels.INFO)
  elseif subcmd == "buffers" then
    local count = multifile.add_open_buffers()
    vim.notify("Curvim: Added " .. count .. " buffers to context", vim.log.levels.INFO)
  elseif subcmd:match("^add ") then
    local path = subcmd:gsub("^add ", "")
    local ok, err = multifile.add(path)
    if ok then
      vim.notify("Curvim: Added " .. path, vim.log.levels.INFO)
    else
      vim.notify("Curvim: " .. (err or "Failed"), vim.log.levels.ERROR)
    end
  else
    vim.notify("Usage: :CurvimContext [show|clear|buffers|add <path>]", vim.log.levels.INFO)
  end
end, {
  nargs = "*",
  desc = "Manage Curvim multi-file context",
  complete = function(_, cmdline)
    local args = vim.split(cmdline, "%s+")
    if #args <= 2 then
      return { "show", "clear", "buffers", "add" }
    end
    return {}
  end,
})

-- :CurvimSessions - List/manage sessions (requires Telescope)
vim.api.nvim_create_user_command("CurvimSessions", function()
  local telescope = require("curvim.telescope")
  telescope.sessions()
end, {
  desc = "Browse Curvim sessions (requires Telescope)",
})

-- :CurvimHistory - Browse conversation history (requires Telescope)
vim.api.nvim_create_user_command("CurvimHistory", function()
  local telescope = require("curvim.telescope")
  telescope.history()
end, {
  desc = "Browse conversation history (requires Telescope)",
})

-- :CurvimReferences - File reference picker (requires Telescope)
vim.api.nvim_create_user_command("CurvimReferences", function()
  local telescope = require("curvim.telescope")
  telescope.references()
end, {
  desc = "Pick file to reference (requires Telescope)",
})

-- :CurvimActions - Browse quick actions (requires Telescope)
vim.api.nvim_create_user_command("CurvimActions", function()
  local telescope = require("curvim.telescope")
  telescope.actions()
end, {
  desc = "Browse quick actions (requires Telescope)",
})

-- :CurvimModel - Show or change the current model
vim.api.nvim_create_user_command("CurvimModel", function(opts)
  local ui = require("curvim.ui")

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
    local ui = require("curvim.ui")
    local models = ui.fetch_models()
    local completions = {}
    for _, model in ipairs(models) do
      table.insert(completions, model.id)
    end
    return completions
  end,
})

-- :CurvimContinue - Continue after timeout/interruption
vim.api.nvim_create_user_command("CurvimContinue", function()
  local ui = require("curvim.ui")
  if not ui.is_open() then
    ui.open()
  end
  ui.continue_task()
end, {
  desc = "Continue previous task after timeout",
})

-- :CurvimBuild - Execute the current plan
vim.api.nvim_create_user_command("CurvimBuild", function(opts)
  local ui = require("curvim.ui")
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

-- :CurvimExecutePlan - Execute plan from current buffer (plan editor)
vim.api.nvim_create_user_command("CurvimExecutePlan", function()
  local ui = require("curvim.ui")
  local buf = vim.api.nvim_get_current_buf()
  local win = vim.api.nvim_get_current_win()
  ui.execute_plan_from_buffer(buf, win)
end, {
  desc = "Execute plan from current buffer",
})

-- :CurvimExport - Export output to editable buffer
vim.api.nvim_create_user_command("CurvimExport", function(opts)
  local ui = require("curvim.ui")
  ui.export_to_buffer(opts.args ~= "" and opts.args or nil)
end, {
  nargs = "?",
  desc = "Export output to editable buffer",
})

-- :CurvimDebugLog - Toggle debug logging
vim.api.nvim_create_user_command("CurvimDebugLog", function()
  local config = require("curvim.config")
  local cfg = config.get()
  cfg.debug = not cfg.debug
  vim.notify("Curvim debug logging: " .. (cfg.debug and "ON" or "OFF"), vim.log.levels.INFO)
  if cfg.debug then
    vim.notify("Debug messages will appear in :messages", vim.log.levels.INFO)
  end
end, {
  desc = "Toggle Curvim debug logging",
})

-- :CurvimDebug - Debug session state
vim.api.nvim_create_user_command("CurvimDebug", function()
  local context = require("curvim.context")
  local session = require("curvim.session")
  local storage = require("curvim.storage")

  local root = context.get_project_root()
  local session_id = session.get(root)
  local stored = storage.load_session(root)

  local lines = {
    "Curvim Debug Info",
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
  desc = "Debug Curvim session state",
})

-- :CurvimProject - Show project config info
vim.api.nvim_create_user_command("CurvimProject", function()
  local project = require("curvim.project")
  project.show()
end, {
  desc = "Show Curvim project configuration",
})

-- :CurvimInitProject - Create project config file
vim.api.nvim_create_user_command("CurvimInitProject", function(opts)
  local project = require("curvim.project")
  local format = opts.args == "text" and "text" or "json"
  
  local has = project.has_config()
  if has then
    vim.notify("Curvim: Project config already exists. Use :CurvimProject to view.", vim.log.levels.WARN)
    return
  end

  local ok, filepath = project.create_default(nil, format)
  if ok then
    vim.notify("Curvim: Created " .. vim.fn.fnamemodify(filepath, ":t"), vim.log.levels.INFO)
    vim.cmd("edit " .. filepath)
  else
    vim.notify("Curvim: " .. (filepath or "Failed to create config"), vim.log.levels.ERROR)
  end
end, {
  nargs = "?",
  desc = "Create Curvim project config file",
  complete = function()
    return { "json", "text" }
  end,
})

-- :CurvimMCP - List MCP servers
vim.api.nvim_create_user_command("CurvimMCP", function(opts)
  local mcp = require("curvim.mcp")
  if opts.args == "reload" then
    mcp.load()
    vim.notify("Curvim: MCP config reloaded", vim.log.levels.INFO)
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

-- :CurvimResources - Browse MCP resources with Telescope
vim.api.nvim_create_user_command("CurvimResources", function()
  local mcp = require("curvim.mcp")
  mcp.picker()
end, {
  desc = "Browse MCP servers (requires Telescope)",
})

-- Autocommand group
local group = vim.api.nvim_create_augroup("Curvim", { clear = true })

-- Cleanup on VimLeave
vim.api.nvim_create_autocmd("VimLeavePre", {
  group = group,
  callback = function()
    local backend = require("curvim.backend")
    backend.cancel()
  end,
  desc = "Cancel running Curvim requests on exit",
})

-- Setup filetype for curvim buffers
vim.api.nvim_create_autocmd("FileType", {
  group = group,
  pattern = { "curvim", "curvim_input", "curvim_review" },
  callback = function()
    vim.opt_local.wrap = true
    vim.opt_local.linebreak = true
    vim.opt_local.spell = false
    vim.opt_local.number = false
    vim.opt_local.relativenumber = false
    vim.opt_local.signcolumn = "no"
  end,
  desc = "Configure Curvim buffer options",
})


