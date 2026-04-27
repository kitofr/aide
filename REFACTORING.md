# Aide Refactoring Plan
**Inspired by Kent Beck & Bob Martin principles**

## Current State Analysis

### Code Metrics
- **Total LOC**: ~13,050 lines
- **Modules**: 27 Lua files
- **Largest file**: `ui.lua` (3,914 lines, 71 public + 29 private functions) 🚨
- **Test coverage**: Minimal (3 test files exist)

### Major Issues

#### 1. 🔴 **God Object: ui.lua** (3,914 lines)
**Violation**: Single Responsibility Principle

Current responsibilities mixed in one file:
- Window/buffer management
- Keymaps (panel + input)
- Rendering (markdown, tools, thinking, spinner)
- State management (mode, context, messages)
- Command handling (/continue, /clear, /help, etc.)
- Completion (omnifunc)
- Help/welcome screens
- Model picker
- Plan editor/execution

**Impact**: 
- Hard to test individual features
- High coupling between UI concerns
- Difficult to onboard new contributors
- Merge conflicts

#### 2. 🟡 **Implicit Dependencies**
Files reach across to require modules inside functions:
```lua
function M.do_something()
  local aide = require('aide')  -- Runtime coupling
  aide.run(...)
end
```

**Better**: Dependency injection or explicit module structure

#### 3. 🟡 **Mixed Abstraction Levels**
Functions mix high-level orchestration with low-level details:
```lua
function M.send_prompt()
  -- High level: validate input
  -- Low level: vim.api calls
  -- High level: call backend
  -- Low level: buffer manipulation
end
```

#### 4. 🟡 **Lack of Tests**
- Only 3 test files (references, context, mode_switch)
- No tests for critical paths: backend, session, UI state
- Manual testing only

#### 5. 🟡 **Long Functions**
Many functions >50 lines, some >100 lines:
- `M.open()` in ui.lua
- `M.run()` in init.lua
- `M.build_command()` in cursor backend

---

## Refactoring Strategy

### Phase 1: Split ui.lua 🎯 **TOP PRIORITY**
**Goal**: Break 3,914-line God Object into focused modules

#### Proposed structure:
```
lua/aide/ui/
  ├── init.lua              (50 lines)  - Public API, delegates to submodules
  ├── state.lua            (100 lines)  - UI state management
  ├── window.lua           (200 lines)  - Window/buffer creation & layout
  ├── render.lua           (300 lines)  - Markdown rendering, tools, thinking
  ├── keymaps.lua          (200 lines)  - All keymap setup
  ├── input.lua            (150 lines)  - Input buffer & completion
  ├── panel.lua            (150 lines)  - Panel buffer & scrolling
  ├── commands.lua         (200 lines)  - /continue, /clear, /help handlers
  ├── statusline.lua       (100 lines)  - Statusline generation
  ├── help.lua             (150 lines)  - Help popup & welcome screen
  └── model_picker.lua     (100 lines)  - Model selection UI
```

**Before/After**:
- Before: 1 file, 3,914 lines, 100 functions
- After: 11 files, ~350 lines avg, ~10 functions each

**Benefits**:
- Single Responsibility per module
- Testable in isolation
- Clear boundaries
- Easy to navigate

### Phase 2: Extract Core Domain Logic
**Goal**: Separate business logic from infrastructure

#### 2.1 Session Management → Pure Domain
```lua
-- Current: session.lua mixes storage + logic
-- After: Split into:
lua/aide/domain/
  └── session.lua         -- Pure logic: what is a session?
lua/aide/infrastructure/
  └── session_storage.lua -- Persistence details
```

#### 2.2 Backend Abstraction
```lua
-- Current: backend.lua + backends/cursor.lua tightly coupled
-- After: Clean port/adapter pattern
lua/aide/ports/
  └── backend_port.lua    -- Interface definition
lua/aide/adapters/
  ├── cursor_adapter.lua  -- Cursor CLI implementation
  ├── openai_adapter.lua  -- Future: Direct API
  └── anthropic_adapter.lua
```

### Phase 3: Introduce Tests 🧪
**Goal**: 80%+ coverage of critical paths

#### Test pyramid:
```
Unit Tests (fast, many)
├── domain/ logic (session, context)
├── references parsing
├── command parsing
└── state transitions

Integration Tests (medium, some)
├── backend adapters
├── file operations
└── UI state + render

E2E Tests (slow, few)
└── Full workflow: open → prompt → continue → review
```

#### Test infrastructure:
```lua
tests/
  ├── helpers/
  │   ├── mock_backend.lua
  │   ├── mock_vim.lua
  │   └── fixtures.lua
  ├── unit/
  │   ├── domain/
  │   ├── ui/
  │   └── adapters/
  └── integration/
```

### Phase 4: Apply SOLID Principles

#### 4.1 Single Responsibility
✅ Each module does ONE thing
- `references.lua` → ONLY parsing/expanding references
- `backend.lua` → ONLY job orchestration
- `session.lua` → ONLY session lifecycle

#### 4.2 Open/Closed
Make extensible without modification:
```lua
-- Current: Hard-coded command list
-- After: Plugin architecture for commands
M.register_command('mycommand', handler)
```

#### 4.3 Dependency Inversion
```lua
-- Before:
function M.save_session()
  storage.save(...)  -- Depends on concrete storage
end

-- After:
function M.new(storage_adapter)
  return {
    save = function() storage_adapter:save(...) end
  }
end
```

### Phase 5: Improve Naming & Clarity

#### Follow Bob Martin's naming rules:
1. **Reveal Intent**: `handle_continue()` → `resume_interrupted_response()`
2. **Avoid Disinformation**: `cfg` → `config` (spell it out)
3. **Searchable Names**: Single-letter vars only in tiny loops
4. **Class/Module names**: Nouns (`Session`, `Backend`)
5. **Function names**: Verbs (`parse_reference`, `render_thinking`)

#### Example refactoring:
```lua
-- Before: Cryptic
function M.gc()
  local ui = require("aide.ui")
  local ctx = ui.get_ctx()
  ...
end

-- After: Clear intent
function M.continue_interrupted_response()
  local current_context = self.ui:get_current_context()
  local last_output = self.ui:get_last_response()
  return self.backend:resume(current_context, last_output)
end
```

### Phase 6: Documentation

#### 6.1 Module-level docs
Every file starts with:
```lua
---@module aide.ui.window
---Window and buffer management for Aide UI
---
---Responsibilities:
--- - Create and configure panel/input buffers
--- - Handle split/float/zen layouts
--- - Window lifecycle management
---
---@see aide.ui.state for UI state
---@see aide.ui.render for rendering logic
```

#### 6.2 Function-level docs (already good with LuaCATS)
Keep the annotations, but ensure:
- Purpose is clear
- Pre/post conditions documented
- Examples for complex functions

---

## Implementation Plan

### Week 1: Foundation
- [ ] Set up test framework (plenary.nvim or busted)
- [ ] Create test helpers & mocks
- [ ] Write tests for existing `references.lua` (already has some)
- [ ] Write tests for `session.lua` core logic

### Week 2: Split ui.lua (Part 1)
- [ ] Extract `ui/state.lua` (state management)
- [ ] Extract `ui/window.lua` (buffer/window creation)
- [ ] Update tests
- [ ] Verify no regressions

### Week 3: Split ui.lua (Part 2)
- [ ] Extract `ui/keymaps.lua`
- [ ] Extract `ui/input.lua`
- [ ] Extract `ui/commands.lua`
- [ ] Update tests

### Week 4: Split ui.lua (Part 3)
- [ ] Extract `ui/render.lua`
- [ ] Extract `ui/help.lua`
- [ ] Extract `ui/model_picker.lua`
- [ ] Final cleanup of `ui/init.lua` → thin orchestration layer

### Week 5: Backend Refactor
- [ ] Define `ports/backend_port.lua` interface
- [ ] Refactor cursor adapter to match port
- [ ] Add tests for backend adapter
- [ ] Document extension points

### Week 6: Polish
- [ ] Run all tests, fix failures
- [ ] Update documentation
- [ ] Performance profiling
- [ ] Update TODO.md with new architecture

---

## Success Metrics

### Code Quality
- [ ] No file >500 lines
- [ ] No function >50 lines
- [ ] No function with >5 parameters
- [ ] No cyclomatic complexity >10

### Testing
- [ ] 80%+ test coverage
- [ ] All critical paths have integration tests
- [ ] CI runs tests on every PR

### Documentation
- [ ] Every module has clear purpose
- [ ] Architecture diagram exists
- [ ] Contributing guide updated

### Developer Experience
- [ ] New contributor can understand structure in <30 min
- [ ] Feature additions touch <3 files on average
- [ ] Tests run in <5 seconds

---

## Open Questions

1. **Backward compatibility**: Keep old `require('aide.ui')` working?
2. **Migration path**: Big bang or gradual?
3. **Test framework**: Plenary vs Busted?
4. **CI**: GitHub Actions setup?

---

## Kent Beck Wisdom Applied

> "Make it work, make it right, make it fast" - Kent Beck

We're at **"Make it right"** phase. Code works, now make it maintainable.

> "If it hurts, do it more often" - Kent Beck

Testing hurts now? Add more tests until it's painless.

> "Duplication is far cheaper than the wrong abstraction" - Sandi Metz

Don't extract too early. Wait for 3 instances before abstracting.

---

## Bob Martin's Rules Applied

### Clean Code
- ✅ Meaningful names
- ✅ Functions do ONE thing
- ✅ Error handling separated from happy path
- ✅ Comments explain WHY, not WHAT

### SOLID
- ✅ Single Responsibility
- ✅ Open/Closed (extensible)
- ✅ Liskov Substitution (backend adapters)
- ✅ Interface Segregation (focused modules)
- ✅ Dependency Inversion (depend on abstractions)

---

## Next Steps

1. **Review this plan** - Get feedback
2. **Pick Phase 1 task** - Start with test infrastructure
3. **Work in small commits** - Each should be mergeable
4. **Document as we go** - Keep REFACTORING.md updated

**Let's make Aide a model of clean Neovim plugin architecture!** 🚀
