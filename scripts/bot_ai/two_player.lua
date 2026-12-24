-- 兩位玩家加八個新機器人，其他和 lua_data/moba_two_player.lua 相同。
local dir=assert(debug.getinfo(1,'S').source:sub(2):match('^(.*)[/\\]'))
return dofile(dir..'/recipe.lua').plan('moba_two_player.lua')
