-- luacheck configuration for aide.nvim
globals = {
  "vim",
}

-- Don't warn about unused function arguments (common in callbacks)
unused_args = false

-- No max line length (stylua handles formatting)
max_line_length = false

-- Exclude test dependencies
exclude_files = {
  "tests/minimal_init.lua",
}
