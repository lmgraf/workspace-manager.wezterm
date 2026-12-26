local modules = require("helpers.modules")
local wezterm_environment = require("helpers.switcher_wezterm")
local state_stubs = require("helpers.switcher_state")
local data_stubs = require("helpers.switcher_data")
local settings_stubs = require("helpers.switcher_settings")
local helper_stubs = require("helpers.switcher_helpers")
local history_stubs = require("helpers.switcher_history")

local SwitcherHarness = {}
SwitcherHarness.__index = SwitcherHarness

function SwitcherHarness.new(options)
  options = options or {}
  modules.reset()

  local switcher = setmetatable({
    active_workspace_name = options.current_workspace or "live_current",
    mux_workspace = options.mux_workspace,
    live_workspaces = options.live_workspaces
      or { "live_current", "live_other" },
    saved_workspaces = options.saved_workspaces or { "saved_archive" },
    suggestions = options.suggestions or {},
    call_log = {},
    event_log = {},
    activity_log = {},
    timers = {},
    formatted = {},
    save_ok = options.save_ok ~= false,
    list_ok = options.list_ok ~= false,
    directory_exists = options.directory_exists ~= false,
    create_directory_ok = options.create_directory_ok ~= false,
    saved_focus = options.saved_focus or false,
    excluded_workspace = options.excluded_workspace,
    kill_fail_id = options.kill_fail_id,
  }, SwitcherHarness)

  local wezterm_stub = wezterm_environment.install(switcher)
  wezterm_stub.GLOBAL = {
    workspace_access_times = options.workspace_access_times or {},
    workspace_paths = options.workspace_paths or {},
    previous_workspace = options.previous_workspace,
  }

  local settings = settings_stubs.new(options)
  local helpers = helper_stubs.new(switcher)
  local history = history_stubs.new(switcher, wezterm_stub)
  local state = state_stubs.new(switcher)

  package.loaded.wezterm = wezterm_stub
  package.loaded["workspace_manager.settings"] = settings
  package.loaded["workspace_manager.helpers"] = helpers
  package.loaded["workspace_manager.history"] = history
  package.loaded["workspace_manager.state"] = state

  -- Load original modules after the mocks, so that it runs with the mocks
  local data = data_stubs.new(switcher)
  package.loaded["workspace_manager.data"] = data
  local theme = require("workspace_manager.theme")
  package.loaded["workspace_manager.theme"] = theme

  switcher.settings = settings
  switcher.stubs = {
    wezterm = wezterm_stub,
    state = state,
    data = data,
    history = history,
  }
  switcher.actions = require("workspace_manager.actions")
  return switcher
end

function SwitcherHarness:record(kind, ...)
  table.insert(self.call_log, { kind = kind, args = table.pack(...) })
  table.insert(self.activity_log, kind)
end

function SwitcherHarness:record_event(name, ...)
  table.insert(self.event_log, { name = name, args = table.pack(...) })
  table.insert(self.activity_log, name)
end

function SwitcherHarness:open()
  self.actions.workspace_switcher()(self.window, self.pane)
end

function SwitcherHarness:select_workspace(name)
  self:open()
  assert(self.selector, "switcher did not open")
  self:choose_workspace_row(name)
end

function SwitcherHarness:choose_workspace_row(name)
  assert(self.selector, "switcher did not open")
  for _, row in ipairs(self.selector.choices) do
    if row.label:find(name, 1, true) then
      self.selector.action(self.window, self.pane, row.id, row.label)
      return
    end
  end
  error("missing workspace row: " .. name)
end

function SwitcherHarness:select_suggestion(suggestion)
  self:open()
  assert(self.selector, "switcher did not open")
  local suggestion_index
  for index, candidate in ipairs(self.suggestions) do
    if
      candidate.name == suggestion.name and candidate.path == suggestion.path
    then
      suggestion_index = index
      break
    end
  end
  assert(suggestion_index, "missing suggestion: " .. suggestion.name)

  -- Suggestion labels omit paths, so resolve the exact choice by its final row position.
  local workspace_rows = #self.live_workspaces + #self.saved_workspaces
  if
    not self.settings.show_current_workspace_in_switcher
    and self.active_workspace_name
  then
    for _, name in ipairs(self.live_workspaces) do
      if name == self.active_workspace_name then
        workspace_rows = workspace_rows - 1
        break
      end
    end
  end
  local row = self.selector.choices[workspace_rows + suggestion_index]
  assert(row, "suggestion row is not visible: " .. suggestion.name)
  self.selector.action(self.window, self.pane, row.id, row.label)
end

function SwitcherHarness:perform_switcher_action(action_name, workspace_name)
  self:open()
  self.actions
    .switcher_keymap("x", "CTRL", action_name)
    .action(self.window, self.pane)
  self:choose_workspace_row(workspace_name)
end

function SwitcherHarness:submit_prompt(value)
  assert(self.prompt, "no prompt is active")
  self.prompt.action(self.window, self.pane, value)
end

function SwitcherHarness:confirm_directory(answer)
  assert(self.selector and self.selector.title == "Create directory")
  self.selector.action(self.window, self.pane, answer, answer)
end

function SwitcherHarness:run_pending_timer()
  assert(#self.timers == 1, "expected one delayed switcher callback")
  local callback = table.remove(self.timers, 1)
  callback()
end

function SwitcherHarness:unload_current_workspace()
  self.actions.unload_current_workspace()(self.window, self.pane)
end

function SwitcherHarness:rename_current_workspace()
  self.actions.rename_current_workspace()(self.window, self.pane)
end

function SwitcherHarness:current_workspace() return self.active_workspace_name end

function SwitcherHarness:get_events(name)
  local matches = {}
  for _, event in ipairs(self.event_log) do
    if event.name == name then table.insert(matches, event.args) end
  end
  return matches
end

function SwitcherHarness:get_calls(name)
  local matches = {}
  for _, call in ipairs(self.call_log) do
    if call.kind == name then table.insert(matches, call.args) end
  end
  return matches
end

function SwitcherHarness:call_order() return self.activity_log end

return SwitcherHarness
