---MCP (Model Context Protocol) integration for Aide
---Reads MCP configuration and provides tools/resources discovery

local M = {}

---@class MCPServer
---@field name string Server name/id
---@field command? string Command to run the server
---@field args? string[] Command arguments
---@field url? string URL for HTTP-based MCP servers
---@field disabled? boolean Whether the server is disabled
---@field tools? MCPTool[] Discovered tools (populated lazily)

---@class MCPTool
---@field name string Tool name
---@field description? string Tool description
---@field server string Server this tool belongs to

---@type MCPServer[]
M.servers = {}

---@type boolean
M.loaded = false

---Get the MCP config file path
---@return string?
local function get_config_path()
  local paths = {
    vim.fn.expand("~/.cursor/mcp.json"),
    vim.fn.expand("~/Library/Application Support/Cursor/User/globalStorage/mcp.json"),
    vim.fn.expand("~/.config/cursor/mcp.json"),
  }

  for _, path in ipairs(paths) do
    if vim.fn.filereadable(path) == 1 then
      return path
    end
  end

  return nil
end

---Parse MCP config file
---@return MCPServer[]
local function parse_config()
  local path = get_config_path()
  if not path then
    return {}
  end

  local content = vim.fn.readfile(path)
  if not content or #content == 0 then
    return {}
  end

  local ok, config = pcall(vim.json.decode, table.concat(content, "\n"))
  if not ok or not config then
    vim.notify("Aide: Failed to parse MCP config", vim.log.levels.WARN)
    return {}
  end

  local servers = {}

  if config.mcpServers then
    for name, server_config in pairs(config.mcpServers) do
      if not server_config.disabled then
        table.insert(servers, {
          name = name,
          command = server_config.command,
          args = server_config.args,
          url = server_config.url,
          disabled = server_config.disabled or false,
          tools = {},
        })
      end
    end
  end

  -- Sort by name
  table.sort(servers, function(a, b)
    return a.name < b.name
  end)

  return servers
end

---Load/reload MCP configuration
function M.load()
  M.servers = parse_config()
  M.loaded = true
end

---Get all configured servers
---@return MCPServer[]
function M.get_servers()
  if not M.loaded then
    M.load()
  end
  return M.servers
end

---Get server by name
---@param name string
---@return MCPServer?
function M.get_server(name)
  for _, server in ipairs(M.get_servers()) do
    if server.name == name then
      return server
    end
  end
  return nil
end

---Parse tool list output into MCPTool table
---@param output string
---@param server_name string
---@return MCPTool[]
local function parse_tools(output, server_name)
  local tools = {}
  for line in output:gmatch("[^\n]+") do
    local tool_name, args = line:match("^%- ([%w_%-]+) %((.*)%)$")
    if tool_name then
      table.insert(tools, {
        name = tool_name,
        args = args,
        server = server_name,
      })
    end
  end
  return tools
end

---Parse MCP status output into table
---@param output string
---@return table<string, string>
local function parse_status(output)
  local status = {}
  for line in output:gmatch("[^\n]+") do
    local name, state = line:match("^([%w_%-%.]+): (.+)$")
    if name and state then
      status[name] = state
    end
  end
  return status
end

---Fetch tools for a specific MCP server from CLI (synchronous)
---@param server_name string
---@return MCPTool[]
function M.get_tools(server_name)
  local result = vim.fn.system({ "agent", "mcp", "list-tools", server_name })
  return parse_tools(result, server_name)
end

---Fetch tools for a specific MCP server from CLI (async)
---@param server_name string
---@param callback fun(tools: MCPTool[])
function M.get_tools_async(server_name, callback)
  vim.fn.jobstart({ "agent", "mcp", "list-tools", server_name }, {
    stdout_buffered = true,
    on_stdout = function(_, data)
      local output = table.concat(data or {}, "\n")
      vim.schedule(function()
        callback(parse_tools(output, server_name))
      end)
    end,
    on_exit = function(_, code)
      if code ~= 0 then
        vim.schedule(function()
          callback({})
        end)
      end
    end,
  })
end

---Get status of all MCP servers from CLI (synchronous)
---@return table<string, string>
function M.get_status()
  local result = vim.fn.system({ "agent", "mcp", "list" })
  return parse_status(result)
end

---Get status of all MCP servers from CLI (async)
---@param callback fun(status: table<string, string>)
function M.get_status_async(callback)
  vim.fn.jobstart({ "agent", "mcp", "list" }, {
    stdout_buffered = true,
    on_stdout = function(_, data)
      local output = table.concat(data or {}, "\n")
      vim.schedule(function()
        callback(parse_status(output))
      end)
    end,
    on_exit = function(_, code)
      if code ~= 0 then
        vim.schedule(function()
          callback({})
        end)
      end
    end,
  })
end

---Get list of server names for completion
---@return string[]
function M.get_server_names()
  local names = {}
  for _, server in ipairs(M.get_servers()) do
    table.insert(names, server.name)
  end
  return names
end

---Format server info for display
---@param server MCPServer
---@param status? string
---@param tools? MCPTool[]
---@return string[]
local function format_server(server, status, tools)
  local lines = {}

  local icon = server.url and "🌐" or "⚡"
  local status_icon = ""
  if status then
    if status:match("ready") then
      status_icon = " ✓"
    elseif status:match("not loaded") then
      status_icon = " ○"
    elseif status:match("error") then
      status_icon = " ✗"
    end
  end

  table.insert(lines, icon .. " " .. server.name .. status_icon)

  if server.command then
    table.insert(lines, "   Type: Local command")
  elseif server.url then
    table.insert(lines, "   Type: HTTP (" .. server.url:sub(1, 40) .. ")")
  end

  if tools and #tools > 0 then
    table.insert(lines, "   Tools:")
    for _, tool in ipairs(tools) do
      table.insert(lines, "     • " .. tool.name .. "(" .. (tool.args or "") .. ")")
    end
  end

  return lines
end

---Render the MCP floating window with status and tools data
---@param servers table[]
---@param status table<string, string>
---@param tools_map table<string, MCPTool[]>
local function render_mcp_window(servers, status, tools_map)
  local lines = {
    "╭─────────────────────────────────────────╮",
    "│          MCP Servers                    │",
    "╰─────────────────────────────────────────╯",
    "",
    "Legend: ✓ ready  ○ needs approval  ✗ error",
    "",
  }

  for _, server in ipairs(servers) do
    local server_status = status[server.name]
    local tools = tools_map[server.name]
    for _, line in ipairs(format_server(server, server_status, tools)) do
      table.insert(lines, line)
    end
    table.insert(lines, "")
  end

  table.insert(
    lines,
    "─────────────────────────────────────────"
  )
  table.insert(lines, "")
  table.insert(lines, "Use in prompts:")
  table.insert(lines, '  "Use context7 to find React docs"')
  table.insert(lines, '  "Search AWS documentation for S3"')
  table.insert(lines, "")
  table.insert(lines, "Press 'q' to close")

  -- Create buffer
  local buf = vim.api.nvim_create_buf(false, true)
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, lines)
  vim.bo[buf].modifiable = false
  vim.bo[buf].bufhidden = "wipe"

  -- Calculate window size
  local width = 50
  local height = math.min(#lines, 25)
  local row = math.floor((vim.o.lines - height) / 2)
  local col = math.floor((vim.o.columns - width) / 2)

  -- Create floating window
  local win = vim.api.nvim_open_win(buf, true, {
    relative = "editor",
    width = width,
    height = height,
    row = row,
    col = col,
    style = "minimal",
    border = "rounded",
    title = " MCP ",
    title_pos = "center",
  })

  -- Keymaps to close
  vim.keymap.set("n", "q", function()
    vim.api.nvim_win_close(win, true)
  end, { buffer = buf, nowait = true })

  vim.keymap.set("n", "<Esc>", function()
    vim.api.nvim_win_close(win, true)
  end, { buffer = buf, nowait = true })

  -- Highlighting
  vim.api.nvim_buf_add_highlight(buf, -1, "Title", 1, 0, -1)
  for i, line in ipairs(lines) do
    if line:match("^[⚡🌐]") then
      vim.api.nvim_buf_add_highlight(buf, -1, "Function", i - 1, 0, -1)
    elseif line:match("^   Command:") or line:match("^   URL:") then
      vim.api.nvim_buf_add_highlight(buf, -1, "Comment", i - 1, 0, -1)
    elseif line:match('^  "') then
      vim.api.nvim_buf_add_highlight(buf, -1, "String", i - 1, 0, -1)
    end
  end
end

---Show MCP servers in a floating window (async)
function M.show()
  local servers = M.get_servers()

  if #servers == 0 then
    vim.notify("Aide: No MCP servers configured", vim.log.levels.INFO)
    return
  end

  -- Fetch status asynchronously, then fetch tools for ready servers
  M.get_status_async(function(status)
    local tools_map = {}
    local ready_servers = {}

    for _, server in ipairs(servers) do
      local server_status = status[server.name]
      if server_status and server_status:match("ready") then
        table.insert(ready_servers, server)
      end
    end

    if #ready_servers == 0 then
      render_mcp_window(servers, status, tools_map)
      return
    end

    -- Fetch tools for all ready servers concurrently
    local pending = #ready_servers
    for _, server in ipairs(ready_servers) do
      M.get_tools_async(server.name, function(tools)
        tools_map[server.name] = tools
        pending = pending - 1
        if pending == 0 then
          render_mcp_window(servers, status, tools_map)
        end
      end)
    end
  end)
end

---Create a Telescope picker for MCP servers
---@param opts? table
function M.picker(opts)
  local has_telescope, _ = pcall(require, "telescope")
  if not has_telescope then
    -- Fallback to floating window
    M.show()
    return
  end

  opts = opts or {}

  local pickers = require("telescope.pickers")
  local finders = require("telescope.finders")
  local conf = require("telescope.config").values
  local actions = require("telescope.actions")
  local action_state = require("telescope.actions.state")
  local entry_display = require("telescope.pickers.entry_display")

  local servers = M.get_servers()

  if #servers == 0 then
    vim.notify("Aide: No MCP servers configured", vim.log.levels.INFO)
    return
  end

  local displayer = entry_display.create({
    separator = " ",
    items = {
      { width = 3 },
      { width = 30 },
      { remaining = true },
    },
  })

  local function make_display(entry)
    local icon = entry.url and "🌐" or "⚡"
    local type_text = entry.url and "HTTP" or "Local"

    return displayer({
      { icon },
      { entry.name, "TelescopeResultsIdentifier" },
      { type_text, "TelescopeResultsComment" },
    })
  end

  pickers
    .new(opts, {
      prompt_title = "MCP Servers",
      finder = finders.new_table({
        results = servers,
        entry_maker = function(entry)
          return {
            value = entry,
            display = make_display,
            ordinal = entry.name,
            name = entry.name,
            url = entry.url,
            command = entry.command,
          }
        end,
      }),
      sorter = conf.generic_sorter(opts),
      attach_mappings = function(prompt_bufnr)
        actions.select_default:replace(function()
          actions.close(prompt_bufnr)
          local selection = action_state.get_selected_entry()
          if selection then
            -- Insert a prompt hint using this MCP
            local hint = "Use " .. selection.name .. " to "
            local aide = require("aide")
            aide.toggle()
            vim.schedule(function()
              local ui = require("aide.ui")
              if ui.input_buf and vim.api.nvim_buf_is_valid(ui.input_buf) then
                vim.api.nvim_buf_set_lines(ui.input_buf, 0, -1, false, { hint })
                -- Move cursor to end
                if ui.input_win and vim.api.nvim_win_is_valid(ui.input_win) then
                  vim.api.nvim_set_current_win(ui.input_win)
                  vim.cmd("startinsert!")
                end
              end
            end)
          end
        end)
        return true
      end,
    })
    :find()
end

---Get completions for @mcp: prefix
---@param prefix string The text after @mcp:
---@return string[]
function M.complete(prefix)
  local completions = {}
  local servers = M.get_servers()

  for _, server in ipairs(servers) do
    if server.name:lower():find(prefix:lower(), 1, true) then
      table.insert(completions, "@mcp:" .. server.name)
    end
  end

  return completions
end

---Expand @mcp: references in a prompt
---@param prompt string
---@return string
function M.expand_references(prompt)
  -- Replace @mcp:servername with a hint for the agent
  return prompt:gsub("@mcp:([%w_%-%.]+)", function(server_name)
    local server = M.get_server(server_name)
    if server then
      return "using the " .. server_name .. " MCP server"
    end
    return "@mcp:" .. server_name
  end)
end

---Check if prompt contains MCP references
---@param prompt string
---@return boolean
function M.has_references(prompt)
  return prompt:match("@mcp:") ~= nil
end

return M
