local M = {}

local function expand_home_path(path) return (path:gsub("^~", "/home/test")) end

local function shorten_home_path(path) return (path:gsub("^/home/test", "~")) end

function M.new(switcher)
  return {
    expand_home_path = expand_home_path,
    shorten_home_path = shorten_home_path,
    derive_workspace_name = shorten_home_path,
    directory_exists = function() return switcher.directory_exists end,
    create_directory = function(path)
      switcher:record("directory.create", path)
      return switcher.create_directory_ok, "", "create failed"
    end,
    get_wezterm_path = function() return "wezterm" end,
    notify = function(_, _, message) switcher:record("notify", message) end,
  }
end

return M
