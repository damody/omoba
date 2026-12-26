-- 每輪整合驗收用的試玩入口：和 omfre_play.lua 走完全相同的流程，只換兩件事，才能同時跑又打得完：
--   1. 用自己的資料夾（.run-local/omfre-accept-lobby），不和使用者或別人開著的試玩互擋，也不動使用者的評分。
--   2. 配到的對局可以用 --recipe 換配方。預設和玩家一樣是信長圖（一局約 40 分鐘）；
--      快速圖不是玩家玩的地圖（使用者 2026-12-26 決定不再用），要明寫 --recipe quick 才會開，並印警告。
--
--   tools\lua\lua.exe scripts\omfre_accept_lobby.lua --package 候選包 [--recipe nobu|quick|配方檔] [--client-arg -om-…] [omfre_play.lua 的其他參數]
--
-- 這支只負責開；按鍵、點擊、截圖與判斷由驗收的人或本機的視窗操作器做。
local source=debug.getinfo(1,'S').source:sub(2)
package.path=assert(source:match('^(.*)[/\\]'))..'/?.lua;'..package.path
local b=require('_bootstrap')
local path,process=b.lib('path'),b.lib('process')
-- 要同時開兩份時，用 OMFRE_ACCEPT_HOME 給第二份另一個資料夾名（只能是 omfre-accept 開頭）。
local home=os.getenv('OMFRE_ACCEPT_HOME') or 'omfre-accept-lobby'
assert(home:match('^omfre%-accept[%w%-]*$'),'OMFRE_ACCEPT_HOME 要用 omfre-accept 開頭：'..home)
local M={HOME=home,RECIPES={quick='scripts/lua_data/moba_single_player_quick.lua'},
  QUICK_WARNING='注意：這一局用快速圖，不是玩家玩的信長圖，結果不能當作信長圖的驗收。'}

-- 取出 --recipe 與 --client-arg；回傳配方檔（信長圖是 nil，用對局服務自己的預設）、其餘參數、要加給遊戲的參數與警告。
function M.take(args)
  local rest,recipe,extra={},'nobu',{}
  local i=1
  while i<=#args do
    if args[i]=='--recipe' then recipe=assert(args[i+1],'--recipe 缺少值');i=i+1
    elseif args[i]=='--client-arg' then extra[#extra+1]=assert(args[i+1],'--client-arg 缺少值');i=i+1
    else rest[#rest+1]=args[i] end
    i=i+1
  end
  if recipe=='nobu' then return nil,rest,extra end
  local file=M.RECIPES[recipe] or recipe
  return file,rest,extra,file:gsub('\\','/'):match('_quick[%w_]*%.lua$') and M.QUICK_WARNING or nil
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
  local recipe,rest,extra,warning=M.take(arg)
  if warning then io.stderr:write(warning..'\n') end
  if recipe then assert(path.is_file(path.absolute(recipe,b.root)),'找不到配方：'..recipe) end
  process.supervise_workflow(source,arg) -- 不管怎麼結束，開的程序都一起結束
  M.install(recipe)
  local play=require('omfre_play')
  local game_args=play.game_args
  function play.game_args(...)
    local args=game_args(...)
    return table.move(extra,1,#extra,#args+1,args)
  end
  local ok,why=xpcall(play.run,debug.traceback,play.options(rest))
  if not ok then io.stderr:write('\n'..tostring(why)..'\n');os.exit(1,true) end
  print('都收乾淨了。')
end
return M
