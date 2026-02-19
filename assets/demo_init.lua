-- Minimal init for VHS demo recording
-- Loads aide.nvim from the local repo

-- Add the plugin to runtimepath
vim.opt.runtimepath:prepend(vim.fn.getcwd())

-- Basic editor settings for a clean look
vim.o.number = true
vim.o.signcolumn = "yes"
vim.o.termguicolors = true
vim.o.showmode = false
vim.o.cmdheight = 1
vim.o.laststatus = 2

-- Setup aide
require("aide").setup({
  ui = {
    layout = "split",
    split_width = 55,
    split_position = "right",
  },
})
