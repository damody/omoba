-- 一位玩家加九個新機器人，其他和 lua_data/moba_single_player.lua 相同。
local dir=assert(debug.getinfo(1,'S').source:sub(2):match('^(.*)[/\\]'))
return dofile(dir..'/recipe.lua').plan('moba_single_player.lua')
