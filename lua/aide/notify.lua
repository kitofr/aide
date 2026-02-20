---@class AideNotify
---Desktop notifications for Aide with rich context
local M = {}

-- Use vim.uv (0.10+) with fallback to vim.loop (0.9.x)
local uv = vim.uv or vim.loop

---Detect the current operating system
---@return "macos"|"linux"|"windows"|"unknown"
local function detect_os()
  local uname = uv.os_uname()
  local sysname = uname.sysname:lower()

  if sysname:match("darwin") then
    return "macos"
  elseif sysname:match("linux") then
    return "linux"
  elseif sysname:match("windows") or sysname:match("mingw") then
    return "windows"
  end
  return "unknown"
end

---Get project name from project root
---@return string
local function get_project_name()
  local ok, context = pcall(require, "aide.context")
  if ok then
    local root = context.get_project_root()
    if root then
      return vim.fn.fnamemodify(root, ":t") or "Unknown Project"
    end
  end
  return vim.fn.fnamemodify(vim.fn.getcwd(), ":t") or "Neovim"
end

---Check if Neovim window is focused
---@return boolean
local function is_focused()
  -- vim.g.aide_nvim_focused is set by autocmds if configured
  -- Default to true (assume focused) if not set
  return vim.g.aide_nvim_focused ~= false
end

---Escape a string for safe use inside AppleScript double-quoted strings
---@param s string
---@return string
local function applescript_escape(s)
  -- AppleScript double-quoted strings need backslash and double-quote escaped
  return s:gsub("\\", "\\\\"):gsub('"', '\\"')
end

---Send a macOS notification using osascript
---Passes the script via stdin to avoid AppleScript injection
---@param title string
---@param subtitle string
---@param message string
---@param sound? boolean Play sound (default: true)
local function notify_macos(title, subtitle, message, sound)
  local sound_cmd = ""
  if sound ~= false then
    sound_cmd = ' sound name "Glass"'
  end

  local subtitle_cmd = ""
  if subtitle and subtitle ~= "" then
    subtitle_cmd = string.format(' subtitle "%s"', applescript_escape(subtitle))
  end

  local script = string.format(
    'display notification "%s" with title "%s"%s%s',
    applescript_escape(message),
    applescript_escape(title),
    subtitle_cmd,
    sound_cmd
  )

  -- Pass script via stdin to osascript (avoids shell interpretation)
  local chan = vim.fn.jobstart({ "osascript" }, {
    detach = true,
    on_exit = function(_, code)
      if code ~= 0 then
        -- Fallback: try terminal-notifier if osascript fails
        vim.schedule(function()
          local args = {
            "terminal-notifier",
            "-title",
            title,
            "-message",
            message,
            "-sound",
            "default",
          }
          if subtitle and subtitle ~= "" then
            table.insert(args, "-subtitle")
            table.insert(args, subtitle)
          end
          vim.fn.jobstart(args, { detach = true })
        end)
      end
    end,
  })

  if chan > 0 then
    vim.fn.chansend(chan, script)
    vim.fn.chanclose(chan, "stdin")
  end
end

---Send a Linux notification using notify-send
---@param title string
---@param subtitle string
---@param message string
---@param urgency? "low"|"normal"|"critical"
local function notify_linux(title, subtitle, message, urgency)
  urgency = urgency or "normal"

  -- Combine subtitle and message for Linux (no native subtitle support)
  local body = message
  if subtitle and subtitle ~= "" then
    body = subtitle .. "\n" .. message
  end

  vim.fn.jobstart({
    "notify-send",
    "--app-name=Aide",
    "--urgency=" .. urgency,
    "--icon=terminal",
    title,
    body,
  }, { detach = true })
end

---Send a Windows notification using PowerShell
---@param title string
---@param subtitle string
---@param message string
local function notify_windows(title, subtitle, message)
  -- Combine subtitle and message for Windows
  local body = message
  if subtitle and subtitle ~= "" then
    body = subtitle .. " - " .. message
  end

  local ps_script = string.format(
    [[
    Add-Type -AssemblyName System.Windows.Forms
    $global:balloon = New-Object System.Windows.Forms.NotifyIcon
    $path = (Get-Process -id $pid).Path
    $balloon.Icon = [System.Drawing.Icon]::ExtractAssociatedIcon($path)
    $balloon.BalloonTipIcon = [System.Windows.Forms.ToolTipIcon]::Info
    $balloon.BalloonTipText = '%s'
    $balloon.BalloonTipTitle = '%s'
    $balloon.Visible = $true
    $balloon.ShowBalloonTip(5000)
    ]],
    body:gsub("'", "''"),
    title:gsub("'", "''")
  )

  vim.fn.jobstart({
    "powershell",
    "-NoProfile",
    "-Command",
    ps_script,
  }, { detach = true })
end

---@class NotifyOpts
---@field sound? boolean Play sound (macOS)
---@field urgency? "low"|"normal"|"critical" Urgency level (Linux)
---@field force? boolean Send even if Neovim is focused
---@field subtitle? string Subtitle/context line (project name, etc.)
---@field action? string Action hint for the user

---Send a desktop notification (cross-platform)
---@param title string Notification title
---@param message string Notification body
---@param opts? NotifyOpts
function M.send(title, message, opts)
  opts = opts or {}

  -- Don't notify if Neovim is focused (unless forced)
  if not opts.force and is_focused() then
    return
  end

  local subtitle = opts.subtitle or ""
  local os_type = detect_os()

  -- Append action hint to message if provided
  local full_message = message
  if opts.action and opts.action ~= "" then
    full_message = message .. "\n→ " .. opts.action
  end

  if os_type == "macos" then
    notify_macos(title, subtitle, full_message, opts.sound)
  elseif os_type == "linux" then
    notify_linux(title, subtitle, full_message, opts.urgency)
  elseif os_type == "windows" then
    notify_windows(title, subtitle, full_message)
  end
end

---@class TaskContext
---@field project? string Project name
---@field prompt? string User's original prompt (truncated)
---@field duration? number How long the task took in seconds
---@field file_count? number Number of files affected

---Notify that agent task is complete
---@param mode string The mode that completed (ask, plan, agent, debug)
---@param success boolean Whether the task completed successfully
---@param ctx? TaskContext Additional context about the task
function M.task_complete(mode, success, ctx)
  local config = require("aide.config").get()

  if not config.notifications or not config.notifications.enabled then
    return
  end

  ctx = ctx or {}
  local duration = ctx.duration or 0

  -- Skip notifications for short tasks — the user is likely still looking
  local min_dur = (config.notifications.min_duration or 10)
  if duration < min_dur then
    return
  end

  -- Also skip error notifications if disabled
  if not success and not config.notifications.on_error then
    return
  end

  -- Title: what happened + which project
  local project = ctx.project or get_project_name()
  local title = string.format("Aide %s — %s", success and "Complete" or "Failed", project)

  -- Subtitle: mode + duration
  local mode_name = mode:sub(1, 1):upper() .. mode:sub(2)
  local duration_str
  if duration < 60 then
    duration_str = string.format("%.0fs", duration)
  else
    duration_str = string.format("%dm %ds", math.floor(duration / 60), math.floor(duration) % 60)
  end
  local subtitle = string.format("%s · %s", mode_name, duration_str)

  -- Message: the prompt the user asked (most important context)
  local message_parts = {}

  if ctx.prompt and ctx.prompt ~= "" then
    local short_prompt = ctx.prompt:sub(1, 60):gsub("\n", " ")
    if #ctx.prompt > 60 then
      short_prompt = short_prompt .. "…"
    end
    table.insert(message_parts, short_prompt)
  end

  if ctx.file_count and ctx.file_count > 0 then
    table.insert(message_parts, string.format("%d file(s) changed", ctx.file_count))
  end

  local message = #message_parts > 0 and table.concat(message_parts, "\n") or "Done"

  M.send(title, message, {
    sound = config.notifications.sound,
    urgency = success and "normal" or "critical",
    subtitle = subtitle,
  })
end

---Set up focus tracking autocmds
function M.setup_focus_tracking()
  local group = vim.api.nvim_create_augroup("AideFocusTracking", { clear = true })

  vim.api.nvim_create_autocmd("FocusGained", {
    group = group,
    callback = function()
      vim.g.aide_nvim_focused = true
    end,
  })

  vim.api.nvim_create_autocmd("FocusLost", {
    group = group,
    callback = function()
      vim.g.aide_nvim_focused = false
    end,
  })

  -- Initialize as focused
  vim.g.aide_nvim_focused = true
end

return M
