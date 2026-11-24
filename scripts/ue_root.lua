-- Prints the omoba Unreal engine root for batch files and other non-Lua callers:
--   tools\lua\lua.exe scripts\ue_root.lua [--ue-root DIR]
-- Same rule as every Lua tool (platform.ue_root): --ue-root, else OMOBA_UE_ROOT, else ue_root in
-- omoba.local.toml. Exits 2 with a message on stderr when nothing is configured or the engine belongs to
-- another project; it never guesses.
local script = debug.getinfo(1, 'S').source:sub(2)
local dir = assert(script:match('^(.*)[/\\]'))
package.path = dir .. '/?.lua;' .. package.path
local platform = require('_bootstrap').lib('platform')
local given
if arg[1] == '--ue-root' then given = assert(arg[2], '--ue-root requires a path')
elseif arg[1] then error('unknown argument ' .. arg[1]) end
local ok, root = pcall(platform.ue_root, given)
if not ok then
  io.stderr:write(tostring(root):gsub('^.-%.lua:%d+: ', ''), '\n')
  os.exit(2)
end
io.write((root:gsub('/', '\\')), '\n')
