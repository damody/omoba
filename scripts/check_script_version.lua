-- script 版本號檢查（omfre 計畫第 9.1 節第一步）。握手改用內容版本比對時，雙方的 script 程式是否
-- 相同只靠 omoba-core 的 SCRIPT_BEHAVIOR_VERSION 宣告；改了行為卻沒加一，要到對局中不同步才會發現。
-- 本工具找出「版本號最後一次變動之後」還有哪些 script 原始碼變更（含未提交的），有就警告。
--
--   tools\lua\lua.exe scripts\check_script_version.lua [--strict] [--list]
--
--   --strict  有未反映的變更時 exit 1（預設只警告，exit 0）
--   --list    列出每一個檔案（預設最多 20 個）
--
-- 數值（scripts/lua_data）不在範圍內：握手另外比對內容目錄雜湊。omoba-core 的模擬程式在範圍內：
-- 它會連進每個 script DLL，檔案雜湊握手看得到它的變更，內容版本握手看不到。
local script=debug.getinfo(1,'S').source:sub(2)
package.path=assert(script:match('^(.*)[/\\]'))..'/?.lua;'..package.path
local M={}

M.VERSION_FILE='omoba-core/src/scripting/handshake.rs'
M.VERSION_PATTERN='SCRIPT_BEHAVIOR_VERSION: u32 = (%d+);'
M.SOURCES={'scripts/base_content','scripts/ability_kit','scripts/script-abi','scripts/heroes','scripts/items',
  'scripts/hero_dlls.lua','docs/character_pipeline/packages','docs/character_pipeline/items',
  'docs/character_pipeline/tools','omoba-core/src/runtime','omoba-core/src/scripting','omoba-core/src/ability_meta.rs',
  'omoba-sim/src','specs'}

-- 會改變 script 或模擬行為的檔案；測試、文件與動作／特效資料不算。
function M.is_behavior_source(file)
  if file=='specs' or file=='scripts/hero_dlls.lua' then return true end
  if file==M.VERSION_FILE or file:find('/tests/',1,true) or file:find('_tests?%.rs$') or file:find('_tests?%.lua$') then return false end
  local package_file=file:match('^docs/character_pipeline/packages/[^/]+/(.*)$')
  if package_file then return package_file=='v3.lua' end
  return file:find('%.rs$')~=nil or file:find('%.lua$')~=nil
end

function M.version_of(text) return text and tonumber(text:match(M.VERSION_PATTERN)) end

-- GIT(args...) 回傳 stdout，失敗回傳 nil。READ(relative) 回傳工作區檔案內容。
function M.inspect(git,read)
  local current=M.version_of(read(M.VERSION_FILE))
  if not current then return nil,'找不到 SCRIPT_BEHAVIOR_VERSION：'..M.VERSION_FILE end
  local committed=M.version_of(git('show','HEAD:'..M.VERSION_FILE))
  local report={version=current,files={}}
  -- 工作區的版本號和 HEAD 不同：這批未提交的變更已經加過號。
  if committed~=current then report.bumped_in_worktree=true;return report end
  local since=git('log','-1','--format=%H','-G','SCRIPT_BEHAVIOR_VERSION: u32 = ','--',M.VERSION_FILE)
  since=since and since:match('%x+')
  if not since then return nil,'git 歷史裡找不到版本號的提交' end
  report.since=since
  local seen={}
  local function collect(text)
    for file in (text or ''):gmatch('[^\r\n]+') do
      if not seen[file] and M.is_behavior_source(file) then seen[file]=true;report.files[#report.files+1]=file end
    end
  end
  local diff=git('diff','--name-only','--no-renames',since,'--',table.unpack(M.SOURCES))
  if not diff then return nil,'git diff 失敗' end
  collect(diff)
  collect(git('ls-files','--others','--exclude-standard','--',table.unpack(M.SOURCES)))
  table.sort(report.files)
  return report
end

-- 加了版本號的變更放回前必跑（協調者 2026-12-25）：預設略過的全英雄測試，約 17 分鐘。
M.REQUIRED='cargo test --manifest-path scripts/Cargo.toml -p base_content --lib -- --include-ignored a_refused_ability_of_any_hero_changes_no_replica'

function M.describe(report,limit)
  if report.bumped_in_worktree then
    return {('script 版本號 %d：工作區已更新'):format(report.version),
      '放回前必跑全英雄測試（約 17 分鐘；先設 RAYON_NUM_THREADS=2、OM_ECS_WORKER_THREADS=1）：','  '..M.REQUIRED}
  end
  if #report.files==0 then return {('script 版本號 %d：之後沒有 script 原始碼變更'):format(report.version)} end
  local lines={('警告：script 版本號 %d（%s）之後有 %d 個原始碼檔案變更。若行為有變，請把 %s 的 SCRIPT_BEHAVIOR_VERSION 加一：')
    :format(report.version,report.since:sub(1,8),#report.files,M.VERSION_FILE)}
  for index,file in ipairs(report.files) do
    if index>limit then lines[#lines+1]=('  …另外 %d 個（--list 列出全部）'):format(#report.files-limit);break end
    lines[#lines+1]='  '..file
  end
  return lines
end

function M.main(args)
  local strict,limit=false,20
  for _,value in ipairs(args) do
    if value=='--strict' then strict=true elseif value=='--list' then limit=math.huge else error('unknown argument: '..value,0) end
  end
  local b=require('_bootstrap');local process,path=b.lib('process'),b.lib('path')
  local function git(...)
    local result=process.run('git',{'-c','core.quotepath=false',...},{cwd=b.root,check=false})
    return result.exit_code==0 and result.stdout or nil
  end
  local report,problem=M.inspect(git,function(file)
    local full=path.join(b.root,file);return path.is_file(full) and path.read(full) or nil
  end)
  if not report then io.stderr:write(problem..'\n');return 2 end
  for _,line in ipairs(M.describe(report,limit)) do print(line) end
  return (strict and #report.files>0) and 1 or 0
end

if arg and arg[0] and arg[0]:find('check_script_version%.lua$') then os.exit(M.main(arg)) end
return M
