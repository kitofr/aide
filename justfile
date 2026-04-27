# Aide development tasks

# Show available commands
default:
    @just --list

# Run all tests
test:
    nvim --headless -u tests/minimal_init.lua -c "PlenaryBustedDirectory tests/ {minimal_init = 'tests/minimal_init.lua'}"

# Run a specific test file
test-file file:
    nvim --headless -u tests/minimal_init.lua -c "PlenaryBustedFile {{file}}"

# Run tests on file changes (requires entr)
test-watch:
    find lua tests -name '*.lua' | entr -c just test

# Lint with luacheck
lint:
    #!/usr/bin/env bash
    if command -v luacheck >/dev/null 2>&1; then
        luacheck lua/ tests/
    else
        echo "luacheck not installed. Run: luarocks install luacheck"
        exit 1
    fi

# Format with stylua
format:
    #!/usr/bin/env bash
    if command -v stylua >/dev/null 2>&1; then
        stylua lua/ tests/
    else
        echo "stylua not installed. Run: cargo install stylua"
        exit 1
    fi

# Check code without modifying
format-check:
    #!/usr/bin/env bash
    if command -v stylua >/dev/null 2>&1; then
        stylua --check lua/ tests/
    else
        echo "stylua not installed. Run: cargo install stylua"
        exit 1
    fi

# Run all quality checks (lint + format-check + test)
check: lint format-check test

# Clean up generated files
clean:
    rm -rf .luacache
    find . -name '*.luac' -delete
