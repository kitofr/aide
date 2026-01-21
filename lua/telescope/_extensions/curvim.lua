---Telescope extension for Curvim
---Provides pickers for sessions, actions, history, and file references

local has_telescope, telescope = pcall(require, "telescope")
if not has_telescope then
  return
end

local curvim_telescope = require("curvim.telescope")

return telescope.register_extension({
  exports = {
    sessions = curvim_telescope.sessions,
    actions = curvim_telescope.actions,
    references = curvim_telescope.references,
    history = curvim_telescope.history,
    -- Default picker
    curvim = curvim_telescope.actions,
  },
})
