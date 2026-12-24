-- 產生 dfx-lang 的第二份模組介面表：ALICE 語料用到、omoba 沒用到的引擎模組與動態輸入。
--
--   tools\lua\lua.exe scripts\omfre_dfx_modules.lua
--
-- 來源是 UE 傾印的 omoba_art/baseline/ue/module-interface/modules-all.json，名單是 omoba_art/baseline/alice/wanted-engine.tsv。
-- 只留輸入的名稱、型別、預設、顯示條件（型別檢查要用的）與粒子屬性的預設值，輸出 omfre/crates/dfx-lang/schema/modules-extra.json。
-- omoba 用到的那 25 個在 omfre/docs/spec/frozen/modules.json，不重複。
local source=debug.getinfo(1,'S').source:sub(2)
package.path=assert(source:match('^(.*)[/\\]'))..'/?.lua;'..package.path
local b=require('_bootstrap')
local path,json=b.lib('path'),b.lib('json')
local function file(name) return path.join(b.root,name) end

-- 傾印還沒有動態輸入的輸出型別時用的表；傾印有寫就以傾印為準。
local OUTPUT={
  float='Multiply_Float Add_Float ReturnNormalizedExecIndex Lerp_Float UniformRangedFloat NormalizedAngleToDegrees Divide_Float Round_Float '..
    'Subtract_Float Sine MakeFloatFromInt MakeFloatFromVector Cosine MakeCustomFloatFromBool VectorLength ClampFloat MakeFloatFromLinearColor '..
    'Multiply_FloatByInt UniformAOrBFloat MaskFloatBySpawnGroup SelectFloatFromArray Power MakeFloatFromVector2d DistanceBetweenPositions '..
    'OneMinusFloat AngleConversion Abs_Float ModuloFloat Max_Float RadiansToNormalizedAngle Frac_Float Min_Float RemapRange',
  int='RandomRangeInt MakeIntFromFloat UniformRangedInt Multiply_Int ReturnParticleIDAttributes ReturnExecIndex Add_Integer Divide_Int '..
    'MakeCustomIntFromBool ModuloInt Subtract_Integer',
  bool='SetBoolByFloatComparison RandomBool Boolean_AndOperation SetBoolByIntComparison InvertBool Boolean_NotOperation',
  Vector2='Vector2DFromCurve UniformRangedVector2D Multiply_Vector2D_ByFloat MakeVector2D RandomRangeVector2D Lerp_Vector2 Multiply_Vector2D '..
    'ScaleVector2DByCurve MaskVector2dBySpawnGroup Multiply_Vector2 Add_Vector2 MakeCustomVector2DFromBool',
  Vector='RandomRangeVector MakeVector MakeVectorFromLinearColorRGB Multiply_VectorByFloat UniformRangedVector Multiply_Vector VectorFromCurve '..
    'Add_Vector Lerp_Vector Subtract_Vector RandomVector ConvertPositionToVector MakeCustomVectorFromBool NormalizeVector Divide_Vector '..
    'Subtract_Position SelectVectorFromArray CrossProduct MaskVectorBySpawnGroup TransformVector RotateVectorByQuaternion SplitVector '..
    'ScaleFloatByCurve ReturnMeshOrientationAxis ReturnCameraVector ScaleVectorByCurve',
  Position='AddVectorToPosition ConvertVectorToPosition LerpPosition ReturnCameraPosition SimulationPosition SubtractVectorFromPosition TransformPosition',
  Color='ColorFromCurve RandomRangeLinearColor SelectLinearColorFromArray MakeLinearColor LerpLinearColors MultiplyLinearColor '..
    'UniformRangedLinearColor MakeLinearColorFromVectorAndFloat MaskLinearColorBySpawnGroup MakeCustomLinearColorFromBool '..
    'MakeLinearColorFromFloat SmoothLerpOverTime_Color HueShiftLinearColor',
  Vector4='MakeFloat4FromVectorAndFloat MakeVector4_FromLinearColor MakeVector4 Vector4FromCurve MakeVector4_FromFloat RandomRangeVector4 MakeCustomVector4FromBool',
  Quat='RandomQuaternion OrientMeshToVector MakeQuatFromAxisAngle MultiplyQuaternion LerpQuaternion',
}
local output={}
for kind,names in pairs(OUTPUT) do for name in names:gmatch('%S+') do output[name]=kind end end

local all=json.read(file('omoba_art/baseline/ue/module-interface/modules-all.json'))
local frozen={}
for _,m in ipairs(json.read(file('omfre/docs/spec/frozen/modules.json')).modules) do frozen[m.path]=true end
local by_path={}
for _,m in ipairs(all.modules) do
  -- 重新導向的舊名字和本尊同路徑，留本尊。
  if not by_path[m.path] or m.name==m.path:match('([^/]+)$') then by_path[m.path]=m end
end

-- 第一份傾印沒有的（向量場、停用的舊模組），從 ALICE 專案匯出的引擎介面表補。
local more=json.read(file('omoba_art/frozen/alice-source-5128ed6f/modules/modules-engine.json'))
for _,m in ipairs(more.modules) do
  if not by_path[m.path] and m.kind~='function' then
    for _,v in ipairs(m.versions) do
      for _,i in ipairs(v.inputs) do
        if i.default and i.default.kind=='dataInterface' then i.default={kind='expression'} end
        if i.default and i.default.kind=='enum' and not i.enum then i.default={kind='none'} end
      end
    end
    by_path[m.path]=m
  end
end
-- 外掛的音效模組匯不出來；只播聲音，不影響粒子。輸入照語料裡出現過的列。
local function input(name,type,static,enum)
  return {name=name,type=type,enum=enum,staticSwitch=static or false,default={kind='none'}}
end
for name,inputs in pairs{
  PlayPersistentFMODEvent={input('New FMOD Event Player','DI<AudioPlayer>'),input('Filter Audio Playback By Distance','bool',true)},
  PlayFMODEvent={input('Play Audio Mode','enum',false,'PlayAudioMode'),input('FMOD Event Player','DI<AudioPlayer>'),input('Play Audio Trigger','bool'),
    input('Audio Playback Enabled','bool')},
} do
  local at='/FMODStudioNiagara/'..name
  by_path[at]={path=at,kind='module',exposedVersion='1.0',versions={{version='1.0',inputs=inputs}}}
end

local wanted,missing={},{}
for line in path.read(file('omoba_art/baseline/alice/wanted-engine.tsv')):gmatch('[^\r\n]+') do
  local name=line:match('^[^\t]+\t([^\t@]+)')
  if name~='path' and not wanted[name] and not frozen[name] then
    local m=by_path[name]
    if not m then for p,candidate in pairs(by_path) do if p:sub(-#name-1)=='/'..name then m=candidate end end end
    if m and not frozen[m.path] then wanted[m.path]=m elseif not m then missing[#missing+1]=name end
  end
end

-- 名單漏掉、語料有寫的（多半在停用的列），以及從原始資產重出的語料才用到的。
for _,name in ipairs{'Modules/Spawn/Location/ConeLocation','Modules/Emitter/EmitterLifeCycle','Modules/Update/Camera/MaintainInCameraParticleScale',
  'Modules/Spawn/Velocity/StaticMeshVelocity','Modules/Update/Position/InheritSourceMovement','DynamicInputs/Math/Max_Int','DynamicInputs/Math/Min_Int',
  'DynamicInputs/Vectors/NegateVector','DynamicInputs/Rotation/MakeQuaternion','DynamicInputs/UniformRange/V2/RandomJitterVector'} do
  wanted['/Niagara/'..name]=assert(by_path['/Niagara/'..name],name)
end

local function default_of(row)
  local d=row.default
  local v=d and d.value
  if not d or d.kind=='none' or v=='None' or row.type=='Matrix' or d.kind=='enum' and type(v)=='table' then return {kind='none'} end
  if d.kind=='literal' or d.kind=='enum' or d.kind=='link' then return {kind=d.kind,value=v} end
  return {kind=d.kind}
end

local enums,modules={},{}
for _,m in pairs(wanted) do
  local dynamic=m.kind=='dynamicInput'
  local versions={}
  for _,v in ipairs(m.versions) do
    local inputs={}
    for _,i in ipairs(v.inputs) do
      if i.enum and i.enum~=json.null then enums[i.enum]=true end
      -- 「等於真」的條件傾印成空字串；讀的一端把空清單當成 1。
      local when=i.visibleWhen
      if when and when~=json.null then
        for _,w in ipairs(when) do
          local kept={}
          for _,x in ipairs(w.equals or {}) do if x~='' then kept[#kept+1]=x end end
          w.equals=kept
        end
      end
      inputs[#inputs+1]={name=i.name,type=i.type,enum=i.enum,staticSwitch=i.staticSwitch,default=default_of(i),visibleWhen=when}
    end
    local out
    if dynamic then
      out=v.output~=json.null and v.output or (m.path:match('Transforms/TransformPosition$') and 'Vector') or output[m.path:match('([^/]+)$')]
      assert(out,'不知道動態輸入的輸出型別：'..m.path)
    end
    versions[#versions+1]={version=v.version,output=out,inputs=#inputs>0 and inputs or json.null}
  end
  modules[#modules+1]={path=m.path,kind=m.kind,exposedVersion=m.exposedVersion,versions=versions}
end
table.sort(modules,function(x,y) return x.path<y.path end)

local lines={'{','"schema": 1,','"enums": ['}
local list={}
for _,e in ipairs(all.enums) do
  if enums[e.name] then
    local entries={}
    for _,x in ipairs(e.entries) do entries[#entries+1]={internal=x.internal,display=x.display,value=x.value} end
    list[#list+1]=json.encode({name=e.name,entries=entries})
  end
end
lines[#lines+1]=table.concat(list,',\n')
lines[#lines+1]='],\n"modules": ['
list={}
for _,m in ipairs(modules) do list[#list+1]=json.encode(m) end
lines[#lines+1]=table.concat(list,',\n')
-- 粒子屬性的預設值：同一個屬性以發射器裡第一個用到的模組為準。omoba 用到的那 25 個也要。
lines[#lines+1]='],\n"attributes": ['
list={}
for _,m in ipairs(more.modules) do
  if wanted[m.path] or frozen[m.path] then
    for _,v in ipairs(m.versions) do
      local values={}
      for _,x in ipairs(v.variables~=json.null and v.variables or {}) do
        if x.name:match('^Particles%.') and not x.name:match('%.Module%.') and x.default.kind=='literal' then
          values[#values+1]={name=x.name,default=x.default}
        end
      end
      if #values>0 then list[#list+1]=json.encode({path=m.path,version=v.version,variables=values}) end
    end
  end
end
table.sort(list)
lines[#lines+1]=table.concat(list,',\n')
lines[#lines+1]=']\n}\n'
local target=file('omfre/crates/dfx-lang/schema/modules-extra.json')
path.write(target,table.concat(lines,'\n'),true,true)
table.sort(missing)
print(('%d 個模組寫到 %s；介面傾印裡沒有的：%s'):format(#modules,target,table.concat(missing,'、')))
