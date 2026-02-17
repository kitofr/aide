# Testing / Running

## 1. Run tests

From the **repository root**:

```bash
make test
```

Or a single file:

```bash
make test-file FILE=tests/config_spec.lua
```

Tests use plenary.nvim's `busted`-style API. Test files live in `tests/` with `*_spec.lua` suffix.

## 2. Lint

```bash
make lint
```

Runs luacheck. Fix any reported issues before committing.

## 3. Format

```bash
make format
```

Runs stylua. Config in `stylua.toml`.

## 4. Health check (Aide-specific)

When testing Aide itself:

```vim
:checkhealth aide
:AideHealth
```

Verifies Neovim version, CLI availability, auth, config, storage.

## 5. Manual verification

For UI or interaction changes:

1. Start Neovim with the plugin loaded (e.g. via your config or `nvim -u minimal_init.lua`)
2. Exercise the affected commands: `:AideToggle`, `:AideAsk`, `:AideAgent`, etc.
3. Verify keymaps, statusline, review UI, undo behavior

## 6. Useful checks for this project

- **Tests**: `make test` before committing
- **Lint**: `make lint` to catch style/logic issues
- **Format**: `make format` to keep code consistent
- **Health**: `:checkhealth aide` when debugging setup

## Test Checklist

Test any new features and any areas your logic changes could affect:

- Core modes (Ask, Plan, Agent, Debug)
- Slash commands and quick actions
- Review UI (apply, reject, navigate)
- Undo (AideStop, AideUndoLast)
- Project config loading
- File references and MCP expansion
- Telescope pickers (if changed)
- Statusline integration (if changed)
