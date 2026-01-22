-- Minimal init for running tests
-- Usage: nvim --headless -u tests/minimal_init.lua -c "PlenaryBustedDirectory tests/ {minimal_init = 'tests/minimal_init.lua'}"

local plenary_dir = os.getenv("PLENARY_DIR") or "/tmp/plenary.nvim"

-- Clone plenary if not present
if vim.fn.isdirectory(plenary_dir) == 0 then
  vim.fn.system({
    "git",
    "clone",
    "--depth",
    "1",
    "https://github.com/nvim-lua/plenary.nvim",
    plenary_dir,
  })
end

-- Add plenary to runtimepath
vim.opt.rtp:append(plenary_dir)

-- Add curvim to runtimepath
vim.opt.rtp:append(".")

-- Load plugin
vim.cmd([[runtime plugin/curvim.lua]])
