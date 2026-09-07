local modules = require("helpers.modules")
local fake_wezterm = require("helpers.fake_wezterm")

describe("workspace state saving", function()
  local state
  local state_value
  local state_error
  local write_ok
  local write_error
  local write_state
  local create_directory
  local loaded_state

  before_each(function()
    modules.reset()
    state_value, state_error = nil, nil
    loaded_state = nil
    write_ok, write_error = true, nil
    write_state = spy.new(function() return write_ok, write_error end)
    create_directory = spy.new(function() end)

    package.loaded.wezterm = fake_wezterm.new({ mux = {} }).wezterm
    package.loaded["workspace_manager.session.workspace_state"] = {
      get_workspace_state_for = function(name)
        if state_error then error(state_error) end
        return state_value
          or {
            workspace = name,
            window_states = { { window_id = 1 } },
          }
      end,
    }
    package.loaded["workspace_manager.session.tab_state"] = {}
    package.loaded["workspace_manager.session.file_io"] = {
      write_state = write_state,
      load_json = function() return loaded_state end,
    }
    package.loaded["workspace_manager.settings"] = {
      session_state_dir = "/tmp/workspace-manager-test",
      session_exclude_workspaces = { "excluded" },
    }
    package.loaded["workspace_manager.helpers"] = {
      path_sep = "/",
      normalize_workspace_name = function(name) return name end,
      canonicalize_workspace_path = function(path) return path end,
      create_directory = create_directory,
    }
    package.loaded["workspace_manager.history"] = {
      HISTORY_DIR = "/tmp",
      load = function() return {} end,
    }

    state = require("workspace_manager.state")
  end)

  after_each(modules.reset)

  it("writes a collected workspace to its state file", function()
    local ok, err = state.save_workspace_state("saved")

    assert.is_true(ok)
    assert.is_nil(err)
    assert.spy(create_directory).was.called(1)
    assert.spy(write_state).was.called(1)
    local path = write_state.calls[1].vals[1]
    assert.is_truthy(path:find("saved.json", 1, true))
  end)

  it("persists a tracked canonical workspace path", function()
    state.set_workspace_path("saved", "/home/test/project")

    local ok = state.save_workspace_state("saved")

    assert.is_true(ok)
    assert.are.equal(
      "/home/test/project",
      write_state.calls[1].vals[2].path
    )
  end)

  it("keeps legacy saved workspaces without a path untracked", function()
    loaded_state = {
      workspace = "legacy",
      window_states = { { window_id = 1 } },
    }

    local saved = state.load_workspace_state("legacy")

    assert.is_nil(saved.path)
    assert.is_nil(state.get_workspace_path("legacy"))
  end)

  it("propagates a state-file write failure", function()
    write_ok, write_error = false, "disk full"

    local ok, err = state.save_workspace_state("write-failure")

    assert.is_false(ok)
    assert.is_truthy(err:find("disk full", 1, true))
    assert.spy(write_state).was.called(1)
  end)

  it("rejects a workspace without windows", function()
    state_value = { workspace = "empty", window_states = {} }

    local ok, err = state.save_workspace_state("empty")

    assert.is_false(ok)
    assert.is_truthy(err:find("no windows", 1, true))
    assert.spy(write_state).was_not.called()
  end)

  it("reports collection failures without writing", function()
    state_error = "collection failed"

    local ok, err = state.save_workspace_state("collection-failure")

    assert.is_false(ok)
    assert.is_truthy(err:find("collection failed", 1, true))
    assert.spy(write_state).was_not.called()
  end)

  it("does not create files for an excluded workspace", function()
    local ok, err = state.save_workspace_state("excluded")

    assert.is_false(ok)
    assert.is_truthy(err:find("excluded", 1, true))
    assert.spy(create_directory).was_not.called()
    assert.spy(write_state).was_not.called()
  end)
end)
