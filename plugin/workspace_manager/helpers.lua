local wezterm = require("wezterm") --[[@as Wezterm]]
local mux = wezterm.mux
local settings = require("workspace_manager.settings")

local M = {}

-- Platform constants
M.is_windows = wezterm.target_triple:find("windows") ~= nil
M.path_sep = M.is_windows and "\\" or "/"

---Lowercases ASCII letters without altering UTF-8 bytes.
---@param value string
---@return string
local function ascii_lower(value)
  local result = {}
  for i = 1, #value do
    local byte = value:byte(i)
    if byte >= 65 and byte <= 90 then
      result[i] = string.char(byte + 32)
    else
      result[i] = string.char(byte)
    end
  end
  return table.concat(result)
end

---Extend an array with new elements
---@param target table The target array to append the elements to
---@param source table The elements to append
---@return table The mutated target array
function M.extend(target, source)
  for _, value in ipairs(source) do
    target[#target + 1] = value
  end
  return target
end

---Merge a source table into a target table
---@param target table The table to merge the entries into
---@param source table The entries to merge
---@return table The mutated target table
function M.merge(target, source)
  for key, value in pairs(source) do
    target[key] = value
  end
  return target
end

-- ============================================================================
-- Path Helpers
-- ============================================================================

---Replaces Windows path separators without interpreting path contents as patterns.
---@param value string
---@return string
local function replace_backslashes(value)
  local result = {}
  for i = 1, #value do
    local byte = value:byte(i)
    result[i] = byte == 92 and "/" or string.char(byte)
  end
  return table.concat(result)
end

---Splits a slash-delimited path without using path contents as Lua patterns.
---@param value string
---@return string[]
local function slash_segments(value)
  local result = {}
  local start = 1
  for i = 1, #value + 1 do
    if i > #value or value:sub(i, i) == "/" then
      table.insert(result, value:sub(start, i - 1))
      start = i + 1
    end
  end
  return result
end

---Collapses dot segments without resolving symlinks or accessing the filesystem.
---@param segments string[]
---@param start_index integer
---@return string[]
local function collapse_segments(segments, start_index)
  local result = {}
  for i = start_index, #segments do
    local segment = segments[i]
    if segment == "" or segment == "." then
      -- Ignore repeated separators and current-directory components.
    elseif segment == ".." then
      if #result > 0 then table.remove(result) end
    else
      table.insert(result, segment)
    end
  end
  return result
end

---Expands a supported home-rooted path.
---@param path string
---@return string
local function expand_home_path(path)
  if path == "~" then return wezterm.home_dir end
  if path:sub(1, 2) == "~/" or path:sub(1, 2) == "~\\" then
    return wezterm.home_dir .. path:sub(2)
  end
  return path
end

---Expands a home-relative path for filesystem operations.
---@param path string
---@return string
function M.expand_home_path(path) return expand_home_path(path) end

---Shortens a path under the home directory for display and path matching.
---@param path string
---@return string
function M.shorten_home_path(path)
  if not path then return path end
  local expanded = expand_home_path(path)
  return string.gsub(expanded, "^" .. wezterm.home_dir, "~")
end

---Lowercases every segment using ASCII-only case folding.
---@param segments string[]
local function lowercase_segments(segments)
  for i, segment in ipairs(segments) do
    segments[i] = ascii_lower(segment)
  end
end

---Canonicalizes a Windows UNC path.
---@param path string Slash-delimited path beginning with `//`.
---@return string?
local function canonicalize_unc_path(path)
  local segments = slash_segments(path:sub(3))
  if
    not segments[1]
    or segments[1] == ""
    or not segments[2]
    or segments[2] == ""
  then
    return nil
  end
  if
    segments[1] == "."
    or segments[1] == ".."
    or segments[2] == "."
    or segments[2] == ".."
  then
    return nil
  end

  local tail = collapse_segments(segments, 3)
  lowercase_segments(tail)
  local root = "//"
    .. ascii_lower(segments[1])
    .. "/"
    .. ascii_lower(segments[2])
  if #tail == 0 then return root end
  return root .. "/" .. table.concat(tail, "/")
end

---Canonicalizes a Windows drive-rooted path.
---@param path string Slash-delimited path.
---@return string?
local function canonicalize_drive_path(path)
  local drive = path:sub(1, 1)
  if
    not drive:match("^[a-zA-Z]$")
    or path:sub(2, 2) ~= ":"
    or path:sub(3, 3) ~= "/"
  then
    return nil
  end

  local tail = collapse_segments(slash_segments(path:sub(4)), 1)
  lowercase_segments(tail)
  local root = ascii_lower(drive) .. ":/"
  if #tail == 0 then return root end
  return root .. table.concat(tail, "/")
end

---Canonicalizes an absolute Windows path.
---@param path string
---@return string?
local function canonicalize_windows_path(path)
  path = replace_backslashes(path)
  if path:sub(1, 2) == "//" then return canonicalize_unc_path(path) end
  if
    path:sub(1, 1) == "/"
    and path:sub(3, 3) == ":"
    and path:sub(4, 4) == "/"
  then
    path = path:sub(2)
  end
  return canonicalize_drive_path(path)
end

---Canonicalizes an absolute POSIX path.
---@param path string
---@return string?
local function canonicalize_posix_path(path)
  if path:sub(1, 1) ~= "/" then return nil end
  local tail = collapse_segments(slash_segments(path:sub(2)), 1)
  if #tail == 0 then return "/" end
  return "/" .. table.concat(tail, "/")
end

---Shows a toast when plugin notifications are enabled.
---@param window Window
---@param title string
---@param message string
---@param timeout? integer
function M.notify(window, title, message, timeout)
  if not settings.notifications_enabled then return end
  pcall(
    function() window:toast_notification(title, message, nil, timeout or 2000) end
  )
end

---Returns the configured or detected WezTerm executable path.
---@return string?
function M.get_wezterm_path()
  if settings.wezterm_path then
    return settings.wezterm_path -- User override
  end

  local exe_dir = wezterm.executable_dir
  if not exe_dir then return nil end

  local exe_name = M.is_windows and "wezterm.exe" or "wezterm"
  return exe_dir .. "/" .. exe_name
end

---Returns a canonical absolute path key suitable for path comparisons.
---This is lexical normalization only: it does not expand environment variables,
---resolve symlinks, access the filesystem, or accept bare relative paths.
---@param path unknown
---@return string?
function M.canonicalize_workspace_path(path)
  if type(path) ~= "string" or path == "" then return nil end
  path = expand_home_path(path)
  if M.is_windows then return canonicalize_windows_path(path) end
  return canonicalize_posix_path(path)
end

---Derives a workspace name from a filesystem path.
---@param path string
---@return string
function M.derive_workspace_name(path)
  local shortened = M.shorten_home_path(path)
  if not settings.use_basename_for_workspace_names then return shortened end

  local basename = string.match(shortened, "([^/\\]+)[/\\]*$")
  if not basename or basename == "" then return shortened end

  for _, ws in ipairs(mux.get_workspace_names()) do
    if ws == basename and M.shorten_home_path(ws) ~= shortened then
      return shortened
    end
  end

  return basename
end

-- ============================================================================
-- Platform Filesystem Helpers
-- ============================================================================

---Returns whether a directory exists.
---@param path string
---@return boolean
function M.directory_exists(path)
  if M.is_windows then
    local success = wezterm.run_child_process({
      "cmd",
      "/c",
      'if exist "' .. path .. '\\" (exit 0) else (exit 1)',
    })
    return success
  else
    local success = wezterm.run_child_process({ "test", "-d", path })
    return success
  end
end

---Creates a directory and returns the child-process result.
---@param path string
---@return boolean success
---@return string stdout
---@return string stderr
function M.create_directory(path)
  if M.is_windows then
    return wezterm.run_child_process({ "cmd", "/c", "mkdir", path })
  else
    return wezterm.run_child_process({ "mkdir", "-p", path })
  end
end

return M
