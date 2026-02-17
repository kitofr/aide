# Pre-Requisites

## Neovim

We use Neovim for development and testing.

1. Ensure Neovim is installed:

```bash
nvim --version
```

2. Minimum version: 0.9.0 (0.10+ recommended for `vim.uv` support).

3. Install from https://neovim.io/ or your package manager if needed.

## Lua and LuaJIT

Neovim embeds LuaJIT. No separate Lua installation is required for plugin development.

## Stylua (formatting)

We use [StyLua](https://github.com/JohnnyMorganz/StyLua) for Lua formatting:

```bash
stylua --version
```

Install with `cargo install stylua` or your package manager. Config: `stylua.toml` at repo root.

## luacheck (linting)

We use [luacheck](https://github.com/lunarmodules/luacheck) for linting:

```bash
luacheck --version
```

Install via LuaRocks or your package manager.

## plenary.nvim (testing)

Tests use [plenary.nvim](https://github.com/nvim-lua/plenary.nvim). Add as dev dependency in your plugin manager or clone into `tests/` for CI.

## Cursor CLI (for Aide itself)

When testing Aide end-to-end:

```bash
which agent
agent --version
```

Install Cursor and ensure the `agent` CLI is on PATH.

## Verify setup

```bash
make format   # Run stylua
make lint     # Run luacheck
make test     # Run tests
```
