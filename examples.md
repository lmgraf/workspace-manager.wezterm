# Suggestion provider recipes

A collection of provider examples for the workspace switcher. Each recipe is
self-contained and can be used as-is or combined with other providers.

See the [Suggestion Providers](README.md#suggestion-providers) section of the
README for the full provider and choice reference.

---

## Directories from a folder + capped zoxide

Scan a project directory for subdirectories, then append the top ten entries
from zoxide history.

```lua
local zoxide = require("workspace_manager.providers.zoxide")

workspace_manager.providers = {
  {
    name = "code-directories",
    collect = function()
      local entries = {}
      local ok, paths = pcall(wezterm.read_dir, wezterm.home_dir .. "/Code")
      if ok and paths then
        for _, path in ipairs(paths) do
          if pcall(wezterm.read_dir, path) then table.insert(entries, path) end
        end
      end
      return entries
    end,
  },
  zoxide.new("zoxide", { limit = 10 }),
}
```

---

## Multiple project directories

Scan several root directories and combine them into a single provider.

```lua
workspace_manager.providers = {
  {
    name = "project-directories",
    collect = function()
      local entries = {}
      local roots = {
        wezterm.home_dir .. "/Code",
        wezterm.home_dir .. "/Work",
      }

      for _, root in ipairs(roots) do
        local ok, paths = pcall(wezterm.read_dir, root)
        if ok and paths then
          for _, path in ipairs(paths) do
            if pcall(wezterm.read_dir, path) then
              table.insert(entries, path)
            end
          end
        end
      end
      return entries
    end,
  },
}
```

---

## Static project list + zoxide

Pin a fixed set of projects, then fill in with zoxide history.

```lua
local zoxide = require("workspace_manager.providers.zoxide")

workspace_manager.providers = {
  {
    name = "pinned-projects",
    collect = function()
      return {
        "~/Code/my-app",
        "~/Code/infra",
        "~/Notes",
      }
    end,
  },
  zoxide.new("zoxide"),
}
```

---

## Live workspaces only

Only show workspaces currently running in memory—not ones from a previous
session waiting to be restored.

```lua
workspace_manager.providers = false

workspace_manager.filter_choices = function(choice)
  return choice.kind ~= "saved"
end
```

---

## All workspaces, no suggestions

Show live and saved workspaces, but hide every provider suggestion.

```lua
workspace_manager.providers = false
```

---

## Zoxide only, capped

Replace the default zoxide provider with a shorter list.

```lua
local zoxide = require("workspace_manager.providers.zoxide")

workspace_manager.providers = {
  zoxide.new("zoxide", { limit = 25 }),
}
```
