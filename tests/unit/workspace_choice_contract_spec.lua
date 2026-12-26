local modules = require("helpers.modules")

describe("workspace choice names", function()
  after_each(modules.reset)

  local function setup()
    local settings = {
      session_enabled = true,
      hide_matching_suggestions = false,
      providers = {
        { name = "zoxide", enabled = true, opts = {} },
      },
    }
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
      canonicalize_workspace_path = function(path) return path end,
      extend = function(target, source)
        for _, value in ipairs(source) do
          target[#target + 1] = value
        end
        return target
      end,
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
    settings.providers = {
      {
        name = "custom",
        enabled = true,
        opts = { source = "test" },
        collect = function(opts, ctx)
          assert.are.equal("test", opts.source)
          assert.are.equal(workspaces, ctx.workspace_choices)
          local saved
          for _, workspace in ipairs(ctx.workspace_choices) do
            if workspace.name == "saved" then saved = workspace end
          end
          assert.are.equal("/saved", saved.path)
          return { { name = "  named  ", path = "~/dir" }, "~/project" }
        end,
      },
    }
    local choices = data.get_suggestions(workspaces)
    assert.are.same({
      name = "  named  ",
      path = "~/dir",
      kind = "suggestion",
      provider = "custom",
    }, choices[1])
    assert.are.equal("~/project", choices[2].name)
  end)

  it("returns zoxide paths as suggestions with names", function()
    local data, settings = setup()
    local workspaces = data.get_workspace_choices()
    settings.providers = {
      {
        name = "zoxide",
        opts = { path = "zoxide", limit = 100 },
        collect = function() return { "~/project", "~/work" } end,
      },
    }
    local choices = data.get_suggestions(workspaces)
    assert.are.equal(2, #choices)
    assert.are.same({
      name = "~/project",
      path = "~/project",
      kind = "suggestion",
      provider = "zoxide",
    }, choices[1])
    assert.are.same({
      name = "~/work",
      path = "~/work",
      kind = "suggestion",
      provider = "zoxide",
    }, choices[2])
  end)

  it("hides only suggestions with matching names and canonical paths", function()
    local data, settings = setup()
    settings.hide_matching_suggestions = true
    settings.providers = {
      {
        name = "custom",
        collect = function()
          return {
            { name = "project", path = "/work/project" },
            { name = "project", path = "/work/other" },
            { name = "project" },
          }
        end,
      },
    }
    local workspaces = {
      { name = "project", path = "/work/project" },
    }

    local choices = data.get_suggestions(workspaces)

    assert.are.equal(2, #choices)
    assert.are.same({
      name = "project",
      path = "/work/other",
      kind = "suggestion",
      provider = "custom",
    }, choices[1])
    assert.are.same({
      name = "project",
      path = nil,
      kind = "suggestion",
      provider = "custom",
    }, choices[2])
  end)

  it("merges enabled providers and skips disabled providers", function()
    local data, settings = setup()
    local workspaces = data.get_workspace_choices()
    settings.providers = {
      {
        name = "first",
        opts = { value = "one" },
        collect = function(opts) return { { name = opts.value } } end,
      },
      {
        name = "disabled",
        enabled = false,
        collect = function() return { { name = "hidden" } } end,
      },
      {
        name = "second",
        collect = function() return { "~/second" } end,
      },
    }

    local choices = data.get_suggestions(workspaces)
    assert.are.equal(2, #choices)
    assert.are.equal("first", choices[1].provider)
    assert.are.equal("second", choices[2].provider)
  end)

  it("requires every provider to define collect", function()
    setup()
    local settings = require("workspace_manager.settings")
    settings.providers = { { name = "invalid" } }
    local providers = require("workspace_manager.providers")

    assert.has_error(function() providers.validate() end)
  end)

  it("rejects duplicate provider names", function()
    setup()
    local settings = require("workspace_manager.settings")
    settings.providers = {
      { name = "duplicate", collect = function() return {} end },
      { name = "duplicate", collect = function() return {} end },
    }
    local providers = require("workspace_manager.providers")

    assert.has_error(function() providers.validate() end)
  end)
end)
