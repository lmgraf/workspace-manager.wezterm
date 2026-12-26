local wezterm = require("wezterm") --[[@as Wezterm]]
local helpers = require("workspace_manager.helpers")

---@class ZoxideProviderOpts
---@field limit number
---@field path string

local M = {}

---Create a new zoxide provider
---@param name string
---@param opts? ZoxideProviderOpts
---@return WorkspaceManagerProvider
function M.new(name, opts)
  return {
    name = name,
    enabled = true,
    opts = helpers.merge({
      limit = 100,
      path = "zoxide",
    }, opts or {}),
    collect = M.collect,
  }
end

---Returns up to `limit` paths from zoxide history as plain strings.
---@param zoxide_path string Path to the zoxide executable.
---@param limit integer Maximum number of paths; defaults to all paths.
---@return string[]
function M.get_zoxide_entries(zoxide_path, limit)
  local paths = {}
  local success, stdout, _ = wezterm.run_child_process({
    zoxide_path,
    "query",
    "-l",
  })
  if success then
    for _, path in ipairs(wezterm.split_by_newlines(stdout)) do
      if path ~= "" then
        table.insert(paths, path)
        if limit and #paths >= limit then break end
      end
    end
  end
  return paths
end

---Returns zoxide suggestions not represented by an existing workspace.
---@param opts ZoxideProviderOpts Provider options, including an optional `path`.
---@param ctx WorkspaceManagerChoiceContext Existing workspace choices.
---@return WorkspaceManagerChoice[]
function M.collect(opts, ctx)
  local workspace_names = {}
  for _, choice in ipairs(ctx.workspace_choices) do
    workspace_names[choice.name] = true
  end

  local choices = {}
  for _, path in ipairs(M.get_zoxide_entries(opts.path, opts.limit)) do
    local name = helpers.derive_workspace_name(path)
    if not workspace_names[name] then
      table.insert(choices, {
        name = name,
        path = path,
        kind = "suggestion",
      })
    end
  end
  return choices
end

return M
