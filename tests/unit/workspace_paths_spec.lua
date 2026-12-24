local modules = require("helpers.modules")
local fake_wezterm = require("helpers.fake_wezterm")

describe("workspace choice paths", function()
  before_each(modules.reset)
  after_each(modules.reset)

  it(
    "attaches tracked live and persisted saved roots to workspace choices",
    function()
      local fake = fake_wezterm.new({
        mux = {
          get_workspace_names = function() return { "live", "external" } end,
        },
        GLOBAL = {
          workspace_paths = { live = "/home/test/live" },
        },
      }).wezterm
      package.loaded.wezterm = fake
      package.loaded["workspace_manager.settings"] = { session_enabled = true }
      package.loaded["workspace_manager.helpers"] = {
        shorten_home_path = function(name) return name end,
      }
      package.loaded["workspace_manager.state"] = {
        get_workspace_path = function(name)
          return fake.GLOBAL.workspace_paths[name]
        end,
        get_saved_workspace_names = function() return { "saved", "legacy" } end,
        get_saved_workspace_path = function(name)
          if name == "saved" then return "/home/test/saved" end
        end,
      }

      local choices = require("workspace_manager.data").get_workspace_choices()
      local paths = {}
      for _, choice in ipairs(choices) do
        paths[choice.name] = choice.path
      end

      assert.are.equal("/home/test/live", paths.live)
      assert.are.equal("/home/test/saved", paths.saved)
      assert.is_nil(paths.external)
      assert.is_nil(paths.legacy)
    end
  )
end)
