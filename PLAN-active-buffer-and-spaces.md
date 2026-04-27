# Plan — Active Buffer Detection + Paths With Spaces

Status: **✅ COMPLETED**

All features implemented and tested:
- Active buffer detection (tracks last real editor buffer)
- Paths with spaces support (bare, bracket, and quote forms)
- Telescope integration with auto-bracketing
- Omni-completion with bracketing and widened findstart
- Comprehensive test suite

## Problem 1 — Aide sees `aide://input` as the current file

`lua/aide/init.lua:177` calls `context.get_context(nil, mode == "agent")`,
which falls back to `nvim_get_current_buf()`. When the user sends a prompt
from the Aide input window, that current buffer is `aide://input` — so
`ctx.file_path`, `ctx.file_type` and (in agent mode) `ctx.buffer_content`
describe the input buffer, not the file being edited.

### Fix — track the last real editor buffer/window

In `lua/aide/ui.lua`:

- Add module fields: `M.last_editor_buf = nil`, `M.last_editor_win = nil`.
- Add a `WinLeave` / `BufLeave` autocmd in a new augroup `AideLastEditor`
  that records the pair whenever we leave a buffer whose name is non-empty,
  does not start with `aide://`, has `buftype == ""`, and whose window is
  not an Aide window.

  ```lua
  vim.api.nvim_create_autocmd({ "WinLeave", "BufLeave" }, {
    group = vim.api.nvim_create_augroup("AideLastEditor", { clear = true }),
    callback = function(args)
      local buf = args.buf
      local win = vim.api.nvim_get_current_win()
      local name = vim.api.nvim_buf_get_name(buf)
      if name == "" then return end
      if name:match("^aide://") then return end
      if vim.bo[buf].buftype ~= "" then return end
      if is_aide_window(win) then return end
      M.last_editor_buf = buf
      M.last_editor_win = win
    end,
  })
  ```

- Set the pair opportunistically in `M.open(mode)` just before focusing the
  panel, so the first toggle still has a value even if no `WinLeave` fired.
- Expose `M.get_active_editor_buf()` returning `M.last_editor_buf` only if it
  still points to a valid, loaded, non-Aide buffer; otherwise `nil`.

In `lua/aide/init.lua` (line 177):

```lua
local ui = require("aide.ui")
local active_buf = ui.get_active_editor_buf()
local ctx = context.get_context(active_buf, mode == "agent")
```

This preserves today's mode semantics — full content in `agent`, just
path/type in `ask` — while pointing at the correct buffer.
`context.get_project_root(buf)` already accepts the buffer arg, so the
project root resolves from the real file too.

## Problem 2 — Paths with spaces (`Bok I/...`)

The current regex in `lua/aide/references.lua:18` is:

```
REFERENCE_PATTERN = "[@#]([%w%._%-/~%*%[%]%{%}]+)"
```

No space, so `@@Bok I/Current-Draft/file.md` matches only `Bok`.
The user already tried `@[Bok I/...]` manually; the warning proves the
parser included the literal `[` and failed to find a file.

### Fix — accept bracketed and quoted forms, plus bare

In `lua/aide/references.lua`, replace the constant + `extract_references`
with a left-to-right scanner. Drop-in replacement:

```lua
---Pattern to match the bare @/# reference form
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
        local close = text:find("]", i + 2, true)
        if close then
          path = text:sub(i + 2, close - 1)
          consumed = close - i + 1
        end
      elseif next_c == '"' then
        local close = text:find('"', i + 2, true)
        if close then
          path = text:sub(i + 2, close - 1)
          consumed = close - i + 1
        end
      else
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

M._scan = scan_references

function M.extract_references(text)
  local refs, seen = {}, {}
  for _, m in ipairs(scan_references(text)) do
    if not seen[m.path] then
      seen[m.path] = true
      table.insert(refs, m.path)
    end
  end
  return refs
end

function M.has_references(prompt)
  return #scan_references(prompt) > 0
end
```

Rewrite `M.expand` to use the scanner so spans (including the brackets/quotes)
are stripped from the cleaned prompt:

```lua
function M.expand(prompt, project_root)
  if not project_root then
    local context = require("aide.context")
    project_root = context.get_project_root()
  end

  local matches = scan_references(prompt)
  if #matches == 0 then
    return prompt, {}
  end

  local parsed_refs, expanded_contents, errors = {}, {}, {}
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

  local parts = {}
  if #errors > 0 then
    table.insert(parts, table.concat(errors, "\n"))
    table.insert(parts, "")
  end
  if #expanded_contents > 0 then
    table.insert(parts, table.concat(expanded_contents, "\n\n"))
    table.insert(parts, "")
  end
  table.insert(parts, clean_prompt)

  return table.concat(parts, "\n"), parsed_refs
end
```

`resolve_path` already handles spaces — the bug was purely the regex.

### Telescope picker — auto-bracket on selection

In `lua/aide/telescope.lua` `M.references` (around line 254):

```lua
local ref
if selection.value:find(" ", 1, true) then
  ref = prefix .. "[" .. selection.value .. "]"
else
  ref = prefix .. selection.value
end
```

### Omni-completion — wrap + widen findstart

In `lua/aide/ui.lua` `aide_complete`:

- In both completion branches (open-buffer near line 832, filesystem after),
  build the `word`:

  ```lua
  local value = rel_path:find(" ", 1, true) and ("[" .. rel_path .. "]") or rel_path
  word = ref_prefix .. value,
  ```

- Widen the word boundary at line 778. After the existing scan, if the line
  up to `start` ends with `@[` or `#[` and there is no closing `]` yet,
  rewind `start` to that `[` so omni-completion keeps the token together
  across spaces.

## Tests

- `tests/references_spec.lua` (new): bare, bracket, quote, mixed
  (`See @[Bok I/a.md] and @b.md`), malformed (`@[unterminated` stays as
  plain text, no crash).
- `tests/context_spec.lua`: regression asserting `get_context(buf, true)`
  uses the passed buf, not the current one.

## Files touched

- `lua/aide/references.lua` — scanner + bracket/quote patterns + expand fix
- `lua/aide/ui.lua` — `last_editor_buf/win`, autocmd, `get_active_editor_buf()`,
  omni-complete bracket wrap, widen `findstart`
- `lua/aide/init.lua` — pass `ui.get_active_editor_buf()` into `context.get_context`
- `lua/aide/telescope.lua` — bracket-wrap in `M.references` when path has spaces
- `tests/references_spec.lua` (new), `tests/context_spec.lua` (amend)

## Out of scope

- Escaping beyond `[...]` and `"..."`
- Showing the active filename in the input winbar
- Changes to `@mcp:` or mention parsing

## Todos

- [x] `refs-pattern`  — scanner + new patterns in `references.lua`
- [x] `refs-expand`   — rewrite `M.expand` to use scanner
- [x] `ui-last-editor` — `last_editor_buf`/`win` + autocmd + getter in `ui.lua`
- [x] `init-ctx`       — thread `ui.get_active_editor_buf()` into `context.get_context` in `init.lua`
- [x] `ui-complete`    — bracket-wrap completions and widen `findstart` for `@[`/`#[`/`@"`/`#"`
- [x] `telescope-wrap` — bracket-wrap selection in `telescope.lua`
- [x] `tests`          — `tests/references_spec.lua` (new) + `context_spec` regression
