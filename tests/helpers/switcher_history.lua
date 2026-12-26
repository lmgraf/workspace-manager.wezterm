local M = {}

function M.new(switcher, wezterm_stub)
  return {
    record_workspace_switch = function(old_name, new_name)
      switcher:record("history.switch", old_name, new_name)
      if not new_name then return end
      if old_name and old_name ~= new_name then
        wezterm_stub.GLOBAL.previous_workspace = old_name
      end
      wezterm_stub.GLOBAL.last_focused_workspace = new_name
    end,
    update_access_time = function(workspace_name)
      wezterm_stub.GLOBAL.workspace_access_times = wezterm_stub.GLOBAL.workspace_access_times
        or {}
      wezterm_stub.GLOBAL.workspace_access_times[workspace_name] = os.time()
      switcher:record("history.access", workspace_name)
      switcher:record(
        "history.save",
        wezterm_stub.GLOBAL.workspace_access_times
      )
    end,
    save = function(history) switcher:record("history.save", history) end,
  }
end

return M
