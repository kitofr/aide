---Telescope integration for Curvim
---Provides pickers for sessions, actions, and history

local M = {}

---Check if telescope is available
---@return boolean
local function has_telescope()
  local ok, _ = pcall(require, "telescope")
  return ok
end

---Create a session picker
---@param opts? table Telescope options
function M.sessions(opts)
  if not has_telescope() then
    vim.notify("Curvim: Telescope not installed", vim.log.levels.WARN)
    return
  end

  opts = opts or {}

  local pickers = require("telescope.pickers")
  local finders = require("telescope.finders")
  local conf = require("telescope.config").values
  local actions = require("telescope.actions")
  local action_state = require("telescope.actions.state")
  local entry_display = require("telescope.pickers.entry_display")

  local session = require("curvim.session")
  local sessions = session.list()

  if #sessions == 0 then
    vim.notify("Curvim: No saved sessions", vim.log.levels.INFO)
    return
  end

  local displayer = entry_display.create({
    separator = " ",
    items = {
      { width = 30 },
      { width = 10 },
      { width = 20 },
      { remaining = true },
    },
  })

  local function make_display(entry)
    local relative_time = ""
    if entry.updated_at then
      local diff = os.time() - entry.updated_at
      if diff < 60 then
        relative_time = "just now"
      elseif diff < 3600 then
        relative_time = math.floor(diff / 60) .. "m ago"
      elseif diff < 86400 then
        relative_time = math.floor(diff / 3600) .. "h ago"
      else
        relative_time = math.floor(diff / 86400) .. "d ago"
      end
    end

    return displayer({
      { entry.project_name, "TelescopeResultsIdentifier" },
      { entry.backend or "cursor", "TelescopeResultsComment" },
      { relative_time, "TelescopeResultsNumber" },
      { entry.session_id:sub(1, 8), "TelescopeResultsComment" },
    })
  end

  pickers
    .new(opts, {
      prompt_title = "Curvim Sessions",
      finder = finders.new_table({
        results = sessions,
        entry_maker = function(entry)
          local project_name = vim.fn.fnamemodify(entry.project_root or "", ":t")
          return {
            value = entry,
            display = make_display,
            ordinal = project_name .. " " .. (entry.session_id or ""),
            project_name = project_name,
            project_root = entry.project_root,
            session_id = entry.session_id or "",
            backend = entry.backend,
            updated_at = entry.updated_at,
          }
        end,
      }),
      sorter = conf.generic_sorter(opts),
      attach_mappings = function(prompt_bufnr, map)
        -- Enter: Resume session
        actions.select_default:replace(function()
          actions.close(prompt_bufnr)
          local selection = action_state.get_selected_entry()
          if selection then
            -- Change to project directory and open curvim
            vim.cmd("cd " .. selection.project_root)
            local curvim = require("curvim")
            curvim.toggle()
            vim.notify("Curvim: Resumed session for " .. selection.project_name, vim.log.levels.INFO)
          end
        end)

        -- d: Delete session
        map("i", "<C-d>", function()
          local selection = action_state.get_selected_entry()
          if selection then
            session.clear(selection.project_root)
            vim.notify("Curvim: Deleted session for " .. selection.project_name, vim.log.levels.INFO)
            -- Refresh picker
            M.sessions(opts)
          end
        end)

        return true
      end,
    })
    :find()
end

---Create an actions picker
---@param opts? table Telescope options
function M.actions(opts)
  if not has_telescope() then
    vim.notify("Curvim: Telescope not installed", vim.log.levels.WARN)
    return
  end

  opts = opts or {}

  local pickers = require("telescope.pickers")
  local finders = require("telescope.finders")
  local conf = require("telescope.config").values
  local actions_mod = require("telescope.actions")
  local action_state = require("telescope.actions.state")
  local entry_display = require("telescope.pickers.entry_display")

  local curvim_actions = require("curvim.actions")
  local action_list = curvim_actions.list()

  local displayer = entry_display.create({
    separator = " ",
    items = {
      { width = 3 },
      { width = 20 },
      { width = 8 },
      { remaining = true },
    },
  })

  local function make_display(entry)
    local mode_color = {
      ask = "TelescopeResultsNumber",
      plan = "TelescopeResultsConstant",
      agent = "TelescopeResultsFunction",
    }

    return displayer({
      { entry.icon or "", "TelescopeResultsIdentifier" },
      { entry.name, "TelescopeResultsIdentifier" },
      { entry.mode, mode_color[entry.mode] or "TelescopeResultsComment" },
      { entry.description or "", "TelescopeResultsComment" },
    })
  end

  pickers
    .new(opts, {
      prompt_title = "Curvim Actions",
      finder = finders.new_table({
        results = action_list,
        entry_maker = function(entry)
          return {
            value = entry,
            display = make_display,
            ordinal = entry.name .. " " .. (entry.description or ""),
            key = entry.key,
            name = entry.name,
            icon = entry.icon,
            mode = entry.mode,
            description = entry.description,
          }
        end,
      }),
      sorter = conf.generic_sorter(opts),
      attach_mappings = function(prompt_bufnr)
        actions_mod.select_default:replace(function()
          actions_mod.close(prompt_bufnr)
          local selection = action_state.get_selected_entry()
          if selection then
            curvim_actions.run(selection.key)
          end
        end)
        return true
      end,
    })
    :find()
end

---Create a file reference picker (for @file completion)
---@param opts? table Telescope options
---@param prefix? string Prefix to use (@ or #), defaults to #
---@param target_buf? number Buffer to insert into (for input field)
---@param target_win? number Window to focus after selection
function M.references(opts, prefix, target_buf, target_win)
  if not has_telescope() then
    vim.notify("Curvim: Telescope not installed", vim.log.levels.WARN)
    return
  end

  opts = opts or {}
  prefix = prefix or "#"

  local pickers = require("telescope.pickers")
  local finders = require("telescope.finders")
  local conf = require("telescope.config").values
  local actions = require("telescope.actions")
  local action_state = require("telescope.actions.state")

  local context = require("curvim.context")
  local project_root = context.get_project_root()

  -- Use fd or find to list files
  local cmd = { "fd", "--type", "f", "--hidden", "--exclude", ".git", ".", project_root }
  if vim.fn.executable("fd") == 0 then
    cmd = { "find", project_root, "-type", "f", "-not", "-path", "*/.git/*" }
  end

  pickers
    .new(opts, {
      prompt_title = "Insert File Reference (" .. prefix .. ")",
      finder = finders.new_oneshot_job(cmd, {
        entry_maker = function(entry)
          -- Make path relative to project root
          local relative = entry
          if entry:sub(1, #project_root) == project_root then
            relative = entry:sub(#project_root + 2)
          end

          return {
            value = relative,
            display = relative,
            ordinal = relative,
            path = entry,
          }
        end,
      }),
      sorter = conf.generic_sorter(opts),
      attach_mappings = function(prompt_bufnr)
        actions.select_default:replace(function()
          actions.close(prompt_bufnr)
          local selection = action_state.get_selected_entry()
          if selection then
            local ref = prefix .. selection.value
            
            -- If we have a target buffer/window, insert there
            if target_win and vim.api.nvim_win_is_valid(target_win) then
              vim.api.nvim_set_current_win(target_win)
            end
            
            if target_buf and vim.api.nvim_buf_is_valid(target_buf) then
              -- Append to the buffer content
              local lines = vim.api.nvim_buf_get_lines(target_buf, 0, -1, false)
              local last_line = lines[#lines] or ""
              -- Add space if there's content
              if last_line ~= "" and not last_line:match("%s$") then
                ref = " " .. ref
              end
              lines[#lines] = last_line .. ref .. " "
              vim.api.nvim_buf_set_lines(target_buf, 0, -1, false, lines)
              -- Move cursor to end
              vim.api.nvim_win_set_cursor(0, { #lines, #lines[#lines] })
              -- Enter insert mode
              vim.cmd("startinsert!")
            else
              -- Fallback: insert at cursor
              vim.api.nvim_put({ ref .. " " }, "c", true, true)
            end
          end
        end)
        return true
      end,
    })
    :find()
end

---Open file picker for curvim input (used by keymaps)
---@param prefix string The prefix (@ or #)
function M.pick_file_for_input(prefix)
  local ui = require("curvim.ui")
  local input_buf = ui.input_buf
  local input_win = ui.input_win
  
  M.references({}, prefix, input_buf, input_win)
end

---Create a history picker for current project
---@param opts? table Telescope options
function M.history(opts)
  if not has_telescope() then
    vim.notify("Curvim: Telescope not installed", vim.log.levels.WARN)
    return
  end

  opts = opts or {}

  local pickers = require("telescope.pickers")
  local finders = require("telescope.finders")
  local conf = require("telescope.config").values
  local actions = require("telescope.actions")
  local action_state = require("telescope.actions.state")
  local previewers = require("telescope.previewers")
  local entry_display = require("telescope.pickers.entry_display")

  local context = require("curvim.context")
  local session = require("curvim.session")

  local project_root = context.get_project_root()
  local history = session.get_history(project_root)

  if #history == 0 then
    vim.notify("Curvim: No conversation history", vim.log.levels.INFO)
    return
  end

  local displayer = entry_display.create({
    separator = " ",
    items = {
      { width = 10 },
      { width = 6 },
      { remaining = true },
    },
  })

  local function make_display(entry)
    local role_color = entry.role == "user" and "TelescopeResultsFunction" or "TelescopeResultsConstant"
    local preview = entry.content:sub(1, 50):gsub("\n", " ")
    if #entry.content > 50 then
      preview = preview .. "..."
    end

    return displayer({
      { entry.role, role_color },
      { entry.mode or "", "TelescopeResultsComment" },
      { preview, "TelescopeResultsNormal" },
    })
  end

  pickers
    .new(opts, {
      prompt_title = "Conversation History",
      finder = finders.new_table({
        results = history,
        entry_maker = function(entry)
          return {
            value = entry,
            display = make_display,
            ordinal = entry.role .. " " .. entry.content,
            role = entry.role,
            mode = entry.mode,
            content = entry.content,
            timestamp = entry.timestamp,
          }
        end,
      }),
      sorter = conf.generic_sorter(opts),
      previewer = previewers.new_buffer_previewer({
        title = "Message",
        define_preview = function(self, entry)
          local lines = vim.split(entry.content, "\n")
          vim.api.nvim_buf_set_lines(self.state.bufnr, 0, -1, false, lines)
          vim.bo[self.state.bufnr].filetype = "markdown"
        end,
      }),
      attach_mappings = function(prompt_bufnr)
        actions.select_default:replace(function()
          actions.close(prompt_bufnr)
          local selection = action_state.get_selected_entry()
          if selection and selection.role == "user" then
            -- Re-run the user's prompt
            local curvim = require("curvim")
            curvim.run(selection.mode or "ask", selection.content)
          end
        end)
        return true
      end,
    })
    :find()
end

---Register telescope extension
function M.register_extension()
  if not has_telescope() then
    return
  end

  local ok, telescope = pcall(require, "telescope")
  if not ok then
    return
  end

  telescope.register_extension({
    exports = {
      sessions = M.sessions,
      actions = M.actions,
      references = M.references,
      history = M.history,
    },
  })
end

return M
