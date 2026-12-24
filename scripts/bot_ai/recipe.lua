-- 把現成的對局配方改成新機器人（行為樹）。配方只差 bot_ai 這一欄；不寫就是原本的機器人。
--
--   local v2=...; return v2('moba_single_player.lua'[, {欄位=值}])
--
-- 欄位全部寫明：選角後會拿後端送回的配方和原配方逐字比對，後端補上的預設值會被當成改了規則。
local source=debug.getinfo(1,'S').source:sub(2)
local dir=assert(source:match('^(.*)[/\\]'))
local M={}
M.DEFAULTS={version='v2',apm=130,reaction_ms=260}
function M.plan(name,changes)
  local plan=assert(loadfile(dir..'/../lua_data/'..name))()
  plan.bot_ai={}
  for key,value in pairs(M.DEFAULTS) do plan.bot_ai[key]=value end
  for key,value in pairs(changes or {}) do
    assert(M.DEFAULTS[key]~=nil,'bot_ai 沒有這個欄位：'..tostring(key))
    plan.bot_ai[key]=value
  end
  return plan
end
return M
