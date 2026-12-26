local M = {}
M.is_windows = package.config:sub(1, 1) == "\\"
M.separator = M.is_windows and "\\" or "/"
local sep = M.separator

local function normalize(value)
  local prefix = ''
  if value:match('^%a:[/\\]') then
    prefix, value = value:sub(1, 2) .. sep, value:sub(4)
  elseif value:match('^[/\\][/\\]') then
    prefix, value = sep .. sep, value:sub(3)
  elseif value:match('^[/\\]') then
    prefix, value = sep, value:sub(2)
  end
  local parts = {}
  for part in value:gmatch('[^/\\]+') do
    if part == '..' then
      if #parts > 0 and parts[#parts] ~= '..' then table.remove(parts)
      elseif prefix == '' then parts[#parts + 1] = part end
    elseif part ~= '.' then parts[#parts + 1] = part end
  end
  local result = prefix .. table.concat(parts, sep)
  return result ~= '' and result or '.'
end

-- Locate the checked-in runtime from this module, before loading native lfs.
-- This also works when Lua or the caller's cwd belongs to another clone.
local source = debug.getinfo(1, 'S').source:sub(2)
local directory = assert(source:match('^(.*)[/\\]lib[/\\]platform%.lua$'),
  'platform.lua must be loaded from tools/lua/lib')
local inherited_cpath = package.cpath
local extension = M.is_windows and 'dll' or 'so'
package.cpath = directory .. sep .. '?.' .. extension .. ';' .. inherited_cpath
local ok, lfs = pcall(require, 'lfs')
assert(ok, 'LuaFileSystem is required beside tools/lua/lua.exe')
if not directory:match('^%a:[/\\]') and not directory:match('^[/\\]') then
  directory = lfs.currentdir() .. sep .. directory
end
M.lua_directory = normalize(directory)
M.repo_root = assert(M.lua_directory:match('^(.*)[/\\]tools[/\\]lua$'),
  'platform.lua must be loaded from tools/lua/lib')
-- A release package carries the scripts that start its matches (scripts/match_launch_files.lua): a small
-- root of its own, marked by this file. It has no .git, no sources and no build output.
M.LAUNCH_FILES = 'launch-files.json'
local function there(file) return lfs.attributes(file, 'mode') == 'file' end
M.packaged = there(M.repo_root .. sep .. M.LAUNCH_FILES)
-- Where match registrations, port blocks and player data live: the root itself, except for a packaged root,
-- which shares those of the checkout it lies in, so every match on the machine counts. A package on a computer
-- without a checkout uses a folder of the user's; the package itself is never written to. OMOBA_SHARED_ROOT names
-- another folder.
function M.shared_root(root)
  if not M.packaged or normalize(root):lower() ~= M.repo_root:lower() then return root end
  local given = os.getenv('OMOBA_SHARED_ROOT')
  if given and given ~= '' then return normalize(given) end
  local current = M.repo_root
  while true do
    current = current:match('^(.*)[/\\][^/\\]+$')
    if not current then
      local home = os.getenv(M.is_windows and 'LOCALAPPDATA' or 'HOME')
      return normalize(assert(home, 'no user folder for the match registrations; set OMOBA_SHARED_ROOT') .. sep .. 'omoba-play')
    end
    if there(current .. sep .. 'scripts' .. sep .. '_bootstrap.lua') and lfs.attributes(current .. sep .. '.git') then return current end
  end
end
M.lua_executable = M.lua_directory .. sep .. (M.is_windows and 'lua.exe' or 'lua')
package.cpath = M.lua_directory .. sep .. '?.' .. extension .. ';' .. inherited_cpath
-- Machine-specific paths (the Unreal engine, Blender, the history_nobu checkout) are never written in the
-- source: they come from an environment variable or from omoba.local.toml, an unversioned file at the repo
-- root (or any directory above it, so clones nested under the main checkout share it). Copy
-- omoba.local.example.toml to start one. Format: `key = "value"` lines and `[section]` tables of them.
M.LOCAL_CONFIG_NAME = 'omoba.local.toml'
local function parse_local_config(text, file)
  local config = {}
  local section = config
  for line in (text .. '\n'):gmatch('([^\r\n]*)\r?\n') do
    local body = line:gsub('^%s+', ''):gsub('%s+$', '')
    if body ~= '' and not body:match('^#') then
      local name = body:match('^%[%s*([%w_]+)%s*%]$')
      if name then
        config[name] = config[name] or {}
        section = config[name]
      else
        local key, value = body:match('^"([^"]+)"%s*=%s*"([^"]*)"%s*$')
        if not key then key, value = body:match('^([%w_]+)%s*=%s*"([^"]*)"%s*$') end
        assert(key, ('%s: cannot read line %q (use key = "value")'):format(file, line))
        section[key] = value
      end
    end
  end
  return config
end
M.parse_local_config = parse_local_config
local local_config_cache
-- The parsed omoba.local.toml nearest the repo root (searching upwards), or {} when there is none.
function M.local_config()
  if local_config_cache then return local_config_cache end
  local dir = M.repo_root
  while true do
    local file = (dir:match('[/\\]$') and dir or dir .. sep) .. M.LOCAL_CONFIG_NAME
    local handle = io.open(file, 'rb')
    if handle then
      local text = handle:read('a'); handle:close()
      local_config_cache = parse_local_config(text, file)
      local_config_cache.__file = file
      return local_config_cache
    end
    local parent = dir:match('^(.*)[/\\][^/\\]+$')
    if not parent or parent == '' then break end
    if parent:match('^%a:$') then parent = parent .. sep end
    if parent == dir then break end
    dir = parent
  end
  local_config_cache = {}
  return local_config_cache
end
-- Tests replace the configuration with a table (nil reloads the file).
function M.set_local_config(value) local_config_cache = value end
-- A machine path: the environment variable `env` if set, else `key` from omoba.local.toml, else nil.
function M.local_path(key, env)
  local value = env and os.getenv(env)
  if value and value ~= '' then return value, 'environment variable ' .. env end
  local config = M.local_config()
  value = config[key]
  if type(value) == 'string' and value ~= '' then return value, config.__file end
  return nil
end
-- Like local_path, but raises a message that says exactly where to set it.
function M.require_local_path(key, env, what)
  local value, origin = M.local_path(key, env)
  assert(value, ('%s is not configured: set %s, or add %s = "<path>" to %s at the repo root (see omoba.local.example.toml)')
    :format(what or key, env or key, key, M.LOCAL_CONFIG_NAME))
  return value, origin
end
local function engine_key(root)
  return (tostring(root):gsub('\\', '/'):gsub('/+$', ''):lower())
end
-- Engines on this machine that belong to other projects ([foreign_ue_roots] in omoba.local.toml: path = owner).
-- 2026-11-10 engine isolation: land_to_live once fell through to another project's engine and UBT stopped.
function M.foreign_ue_roots()
  local result = {}
  for root, owner in pairs(M.local_config().foreign_ue_roots or {}) do result[engine_key(root)] = owner end
  return result
end
-- The engine omoba builds and runs with: OMOBA_UE_ROOT, else ue_root in omoba.local.toml. Raises when neither
-- is set; there is no built-in default, so nothing silently picks up another project's engine.
function M.omoba_ue_root()
  return (M.require_local_path('ue_root', 'OMOBA_UE_ROOT', 'The omoba Unreal engine'))
end
-- An explicit --ue-root, else the configured omoba engine. Raises on an engine another project owns,
-- whichever way it was chosen.
function M.ue_root(given)
  local root = given or M.omoba_ue_root()
  local owner = M.foreign_ue_roots()[engine_key(root)]
  assert(not owner, ('Unreal engine %s belongs to %s; omoba uses only its configured engine (check --ue-root, OMOBA_UE_ROOT, %s)')
    :format(root, owner or '', M.LOCAL_CONFIG_NAME))
  return root
end
-- For the steps that build or run omfue itself (UBT of a shadow, land_to_live): exactly the configured engine.
function M.assert_omoba_engine(root)
  local omoba = M.omoba_ue_root()
  assert(engine_key(root) == engine_key(omoba),
    ('omfue builds only with %s, not %s'):format(omoba, tostring(root)))
  return root
end
-- Where rustup puts cargo, rustc and cbindgen. The desktop app's processes start without it on PATH
-- (land_to_live once failed with "cargo not found"), so the steps that run cargo prepend it.
function M.cargo_bin()
  local home = os.getenv('CARGO_HOME') or ((os.getenv('USERPROFILE') or os.getenv('HOME') or '') .. sep .. '.cargo')
  return normalize(home .. sep .. 'bin')
end
function M.path_with_cargo()
  local current = os.getenv('PATH') or ''
  local bin = M.cargo_bin()
  if current:lower():find(bin:lower(), 1, true) then return current end
  return bin .. (M.is_windows and ';' or ':') .. current
end

return M
