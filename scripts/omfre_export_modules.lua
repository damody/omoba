-- 把 OmFreExport -Mode=modules 的原始傾印（target/export-raw/modules/*.json）整理成
-- omfre/docs/spec/frozen/modules.json。格式見 omfre/docs/spec/ue-dump-requirements.md 第 1 節
-- 與 omfre/docs/spec/modules/README.md。不需要編輯器。
-- 輸入的說明文字是 Epic 的原文，只留在本機的原始傾印：description 一律寫成空字串。
--
-- 用法：tools\lua\lua.exe scripts\omfre_export_modules.lua [原始傾印目錄] [輸出檔] [all]
-- all：引擎全部模組的查閱用清單。沒見過的型別照 UE 原名寫成 UE<…>，動態輸入以路徑判斷、output 不明時是 null。
local source=debug.getinfo(1,'S').source:sub(2)
package.path=assert(source:match('^(.*)[/\\]'))..'/?.lua;'..package.path
local c=require('omfre_export_common')
local json=c.bootstrap.lib('json')

-- UE 型別名 → DreamFX 型別名
local TYPES={NiagaraFloat='float',NiagaraInt32='int',NiagaraBool='bool',Vector2f='Vector2',Vector3f='Vector',Vector4f='Vector4',
  LinearColor='Color',NiagaraPosition='Position',Quat4f='Quat',NiagaraID='NiagaraID',NiagaraMatrix='Matrix',
  MeshTriCoordinate='MeshTriCoordinate',NiagaraRandInfo='NiagaraRandInfo',NiagaraSpawnInfo='NiagaraSpawnInfo'}
local DYNAMIC={RandomRangeFloat='float',FloatFromCurve='float',Vector2DFromFloat='Vector2',VectorFromFloat='Vector'}

local function type_name(row)
  if row.enum then return 'enum' end
  local di=row.type:match('^NiagaraDataInterface(.+)$')
  if di then return 'DI<'..di..'>' end
  return TYPES[row.type] or assert(arg[3]=='all','未知型別 '..row.type) and 'UE<'..row.type..'>'
end

local function default_of(row)
  local v=row.default
  if row.default_binding then return {kind='link',value=row.default_binding} end
  if v==json.null or v==nil then return {kind='none'} end
  if type(v)=='table' and v.expression then
    if v.expression:match('^%a%w*%.[%w%.]+$') then return {kind='link',value=v.expression} end
    return {kind='expression',value=v.expression}
  end
  -- 模組圖裡同一個輸入在不同分支有不同預設：全部列出，實際用哪個看靜態開關選到的分支。
  if type(v)=='table' and v.differs_by_use then return {kind='differsByUse',value=v.differs_by_use} end
  if row.enum then return {kind='enum',value=v} end
  if row.type:match('^NiagaraDataInterface') then return {kind='none'} end
  return {kind='literal',value=v}
end

local function condition(value)
  if not value then return json.null end
  return {{input=(value.input:gsub('^Module%.','')),equals=value.values}}
end

local function input(row)
  return {name=(row.name:gsub('^Module%.','')),type=type_name(row),enum=row.enum or json.null,staticSwitch=row.static_switch,
    default=default_of(row),visibleWhen=condition(row.visible_condition),editWhen=condition(row.edit_condition),
    description=''}
end

-- 一層一層縮排、鍵依字母排序，讓差異看得懂；模組輸入每筆一行。
local function encode(value,indent,depth)
  if type(value)~='table' or value==json.null or depth==0 then return json.encode(value) end
  local inner=indent..'  '
  if #value>0 or next(value)==nil then
    if #value==0 then return '[]' end
    local rows={}
    for i,v in ipairs(value) do rows[i]=inner..encode(v,inner,depth-1) end
    return '[\n'..table.concat(rows,',\n')..'\n'..indent..']'
  end
  local keys,rows={},{}
  for k in pairs(value) do keys[#keys+1]=k end
  table.sort(keys)
  for i,k in ipairs(keys) do rows[i]=inner..json.encode(k)..': '..encode(value[k],inner,depth-1) end
  return '{\n'..table.concat(rows,',\n')..'\n'..indent..'}'
end

local dir=arg[1] or c.path('omfre/target/export-raw/modules')
local out=arg[2] or c.path('omfre/docs/spec/frozen/modules.json')
local names={}
for file in require('lfs').dir(dir) do names[#names+1]=file:match('^(.+)%.json$') end
table.sort(names)
local enum_paths={}
local modules,enums,counts={},{},{modules=0,versions=0,inputs=0,visible=0}
for _,name in ipairs(names) do
  local raw=json.decode(c.read(dir..'/'..name..'.json'))
  local m={name=raw.name,path=raw.source,kind=(DYNAMIC[name] or raw.source:find('^/Niagara/DynamicInputs/')) and 'dynamicInput' or 'module',exposedVersion=raw.exposed_version,versions={}}
  -- 引擎改名後留下的轉址檔：內容和 path 那一個相同，alias 是舊路徑。
  if raw.requested and raw.requested~=raw.source then m.alias=raw.requested end
  for _,v in ipairs(raw.versions) do
    -- 動態輸入只有一個輸出；型別來自圖的輸出節點（舊的原始傾印沒有這一欄，用手寫的四個）。
    local given=m.kind=='dynamicInput' and v.outputs and v.outputs[1]
    assert(not (given and v.outputs[2]),name..' 有兩個輸出')
    local row={version=v.version,output=given and type_name(given) or DYNAMIC[name] or json.null,stacks=v.usages,inputs={},variables={}}
    for i,r in ipairs(v.inputs) do
      row.inputs[i]=input(r);counts.inputs=counts.inputs+1
      if r.visible_condition then counts.visible=counts.visible+1 end
    end
    for i,r in ipairs(v.variables) do row.variables[i]={name=r.name,type=type_name(r)} end
    m.versions[#m.versions+1]=row;counts.versions=counts.versions+1
  end
  for enum,entries in pairs(raw.enums) do enums[enum]=entries end
  for _,v in ipairs(raw.versions) do for _,i in ipairs(v.inputs) do if i.enum then enum_paths[i.enum]=i.enum_path end end end
  modules[#modules+1]=m;counts.modules=counts.modules+1
end
assert(counts.modules>0,'原始傾印資料夾沒有模組：'..dir..'；不覆寫 '..out)
local enum_rows={}
for name,entries in pairs(enums) do enum_rows[#enum_rows+1]={name=name,path=enum_paths[name] or json.null,entries=entries} end
table.sort(enum_rows,function(a,b) return a.name<b.name end)
local changed=c.write(out,encode({schema=1,modules=modules,enums=enum_rows},'',6)..'\n')
print(('%d 個模組、%d 個版本、%d 個輸入（%d 個有顯示條件）、%d 個列舉 → %s%s'):format(
  counts.modules,counts.versions,counts.inputs,counts.visible,#enum_rows,out,changed and '' or '（內容沒變）'))
