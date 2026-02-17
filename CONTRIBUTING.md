# Contributing to aide.nvim

Thanks for your interest in contributing!

## Agent Structure

For AI agents and structured development:

- **[DESIGN-DOCUMENT.md](DESIGN-DOCUMENT.md)** — Architecture, modes, components, extension points
- **[PROGRESS.md](PROGRESS.md)** — Development log, current state, TODOs, key decisions
- **[.agents/skills/neovim-plugin/](.agents/skills/neovim-plugin/)** — Skill docs for Neovim plugin development (prerequisites, workflow, API, testing)

## Development Setup

1. Clone the repo and add it to your Neovim runtime path:

```bash
git clone https://github.com/kitofr/aide.nvim.git
cd aide.nvim
```

2. Install dev dependencies:
   - [StyLua](https://github.com/JohnnyMorganz/StyLua) for formatting
   - [luacheck](https://github.com/lunarmodules/luacheck) for linting
   - [plenary.nvim](https://github.com/nvim-lua/plenary.nvim) for testing

3. Run tests:

```bash
make test                              # all tests
make test-file FILE=tests/config_spec.lua  # single file
```

4. Format and lint:

```bash
make format   # run stylua
make lint     # run luacheck
```

## Code Style

- Use 2-space indentation (enforced by stylua.toml)
- Add LuaDoc (`---@param`, `---@return`) annotations to public functions
- Use `local M = {} ... return M` module pattern
- Lazy-require dependencies inside functions, not at module top level
- Use `vim.uv or vim.loop` for libuv, not `vim.loop` directly

## Pull Requests

1. Fork the repo and create a branch from `main`
2. Add tests for new functionality
3. Ensure `make test`, `make lint`, and `make format` pass
4. Keep commits focused — one logical change per commit
5. Write a clear PR description

## Reporting Issues

Include:
- Neovim version (`nvim --version`)
- Plugin version / commit hash
- Minimal config to reproduce
- Steps to reproduce
- Expected vs actual behavior
