-- 試玩驗收入口的預設地圖：信長圖；快速圖要明寫，而且會警告。不開任何程序。
local dir=debug.getinfo(1,'S').source:sub(2):match('^(.*)[/\\]')
package.path=dir..'/../?.lua;'..package.path
local M=require('omfre_accept_lobby')
local b=require('_bootstrap')
local path=b.lib('path')

local recipe,rest,extra,warning=M.take{'--package','x','--client-arg','-om-a','--demo'}
assert(recipe==nil and warning==nil,'沒寫就是玩家玩的信長圖')
assert(table.concat(rest,' ')=='--package x --demo' and table.concat(extra,' ')=='-om-a')
recipe,rest,extra,warning=M.take{'--recipe','nobu'}
assert(recipe==nil and warning==nil and #rest==0)
recipe,rest,extra,warning=M.take{'--recipe','quick'}
assert(path.is_file(path.join(b.root,recipe)) and warning==M.QUICK_WARNING)
warning=select(4,M.take{'--recipe','scripts\\lua_data\\moba_two_player_quick_summoners.lua'})
assert(warning==M.QUICK_WARNING,'直接給快速圖的檔名也要警告')
recipe,rest,extra,warning=M.take{'--recipe','a/moba_single_player.lua'}
assert(recipe=='a/moba_single_player.lua' and warning==nil)
assert(not pcall(M.take,{'--recipe'}))
print('omfre_accept_lobby_test ok')
