local modules = require("helpers.modules")

describe("workspace choice names", function()
  after_each(modules.reset)

  local function setup()
    local settings = { session_enabled = true, zoxide_path = "zoxide" }
    local wezterm = {
      GLOBAL = { workspace_access_times = { ["/home/test/work"] = 12 } },
      mux = {
        get_workspace_names = function() return { "/home/test/work", "~/work" } end,
      },
      run_child_process = function() return true, "~/project\n~/work" end,
      split_by_newlines = function() return { "~/project", "~/work" } end,
    }
    package.loaded.wezterm = wezterm
    package.loaded["workspace_manager.settings"] = settings
    package.loaded["workspace_manager.helpers"] = {
      derive_workspace_name = function(path) return path end,
    }
    package.loaded["workspace_manager.state"] = {
      get_workspace_path = function() end,
      get_saved_workspace_names = function() return { "saved" } end,
      get_saved_workspace_path = function() return "/saved" end,
    }
    return require("workspace_manager.data"), settings
  end

  it("keeps raw workspace names and history distinct", function()
    local data = setup()
    local choices = data.get_workspace_choices()
    assert.are.equal("/home/test/work", choices[1].name)
    assert.are.equal(12, choices[1].access_time)
    assert.is_nil(choices[1].id)
    assert.is_nil(choices[1].label)
    local cycle = data.get_workspace_cycle_order()
    assert.are.same({ "/home/test/work", "~/work" }, {
      cycle[1].name,
      cycle[2].name,
    })
  end)

  it("passes workspace choices to custom providers", function()
    local data, settings = setup()
    local workspaces = data.get_workspace_choices()
    settings.get_choices = function(ctx)
      assert.are.equal(workspaces, ctx.workspace_choices)
      local saved
      for _, workspace in ipairs(ctx.workspace_choices) do
        if workspace.name == "saved" then saved = workspace end
      end
      assert.are.equal("/saved", saved.path)
      return { { name = "  named  ", path = "~/dir" }, "~/project" }
    end
    local choices, zoxide = data.get_suggestions({}, workspaces)
    assert.is_false(zoxide)
    assert.are.same(
      { name = "  named  ", path = "~/dir", kind = "suggestion" },
      choices[1]
    )
    assert.are.equal("~/project", choices[2].name)
  end)

  it("returns zoxide paths as suggestions with names", function()
    local data = setup()
    local choices, zoxide = data.get_suggestions({ ["~/work"] = true })
    assert.is_true(zoxide)
    assert.are.equal(1, #choices)
    assert.are.same(
      { name = "~/project", path = "~/project", kind = "suggestion" },
      choices[1]
    )
  end)
end)
