-- omoba.local.toml parsing and the engine rules built on it (platform.lua). Uses fixture tables only, so it
-- passes on any machine whether or not omoba.local.toml exists.
local script = debug.getinfo(1, 'S').source:sub(2)
local dir = assert(script:match('^(.*)[/\\]tests[/\\]local_config%.lua$'))
local P = dofile(dir .. '/lib/platform.lua')

local c = P.parse_local_config('# comment\nue_root = "E:/Omoba UE"\r\n\n[foreign_ue_roots]\n"E:/Other" = "someone"\n', 'fixture')
assert(c.ue_root == 'E:/Omoba UE' and c.foreign_ue_roots['E:/Other'] == 'someone', 'parse keys and sections')
assert(not pcall(P.parse_local_config, 'ue_root = bare', 'fixture'), 'unquoted values are rejected')

if not os.getenv('OMOBA_UE_ROOT') then
  P.set_local_config({})
  local ok, err = pcall(P.ue_root)
  assert(not ok and tostring(err):find('OMOBA_UE_ROOT', 1, true), 'no configuration raises instead of guessing')
  P.set_local_config({ ue_root = 'E:/Omoba UE', foreign_ue_roots = { ['E:/Other'] = 'someone' } })
  assert(P.ue_root() == 'E:/Omoba UE', 'the configured engine')
  assert(P.ue_root('E:/Explicit') == 'E:/Explicit', 'an explicit root wins')
  ok, err = pcall(P.ue_root, [[e:\other\]])
  assert(not ok and tostring(err):find('someone', 1, true), 'a foreign engine is rejected in any spelling')
  assert(P.assert_omoba_engine([[E:\Omoba UE\]]), 'the omoba engine in another spelling')
  assert(not pcall(P.assert_omoba_engine, 'E:/Explicit'), 'omfue builds only with the configured engine')
  P.set_local_config(nil)
end
print('local_config ok')
