local settings = require("workspace_manager.settings")
---@alias WorkspaceManagerProviderName "zoxide"|string
---Raw value accepted from a choice provider.
---@alias WorkspaceManagerChoiceInput WorkspaceManagerChoice|WorkspaceManagerChoiceInputTable|string
---@alias WorkspaceManagerProviderFunc fun(opts: table, ctx: WorkspaceManagerChoiceContext): WorkspaceManagerChoiceInput[]

---@class WorkspaceManagerChoiceInputTable
---@field name string Suggested workspace name.
---@field path? string Initial working directory; defaults to the home directory.

---@class WorkspaceManagerChoiceContext
---@field workspace_choices WorkspaceManagerChoice[] Existing live and saved workspaces available to the provider.

---@class WorkspaceManagerProvider
---@field name WorkspaceManagerProviderName Unique provider name.
---@field enabled? boolean Whether the provider is enabled; defaults to true.
---@field opts? table Provider settings.
---@field collect WorkspaceManagerProviderFunc Function that returns suggestions for the switcher.

local M = {}

---Get a defined provider
---@param name WorkspaceManagerProviderName
---@return WorkspaceManagerProvider|nil
function M.get_provider(name)
  if type(settings.providers) ~= "table" then return nil end
  for _, provider in ipairs(settings.providers) do
    if provider.name == name and provider.enabled ~= false then
      return provider
    end
  end
end

---Validates the configured provider list after user configuration is applied.
---@return true
function M.validate()
  if settings.providers == false then return true end
  if type(settings.providers) ~= "table" then
    error("workspace manager providers must be a list or false")
  end
  local names = {}
  for index, provider in ipairs(settings.providers) do
    if names[provider.name] then
      error("duplicate workspace manager provider: " .. tostring(provider.name))
    end
    names[provider.name] = true
    if type(provider.collect) ~= "function" then
      error(
        "workspace manager provider at index "
          .. tostring(index)
          .. " must define collect"
      )
    end
  end
  return true
end

return M
