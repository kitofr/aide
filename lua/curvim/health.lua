---Health checks for Curvim
---Integrates with :checkhealth curvim

local M = {}

---Run health checks
---Called by :checkhealth curvim
function M.check()
  vim.health.start("curvim")

  -- Check Neovim version
  M.check_neovim_version()

  -- Check backend availability
  M.check_backend()

  -- Check configuration
  M.check_config()

  -- Check session storage
  M.check_storage()
end

---Check Neovim version
function M.check_neovim_version()
  local version = vim.version()
  local version_str = string.format("%d.%d.%d", version.major, version.minor, version.patch)

  if version.major == 0 and version.minor < 9 then
    vim.health.error(
      "Neovim version " .. version_str .. " is not supported",
      { "Upgrade to Neovim 0.9.0 or later" }
    )
  elseif version.major == 0 and version.minor < 10 then
    vim.health.warn(
      "Neovim version " .. version_str .. " works but 0.10+ is recommended",
      { "Upgrade to Neovim 0.10+ for better async support (vim.system)" }
    )
  else
    vim.health.ok("Neovim version " .. version_str)
  end
end

---Check backend availability
function M.check_backend()
  local config = require("curvim.config")
  local backend = require("curvim.backend")

  local cfg = config.get()
  local backend_name = cfg.backend or "cursor"

  vim.health.info("Configured backend: " .. backend_name)

  -- Check CLI availability
  local ok, err = backend.check_cli()
  if ok then
    vim.health.ok("Backend CLI is available")

    -- Try to get version
    local version = backend.get_version()
    if version then
      vim.health.ok("Backend version: " .. version)
    end
  else
    vim.health.error("Backend CLI not available: " .. (err or "unknown error"), {
      "Ensure the CLI command is installed and on your PATH",
      "For Cursor Agent: install Cursor and run 'agent --version'",
      "Check cli.command in your config if using a custom path",
    })
  end

  -- Check authentication (Cursor-specific)
  if backend_name == "cursor" then
    M.check_cursor_auth()
  end
end

---Check Cursor authentication status
function M.check_cursor_auth()
  local result = vim.fn.system("agent status 2>&1")
  local exit_code = vim.v.shell_error

  if exit_code == 0 then
    if result:match("Logged in") or result:match("authenticated") then
      vim.health.ok("Cursor authentication: logged in")
    else
      vim.health.info("Cursor authentication status: " .. vim.trim(result):sub(1, 100))
    end
  else
    vim.health.warn("Could not check authentication status", {
      "Run 'agent login' to authenticate with Cursor",
    })
  end
end

---Check configuration
function M.check_config()
  local config = require("curvim.config")

  local ok, err = pcall(function()
    config.validate()
  end)

  if ok then
    vim.health.ok("Configuration is valid")
  else
    vim.health.error("Configuration error: " .. tostring(err), {
      "Check your require('curvim').setup({}) call",
      "See :help curvim-configuration for options",
    })
  end

  -- Show key config values
  local cfg = config.get()
  vim.health.info("UI layout: " .. cfg.ui.layout)
  vim.health.info("Output format: " .. cfg.cli.output_format)

  if cfg.model then
    vim.health.info("Model: " .. cfg.model)
  end
end

---Check session storage
function M.check_storage()
  local storage = require("curvim.storage")
  local session = require("curvim.session")

  local stats = session.stats()

  vim.health.ok("Session storage directory: " .. stats.data_dir)
  vim.health.info("Stored sessions: " .. stats.stored_sessions)
  vim.health.info("Active sessions: " .. stats.active_sessions)

  -- Check directory is writable
  local data_dir = storage.get_data_dir()
  if vim.fn.isdirectory(data_dir) == 1 then
    vim.health.ok("Storage directory exists and is accessible")
  else
    -- Try to create it
    if vim.fn.mkdir(data_dir, "p") == 1 then
      vim.health.ok("Created storage directory")
    else
      vim.health.warn("Could not create storage directory", {
        "Sessions will not persist across Neovim restarts",
        "Check permissions on: " .. data_dir,
      })
    end
  end
end

---Get a summary of health status (for statusline etc.)
---@return table
function M.summary()
  local backend = require("curvim.backend")
  local session = require("curvim.session")

  local cli_ok, _ = backend.check_cli()

  return {
    cli_available = cli_ok,
    backend_name = backend.get_backend_name(),
    backend_version = backend.get_version(),
    active_sessions = session.stats().active_sessions,
  }
end

return M
