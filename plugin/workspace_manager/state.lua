local wezterm = require("wezterm") --[[@as Wezterm]]
local mux = wezterm.mux
local settings = require("workspace_manager.settings")
local helpers = require("workspace_manager.helpers")
local history = require("workspace_manager.history")

local M = {}

local MISSING_WORKSPACE_PATH = {}
local saved_workspace_path_cache = {}

---Caches a canonical saved path or a sentinel for a missing path.
---@param workspace_name string
---@param path? string
local function cache_saved_workspace_path(workspace_name, path)
  saved_workspace_path_cache[workspace_name] = path or MISSING_WORKSPACE_PATH
end

---Removes cached paths for workspaces no longer present in the saved list.
---@param workspace_names string[]
local function prune_saved_workspace_path_cache(workspace_names)
  local saved_names = {}
  for _, workspace_name in ipairs(workspace_names) do
    saved_names[workspace_name] = true
  end
  for workspace_name in pairs(saved_workspace_path_cache) do
    if not saved_names[workspace_name] then
      saved_workspace_path_cache[workspace_name] = nil
    end
  end
end

-- WezTerm stores nested GLOBAL tables as indexable userdata.
local function is_workspace_path_map(paths)
  return type(paths) == "table" or type(paths) == "userdata"
end

---Returns the canonical creation root tracked for a live workspace.
---@param workspace_name string
---@return string?
function M.get_workspace_path(workspace_name)
  local paths = wezterm.GLOBAL.workspace_paths
  if not is_workspace_path_map(paths) then return nil end
  return paths[workspace_name]
end

---Stores a canonical creation root for a live workspace.
---@param workspace_name string
---@param path string
---@return string? canonical_path
function M.set_workspace_path(workspace_name, path)
  local canonical_path = helpers.canonicalize_workspace_path(path)
  if not canonical_path then return nil end

  if not is_workspace_path_map(wezterm.GLOBAL.workspace_paths) then
    wezterm.GLOBAL.workspace_paths = {}
  end
  wezterm.GLOBAL.workspace_paths[workspace_name] = canonical_path
  return canonical_path
end

---Removes the tracked creation root for a live workspace.
---@param workspace_name string
function M.remove_workspace_path(workspace_name)
  local paths = wezterm.GLOBAL.workspace_paths
  if is_workspace_path_map(paths) then paths[workspace_name] = nil end
end

---Moves a tracked live workspace root to a new workspace name.
---@param old_name string
---@param new_name string
function M.rename_workspace_path(old_name, new_name)
  local path = M.get_workspace_path(old_name)
  M.remove_workspace_path(old_name)
  if path then M.set_workspace_path(new_name, path) end
end

---Returns a saved workspace path, loading its state once on a cache miss.
---@param workspace_name string
---@return string?
function M.get_saved_workspace_path(workspace_name)
  local cached = saved_workspace_path_cache[workspace_name]
  if cached ~= nil then
    if cached == MISSING_WORKSPACE_PATH then return nil end
    return cached
  end

  local workspace_state = M.load_workspace_state(workspace_name)
  return workspace_state and workspace_state.path or nil
end

---@class WorkspaceManagerRestoreOptions
---@field window? MuxWindow Window that receives the restored state.
---@field tab? MuxTab Tab reused for the first restored tab.
---@field pane? Pane Pane reused for the first restored pane.
---@field relative? boolean Restore split sizes proportionally.
---@field absolute? boolean Restore split sizes by cell count.
---@field close_open_tabs? boolean Close tabs not represented by saved state.
---@field close_open_panes? boolean Close panes not represented by saved state.
---@field resize_window? boolean Restore the saved window pixel size.
---@field defer_pane_restore? boolean Wait for new panes before restoring content.
---@field spawn_in_workspace? boolean Spawn additional windows in the saved workspace.
---@field on_pane_restore? fun(pane_tree: WorkspaceManagerPaneTree)

-- Lazy-loaded session modules (only required when session_enabled = true)
local _workspace_state_mod = nil
local _tab_state_mod = nil
local _file_io_mod = nil

---Returns the lazily loaded session persistence modules.
---@return table workspace_state_module
---@return table tab_state_module
---@return table file_io_module
local function get_session_modules()
  if not _workspace_state_mod then
    _workspace_state_mod = require("workspace_manager.session.workspace_state")
    _tab_state_mod = require("workspace_manager.session.tab_state")
    _file_io_mod = require("workspace_manager.session.file_io")
  end
  return _workspace_state_mod, _tab_state_mod, _file_io_mod
end

---Returns the directory containing saved workspace state.
---@return string
function M.get_state_dir()
  if settings.session_state_dir then return settings.session_state_dir end
  return history.HISTORY_DIR .. "/workspace_state"
end

---Creates the state directory if it does not exist.
local function ensure_state_dir()
  -- os.execute() goes through the C runtime's system(), which allocates a
  -- visible console for cmd.exe when the caller is a GUI process. That flashed
  -- a window on every periodic save. run_child_process() does not.
  helpers.create_directory(M.get_state_dir())
end

---Returns whether a workspace is excluded from session persistence.
---@param name string
---@return boolean
function M.is_excluded_workspace(name)
  local normalized = helpers.normalize_workspace_name(name)
  for _, excluded in ipairs(settings.session_exclude_workspaces) do
    if normalized == excluded or name == excluded then return true end
  end
  return false
end

---Encodes a workspace name for use as a state filename.
---@param name string
---@return string
local function workspace_name_to_filename(name)
  return name:gsub(helpers.path_sep, "+")
end

---Decodes a state filename into its workspace name.
---@param filename string
---@return string
local function filename_to_workspace_name(filename)
  -- Remove .json extension, then replace + back to path separator
  local name = filename:gsub("%.json$", "")
  return name:gsub("%+", helpers.path_sep)
end

---Returns the state-file path for a workspace.
---@param workspace_name string
---@return string
local function get_state_file_path(workspace_name)
  return M.get_state_dir()
    .. "/"
    .. workspace_name_to_filename(workspace_name)
    .. ".json"
end

---Returns the newest non-excluded workspace that has saved state.
---@return string?
function M.get_most_recent_saved_workspace()
  local hist = history.load()
  local entries = {}
  for name, time in pairs(hist) do
    if not M.is_excluded_workspace(name) then
      table.insert(entries, { name = name, time = time })
    end
  end
  table.sort(entries, function(a, b) return a.time > b.time end)
  for _, entry in ipairs(entries) do
    local f = io.open(get_state_file_path(entry.name), "r")
    if f then
      f:close()
      return entry.name
    end
  end
  return nil
end

---Saves a workspace and optional GUI window dimensions.
---@param workspace_name string
---@param gui_win? Window
---@return boolean success
---@return string|nil error
function M.save_workspace_state(workspace_name, gui_win)
  if M.is_excluded_workspace(workspace_name) then
    return false, "workspace is excluded from session saves"
  end

  local ok, err = pcall(function()
    local workspace_state_mod, _, file_io = get_session_modules()
    ensure_state_dir()
    local state = workspace_state_mod.get_workspace_state_for(workspace_name)
    if not state or not state.window_states or #state.window_states == 0 then
      error("workspace has no windows to save")
    end
    state.path = M.get_workspace_path(workspace_name)

    -- Inject full window pixel dimensions when called from a GUI event context.
    -- mux_window:gui_window() only works for the *active* workspace, so we accept the
    -- GUI window directly from callers that already have it.
    if gui_win then
      local dims = gui_win:get_dimensions()
      local target_id = gui_win:mux_window():window_id()
      local matched = false
      for _, ws in ipairs(state.window_states) do
        if ws.window_id == target_id then
          ws.window_pixel_width = dims.pixel_width
          ws.window_pixel_height = dims.pixel_height
          matched = true
          break
        end
      end
      -- Fallback: inject into first window if no id match (shouldn't happen).
      if not matched and state.window_states[1] then
        state.window_states[1].window_pixel_width = dims.pixel_width
        state.window_states[1].window_pixel_height = dims.pixel_height
      end
    end
    local path = get_state_file_path(workspace_name)
    local write_ok, write_err = file_io.write_state(path, state, "workspace")
    if not write_ok then
      error(write_err or "failed to write workspace state")
    end
    cache_saved_workspace_path(workspace_name, state.path)
    wezterm.log_info(
      "workspace_manager: saved state for workspace '" .. workspace_name .. "'"
    )
  end)
  if not ok then
    wezterm.log_error(
      "workspace_manager: failed to save state for '"
        .. workspace_name
        .. "': "
        .. tostring(err)
    )
    return false, tostring(err)
  end
  return true
end

---Loads a workspace state file when it contains window state.
---@param workspace_name string
---@return WorkspaceManagerWorkspaceState?
function M.load_workspace_state(workspace_name)
  local _, _, file_io = get_session_modules()
  local path = get_state_file_path(workspace_name)
  local ok, state = pcall(function() return file_io.load_json(path) end)
  if ok and state and state.window_states then
    if state.path then
      state.path = helpers.canonicalize_workspace_path(state.path)
    end
    cache_saved_workspace_path(workspace_name, state.path)
    wezterm.log_info(
      "workspace_manager: loaded state for workspace '" .. workspace_name .. "'"
    )
    return state
  end
  cache_saved_workspace_path(workspace_name, nil)
  return nil
end

---Deletes a workspace's saved state file when present.
---@param workspace_name string
function M.delete_workspace_state(workspace_name)
  local path = get_state_file_path(workspace_name)
  local ok = os.remove(path)
  saved_workspace_path_cache[workspace_name] = nil
  if ok then
    wezterm.log_info(
      "workspace_manager: deleted state file for workspace '"
        .. workspace_name
        .. "'"
    )
  end
end

---Renames a workspace's saved state file.
---@param old_name string
---@param new_name string
function M.rename_workspace_state(old_name, new_name)
  local old_path = get_state_file_path(old_name)
  local new_path = get_state_file_path(new_name)
  os.rename(old_path, new_path)
  saved_workspace_path_cache[old_name] = nil
  saved_workspace_path_cache[new_name] = nil
end

---Restores a saved workspace into a mux window.
---@param workspace_name string
---@param mux_window MuxWindow
---@param restore_opts? WorkspaceManagerRestoreOptions
function M.restore_workspace_state(workspace_name, mux_window, restore_opts)
  local workspace_state_mod, tab_state_mod, _ = get_session_modules()
  local state = M.load_workspace_state(workspace_name)
  if state then
    if state.path then M.set_workspace_path(workspace_name, state.path) end
    local on_pane_restore = settings.session_on_pane_restore
      or tab_state_mod.default_on_pane_restore
    local opts = {
      window = mux_window,
      relative = true,
      close_open_panes = true,
      on_pane_restore = on_pane_restore,
      resize_window = false,
    }
    if restore_opts then
      for k, v in pairs(restore_opts) do
        opts[k] = v
      end
    end
    local pending_panes = {}
    local restore_pane = opts.on_pane_restore
    if opts.defer_pane_restore then
      opts.on_pane_restore = function(pane_tree)
        table.insert(pending_panes, pane_tree)
      end
    end
    local ok, err = pcall(
      function() workspace_state_mod.restore_workspace(state, opts) end
    )
    if not ok then
      wezterm.log_error(
        "workspace_manager: failed to restore state for '"
          .. workspace_name
          .. "': "
          .. tostring(err)
      )
    elseif opts.defer_pane_restore then
      -- Startup creates and resizes new panes after the initial window wait.
      -- Start these waits only once the full layout has been constructed.
      for _, pane_tree in ipairs(pending_panes) do
        tab_state_mod.restore_pane_when_stable(pane_tree, restore_pane)
      end
    end
  end
end

---Waits until window pixel dimensions remain stable or the check limit expires.
---@param window MuxWindow
---@param interval_s number
---@param stable_samples integer
---@param max_checks integer
---@param on_ready fun(stable: boolean)
function M.wait_for_stable_window(
  window,
  interval_s,
  stable_samples,
  max_checks,
  on_ready
)
  local checks = 0
  local stable_count = 0
  local last_w, last_h

  local function sample()
    checks = checks + 1
    local ok, dims_or_err = pcall(function()
      local gui_win = window:gui_window()
      if not gui_win then error("missing gui_window") end
      return gui_win:get_dimensions()
    end)

    if not ok then
      wezterm.log_warn(
        "workspace_manager: window stability wait aborted: "
          .. tostring(dims_or_err)
      )
      on_ready(false)
      return
    end

    local dims = dims_or_err
    local w = dims.pixel_width
    local h = dims.pixel_height

    if last_w == w and last_h == h then
      stable_count = stable_count + 1
    else
      stable_count = 0
    end
    last_w = w
    last_h = h

    if stable_count >= stable_samples then
      on_ready(true)
      return
    end

    if checks >= max_checks then
      wezterm.log_warn(
        "workspace_manager: window did not stabilize before timeout; continuing restore"
      )
      on_ready(false)
      return
    end

    wezterm.time.call_after(interval_s, sample)
  end

  sample()
end

---Returns saved workspace names that are neither excluded nor currently live.
---@return string[]
function M.get_saved_workspace_names()
  local state_dir = M.get_state_dir()
  local names = {}

  local ok, entries = pcall(wezterm.read_dir, state_dir)
  if not ok or not entries then
    prune_saved_workspace_path_cache(names)
    return names
  end

  -- Build set of live workspace names (normalized)
  local live_set = {}
  for _, ws in ipairs(mux.get_workspace_names()) do
    live_set[helpers.normalize_workspace_name(ws)] = true
    live_set[ws] = true
  end

  for _, entry in ipairs(entries) do
    -- entry is a full path; extract just the filename
    local filename = entry:match("([^/\\]+)$")
    if filename and filename:match("%.json$") then
      local ws_name = filename_to_workspace_name(filename)
      local normalized = helpers.normalize_workspace_name(ws_name)
      if
        not live_set[ws_name]
        and not live_set[normalized]
        and not M.is_excluded_workspace(ws_name)
      then
        table.insert(names, ws_name)
      end
    end
  end

  prune_saved_workspace_path_cache(names)
  return names
end

return M
