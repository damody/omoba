local path = require("tools.lua.lib.path")
local host = require("tools.lua.lib.host")
local M = {}

function M.sha256(file)
  assert(path.is_file(file), "hash input not found: " .. file)
  local digest = host.call('sha256',{path=path.absolute(file)}).sha256
  assert(digest and #digest == 64, "invalid SHA-256 output for " .. file)
  return digest:lower()
end

-- The digests of many files, in the order given, by one helper process.
function M.sha256_many(files)
  if #files == 0 then return {} end
  local paths = {}
  for index, file in ipairs(files) do paths[index] = path.absolute(file) end
  local digests = host.call('sha256_many', {paths = paths}).sha256
  assert(#digests == #files, 'invalid SHA-256 output')
  return digests
end

return M
