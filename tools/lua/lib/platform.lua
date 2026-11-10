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
M.lua_executable = M.lua_directory .. sep .. (M.is_windows and 'lua.exe' or 'lua')
package.cpath = M.lua_directory .. sep .. '?.' .. extension .. ';' .. inherited_cpath
-- The Unreal engine omoba builds against (2026-11-10 engine isolation): D:/UE5.8 belongs to ALICE_Mobile
-- and D:/UE5.8_VFX to the VFX service; neither may build or run omfue. land_to_live once fell through to
-- D:/UE5.8 here and UBT stopped on the engine mismatch.
M.OMOBA_UE_ROOT = 'D:/UE5.8_Omoba'
M.FOREIGN_UE_ROOTS = { ['d:/ue5.8'] = 'ALICE_Mobile', ['d:/ue5.8_vfx'] = 'the VFX service' }
local function engine_key(root)
  return (tostring(root):gsub('\\', '/'):gsub('/+$', ''):lower())
end
-- An explicit --ue-root, else UE_5_8_ROOT, UE_ROOT or UE_5_7_ROOT, else D:/UE5.8_Omoba. Raises on an
-- engine another project owns, whichever way it was chosen.
function M.ue_root(given)
  local root = given or os.getenv('UE_5_8_ROOT') or os.getenv('UE_ROOT') or os.getenv('UE_5_7_ROOT') or M.OMOBA_UE_ROOT
  local owner = M.FOREIGN_UE_ROOTS[engine_key(root)]
  assert(not owner, ('Unreal engine %s belongs to %s; omoba uses only %s (check --ue-root, UE_5_8_ROOT, UE_ROOT)')
    :format(root, owner or '', M.OMOBA_UE_ROOT))
  return root
end
-- For the steps that build or run omfue itself (UBT of a shadow, land_to_live): exactly D:/UE5.8_Omoba.
function M.assert_omoba_engine(root)
  assert(engine_key(root) == engine_key(M.OMOBA_UE_ROOT),
    ('omfue builds only with %s, not %s'):format(M.OMOBA_UE_ROOT, tostring(root)))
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
