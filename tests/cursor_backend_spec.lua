local cursor = require("aide.backends.cursor")

describe("aide.backends.cursor", function()
  describe("parse_line", function()
    it("returns nil for empty lines", function()
      assert.is_nil(cursor.parse_line(""))
      assert.is_nil(cursor.parse_line("   "))
      assert.is_nil(cursor.parse_line("\t"))
    end)

    it("returns nil for non-JSON input", function()
      assert.is_nil(cursor.parse_line("not json at all"))
      assert.is_nil(cursor.parse_line("{ broken json"))
    end)

    -- System messages
    describe("system messages", function()
      it("extracts session_id from system message", function()
        local line = vim.json.encode({ type = "system", session_id = "abc-123" })
        local result = cursor.parse_line(line)
        assert.is_not_nil(result)
        assert.equals("session", result.type)
        assert.equals("abc-123", result.session_id)
      end)

      it("returns nil for system message without session_id", function()
        local line = vim.json.encode({ type = "system", info = "ready" })
        assert.is_nil(cursor.parse_line(line))
      end)
    end)

    -- User messages (echoed, should be skipped)
    describe("user messages", function()
      it("skips user messages", function()
        local line = vim.json.encode({ type = "user", content = "hello" })
        assert.is_nil(cursor.parse_line(line))
      end)
    end)

    -- Assistant messages
    describe("assistant messages", function()
      it("extracts text content from assistant message", function()
        local line = vim.json.encode({
          type = "assistant",
          message = {
            content = {
              { type = "text", text = "Hello, world!" },
            },
          },
        })
        local result = cursor.parse_line(line)
        assert.is_not_nil(result)
        assert.equals("text", result.type)
        assert.equals("Hello, world!", result.content)
      end)

      it("concatenates multiple text blocks", function()
        local line = vim.json.encode({
          type = "assistant",
          message = {
            content = {
              { type = "text", text = "Hello, " },
              { type = "text", text = "world!" },
            },
          },
        })
        local result = cursor.parse_line(line)
        assert.is_not_nil(result)
        assert.equals("text", result.type)
        assert.equals("Hello, world!", result.content)
      end)

      it("returns nil for empty assistant message", function()
        local line = vim.json.encode({
          type = "assistant",
          message = { content = {} },
        })
        assert.is_nil(cursor.parse_line(line))
      end)

      it("extracts tool_use blocks from assistant message", function()
        local line = vim.json.encode({
          type = "assistant",
          message = {
            content = {
              { type = "tool_use", name = "Read", input = { path = "/foo.lua" }, id = "tool-1" },
            },
          },
        })
        local result = cursor.parse_line(line)
        assert.is_not_nil(result)
        assert.equals("assistant_with_tools", result.type)
        assert.equals(1, #result.tool_calls)
        assert.equals("Read", result.tool_calls[1].name)
        assert.equals("/foo.lua", result.tool_calls[1].input.path)
      end)

      it("handles mixed text and tool_use blocks", function()
        local line = vim.json.encode({
          type = "assistant",
          message = {
            content = {
              { type = "text", text = "Let me read the file." },
              { type = "tool_use", name = "Read", input = { path = "/bar.lua" }, id = "t2" },
            },
          },
        })
        local result = cursor.parse_line(line)
        assert.is_not_nil(result)
        assert.equals("assistant_with_tools", result.type)
        assert.equals("Let me read the file.", result.content)
        assert.equals(1, #result.tool_calls)
        assert.equals("Read", result.tool_calls[1].name)
      end)
    end)

    -- Result messages
    describe("result messages", function()
      it("returns done for successful result", function()
        local line = vim.json.encode({ type = "result", is_error = false, result = "ok" })
        local result = cursor.parse_line(line)
        assert.is_not_nil(result)
        assert.equals("done", result.type)
      end)

      it("returns error for error result", function()
        local line =
          vim.json.encode({ type = "result", is_error = true, result = "Something broke" })
        local result = cursor.parse_line(line)
        assert.is_not_nil(result)
        assert.equals("error", result.type)
        assert.equals("Something broke", result.content)
      end)

      it("returns 'Unknown error' when result is missing", function()
        local line = vim.json.encode({ type = "result", is_error = true })
        local result = cursor.parse_line(line)
        assert.is_not_nil(result)
        assert.equals("error", result.type)
        assert.equals("Unknown error", result.content)
      end)
    end)

    -- Thinking messages
    describe("thinking messages", function()
      it("extracts thinking content", function()
        local line = vim.json.encode({ type = "thinking", content = "Hmm, let me consider..." })
        local result = cursor.parse_line(line)
        assert.is_not_nil(result)
        assert.equals("thinking", result.type)
        assert.equals("Hmm, let me consider...", result.content)
      end)

      it("uses text field as fallback for thinking", function()
        local line = vim.json.encode({ type = "thinking", text = "Considering options" })
        local result = cursor.parse_line(line)
        assert.is_not_nil(result)
        assert.equals("thinking", result.type)
        assert.equals("Considering options", result.content)
      end)

      it("returns nil for empty thinking content", function()
        local line = vim.json.encode({ type = "thinking", content = "" })
        assert.is_nil(cursor.parse_line(line))
      end)
    end)

    -- Text delta / streaming chunks
    describe("text delta messages", function()
      it("handles type=text", function()
        local line = vim.json.encode({ type = "text", content = "partial " })
        local result = cursor.parse_line(line)
        assert.is_not_nil(result)
        assert.equals("text", result.type)
        assert.equals("partial ", result.content)
      end)

      it("handles type=content", function()
        local line = vim.json.encode({ type = "content", text = "some text" })
        local result = cursor.parse_line(line)
        assert.is_not_nil(result)
        assert.equals("text", result.type)
        assert.equals("some text", result.content)
      end)

      it("handles type=delta", function()
        local line = vim.json.encode({ type = "delta", delta = "chunk" })
        local result = cursor.parse_line(line)
        assert.is_not_nil(result)
        assert.equals("text", result.type)
        assert.equals("chunk", result.content)
      end)

      it("returns nil for empty text delta", function()
        local line = vim.json.encode({ type = "text", content = "" })
        assert.is_nil(cursor.parse_line(line))
      end)
    end)

    -- Tool call messages (Cursor CLI format)
    describe("tool_call messages", function()
      it("parses Cursor CLI tool_call format", function()
        local line = vim.json.encode({
          type = "tool_call",
          subtype = "started",
          tool_call = {
            readToolCall = {
              args = { path = "/src/main.lua" },
            },
          },
        })
        local result = cursor.parse_line(line)
        assert.is_not_nil(result)
        assert.equals("tool_call", result.type)
        assert.equals("Read", result.tool_name)
        assert.equals("/src/main.lua", result.tool_input.path)
      end)

      it("parses grepToolCall correctly", function()
        local line = vim.json.encode({
          type = "tool_call",
          subtype = "started",
          tool_call = {
            grepToolCall = {
              args = { pattern = "function", path = "lua/" },
            },
          },
        })
        local result = cursor.parse_line(line)
        assert.is_not_nil(result)
        assert.equals("tool_call", result.type)
        assert.equals("Grep", result.tool_name)
        assert.equals("function", result.tool_input.pattern)
      end)

      it("skips completed tool calls to avoid duplicates", function()
        local line = vim.json.encode({
          type = "tool_call",
          subtype = "completed",
          tool_call = {
            readToolCall = {
              args = { path = "/src/main.lua" },
              result = {},
            },
          },
        })
        assert.is_nil(cursor.parse_line(line))
      end)

      it("falls back to name field when tool_call structure is missing", function()
        local line = vim.json.encode({
          type = "tool_call",
          name = "Shell",
          input = { command = "ls" },
        })
        local result = cursor.parse_line(line)
        assert.is_not_nil(result)
        assert.equals("tool_call", result.type)
        -- tool_name comes from fallback or describe_tool
        assert.is_truthy(result.tool_name)
      end)
    end)

    -- Tool use format (Claude API style)
    describe("tool_use messages", function()
      it("parses tool_use type", function()
        local line = vim.json.encode({
          type = "tool_use",
          name = "Write",
          input = { path = "/out.txt", content = "hello" },
        })
        local result = cursor.parse_line(line)
        assert.is_not_nil(result)
        assert.equals("tool_call", result.type)
        assert.equals("Write", result.tool_name)
        assert.equals("/out.txt", result.tool_input.path)
      end)

      it("parses tool type (alias)", function()
        local line = vim.json.encode({
          type = "tool",
          tool_name = "Grep",
          arguments = { pattern = "TODO" },
        })
        local result = cursor.parse_line(line)
        assert.is_not_nil(result)
        assert.equals("tool_call", result.type)
        assert.equals("Grep", result.tool_name)
      end)
    end)

    -- Batch tool_calls array
    describe("batch tool_calls", function()
      it("parses tool_calls array in data", function()
        local line = vim.json.encode({
          type = "unknown_batch",
          tool_calls = {
            { name = "Read", input = { path = "a.lua" } },
            { name = "Grep", input = { pattern = "foo" } },
          },
        })
        local result = cursor.parse_line(line)
        assert.is_not_nil(result)
        assert.equals("assistant_with_tools", result.type)
        assert.equals(2, #result.tool_calls)
        assert.equals("Read", result.tool_calls[1].name)
        assert.equals("Grep", result.tool_calls[2].name)
      end)

      it("parses function-style tool_calls", function()
        local line = vim.json.encode({
          type = "response",
          tool_calls = {
            { ["function"] = { name = "Shell", arguments = '{"command":"ls"}' } },
          },
        })
        local result = cursor.parse_line(line)
        assert.is_not_nil(result)
        assert.equals("assistant_with_tools", result.type)
        assert.equals(1, #result.tool_calls)
        assert.equals("Shell", result.tool_calls[1].name)
        -- JSON string arguments should be parsed
        assert.equals("ls", result.tool_calls[1].input.command)
      end)
    end)

    -- Tool results
    describe("tool_result messages", function()
      it("parses tool_result with output", function()
        local line = vim.json.encode({
          type = "tool_result",
          output = "file contents here",
        })
        local result = cursor.parse_line(line)
        assert.is_not_nil(result)
        assert.equals("tool_result", result.type)
        assert.equals("file contents here", result.tool_output)
      end)

      it("uses result field as fallback", function()
        local line = vim.json.encode({
          type = "tool_result",
          result = "some output",
        })
        local result = cursor.parse_line(line)
        assert.is_not_nil(result)
        assert.equals("tool_result", result.type)
        assert.equals("some output", result.tool_output)
      end)
    end)

    -- File edit messages
    describe("file_edit messages", function()
      it("parses file_edit messages", function()
        local line = vim.json.encode({
          type = "file_edit",
          file_path = "/src/main.lua",
          diff = "--- a\n+++ b",
          original = "old",
          modified = "new",
        })
        local result = cursor.parse_line(line)
        assert.is_not_nil(result)
        assert.equals("file_edit", result.type)
        assert.equals("/src/main.lua", result.file_path)
        assert.equals("old", result.original)
        assert.equals("new", result.modified)
      end)

      it("handles edit type alias", function()
        local line = vim.json.encode({
          type = "edit",
          path = "/foo.txt",
          new_content = "updated",
        })
        local result = cursor.parse_line(line)
        assert.is_not_nil(result)
        assert.equals("file_edit", result.type)
        assert.equals("/foo.txt", result.file_path)
        assert.equals("updated", result.modified)
      end)
    end)

    -- Error messages
    describe("error messages", function()
      it("parses error with message field", function()
        local line = vim.json.encode({ type = "error", message = "Auth failed" })
        local result = cursor.parse_line(line)
        assert.is_not_nil(result)
        assert.equals("error", result.type)
        assert.equals("Auth failed", result.content)
      end)

      it("uses error field as fallback", function()
        local line = vim.json.encode({ type = "error", error = "Timeout" })
        local result = cursor.parse_line(line)
        assert.is_not_nil(result)
        assert.equals("error", result.type)
        assert.equals("Timeout", result.content)
      end)

      it("returns 'Unknown error' when no message", function()
        local line = vim.json.encode({ type = "error" })
        local result = cursor.parse_line(line)
        assert.is_not_nil(result)
        assert.equals("error", result.type)
        assert.equals("Unknown error", result.content)
      end)
    end)

    -- Fallback: unknown types with tool-like fields
    describe("fallback tool detection", function()
      it("detects tools from nested name field", function()
        local line = vim.json.encode({
          type = "custom_action",
          action = { name = "CustomTool", input = { key = "val" } },
        })
        local result = cursor.parse_line(line)
        assert.is_not_nil(result)
        assert.equals("tool_call", result.type)
        assert.equals("CustomTool", result.tool_name)
      end)
    end)
  end)

  describe("parse_json_response", function()
    it("extracts text content from full JSON response", function()
      local output = vim.json.encode({ content = "The answer is 42." })
      local chunks, edits, err = cursor.parse_json_response(output)
      assert.is_nil(err)
      assert.equals(1, #chunks)
      assert.equals("text", chunks[1].type)
      assert.equals("The answer is 42.", chunks[1].content)
      assert.equals(0, #edits)
    end)

    it("extracts file edits from response", function()
      local output = vim.json.encode({
        content = "Done.",
        file_edits = {
          { file_path = "/a.lua", original = "old", modified = "new" },
        },
      })
      local chunks, edits, err = cursor.parse_json_response(output)
      assert.is_nil(err)
      assert.equals(1, #edits)
      assert.equals("/a.lua", edits[1].file_path)
      assert.equals("pending", edits[1].status)
    end)

    it("returns error for invalid JSON", function()
      local chunks, edits, err = cursor.parse_json_response("not json")
      assert.is_not_nil(err)
      assert.equals(0, #chunks)
      assert.equals(0, #edits)
    end)
  end)

  describe("get_session_id", function()
    it("returns session_id from session chunk", function()
      assert.equals("abc", cursor.get_session_id({ type = "session", session_id = "abc" }))
    end)

    it("returns nil for non-session chunks", function()
      assert.is_nil(cursor.get_session_id({ type = "text", content = "hi" }))
    end)
  end)

  describe("metadata", function()
    it("has expected name", function()
      assert.equals("Cursor Agent", cursor.name)
    end)

    it("supports streaming", function()
      assert.is_true(cursor.supports_streaming)
    end)

    it("supports resume", function()
      assert.is_true(cursor.supports_resume)
    end)
  end)
end)
