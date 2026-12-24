-- 記下 om-client 與 client runtime 怎麼結束的。
-- moba_role_launch 只看程序還在不在，用戶端當掉也會被當成正常結束；Windows 也不會替這樣啟動的程式留下當機紀錄。
--
-- 用法：把 `M.watch(process,time,output)` 回傳的 `process` 交給 launch，結束後呼叫 `finish()`。
-- 每個程式由一個等候程序握著，結束時寫 `<output>/process-<名稱>/exit.json`；`finish()` 彙整成 `<output>/client-exits.json`。
local source=debug.getinfo(1,'S').source:sub(2)
package.path=assert(source:match('^(.*)[/\\]'))..'/?.lua;'..package.path
local b=require('_bootstrap')
local path,json=b.lib('path'),b.lib('json')
local session=require('moba_session_process')
local M={}

local KNOWN={[0xC0000005]='存取違規',[0xC0000409]='強制中止（abort 或堆疊檢查失敗）',[0xC0000374]='堆積損毀',[0xC00000FD]='堆疊用盡',
  [0xC000013A]='主控台關閉',[0xC0000142]='DLL 初始化失敗',[101]='Rust panic',
  [86]='顯示卡中斷後沒有恢復'} -- om-game 的 lost.rs

-- 給人看的一句話。
function M.describe(code)
  local text=code>=0x80000000 and ('0x%08X'):format(code) or tostring(code)
  return KNOWN[code] and text..'（'..KNOWN[code]..'）' or text
end

-- `deps.session` 給測試替換。
function M.watch(process,time,output,deps)
  local spawner=deps and deps.session or session
  local entries={}
  local proxy=setmetatable({},{__index=process})
  function proxy.spawn_owned(exe,args,options)
    local label=options.stdout:match('([^/\\]+)%.stdout%.log$') or ('process-'..#entries+1)
    -- 後端由別的紀錄管；只看用戶端這兩個。
    if not (label:match('^unreal%-p') or label:match('^runtime%-p')) then return process.spawn_owned(exe,args,options) end
    local entry=spawner.spawn(label,{exe=exe,args=args,cwd=options.cwd,env=options.env,stdout=options.stdout,stderr=options.stderr},
      path.join(output,'process-'..label),process,time,function() end)
    entry.started=os.time()
    entries[#entries+1]=entry
    return entry.child.pid,entry.child
  end
  function proxy.stop_owned(record)
    for _,entry in ipairs(entries) do if entry.child.pid==record.pid and entry.child.creation_token==record.creation_token then entry.stopped=true end end
    return process.stop_owned(record)
  end
  -- 回傳自己結束而且代碼不是 0 的說明；沒有就是 nil。
  local function finish()
    local rows,bad={},{}
    for _,entry in ipairs(entries) do
      local row={label=entry.label,pid=entry.child.pid,executable=entry.child.executable,started=entry.started,stopped_by_launcher=entry.stopped==true}
      local ok,result=pcall(spawner.exit,entry,process)
      if ok then
        row.exit_code=result.exit_code
        row.exit_text=M.describe(result.exit_code)
        row.ended=path.attributes(entry.exit_file).modification
        if not entry.stopped and result.exit_code~=0 then
          bad[#bad+1]=('%s 在 %s 自己結束，代碼 %s'):format(entry.label,os.date('%H:%M:%S',row.ended),row.exit_text)
        end
      else row.error=tostring(result);bad[#bad+1]=entry.label..' 的結束代碼讀不到：'..tostring(result) end
      rows[#rows+1]=row
    end
    path.write(path.join(output,'client-exits.json'),json.encode({schema='omfre.client-exits.v1',processes=rows}),true)
    return #bad>0 and table.concat(bad,'；') or nil
  end
  return proxy,finish
end

-- 一局裡（含 split 的每位玩家）所有已寫下的紀錄，逐行文字。
function M.report(root)
  local lfs,lines=require('lfs'),{}
  local function read(folder,name)
    local file=path.join(folder,'client-exits.json')
    if not path.is_file(file) then return end
    for _,row in ipairs(json.read(file).processes) do
      lines[#lines+1]=('%s%s：%s，%s'):format(name,row.label,row.stopped_by_launcher and '由腳本收掉' or '自己結束',
        row.exit_text and ('代碼 '..row.exit_text..'，'..os.date('%H:%M:%S',row.ended)) or (row.error or '沒有代碼'))
    end
  end
  read(root,'')
  local names={}
  for name in lfs.dir(root) do if name:match('^p%d+$') then names[#names+1]=name end end
  table.sort(names)
  for _,name in ipairs(names) do read(path.join(root,name),name..' ') end
  return lines
end
return M
