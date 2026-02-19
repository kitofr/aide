---Repo Map for Aide
---Extracts top-level definitions from project files using Treesitter
---and provides a condensed project structure map for AI context

local uv = vim.uv or vim.loop

local M = {}

---@type table<string, string>? Cached repo map keyed by project root
M._cache = {}

---@type table<string, number>? Timestamp of last cache build
M._cache_time = {}

---@type number Cache TTL in seconds (rebuild after this)
M._cache_ttl = 120

---Maximum total characters for the repo map (to avoid blowing up context)
M._max_chars = 3000

---Maximum number of files to scan
M._max_files = 200

---Treesitter queries for extracting top-level definitions per language
---@type table<string, string>
local TS_QUERIES = {
  lua = [[
    (function_declaration name: (_) @name)
    (assignment_statement (variable_list (variable field: (identifier) @name)))
  ]],
  python = [[
    (function_definition name: (identifier) @name)
    (class_definition name: (identifier) @name)
  ]],
  javascript = [[
    (function_declaration name: (identifier) @name)
    (class_declaration name: (identifier) @name)
    (export_statement declaration: (function_declaration name: (identifier) @name))
    (export_statement declaration: (class_declaration name: (identifier) @name))
  ]],
  typescript = [[
    (function_declaration name: (identifier) @name)
    (class_declaration name: (identifier) @name)
    (export_statement declaration: (function_declaration name: (identifier) @name))
    (export_statement declaration: (class_declaration name: (identifier) @name))
    (interface_declaration name: (type_identifier) @name)
  ]],
  go = [[
    (function_declaration name: (identifier) @name)
    (method_declaration name: (field_identifier) @name)
    (type_declaration (type_spec name: (type_identifier) @name))
  ]],
  rust = [[
    (function_item name: (identifier) @name)
    (struct_item name: (type_identifier) @name)
    (enum_item name: (type_identifier) @name)
    (trait_item name: (type_identifier) @name)
    (impl_item type: (type_identifier) @name)
  ]],
  ruby = [[
    (method name: (identifier) @name)
    (class name: (constant) @name)
    (module name: (constant) @name)
  ]],
}

-- typescript aliases
TS_QUERIES["typescriptreact"] = TS_QUERIES["typescript"]
TS_QUERIES["javascriptreact"] = TS_QUERIES["javascript"]

---Get list of project files respecting .gitignore
---@param project_root string
---@return string[]
local function get_project_files(project_root)
  local files = vim.fn.systemlist({ "git", "-C", project_root, "ls-files" })
  if vim.v.shell_error ~= 0 then
    return {}
  end

  -- Limit file count
  if #files > M._max_files then
    files = vim.list_slice(files, 1, M._max_files)
  end

  return files
end

---Get filetype for a file path
---@param filepath string
---@return string?
local function get_filetype(filepath)
  local ext = vim.fn.fnamemodify(filepath, ":e")
  local ft_map = {
    lua = "lua",
    py = "python",
    js = "javascript",
    jsx = "javascriptreact",
    ts = "typescript",
    tsx = "typescriptreact",
    go = "go",
    rs = "rust",
    rb = "ruby",
  }
  return ft_map[ext]
end

---Extract definition names from a file using Treesitter
---@param filepath string Absolute path to the file
---@param filetype string Language/filetype
---@return string[]? List of definition names, or nil if parsing fails
local function extract_definitions(filepath, filetype)
  local query_str = TS_QUERIES[filetype]
  if not query_str then
    return nil
  end

  -- Read file content
  local stat = uv.fs_stat(filepath)
  if not stat or stat.type ~= "file" or stat.size > 100 * 1024 then
    return nil
  end

  local file = io.open(filepath, "r")
  if not file then
    return nil
  end
  local content = file:read("*a")
  file:close()

  if not content or content == "" then
    return nil
  end

  -- Get the Treesitter language name
  local ts_lang = filetype
  if filetype == "typescriptreact" then
    ts_lang = "tsx"
  elseif filetype == "javascriptreact" then
    ts_lang = "javascript"
  end

  -- Try to parse with Treesitter
  local ok, parser = pcall(vim.treesitter.get_string_parser, content, ts_lang)
  if not ok or not parser then
    return nil
  end

  local parse_ok, trees = pcall(function()
    return parser:parse()
  end)
  if not parse_ok or not trees or #trees == 0 then
    return nil
  end

  local root = trees[1]:root()

  -- Run the query
  local query_ok, query = pcall(vim.treesitter.query.parse, ts_lang, query_str)
  if not query_ok or not query then
    return nil
  end

  local names = {}
  local seen = {}

  for _, match, _ in query:iter_matches(root, content) do
    for _, node in pairs(match) do
      local text_ok, name = pcall(vim.treesitter.get_node_text, node, content)
      if text_ok and name and not seen[name] then
        seen[name] = true
        table.insert(names, name)
      end
    end
  end

  return #names > 0 and names or nil
end

---Build the repo map for a project
---@param project_root string
---@return string The formatted repo map text
function M.build(project_root)
  local files = get_project_files(project_root)
  if #files == 0 then
    return ""
  end

  local entries = {}
  local total_chars = 0

  for _, rel_path in ipairs(files) do
    if total_chars >= M._max_chars then
      break
    end

    local ft = get_filetype(rel_path)
    if ft then
      local abs_path = project_root .. "/" .. rel_path
      local defs = extract_definitions(abs_path, ft)
      if defs and #defs > 0 then
        local entry = rel_path .. ": " .. table.concat(defs, ", ")
        total_chars = total_chars + #entry + 1
        if total_chars <= M._max_chars then
          table.insert(entries, entry)
        end
      end
    end
  end

  if #entries == 0 then
    return ""
  end

  return "Project structure:\n" .. table.concat(entries, "\n")
end

---Get the repo map, using cache if available
---@param project_root string
---@return string
function M.get(project_root)
  local now = os.time()
  local cached_time = M._cache_time[project_root]

  if cached_time and (now - cached_time) < M._cache_ttl and M._cache[project_root] then
    return M._cache[project_root]
  end

  local map = M.build(project_root)
  M._cache[project_root] = map
  M._cache_time[project_root] = now

  return map
end

---Invalidate the cache for a project
---@param project_root string
function M.invalidate(project_root)
  M._cache[project_root] = nil
  M._cache_time[project_root] = nil
end

---Clear all caches
function M.clear()
  M._cache = {}
  M._cache_time = {}
end

return M
