---Telescope extension for Aide
---Provides pickers for sessions, actions, history, and file references

local has_telescope, telescope = pcall(require, "telescope")
if not has_telescope then
  return
end

local aide_telescope = require("aide.telescope")

return telescope.register_extension({
  exports = {
    sessions = aide_telescope.sessions,
    actions = aide_telescope.actions,
    references = aide_telescope.references,
    history = aide_telescope.history,
    output = aide_telescope.output,
    -- Default picker
    aide = aide_telescope.actions,
  },
})
