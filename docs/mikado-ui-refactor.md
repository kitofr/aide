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
                  ✅ state.lua           ✅ window.lua           ✅ render.lua
                   (330 lines)            (260 lines)            (280 lines)
                        |                      |                      |
                   27 tests               15 tests               27 tests
                                              |                      |
                                    +---------+---------+           |
                                    |                   |           |
                              ⭕ keymaps.lua      ✅ input.lua    |
                               (est. 200)         (188 lines)     |
                                    |              22 tests         |
                                    +--------+----------+-----------+
                                             |
                                       ✅ commands.lua
                                        (171 lines)
                                         14 tests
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

### window.lua ✅ (DONE)
**Dependencies**: 
- state.lua ✅
**Responsibilities**:
- Buffer creation (panel, input)
- Window creation (split, float, zen)
- Layout management
- Buffer/window lifecycle
**Status**: Completed with 15 tests
**Size**: 260 lines
**Commit**: [pending]

### input.lua ✅ (DONE)
**Dependencies**:
- state.lua ✅
- window.lua ✅
**Responsibilities**:
- Input buffer setup
- Completion (omnifunc)
- Input-specific behavior
**Status**: Completed with 22 tests
**Size**: 188 lines
**Commit**: [pending]

### keymaps.lua ⏸️
**Dependencies**:
- state.lua ✅
- window.lua 🚧
- commands.lua ⏸️
**Responsibilities**:
- Panel keymaps
- Input keymaps
- Global keymaps

### render.lua ✅ (DONE)
**Dependencies**:
- state.lua ✅
**Responsibilities**:
- Markdown rendering
- Tool rendering (collapsed/expanded)
- Thinking rendering (collapsed/expanded)
- Highlight application
- Header generation
**Status**: Completed with 27 tests
**Size**: 280 lines
**Commit**: [pending]

### commands.lua ✅ (DONE - PARALLEL)
**Dependencies**:
- state.lua ✅
- render.lua ✅
**Responsibilities**:
- /continue, /clear, /help, /context handlers
- Command routing
- Help popup display
**Status**: Completed with 14 tests
**Size**: 171 lines
**Commit**: [pending]

### help.lua ⏸️
**Dependencies**:
- render.lua ⏸️
**Responsibilities**:
- Help popup
- Welcome screen

### model_picker.lua ✅ (DONE - PARALLEL)
**Dependencies**:
- state.lua ✅
- window.lua ✅
**Responsibilities**:
- Model selection UI
- Fetch available models
- Parse model list from CLI
**Status**: Completed with 18 tests
**Size**: 151 lines
**Commit**: [pending]

### statusline.lua ✅ (DONE - PARALLEL)
**Dependencies**:
- state.lua ✅
**Responsibilities**:
- Generate statusline
- Mode indicators
- Activity/progress
- Token count display
**Status**: Completed with 14 tests
**Size**: 108 lines
**Commit**: [pending]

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

### Phase 2: Window Management ✅ (DONE)
- [x] Extract buffer creation functions
- [x] Extract window creation functions
- [x] Extract layout functions (split/float/zen)
- [x] Write tests for window module
- [x] Update ui.lua to use window module

### Phase 3: Input Management ✅ (DONE)
- [x] Extract completion logic (omnifunc)
- [x] Extract syntax highlighting setup
- [x] Write comprehensive tests (22 tests)
- [x] Update ui.lua to use input module

### Phase 4: Rendering ✅ (DONE - PARALLEL)
- [x] Extract header generation
- [x] Extract highlight setup and application
- [x] Extract tool rendering (collapsed/expanded)
- [x] Extract thinking section rendering
- [x] Write comprehensive tests (27 tests)
- [x] Update ui.lua to use render module

### Phase 5: Three Parallel Modules ✅ (DONE - PARALLEL)
- [x] **commands.lua**: Extract /clear, /continue, /help handlers (14 tests)
- [x] **model_picker.lua**: Extract model selection UI (18 tests)
- [x] **statusline.lua**: Extract statusline generation (14 tests)
- [x] Integrate into ui.lua (statusline, commands partially integrated)

### Phase 6: Integration Complete 🚧 (CURRENT)
- [x] statusline.lua integrated (get_panel_statusline, get_input_winbar)
- [x] commands.lua integrated (show_help)
- [ ] model_picker.lua full integration
- [ ] Clean up remaining duplicates

---

## Next Steps

1. **Extract render.lua** (NEXT - leaf node, can work in parallel)
   - Large module, may need sub-splitting
   - Critical for other modules
   - Lines 1100-1500+ in ui.lua (markdown rendering, tool rendering, thinking)
   - Est. 350+ lines

2. **Extract keymaps.lua** (blocked by commands.lua)
   - Panel keymaps
   - Input keymaps
   - Global keymaps

3. **Extract commands.lua** (blocked by render.lua)
   - /continue, /clear, /help, /context handlers
   - Command routing

4. **Continue per dependency graph**

---

## Success Criteria

- [x] All modules < 500 lines (largest so far: 330 lines)
- [x] All modules have tests (state: 27, window: 15, input: 22)
- [ ] ui/init.lua < 100 lines (currently ui.lua at 3,756 lines)
- [x] All existing tests still pass (64 tests passing)
- [ ] No regressions in functionality

## Progress

**Lines extracted**: ~1,450 lines across 7 modules
- state.lua: 330 lines (27 tests)
- window.lua: 260 lines (15 tests)
- input.lua: 188 lines (22 tests)
- render.lua: 280 lines (27 tests)
- commands.lua: 171 lines (14 tests)
- model_picker.lua: 151 lines (18 tests)
- statusline.lua: 108 lines (14 tests)

**Original ui.lua**: 3,914 lines
**Current ui.lua**: 3,637 lines (after partial integrations)
**Reduction**: 277 lines (~7%)
**Tests added**: 137 tests total ✅
**All tests passing**: 137/137 ✅

### Integrations Done
- ✅ render.lua → ui.lua (setup_highlights)
- ✅ input.lua → ui.lua (complete function)
- ✅ statusline.lua → ui.lua (get_panel_statusline, get_input_winbar)
- ✅ commands.lua → ui.lua (show_help)
- ⏸️ model_picker.lua → ui.lua (partial, needs more work)

---

## Notes

- Keep ui.lua working throughout refactoring
- Each module should be committable independently
- Update this graph after each module completion
