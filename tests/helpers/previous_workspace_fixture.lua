local modules = require("helpers.modules")
local fake_wezterm = require("helpers.fake_wezterm")

local M = {}

function M.new()
  modules.reset()
  local ctx = {
    events = {},
    current = "A",
    focused = true,
    switch_count = 0,
  }
  local common = fake_wezterm.new()
  local fake = common.wezterm
  fake.GLOBAL = { workspace_access_times = {} }
  fake.on = function(name, callback) ctx.events[name] = callback end
  fake.emit = function() end
  fake.format = function() return "" end
  fake.mux = { get_active_workspace = function() return ctx.current end }
  package.loaded.wezterm = fake

  local settings = {
    session_enabled = false,
    show_current_workspace_in_switcher = true,
    providers = {},
  }
  local deps = {
    theme = {
      fg = function() return {} end,
      get_color = function() return "" end,
      build_heading = function() return {} end,
      format = function() return "" end,
      build_format_items = function(segments)
        local items = {}
        for _, segment in ipairs(segments) do
          table.insert(items, { Text = segment.text })
        end
        return items
      end,
      build_switcher_label = function(_, label) return label end,
    },
    helpers = {
      expand_home_path = function(name) return name end,
      shorten_home_path = function(name) return name end,
      derive_workspace_name = function(name) return name end,
      directory_exists = function() return true end,
      notify = function() end,
    },
    data = {
      get_workspace_cycle_order = function()
        return {
          {
            name = "A",
            kind = "live",
            access_time = 0,
          },
          {
            name = "B",
            kind = "live",
            access_time = 0,
          },
          {
            name = "C",
            kind = "live",
            access_time = 0,
          },
        }
      end,
      get_workspace_choices = function()
        return {
          { name = "A", kind = "live" },
          { name = "B", kind = "live" },
          { name = "C", kind = "live" },
          { name = "Saved", kind = "saved" },
        }
      end,
      get_suggestions = function()
        return {
          { name = "Custom", kind = "suggestion" },
          { name = "~/project", path = "~/project", kind = "suggestion" },
        },
          false
      end,
      get_current_mux_window = function(name) return { name = name } end,
    },
    state = {
      is_excluded_workspace = function() return false end,
      save_workspace_state = function() end,
      restore_workspace_state = function() end,
      set_workspace_path = function() end,
      remove_workspace_path = function() end,
      rename_workspace_path = function() end,
      get_most_recent_saved_workspace = function() return "B" end,
      get_saved_workspace_path = function() return ctx.saved_path end,
      load_workspace_state = function() return { window_states = {} } end,
      wait_for_stable_window = function(_, _, _, _, callback)
        ctx.pending_restore = callback
      end,
    },
  }
  package.loaded["workspace_manager.settings"] = settings
  package.loaded["workspace_manager.theme"] = deps.theme
  package.loaded["workspace_manager.helpers"] = deps.helpers
  package.loaded["workspace_manager.data"] = deps.data
  package.loaded["workspace_manager.state"] = deps.state

  local history = require("workspace_manager.history")
  history.update_access_time = function() end
  local actions = require("workspace_manager.actions")
  local config = require("workspace_manager.config")
  config.apply_to_config({})

  local window = {
    active_workspace = function() return ctx.current end,
    is_focused = function() return ctx.focused end,
  }
  function window:perform_action(action)
    if type(action) ~= "table" then return end
    if action.kind == "SwitchToWorkspace" then
      if ctx.fail_switch then error("switch failed") end
      ctx.current = action.opts.name
      ctx.switch_count = ctx.switch_count + 1
      if ctx.focus_during_switch then
        ctx.events["window-focus-changed"](self)
      end
    elseif action.kind == "InputSelector" then
      ctx.selector = action.opts.action
      ctx.selector_choices = action.opts.choices
    elseif action.kind == "PromptInputLine" then
      ctx.prompt = action.opts.action
    end
  end

  ctx.fake = fake
  ctx.actions = actions
  ctx.config = config
  ctx.settings = settings
  ctx.deps = deps
  ctx.window = window
  ctx.pane = {}
  ctx.toggle = actions.last_workspace()
  ctx.next_workspace = actions.next_workspace()
  ctx.previous_workspace = actions.previous_workspace()

  function ctx:reset()
    fake.GLOBAL = { workspace_access_times = {} }
    self.current, self.focused, self.switch_count = "A", true, 0
    self.selector, self.prompt = nil, nil
    self.fail_switch, self.focus_during_switch = false, false
    self.pending_restore = nil
    self.saved_path = nil
    self.events["window-focus-changed"](window, self.pane)
  end

  function ctx:select_workspace(name)
    actions.workspace_switcher()(window, self.pane)
    assert(self.selector, "switcher did not open")
    local row_id
    for i, row in ipairs(self.selector_choices) do
      if row.label:find(name, 1, true) then
        row_id = row.id
        break
      end
    end
    assert(row_id, "missing selector row: " .. name)
    self.selector(window, self.pane, row_id, row_id)
  end

  ctx:reset()
  return ctx
end

return M
