local M = {}

function M.new(switcher)
  local production_data = require("workspace_manager.data")

  local function choices()
    local result = {}
    for _, name in ipairs(switcher.live_workspaces) do
      table.insert(result, { name = name, kind = "live" })
    end
    for _, name in ipairs(switcher.saved_workspaces) do
      table.insert(result, { name = name, kind = "saved" })
    end
    return result
  end

  local data = {
    get_workspace_choices = choices,
    get_workspace_choices_alphabetical = function()
      switcher:record("data.alphabetical")
      return choices()
    end,
    get_workspace_cycle_order = function()
      local result = {}
      for _, name in ipairs(switcher.live_workspaces) do
        table.insert(result, { name = name, kind = "live", access_time = 0 })
      end
      return result
    end,
    get_suggestions = function(workspace_choices)
      switcher.observed_workspace_choices = workspace_choices
      return switcher.suggestions
    end,
    get_current_mux_window = function(name) return "mux:" .. name end,
    get_workspace_counts = function()
      return { ["live_other"] = { windows = 1, tabs = 2, panes = 3 } }
    end,
  }
  data.format_counts = production_data.format_counts
  return data
end

return M
