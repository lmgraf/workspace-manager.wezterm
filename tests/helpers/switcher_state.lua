local M = {}

function M.new(switcher)
  return {
    is_excluded_workspace = function(name)
      return switcher.excluded_workspace == name
    end,
    set_workspace_path = function(name, path)
      switcher:record("state.set_path", name, path)
      switcher.wezterm_stub.GLOBAL.workspace_paths[name] = path
    end,
    remove_workspace_path = function(name)
      switcher:record("state.remove_path", name)
      switcher.wezterm_stub.GLOBAL.workspace_paths[name] = nil
    end,
    rename_workspace_path = function(old_name, new_name)
      switcher:record("state.rename_path", old_name, new_name)
      switcher.wezterm_stub.GLOBAL.workspace_paths[new_name] =
        switcher.wezterm_stub.GLOBAL.workspace_paths[old_name]
      switcher.wezterm_stub.GLOBAL.workspace_paths[old_name] = nil
    end,
    save_workspace_state = function(name, gui_window)
      switcher:record("state.save", name, gui_window)
      return switcher.save_ok, switcher.save_ok and nil or "disk full"
    end,
    restore_workspace_state = function(...)
      switcher:record("state.restore", ...)
    end,
    delete_workspace_state = function(...) switcher:record("state.delete", ...) end,
    rename_workspace_state = function(...) switcher:record("state.rename", ...) end,
    load_workspace_state = function()
      return {
        window_states = switcher.saved_focus and {
          { window_id = 42, is_focused = true },
        } or {},
      }
    end,
  }
end

return M
