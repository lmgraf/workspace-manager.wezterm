local M = {}

function M.new(options)
  options = options or {}
  return {
    session_enabled = options.session_enabled ~= false,
    providers = options.providers or {},
    show_current_workspace_in_switcher = options.show_current_workspace_in_switcher
      or false,
  }
end

return M
