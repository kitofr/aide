---@ File References for Aide
---Parses @path and #path syntax and expands to file contents

-- Use vim.uv (0.10+) with fallback to vim.loop (0.9.x)
local uv = vim.uv or vim.loop

local M = {}

---@class AideReference
---@field type "file"|"directory"|"glob"|"symbol"|"url"
---@field path string Original reference path
---@field resolved string? Resolved absolute path
---@field content string? File content
---@field error string? Error message if failed

---Pattern to match the bare @/# reference form (stops at whitespace)
local BARE_PATTERN = "^[%w%._%-/~%*%[%]%{%}]+"

---Scan a string for @/# references, supporting three forms:
---  1. Bare:    @path/to/file.md   (stops at whitespace)
---  2. Bracket: @[path with spaces/file.md]
---  3. Quote:   @"path with spaces/file.md"
---@param text string
---@return { path: string, raw: string, start: number, stop: number }[]
local function scan_references(text)
  local out = {}
  local i, n = 1, #text
  while i <= n do
    local c = text:sub(i, i)
    if c == "@" or c == "#" then
      local next_c = text:sub(i + 1, i + 1)
      local path, consumed
      if next_c == "[" then
        -- Bracketed form: @[path with spaces]
        local close = text:find("]", i + 2, true)
        if close then
          path = text:sub(i + 2, close - 1)
          consumed = close - i + 1
        end
      elseif next_c == '"' then
        -- Quoted form: @"path with spaces"
        local close = text:find('"', i + 2, true)
        if close then
          path = text:sub(i + 2, close - 1)
          consumed = close - i + 1
        end
      else
        -- Bare form: @path (stops at whitespace)
        local m = text:sub(i + 1):match(BARE_PATTERN)
        if m and #m > 0 then
          path = m
          consumed = #m + 1
        end
      end
      if path and #path > 0 then
        table.insert(out, {
          path = path,
          raw = text:sub(i, i + consumed - 1),
          start = i,
          stop = i + consumed - 1,
        })
        i = i + consumed
      else
        i = i + 1
      end
    else
      i = i + 1
    end
  end
  return out
end

---Check if a path is a glob pattern
---@param path string
---@return boolean
local function is_glob(path)
  return path:match("[%*%?%[%]]") ~= nil
end

---Check if a path is a URL
---@param path string
---@return boolean
local function is_url(path)
  return path:match("^https?://") ~= nil
end

---Resolve a path relative to project root (with security check)
---@param path string
---@param project_root string
---@return string?, string?
local function resolve_path(path, project_root)
  -- Handle home directory
  if path:match("^~") then
    path = path:gsub("^~", vim.fn.expand("~"))
  -- Handle relative paths
  elseif not path:match("^/") then
    path = project_root .. "/" .. path
  end

  -- Normalize path
  local resolved = vim.fn.fnamemodify(path, ":p")
  local real_root = vim.fn.fnamemodify(project_root, ":p")

  -- Security: Prevent path traversal outside project root
  if not vim.startswith(resolved, real_root) then
    return nil, "Path escapes project root: " .. path
  end

  return resolved, nil
end

---Read file content with size limit
---@param path string
---@param max_size? number Maximum size in bytes (default 100KB)
---@return string?, string?
local function read_file(path, max_size)
  max_size = max_size or 100 * 1024 -- 100KB default

  local stat = uv.fs_stat(path)
  if not stat then
    return nil, "File not found: " .. path
  end

  if stat.type ~= "file" then
    return nil, "Not a file: " .. path
  end

  if stat.size > max_size then
    return nil, string.format("File too large: %s (%d bytes, max %d)", path, stat.size, max_size)
  end

  local file = io.open(path, "r")
  if not file then
    return nil, "Cannot read file: " .. path
  end

  local content = file:read("*a")
  file:close()

  return content, nil
end

---List directory contents
---@param path string
---@param max_depth? number Maximum recursion depth (default 2)
---@return string[], string?
local function list_directory(path, max_depth)
  max_depth = max_depth or 2

  local stat = uv.fs_stat(path)
  if not stat then
    return {}, "Directory not found: " .. path
  end

  if stat.type ~= "directory" then
    return {}, "Not a directory: " .. path
  end

  local files = {}
  local function scan(dir, depth)
    if depth > max_depth then
      return
    end

    local handle = uv.fs_scandir(dir)
    if not handle then
      return
    end

    while true do
      local name, type = uv.fs_scandir_next(handle)
      if not name then
        break
      end

      -- Skip hidden files
      if not name:match("^%.") then
        local full_path = dir .. "/" .. name
        if type == "file" then
          table.insert(files, full_path)
        elseif type == "directory" then
          scan(full_path, depth + 1)
        end
      end
    end
  end

  scan(path, 1)
  table.sort(files)

  return files, nil
end

---Expand glob pattern
---@param pattern string
---@param project_root string
---@return string[]
local function expand_glob(pattern, project_root)
  -- Use vim.fn.glob for pattern expansion
  local full_pattern = project_root .. "/" .. pattern
  local files = vim.fn.glob(full_pattern, false, true)

  -- Filter to only files
  local result = {}
  for _, file in ipairs(files) do
    local stat = uv.fs_stat(file)
    if stat and stat.type == "file" then
      table.insert(result, file)
    end
  end

  return result
end

---Get file extension for syntax highlighting
---@param path string
---@return string
local function get_language(path)
  local util = require("aide.util")
  return util.get_language(path)
end

---Format file content for inclusion in prompt
---@param path string
---@param content string
---@param project_root string
---@return string
local function format_file_content(path, content, project_root)
  -- Make path relative to project root
  local relative_path = path
  if path:sub(1, #project_root) == project_root then
    relative_path = path:sub(#project_root + 2)
  end

  local lang = get_language(path)

  return string.format("File: %s\n```%s\n%s\n```", relative_path, lang, content)
end

---Parse a single reference
---@param ref_str string Reference string (without @)
---@param project_root string
---@return AideReference
function M.parse_reference(ref_str, project_root)
  local ref = {
    type = "file",
    path = ref_str,
    resolved = nil,
    content = nil,
    error = nil,
  }

  -- Check for URL
  if is_url(ref_str) then
    ref.type = "url"
    ref.error = "URL references not yet supported"
    return ref
  end

  -- Resolve path
  local resolved, resolve_err = resolve_path(ref_str, project_root)
  if resolve_err then
    ref.error = resolve_err
    return ref
  end
  ref.resolved = resolved

  -- Check for glob pattern
  if is_glob(ref_str) then
    ref.type = "glob"
    local files = expand_glob(ref_str, project_root)

    if #files == 0 then
      ref.error = "No files match pattern: " .. ref_str
      return ref
    end

    -- Combine content from all matching files
    local contents = {}
    for _, file in ipairs(files) do
      local content = read_file(file)
      if content then
        table.insert(contents, format_file_content(file, content, project_root))
      end
    end

    if #contents > 0 then
      ref.content = table.concat(contents, "\n\n")
    else
      ref.error = "Could not read any matching files"
    end

    return ref
  end

  -- Check if directory
  local stat = uv.fs_stat(resolved)
  if stat and stat.type == "directory" then
    ref.type = "directory"
    local files, err = list_directory(resolved)

    if err then
      ref.error = err
      return ref
    end

    if #files == 0 then
      ref.error = "Directory is empty: " .. ref_str
      return ref
    end

    -- Format as file listing
    local relative_files = {}
    for _, file in ipairs(files) do
      if file:sub(1, #project_root) == project_root then
        table.insert(relative_files, file:sub(#project_root + 2))
      else
        table.insert(relative_files, file)
      end
    end

    ref.content =
      string.format("Directory: %s\nFiles:\n- %s", ref_str, table.concat(relative_files, "\n- "))

    return ref
  end

  -- Regular file
  local content, err = read_file(resolved)
  if err then
    ref.error = err
    return ref
  end

  ref.content = format_file_content(resolved, content, project_root)
  return ref
end

---Extract all @ and # references from text
---@param text string
---@return string[] List of reference strings (without @ or #)
function M.extract_references(text)
  local refs = {}
  local seen = {}

  for _, m in ipairs(scan_references(text)) do
    if not seen[m.path] then
      seen[m.path] = true
      table.insert(refs, m.path)
    end
  end

  return refs
end

---Expand all @ and # references in a prompt
---@param prompt string
---@param project_root? string
---@return string Expanded prompt
---@return AideReference[] Parsed references
function M.expand(prompt, project_root)
  if not project_root then
    local context = require("aide.context")
    project_root = context.get_project_root()
  end

  local matches = scan_references(prompt)
  if #matches == 0 then
    return prompt, {}
  end

  local parsed_refs = {}
  local expanded_contents = {}
  local errors = {}
  local seen = {}

  for _, m in ipairs(matches) do
    if not seen[m.path] then
      seen[m.path] = true
      local ref = M.parse_reference(m.path, project_root)
      table.insert(parsed_refs, ref)

      if ref.error then
        table.insert(errors, string.format("Warning: %s - %s", m.path, ref.error))
      elseif ref.content then
        table.insert(expanded_contents, ref.content)
      end
    end
  end

  -- Strip each matched span (reverse order keeps earlier indices valid)
  local clean_prompt = prompt
  for i = #matches, 1, -1 do
    local m = matches[i]
    clean_prompt = clean_prompt:sub(1, m.start - 1) .. clean_prompt:sub(m.stop + 1)
  end
  clean_prompt = clean_prompt:gsub("%s+", " "):gsub("^%s+", ""):gsub("%s+$", "")

  -- Build final prompt
  local parts = {}

  -- Add errors as warnings
  if #errors > 0 then
    table.insert(parts, table.concat(errors, "\n"))
    table.insert(parts, "")
  end

  -- Add expanded file contents
  if #expanded_contents > 0 then
    table.insert(parts, table.concat(expanded_contents, "\n\n"))
    table.insert(parts, "")
  end

  -- Add the cleaned prompt
  table.insert(parts, clean_prompt)

  return table.concat(parts, "\n"), parsed_refs
end

---Check if prompt contains any @ or # references
---@param prompt string
---@return boolean
function M.has_references(prompt)
  return #scan_references(prompt) > 0
end

---Get completion candidates for @ references
---@param prefix string Current input after @
---@param project_root? string
---@return string[]
function M.complete(prefix, project_root)
  if not project_root then
    local context = require("aide.context")
    project_root = context.get_project_root()
  end

  local candidates = {}

  -- If prefix has a directory part, complete within that directory
  local dir = vim.fn.fnamemodify(prefix, ":h")
  local base = vim.fn.fnamemodify(prefix, ":t")

  local search_dir = project_root
  if dir ~= "." then
    search_dir = project_root .. "/" .. dir
  end

  local stat = uv.fs_stat(search_dir)
  if not stat or stat.type ~= "directory" then
    return candidates
  end

  local handle = uv.fs_scandir(search_dir)
  if not handle then
    return candidates
  end

  while true do
    local name, type = uv.fs_scandir_next(handle)
    if not name then
      break
    end

    -- Skip hidden files unless explicitly requested
    if not name:match("^%.") or base:match("^%.") then
      if name:match("^" .. vim.pesc(base)) then
        local entry = dir ~= "." and (dir .. "/" .. name) or name
        if type == "directory" then
          entry = entry .. "/"
        end
        table.insert(candidates, entry)
      end
    end
  end

  table.sort(candidates)
  return candidates
end

-- Expose scanner for testing
M._scan = scan_references

return M
