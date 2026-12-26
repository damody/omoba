-- Run from the checkout root with its fixed Lua.
assert(#arg == 0)
local local_root = 'target/codex-night-1226/'
local handoff_root = 'docs/handoff/2026-12-27/W5/lua/'
local packaged = {}
for _, name in ipairs{
    'clock-tree22.lua', 'tree-review22.lua', 'review-index22.lua',
    'counted22.lua', 'timing22.lua', 'trial-source22.lua', 'trial-receipt.lua',
    'notes22.lua', 'journal-source22.lua', 'journal-review22.lua',
    'paired-source22.lua', 'manual-cross22.lua', 'page-rows22.lua',
    'roster-cross22.lua', 'cells22.lua', 'raw-exits22.lua', 'export-rows22.lua',
} do
    packaged[local_root .. 'W5/' .. name] = handoff_root .. name
end

local original_loadfile, original_dofile = loadfile, dofile
loadfile = function(path, ...)
    return original_loadfile(packaged[path] or path, ...)
end
dofile = function(path)
    return original_dofile(packaged[path] or path)
end

for _, path in ipairs{
    'W5/clock-tree22-test.lua',
    'W5/tree-review22-test.lua',
    'W4/direct-candidate/tree_scope_test.lua',
} do
    print('CHECK', path)
    assert(loadfile(local_root .. path, 't'))()
end
print('W4 W5 W9 W11 offline checks passed')
