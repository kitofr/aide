---Backend Interface for Curvim
---Defines the protocol that any AI agent backend must implement

---@class CurvimBackend
---@field name string Display name of the backend
---@field command string CLI command to execute
---@field supports_streaming boolean Whether backend supports streaming output
---@field supports_resume boolean Whether backend supports session resume

---@class CurvimBackendModule
---@field name string
---@field check fun(): boolean, string? Check if backend is available, returns (ok, error_msg)
---@field get_version fun(): string? Get backend version string
---@field build_command fun(config: CurvimConfig, request: CurvimRequest): string, string[] Build command and args
---@field parse_line fun(line: string): CurvimChunk? Parse a line of output into a chunk
---@field supports_streaming boolean
---@field supports_resume boolean
---@field get_session_id fun(data: table): string? Extract session ID from parsed data

local M = {}

---@type table<string, CurvimBackendModule>
M.backends = {}

---Register a backend
---@param name string
---@param backend CurvimBackendModule
function M.register(name, backend)
  -- Validate required fields
  assert(backend.name, "Backend must have a name")
  assert(type(backend.check) == "function", "Backend must implement check()")
  assert(type(backend.build_command) == "function", "Backend must implement build_command()")
  assert(type(backend.parse_line) == "function", "Backend must implement parse_line()")

  M.backends[name] = backend
end

---Get a registered backend
---@param name string
---@return CurvimBackendModule?
function M.get(name)
  return M.backends[name]
end

---List all registered backends
---@return string[]
function M.list()
  local names = {}
  for name, _ in pairs(M.backends) do
    table.insert(names, name)
  end
  table.sort(names)
  return names
end

---Check if a backend is available
---@param name string
---@return boolean, string?
function M.check(name)
  local backend = M.backends[name]
  if not backend then
    return false, string.format("Backend '%s' not found. Available: %s", name, table.concat(M.list(), ", "))
  end
  return backend.check()
end

---Create a base chunk structure
---@param chunk_type string
---@return CurvimChunk
function M.create_chunk(chunk_type)
  return { type = chunk_type }
end

---Standard chunk types that all backends should use
M.CHUNK_TYPES = {
  TEXT = "text",
  THINKING = "thinking",
  TOOL_CALL = "tool_call",
  TOOL_RESULT = "tool_result",
  FILE_EDIT = "file_edit",
  ERROR = "error",
  SESSION = "session",
  DONE = "done",
}

return M
