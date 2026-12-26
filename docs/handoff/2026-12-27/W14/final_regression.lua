-- Run from the clone root with tools/lua/lua.exe.
local root="target/codex-night-1226/"
local tests={
  {"雙塔進出與後續命令", "W18/trace18-corner155.lua"},
  {"待送指令與失效", "W14/idle_pending.lua"},
  {"逐塔掩護、送單與抽樣", "W14/line216.lua", "due"},
  {"W23 大廳分流、角色與 W10 魔力", "W14/mana_seat_test.lua", "w10"},
  {"教練魔力物品反例", "W14/coach_mana_item.lua"},
  {"段位與同操作條件", "W14/accept_step.lua"},
}
local failures=0
for _,test in ipairs(tests) do
  local label,path,mode=table.unpack(test)
  local savedArg,savedPrint=arg,print
  arg={[0]=root..path,[1]=mode}
  print=function()end
  local ok,err=xpcall(function() assert(loadfile(root..path))(mode) end,debug.traceback)
  arg,print=savedArg,savedPrint
  if ok then print("PASS",label)
  else failures=failures+1; print("FAIL",label,err) end
end
print(("%d/%d passed"):format(#tests-failures,#tests))
if failures~=0 then os.exit(1) end
