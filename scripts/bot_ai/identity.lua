-- 評測前核對執行檔：開跑的內容與腳本模組必須是正式版那一份，差異要逐檔申報（計畫 docs/plans/2026-12-24-bot-ai）。
--
-- 2026-12-26 的教訓：副本漏同步 docs/character_pipeline，編出上一版的英雄技能；內容身分只看 lua_data，看不出來。
-- 所以不靠人列資料夾，直接用 cargo 寫的建置紀錄（<模組>.d）：每個模組實際讀過的檔，逐一和正式版比。
--   一、模組名單等於 hero_dlls.lua 加 base_content 與 items，全部和評測程式帶同一個內容身分。
--   二、沒有任何來源比執行檔新；run_artifacts.stale_sources 不看以資料夾登記的來源，技能文件正是，所以這裡展開來看。
--   三、來源和正式版內容相同；不同、多出、缺少的檔都要在 --changed 名單裡，名單裡沒有真的不同的也不行。
local source=debug.getinfo(1,'S').source:sub(2)
local here=assert(source:match('^(.*)[/\\]'))
package.path=here..'/../?.lua;'..package.path
local b=require('_bootstrap')
local path,hash,lfs=b.lib('path'),b.lib('hash'),require('lfs')
local artifacts=require('run_artifacts')
local M={}

local function slashed(file) return (file:gsub('\\','/')) end
local function text(file) return (path.read(file,true):gsub('\r\n','\n')) end
local function same(a,b_)
  local x,y=lfs.attributes(a),lfs.attributes(b_)
  return x and y and text(a)==text(b_)
end
-- 產物與快取不是來源。
local SKIP={target=true,log=true,['.git']=true}
local function walk(root,rel,out)
  local mode=lfs.attributes(root..'/'..rel,'mode')
  if mode=='file' then out[rel]=true
  elseif mode=='directory' then
    for name in lfs.dir(root..'/'..rel) do
      if name~='.' and name~='..' and not SKIP[name] then walk(root,rel..'/'..name,out) end
    end
  end
end

function M.marker(file)
  return path.read(file,true):match('OM_CONTENT_CATALOG_DATA_HASH=(%x+)')
end

-- 一個執行檔的建置紀錄列出的來源，相對於 ROOT；不在 ROOT 底下的（工具鏈、產生檔、套件快取）略過。
function M.listed(root,dep_info)
  local prefix,out=slashed(root):lower()..'/',{}
  for _,entry in ipairs(artifacts.dep_info_sources(path.read(dep_info,true))) do
    local full=slashed(entry)
    if full:lower():sub(1,#prefix)==prefix then
      local rel=full:sub(#prefix+1)
      if not rel:find('^target/') and not rel:find('/target/') then out[#out+1]=rel end
    end
  end
  return out
end

-- 列的可能是資料夾（英雄技能文件就是），展開到檔；每個來源只看一次磁碟。
local function expander(root)
  local known={}
  return function(rel)
    if not known[rel] then
      local files={};walk(root,rel,files)
      local newest,name=0,nil
      for file in pairs(files) do
        local at=lfs.attributes(root..'/'..file,'modification')
        if at>newest then newest,name=at,file end
      end
      known[rel]={files=files,newest=newest,name=name}
    end
    return known[rel]
  end
end

function M.differences(root,official,names)
  local out={}
  if slashed(root):lower()==slashed(official):lower() then return out end
  for _,rel in ipairs(names) do if not same(root..'/'..rel,official..'/'..rel) then out[#out+1]=rel end end
  return out
end

-- 申報名單與實際差異必須一致；回傳錯誤清單。
function M.undeclared(found,changed)
  local declared,errors={},{}
  for _,rel in ipairs(changed) do declared[rel]=true end
  for _,rel in ipairs(found) do
    if not declared[rel] then errors[#errors+1]='和正式版不同，沒有申報：'..rel end
    declared[rel]=nil
  end
  local rest={} for rel in pairs(declared) do rest[#rest+1]=rel end
  table.sort(rest)
  for _,rel in ipairs(rest) do errors[#errors+1]='申報了，但和正式版相同或沒有編進去：'..rel end
  return errors
end

function M.modules(root)
  local names={'base_content','items'}
  for _,row in ipairs(dofile(root..'/scripts/hero_dlls.lua')) do names[#names+1]=row.package end
  return names
end

-- 通過就回傳要寫進每份報告的身分；不通過就 error，不開跑。
function M.check(o)
  local root,official,bin=slashed(o.root),slashed(o.official),slashed(o.bin)
  local errors,expected={}, {}
  local names=M.modules(root)
  for _,name in ipairs(names) do expected[name..'.dll']=true end
  for file in lfs.dir(bin) do
    if file:find('%.dll$') and not expected[file] then errors[#errors+1]='多出模組：'..file end
  end
  local exe=bin..'/bot_ai_eval.exe'
  local content=assert(M.marker(exe),'評測程式沒有內容身分：'..exe)
  local binaries,all,mine_of,main_of={exe},{},expander(root),expander(official)
  for _,name in ipairs(names) do binaries[#binaries+1]=bin..'/'..name..'.dll' end
  for _,file in ipairs(binaries) do
    local info=file:gsub('%.[^./]+$','')..'.d'
    if not path.is_file(file) then errors[#errors+1]='缺少模組：'..file
    elseif not path.is_file(info) then errors[#errors+1]='缺少建置紀錄：'..info
    else
      artifacts.require_intact(file,path.read(info,true))
      local built,newest=lfs.attributes(file,'modification'),nil
      for _,rel in ipairs(M.listed(root,info)) do
        local seen=mine_of(rel)
        for one in pairs(seen.files) do all[one]=true end
        for one in pairs(main_of(rel).files) do all[one]=true end
        if not next(seen.files) then errors[#errors+1]='來源不見了，要重編：'..file..' ← '..rel
        elseif seen.newest>built and (not newest or seen.newest>newest.newest) then newest=seen end
      end
      if newest then errors[#errors+1]='來源比執行檔新，要重編：'..file..' ← '..newest.name end
      local mine=M.marker(file)
      if mine~=content then errors[#errors+1]=('內容身分不同：%s 是 %s，評測程式是 %s'):format(file,tostring(mine),content) end
    end
  end
  local sources={} for rel in pairs(all) do sources[#sources+1]=rel end
  table.sort(sources)
  if #sources==0 then errors[#errors+1]='建置紀錄裡沒有這份原始碼的檔，--root 是不是給錯了：'..root end
  local found=M.differences(root,official,sources)
  for _,line in ipairs(M.undeclared(found,o.changed or {})) do errors[#errors+1]=line end
  if #errors>0 then
    local shown=table.concat(errors,'\n  ',1,math.min(#errors,20))
    error(('評測不開跑：執行檔不是正式版那一份（%d 項）\n  %s'):format(#errors,shown),0)
  end
  local digests,modules=hash.sha256_many(binaries),{}
  for index,file in ipairs(binaries) do modules[file:match('([^/]+)$')]=digests[index] end
  return {content=content,behavior=tonumber(text(root..'/omoba-core/src/scripting/handshake.rs'):match('SCRIPT_BEHAVIOR_VERSION: u32 = (%d+)')),
    official=o.commit,sources=#sources,changed=found,modules=modules}
end

return M
