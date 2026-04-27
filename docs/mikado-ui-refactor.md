# Mikado Graph: UI Refactoring

**Goal**: Split `ui.lua` (3,914 lines) into focused modules

## Progress Tracking

- ✅ = Completed
- 🚧 = In Progress  
- ⏸️ = Blocked (waiting for dependencies)
- ⭕ = Not Started

## The Mikado Graph

```
                                    [GOAL: ui.lua split complete]
                                                |
                        +----------------------+----------------------+
                        |                      |                      |
                  ✅ state.lua           🚧 window.lua           ⭕ render.lua
                   (330 lines)            (est. 250)             (est. 350)
                        |                      |                      |
                   27 tests                    |                      |
                                              |                      |
                                    +---------+---------+           |
                                    |                   |           |
                              ⭕ keymaps.lua      ⭕ input.lua    |
                               (est. 200)         (est. 150)      |
                                    |                   |           |
                                    +--------+----------+-----------+
                                             |
                                       ⭕ commands.lua
                                        (est. 200)
                                             |
                                    +--------+--------+
                                    |                 |
                              ⭕ help.lua      ⭕ model_picker.lua
                               (est. 150)        (est. 100)
                                    |                 |
                                    +--------+--------+
                                             |
                                      ⭕ statusline.lua
                                        (est. 100)
                                             |
                                       ⭕ init.lua
                                      (est. 50 - thin orchestrator)
```

## Module Dependencies

### state.lua ✅ (DONE)
**Dependencies**: None (pure state management)
**Status**: Completed with 27 tests
**Size**: 330 lines
**Commit**: dc44ef2

### window.lua 🚧 (IN PROGRESS)
**Dependencies**: 
- state.lua ✅
**Responsibilities**:
- Buffer creation (panel, input)
- Window creation (split, float, zen)
- Layout management
- Buffer/window lifecycle
**Status**: Starting now
**Est. Size**: 250 lines

### input.lua ⏸️
**Dependencies**:
- state.lua ✅
- window.lua 🚧
**Responsibilities**:
- Input buffer setup
- Completion (omnifunc)
- Input-specific behavior

### keymaps.lua ⏸️
**Dependencies**:
- state.lua ✅
- window.lua 🚧
- commands.lua ⏸️
**Responsibilities**:
- Panel keymaps
- Input keymaps
- Global keymaps

### render.lua ⏸️
**Dependencies**:
- state.lua ✅
**Responsibilities**:
- Markdown rendering
- Tool rendering
- Thinking rendering
- Highlight application

### commands.lua ⏸️
**Dependencies**:
- state.lua ✅
- render.lua ⏸️
**Responsibilities**:
- /continue, /clear, /help, /context handlers
- Command routing

### help.lua ⏸️
**Dependencies**:
- render.lua ⏸️
**Responsibilities**:
- Help popup
- Welcome screen

### model_picker.lua ⏸️
**Dependencies**:
- state.lua ✅
- window.lua 🚧
**Responsibilities**:
- Model selection UI
- Fetch available models

### statusline.lua ⏸️
**Dependencies**:
- state.lua ✅
**Responsibilities**:
- Generate statusline
- Mode indicators
- Activity/progress

### init.lua ⏸️ (FINAL)
**Dependencies**: ALL above modules
**Responsibilities**:
- Public API
- Delegate to submodules
- Thin orchestration layer

---

## Completed Work

### Phase 1: Foundation ✅
- [x] Test infrastructure (mock_backend, fixtures, justfile)
- [x] state.lua extracted with 27 tests
- [x] Mikado graph created

### Phase 2: Window Management 🚧 (CURRENT)
- [ ] Extract buffer creation functions
- [ ] Extract window creation functions
- [ ] Extract layout functions (split/float/zen)
- [ ] Write tests for window module
- [ ] Update ui.lua to use window module

---

## Next Steps

1. **Extract window.lua** (current)
   - Identify all buffer/window functions in ui.lua
   - Create new module with clear API
   - Write tests
   - Update ui.lua imports

2. **Extract input.lua**
   - Depends on window.lua
   - Focus on input-specific logic

3. **Extract render.lua**
   - Large module, may need sub-splitting
   - Critical for other modules

4. **Continue per dependency graph**

---

## Success Criteria

- [ ] All modules < 500 lines
- [ ] All modules have tests
- [ ] ui/init.lua < 100 lines
- [ ] All existing tests still pass
- [ ] No regressions in functionality

---

## Notes

- Keep ui.lua working throughout refactoring
- Each module should be committable independently
- Update this graph after each module completion
