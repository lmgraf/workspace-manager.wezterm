local fake_wezterm = require("helpers.fake_wezterm")

local M = {}

function M.install(switcher)
  local common = fake_wezterm.new()
  local wezterm_stub = common.wezterm
  local window, pane = {}, {}
  local mux_window = {
    get_workspace = function()
      return switcher.mux_workspace or switcher.active_workspace_name
    end,
    window_id = function() return 42 end,
    gui_window = function()
      return {
        focus = function()
          switcher:record("focus", switcher.active_workspace_name)
        end,
      }
    end,
    set_workspace = function(_, name)
      switcher.mux_workspace = name
      switcher:record("move_window", name)
    end,
  }

  wezterm_stub.emit = function(name, ...) switcher:record_event(name, ...) end
  wezterm_stub.format = function(parts)
    local text = {}
    for _, part in ipairs(parts) do
      if part.Text then table.insert(text, part.Text) end
    end
    local label = table.concat(text):gsub("\27%[[%d;]*m", "")
    switcher.formatted[label] = parts
    return label
  end
  wezterm_stub.json_parse = function()
    return {
      { workspace = "live_current", pane_id = 10 },
      { workspace = "live_current", pane_id = 11 },
      { workspace = "live_other", pane_id = 20 },
      { workspace = "live_other", pane_id = 21 },
    }
  end
  wezterm_stub.run_child_process = function(args)
    switcher:record("command", args)
    if args[3] == "list" and not switcher.list_ok then
      return false, "", "list failed"
    end
    if
      args[3] == "kill-pane"
      and args[4] == "--pane-id=" .. tostring(switcher.kill_fail_id)
    then
      return false, "", "kill failed"
    end
    return true, "[]", ""
  end
  wezterm_stub.time = {
    call_after = function(delay, callback)
      if delay ~= 0.1 then error("unexpected timer delay") end
      table.insert(switcher.timers, callback)
    end,
  }
  wezterm_stub.mux = {
    get_workspace_names = function() return switcher.live_workspaces end,
    all_windows = function() return { mux_window } end,
    rename_workspace = function(...) switcher:record("rename", ...) end,
  }

  function window:active_workspace() return switcher.active_workspace_name end
  function window:perform_action(action)
    if type(action) == "function" then return action(self, pane) end
    switcher:record("action", action.kind, action.opts)
    if action.kind == "InputSelector" then
      switcher.selector = action.opts
    elseif action.kind == "PromptInputLine" then
      switcher.prompt = action.opts
    elseif action.kind == "SwitchToWorkspace" then
      switcher.active_workspace_name = action.opts.name
    end
  end

  switcher.wezterm_stub = wezterm_stub
  switcher.window = window
  switcher.pane = pane
  switcher.mux_window = mux_window
  return wezterm_stub
end

return M
