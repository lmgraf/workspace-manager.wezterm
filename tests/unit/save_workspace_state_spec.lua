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
  local load_count
  local saved_entries
  local wezterm

  before_each(function()
    modules.reset()
    state_value, state_error = nil, nil
    loaded_state = nil
    load_count = 0
    saved_entries = {}
    write_ok, write_error = true, nil
    write_state = spy.new(function() return write_ok, write_error end)
    create_directory = spy.new(function() end)

    wezterm = fake_wezterm.new({
      mux = { get_workspace_names = function() return {} end },
      read_dir = function() return saved_entries end,
    }).wezterm
    package.loaded.wezterm = wezterm
    package.loaded["workspace_manager.session.workspace_state"] = {
      get_workspace_state_for = function(name)
        if state_error then error(state_error) end
        return state_value
          or {
            workspace = name,
            window_states = { { window_id = 1 } },
          }
      end,
      restore_workspace = function() end,
    }
    package.loaded["workspace_manager.session.tab_state"] = {}
    package.loaded["workspace_manager.session.file_io"] = {
      write_state = write_state,
      load_json = function()
        load_count = load_count + 1
        return loaded_state
      end,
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

  -- WezTerm exposes nested GLOBAL tables as indexable userdata, not Lua tables.
  local function userdata_map(values)
    local handle = assert(io.tmpfile())
    handle:close()
    return debug.setmetatable(handle, {
      __index = values,
      __newindex = values,
    })
  end

  it("persists a path from a GLOBAL userdata map", function()
    wezterm.GLOBAL.workspace_paths = userdata_map({
      saved = "/home/test/project",
    })

    assert.is_true(state.save_workspace_state("saved"))
    assert.are.equal("/home/test/project", write_state.calls[1].vals[2].path)
  end)

  it("preserves, renames and removes paths in a GLOBAL userdata map", function()
    local paths = userdata_map({ other = "/home/test/other" })
    wezterm.GLOBAL.workspace_paths = paths

    state.set_workspace_path("old", "/home/test/project")
    assert.are.equal(paths, wezterm.GLOBAL.workspace_paths)
    assert.are.equal("/home/test/other", state.get_workspace_path("other"))
    state.rename_workspace_path("old", "new")
    assert.is_nil(paths.old)
    assert.are.equal("/home/test/project", paths.new)
    state.remove_workspace_path("new")
    assert.is_nil(paths.new)
    assert.are.equal("/home/test/other", paths.other)
  end)

  it("moves and removes live workspace paths", function()
    state.set_workspace_path("old", "/home/test/project")

    state.rename_workspace_path("old", "new")
    assert.is_nil(state.get_workspace_path("old"))
    assert.are.equal("/home/test/project", state.get_workspace_path("new"))

    state.remove_workspace_path("new")
    assert.is_nil(state.get_workspace_path("new"))
  end)

  it("tracks a saved root when restoring a workspace", function()
    loaded_state = {
      workspace = "saved",
      path = "/home/test/project",
      window_states = { { window_id = 1 } },
    }

    state.restore_workspace_state("saved", {})

    assert.are.equal(
      "/home/test/project",
      state.get_workspace_path("saved")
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

  it("caches saved paths and missing-path results after the first read", function()
    loaded_state = {
      workspace = "saved",
      path = "/home/test/project",
      window_states = { { window_id = 1 } },
    }

    assert.are.equal(
      "/home/test/project",
      state.get_saved_workspace_path("saved")
    )
    assert.are.equal(
      "/home/test/project",
      state.get_saved_workspace_path("saved")
    )
    assert.are.equal(1, load_count)

    loaded_state = {
      workspace = "legacy-cached",
      window_states = { { window_id = 1 } },
    }
    assert.is_nil(state.get_saved_workspace_path("legacy-cached"))
    assert.is_nil(state.get_saved_workspace_path("legacy-cached"))
    assert.are.equal(2, load_count)
  end)

  it("refreshes the saved-path cache after explicit loads and saves", function()
    loaded_state = {
      workspace = "saved",
      path = "/home/test/old",
      window_states = { { window_id = 1 } },
    }
    assert.are.equal("/home/test/old", state.get_saved_workspace_path("saved"))

    loaded_state.path = "/home/test/reloaded"
    state.load_workspace_state("saved")
    assert.are.equal(
      "/home/test/reloaded",
      state.get_saved_workspace_path("saved")
    )
    assert.are.equal(2, load_count)

    state.set_workspace_path("saved", "/home/test/written")
    assert.is_true(state.save_workspace_state("saved"))
    assert.are.equal(
      "/home/test/written",
      state.get_saved_workspace_path("saved")
    )
    assert.are.equal(2, load_count)
  end)

  it("invalidates cached paths after rename and delete operations", function()
    loaded_state = {
      workspace = "saved",
      path = "/home/test/old",
      window_states = { { window_id = 1 } },
    }
    state.get_saved_workspace_path("saved")

    state.rename_workspace_state("saved", "renamed")
    loaded_state.path = "/home/test/after-rename"
    assert.are.equal(
      "/home/test/after-rename",
      state.get_saved_workspace_path("saved")
    )

    state.delete_workspace_state("saved")
    loaded_state.path = "/home/test/after-delete"
    assert.are.equal(
      "/home/test/after-delete",
      state.get_saved_workspace_path("saved")
    )
    assert.are.equal(3, load_count)
  end)

  it("prunes cached paths that disappear from the saved workspace list", function()
    loaded_state = {
      workspace = "removed",
      path = "/home/test/old",
      window_states = { { window_id = 1 } },
    }
    state.get_saved_workspace_path("removed")

    saved_entries = { "/tmp/workspace-manager-test/kept.json" }
    state.get_saved_workspace_names()
    loaded_state.path = "/home/test/fresh"

    assert.are.equal(
      "/home/test/fresh",
      state.get_saved_workspace_path("removed")
    )
    assert.are.equal(2, load_count)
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
