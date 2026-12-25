-- 每輪整合驗收用的試玩入口：和 omfre_play.lua 走完全相同的流程，只換兩件事，才能同時跑又打得完：
--   1. 用自己的資料夾（.run-local/omfre-accept-lobby），不和使用者或別人開著的試玩互擋，也不動使用者的評分。
--   2. 配到的對局用 --recipe 指定的配方；預設是快速圖，十分鐘內會分出勝負。--recipe nobu 就是和玩家一樣的信長圖。
--
--   tools\lua\lua.exe scripts\omfre_accept_lobby.lua --package 候選包 [--recipe quick|nobu|配方檔] [omfre_play.lua 的其他參數]
--
-- 這支只負責開；按鍵、點擊、截圖與判斷由驗收的人或本機的視窗操作器做。
local source=debug.getinfo(1,'S').source:sub(2)
package.path=assert(source:match('^(.*)[/\\]'))..'/?.lua;'..package.path
local b=require('_bootstrap')
local path,process=b.lib('path'),b.lib('process')
local M={HOME='omfre-accept-lobby',RECIPES={quick='scripts/lua_data/moba_single_player_quick.lua'}}

-- 取出 --recipe；回傳配方檔（信長圖是 nil，用對局服務自己的預設）與其餘參數。
function M.take(args)
  local rest,recipe={},'quick'
  local i=1
  while i<=#args do
    if args[i]=='--recipe' then recipe=assert(args[i+1],'--recipe 缺少值');i=i+1 else rest[#rest+1]=args[i] end
    i=i+1
  end
  if recipe=='nobu' then return nil,rest end
  return M.RECIPES[recipe] or recipe,rest
end

function M.install(recipe)
  local join,spawn=path.join,process.spawn_owned
  function path.join(...)
    local parts=table.pack(...)
    for i=2,parts.n do if parts[i]=='omfre-play' and parts[i-1]=='.run-local' then parts[i]=M.HOME end end
    return join(table.unpack(parts,1,parts.n))
  end
  function process.spawn_owned(exe,args,...)
    if recipe and tostring(exe):match('omoba%-match%-agent%.exe$') then
      args=table.move(args,1,#args,1,{})
      args[#args+1],args[#args+2]='--recipe',recipe
    end
    return spawn(exe,args,...)
  end
end

if arg and arg[0] and arg[0]:match('omfre_accept_lobby%.lua$') then
  local recipe,rest=M.take(arg)
  if recipe then assert(path.is_file(path.absolute(recipe,b.root)),'找不到配方：'..recipe) end
  process.supervise_workflow(source,arg) -- 不管怎麼結束，開的程序都一起結束
  M.install(recipe)
  local play=require('omfre_play')
  local ok,why=xpcall(play.run,debug.traceback,play.options(rest))
  if not ok then io.stderr:write('\n'..tostring(why)..'\n');os.exit(1,true) end
  print('都收乾淨了。')
end
return M
