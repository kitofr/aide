.PHONY: test test-file lint format clean

# Run all tests
test:
	@echo "Running tests..."
	nvim --headless -u tests/minimal_init.lua \
		-c "PlenaryBustedDirectory tests/ {minimal_init = 'tests/minimal_init.lua', sequential = true}"

# Run a specific test file
# Usage: make test-file FILE=tests/config_spec.lua
test-file:
	@echo "Running $(FILE)..."
	nvim --headless -u tests/minimal_init.lua \
		-c "PlenaryBustedFile $(FILE)"

# Lint with luacheck (if installed)
lint:
	@echo "Linting..."
	luacheck lua/ --no-unused-args --no-max-line-length --globals vim

# Format with stylua
format:
	@echo "Formatting..."
	stylua lua/ tests/ plugin/ --config-path stylua.toml

# Check formatting without modifying files
format-check:
	@echo "Checking formatting..."
	stylua --check lua/ tests/ plugin/ --config-path stylua.toml

# Clean generated files
clean:
	@echo "Cleaning..."
	rm -rf /tmp/plenary.nvim
