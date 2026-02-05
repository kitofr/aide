---Shared utilities for Aide
---Common helpers used across multiple modules

local M = {}

---Map file extensions to language names for syntax highlighting
---@type table<string, string>
M.lang_map = {
  lua = "lua",
  py = "python",
  js = "javascript",
  ts = "typescript",
  jsx = "jsx",
  tsx = "tsx",
  rs = "rust",
  go = "go",
  rb = "ruby",
  java = "java",
  c = "c",
  cpp = "cpp",
  h = "c",
  hpp = "cpp",
  cs = "csharp",
  php = "php",
  swift = "swift",
  kt = "kotlin",
  scala = "scala",
  sh = "bash",
  bash = "bash",
  zsh = "zsh",
  fish = "fish",
  sql = "sql",
  json = "json",
  yaml = "yaml",
  yml = "yaml",
  toml = "toml",
  xml = "xml",
  html = "html",
  css = "css",
  scss = "scss",
  md = "markdown",
  vim = "vim",
  ex = "elixir",
  exs = "elixir",
  erl = "erlang",
  hs = "haskell",
  ml = "ocaml",
  clj = "clojure",
  lisp = "lisp",
  r = "r",
  jl = "julia",
  dart = "dart",
  zig = "zig",
  nix = "nix",
}

---Get file language from extension
---@param path string
---@return string
function M.get_language(path)
  local ext = vim.fn.fnamemodify(path, ":e")
  return M.lang_map[ext] or ext
end

return M
