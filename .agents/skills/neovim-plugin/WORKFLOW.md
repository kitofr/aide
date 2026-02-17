# Workflow

Build the plugin in small steps and validate every change. Treat each iteration as: implement → act → pause → observe → adjust.

Keep referring to `$PROJECT_ROOT/DESIGN-DOCUMENT.md` since this specifies the architecture, modes, components, and extension points.

Initialize and keep up to date a development log inside `$PROJECT_ROOT/PROGRESS.md`; this should contain what works, what doesn't, TODOs, and key implementation decisions.

The general workflow sequence should be as follows:

1. **Read the DESIGN-DOCUMENT.md.** Understand the plugin architecture and ensure the current implementation adheres to the design spec.
2. **Pick a goal.** Define a single feature or fix to implement.
3. **Implement small.** Make the smallest change that moves the plugin forward.
4. **Update PROGRESS.md.** If `PROGRESS.md` exists, read it first and confirm the original user prompt is recorded at the top (prefix with `Original prompt:`). Also note any TODOs and suggestions left by the previous agent. If missing, create it and write `Original prompt: <prompt>` at the top before appending updates.
5. **Run tests.** Use `make test` (or `make test-file FILE=tests/foo_spec.lua` for a single file).
6. **Lint and format.** Run `make lint` and `make format` before considering the change complete.
7. **Manual verification.** For UI or interaction changes, start Neovim with the plugin and exercise the affected commands/keymaps.
8. **Check errors.** Review any test failures or lint output and fix the first issue before continuing.
9. **Iterate with small deltas.** Change one thing at a time, then repeat steps 3–8 until stable.
