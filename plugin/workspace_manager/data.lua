local wezterm = require("wezterm") --[[@as Wezterm]]
local mux = wezterm.mux
local settings = require("workspace_manager.settings")
local helpers = require("workspace_manager.helpers")
local state = require("workspace_manager.state")

local M = {}

---@class WorkspaceManagerCounts
---@field windows integer
---@field tabs integer
---@field panes integer

---Returns live and saved workspace choices in recency order.
---@return WorkspaceManagerChoice[]
function M.get_workspace_choices()
  local choices = {}
  local access_times = wezterm.GLOBAL.workspace_access_times or {}

  -- Live (in-memory) workspaces
  for _, ws in ipairs(mux.get_workspace_names()) do
    table.insert(choices, {
      name = ws,
      kind = "live",
      access_time = access_times[ws] or 0,
      path = state.get_workspace_path(ws),
    })
  end

  -- Saved (on-disk only) workspaces, when session is enabled
  if settings.session_enabled then
    for _, ws_name in ipairs(state.get_saved_workspace_names()) do
      local saved_path = state.get_saved_workspace_path(ws_name)
      table.insert(choices, {
        name = ws_name,
        kind = "saved",
        access_time = access_times[ws_name] or 0,
        path = saved_path,
      })
    end
  end

  table.sort(choices, function(a, b) return a.access_time > b.access_time end)

  return choices
end

---Returns live workspace choices in alphabetical cycle order.
---@return WorkspaceManagerChoice[]
function M.get_workspace_cycle_order()
  local choices = {}

  for _, ws in ipairs(mux.get_workspace_names()) do
    table.insert(choices, {
      name = ws,
      kind = "live",
      access_time = 0,
    })
  end

  -- Sort alphabetically (case-insensitive) for predictable cycling
  table.sort(choices, function(a, b) return a.name:lower() < b.name:lower() end)

  return choices
end

---Returns live and saved workspace choices in alphabetical order.
---@return WorkspaceManagerChoice[]
function M.get_workspace_choices_alphabetical()
  local choices = M.get_workspace_choices()
  table.sort(choices, function(a, b) return a.name:lower() < b.name:lower() end)
  return choices
end

---Builds a set of paths for each workspace name
---@param workspace_choices WorkspaceManagerChoice[] Existing choices exposed to providers.
---@return WorkspaceManagerPathSet Set of workspace paths grouped by workspace names
function M.get_workspace_path_set(workspace_choices)
  local workspace_names = {}
  for _, choice in ipairs(workspace_choices or {}) do
    local canonical_path = helpers.canonicalize_workspace_path(choice.path)
    if canonical_path then
      workspace_names[choice.name] = workspace_names[choice.name] or {}
      workspace_names[choice.name][canonical_path] = true
    end
  end
  return workspace_names
end

---Normalizes a raw provider suggestion into a switcher choice.
---@param input WorkspaceManagerChoiceInput Raw string or table returned by a provider.
---@param provider_name WorkspaceManagerProviderName Provider that returned it.
---@return WorkspaceManagerChoice|nil
local function normalize_suggestion(input, provider_name)
  if type(input) == "string" then
    return {
      name = helpers.derive_workspace_name(input),
      path = input,
      kind = "suggestion",
      provider = provider_name,
    }
  elseif type(input) == "table" then
    return {
      name = input.name,
      path = input.path,
      kind = "suggestion",
      provider = provider_name,
    }
  else
    return error("invalid-entry")
  end
end

---Get the choices from a provider
---@param provider WorkspaceManagerProvider
---@param workspace_choices WorkspaceManagerChoice[]
---@return WorkspaceManagerChoice[]
function M.get_provider_choices(provider, workspace_choices)
  local choices = {}
  if provider.enabled ~= false then
    local raw_choices = provider.collect(provider.opts or {}, {
      workspace_choices = workspace_choices,
    }) or {}
    for _, entry in ipairs(raw_choices) do
      local choice = normalize_suggestion(entry, provider.name)
      if choice and choice.name then table.insert(choices, choice) end
    end
  end
  return choices
end

---Returns suggestions by all registered providers.
---@param workspace_choices WorkspaceManagerChoice[] Existing choices exposed to providers.
---@return WorkspaceManagerChoice[] choices
function M.get_suggestions(workspace_choices)
  if settings.providers == false or not settings.providers then return {} end

  local choices = {}
  local pathless_names = {}
  local workspace_paths = settings.hide_matching_suggestions
      and M.get_workspace_path_set(workspace_choices)
    or {}

  for _, provider in ipairs(settings.providers) do
    for _, choice in ipairs(M.get_provider_choices(provider, workspace_choices)) do
      local matches_workspace = false
      if settings.hide_matching_suggestions then
        local canonical_path = helpers.canonicalize_workspace_path(choice.path)
        local matching_paths = workspace_paths[choice.name]
        matches_workspace = canonical_path
          and matching_paths
          and matching_paths[canonical_path]
      end
      if not matches_workspace then
        if choice.path ~= nil then
          table.insert(choices, choice)
        elseif not pathless_names[choice.name] then
          -- Pathless duplicates share a name and cannot be distinguished in the UI.
          pathless_names[choice.name] = true
          table.insert(choices, choice)
        end
      end
    end
  end
  return choices
end

---Counts windows, tabs, and panes in each live workspace.
---@return table<string, WorkspaceManagerCounts>
function M.get_workspace_counts()
  local counts = {}

  for _, mux_win in ipairs(mux.all_windows()) do
    local ws = mux_win:get_workspace()
    if not counts[ws] then counts[ws] = { windows = 0, tabs = 0, panes = 0 } end
    counts[ws].windows = counts[ws].windows + 1
    for _, tab in ipairs(mux_win:tabs()) do
      counts[ws].tabs = counts[ws].tabs + 1
      counts[ws].panes = counts[ws].panes + #tab:panes()
    end
  end

  return counts
end

---Formats a workspace's resource counts for a switcher label.
---@param counts? WorkspaceManagerCounts
---@param format? WorkspaceManagerCountFormat
---@return string
function M.format_counts(counts, format)
  if not counts or not format then return "" end

  local parts = {}

  if format == "compact" then
    if counts.windows > 1 then table.insert(parts, counts.windows .. "w") end
    if counts.tabs > 1 or counts.windows > 1 then
      table.insert(parts, counts.tabs .. "t")
    end
    if counts.panes > 1 or counts.tabs > 1 then
      table.insert(parts, counts.panes .. "p")
    end
    if #parts == 0 then return "" end
    return " (" .. table.concat(parts, " ") .. ")"
  elseif format == "full" then
    if counts.windows > 1 then
      table.insert(parts, counts.windows .. " wins")
    end
    if counts.tabs > 1 or counts.windows > 1 then
      table.insert(parts, counts.tabs .. " tabs")
    end
    if counts.panes > 1 or counts.tabs > 1 then
      table.insert(parts, counts.panes .. " panes")
    end
    if #parts == 0 then return "" end
    return " (" .. table.concat(parts, ", ") .. ")"
  end

  return ""
end

---Returns the first mux window belonging to a workspace.
---@param workspace string
---@return MuxWindow
function M.get_current_mux_window(workspace)
  wezterm.log_info(
    "get_current_mux_window called for workspace: " .. tostring(workspace)
  )
  local all_wins = mux.all_windows()
  wezterm.log_info("Total mux windows: " .. tostring(#all_wins))

  for _, mux_win in ipairs(all_wins) do
    local ws = mux_win:get_workspace()
    wezterm.log_info(
      "Checking mux_win workspace: "
        .. tostring(ws)
        .. " against "
        .. tostring(workspace)
    )
    if ws == workspace then
      wezterm.log_info("Found matching MuxWindow!")
      wezterm.log_info("MuxWindow type: " .. tostring(type(mux_win)))
      wezterm.log_info(
        "Has gui_window method: " .. tostring(type(mux_win.gui_window))
      )
      return mux_win
    end
  end
  wezterm.log_error(
    "Could not find a workspace with the name: " .. tostring(workspace)
  )
  error("Could not find a workspace with the name: " .. workspace)
end

return M
