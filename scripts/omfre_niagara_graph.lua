-- 把 OmFreGraph 傾印的 Niagara 圖轉成一段 HLSL 文字。格式說明見 omfre/docs/spec/export-niagara-graph.md。
--
-- 做法和引擎的翻譯器一樣：從輸出節點往回走，照參數圖的順序執行「讀」和「寫」，呼叫的子腳本就地展開。
-- 讀會被本腳本改寫的屬性時先存成區域變數，所以先讀後寫的順序不變。
--
--   local graph=require('omfre_niagara_graph')
--   local out=graph.convert(load, path, version)   -- load(path) 回傳解好的 JSON
--   out.text       HLSL；動態輸入以 return 結尾
--   out.single     動態輸入是不是單一運算式
--   out.needs      本體用到、語言子集以外的東西（資料介面函式、結構、GPU 專用）
--   out.names      帶空格或特殊字元、寫法改過的名稱：{寫進本體的名稱=原名}
local M={}

local TYPES={NiagaraFloat='float',NiagaraInt32='int',NiagaraBool='bool',NiagaraHalf='float',Vector2f='float2',Vector3f='float3',Vector4f='float4',LinearColor='float4',
  NiagaraPosition='float3',Quat4f='float4',NiagaraMatrix='float4x4',NiagaraID='NiagaraID',NiagaraParameterMap='map',NiagaraNumeric='numeric',['']='none'}
local DFX={NiagaraFloat='float',NiagaraInt32='int',NiagaraBool='bool',Vector2f='Vector2',Vector3f='Vector',Vector4f='Vector4',LinearColor='Color',NiagaraPosition='Position',
  Quat4f='Quat',NiagaraID='NiagaraID',NiagaraMatrix='Matrix'}
local WIDTH={bool=1,int=1,float=1,float2=2,float3=3,float4=4}
local PART={X='x',Y='y',Z='z',W='w',R='x',G='y',B='z',A='w',x='x',y='y',z='z',w='w'}
local FIELDS={NiagaraID={'Index','AcquireTag'},NiagaraSpawnInfo={'Count','InterpStartDt','IntervalDt','SpawnGroup'},NiagaraRandInfo={'Seed1','Seed2','Seed3'}}

-- 引擎每個運算的 HLSL 片段（NiagaraEditorCommon.cpp）。out：n 是跟著最寬的輸入，其他是固定型別。
local TWO='6.28318530717958647693'
local OPS={
  Add={'{0} + {1}',more=' + '},Subtract={'{0} - {1}',more=' - '},Mul={'{0} * {1}',more=' * '},Div={'{0} / {1}'},Madd={'{0} * {1} + {2}'},Lerp={'lerp({0}, {1}, {2})'},
  RcpFast={'1.0 / {0}'},Rcp={'1.0 / {0}'},RSqrt={'rsqrt({0})'},Sqrt={'sqrt({0})'},OneMinus={'1 - {0}'},Negate={'-{0}'},Abs={'abs({0})'},Exp={'exp({0})'},Exp2={'exp2({0})'},
  Log={'log({0})'},Log2={'log2({0})'},Sine={'sin({0} * ('..TWO..' / {1}))'},Cosine={'cos({0} * ('..TWO..' / {1}))'},Tangent={'tan({0} * ('..TWO..' / {1}))'},
  ['Sine(Radians)']={'sin({0})'},['Cosine(Radians)']={'cos({0})'},['Tangent(Radians)']={'tan({0})'},
  ['Sine(Degrees)']={'sin(0.01745329251994329577 * {0})'},['Cosine(Degrees)']={'cos(0.01745329251994329577 * {0})'},['Tangent(Degrees)']={'tan(0.01745329251994329577 * {0})'},
  ArcSine={'asin(clamp({0}, -1.0, 1.0)) * ({1} / '..TWO..')'},ArcCosine={'acos(clamp({0}, -1.0, 1.0)) * ({1} / '..TWO..')'},ArcTangent={'atan({0}) * ({1} / '..TWO..')'},
  ArcTangent2={'atan2({0}, {1}) * ({2} / '..TWO..')'},
  ['ArcSine(Radians)']={'asin(clamp({0}, -1.0, 1.0))'},['ArcCosine(Radians)']={'acos(clamp({0}, -1.0, 1.0))'},['ArcTangent(Radians)']={'atan({0})'},['ArcTangent2(Radians)']={'atan2({0}, {1})'},
  ['ArcSine(Degrees)']={'57.29577951308232087680 * asin(clamp({0}, -1.0, 1.0))'},['ArcCosine(Degrees)']={'57.29577951308232087680 * acos(clamp({0}, -1.0, 1.0))'},
  ['ArcTangent(Degrees)']={'57.29577951308232087680 * atan({0})'},['ArcTangent2(Degrees)']={'atan2({0}, {1}) * 57.29577951308232087680'},
  PI={'3.14159265358979323846',out='float'},TWO_PI={TWO,out='float'},DegreesToRadians={'0.01745329251994329577 * {0}',out='float'},RadiansToDegrees={'57.29577951308232087680 * {0}',out='float'},
  Ceil={'ceil({0})'},Floor={'floor({0})'},Round={'round({0})'},FMod={'fmod({0}, {1})'},FModFast={'fmod({0}, {1})'},Frac={'frac({0})'},Trunc={'trunc({0})'},Clamp={'clamp({0}, {1}, {2})'},
  Min={'min({0}, {1})',call='min'},Max={'max({0}, {1})',call='max'},Pow={'pow(max(0.0, {0}), {1})'},Sign={'sign({0})'},Step={'step(0.0, {0})'},
  Dot={'dot({0}, {1})',out='float'},Normalize={'normalize({0})'},Length={'length({0})',out='float'},DistancePos={'length({0} - {1})',out='float'},
  Rand={'rand({0})',random=true},['Rand Integer']={'rand_int({0})',random=true},['Rand Float']={'rand_float({0})',random=true},
  SeededRand={'rand({0}, {1}, {2}, {3})',random=true,first=true},['SeededRand Integer']={'rand_int({0}, {1}, {2}, {3})',random=true,first=true},['SeededRand Float']={'rand_float({0}, {1}, {2}, {3})',random=true,first=true},
  ['Hash Integer']={'hash({0}, {1})',out='int',call='hash',need='hash'},['Hash Float']={'hash_float({0}, {1})',out='float',call='hash_float',need='hash_float'},
  CmpLT={'{0} < {1}',out='bool',all=true},CmpLE={'{0} <= {1}',out='bool',all=true},CmpGT={'{0} > {1}',out='bool',all=true},CmpGE={'{0} >= {1}',out='bool',all=true},
  CmpEQ={'{0} == {1}',out='bool',all=true},CmpNEQ={'{0} != {1}',out='bool',any=true},EnumEq={'{0} == {1}',out='bool'},EnumNEq={'{0} != {1}',out='bool'},
  SelectStaticInt={'{0} ? {1} : {2}',out='int'},
  BitAnd={'{0} & {1}',out='int',more=' & '},BitOr={'{0} | {1}',out='int',more=' | '},BitXOr={'{0} ^ {1}',out='int',more=' ^ '},BitNot={'~{0}',out='int'},BitLShift={'{0} << {1}',out='int'},BitRShift={'{0} >> {1}',out='int'},
  LogicAnd={'{0} && {1}',out='bool',more=' && '},LogicOr={'{0} || {1}',out='bool',more=' || '},LogicNot={'!{0}',out='bool'},LogicEq={'{0} == {1}',out='bool'},LogicNEq={'{0} != {1}',out='bool'},
  Transpose={'transpose({0})',out='float4x4'},Row0={'{0}[0]',out='float4'},Row1={'{0}[1]',out='float4'},Row2={'{0}[2]',out='float4'},Row3={'{0}[3]',out='float4'},
  MatrixMultiply={'mul({0}, {1})',out='float4x4'},MatrixVectorMultiply={'mul({1}, {0})',out='float4'},
  TransformPosition={'mul(float4({1}, 1.0), {0}).xyz',out='float3'},TransformVector={'mul(float4({1}, 0.0), {0}).xyz',out='float3'},
  Cross={'cross({0}, {1})',out='float3'},ExecIndex={'ExecIndex()',out='int',need='ExecIndex'},SpawnInterpolation={'GetSpawnInterpolation()',out='float',need='GetSpawnInterpolation'},
}

local function hlsl_type(ty) return TYPES[ty] or (ty:match('^NiagaraDataInterface') and 'di') or (FIELDS[ty] or ty=='MeshTriCoordinate') and ty or 'int' end
M.hlsl_type,M.dfx_types=hlsl_type,DFX

-- 「((鍵, 值),…)」與「(名="值",…)」：引擎的屬性文字。
local function map_text(text) local out={};for k,v in (text or ''):gmatch('%(([%x]+), ([%x]+)%)') do out[k]=v end;return out end
local function field(text,name) local v=text and (text:match('[%(,]'..name..'="([^"]*)"') or text:match('[%(,]'..name..'=([^,%)]*)'));return v and (v:gsub("\\'","'")) end

local function atom(text) return text:match('^[%w_%.]+$') or text:match('^[%w_%.]+%b()$') or text:match('^%b()$') end
local function wrap(text) return atom(text) and text or '('..text..')' end

-- 輸入可以叫 float 或 t1；和關鍵字、自己產生的區域變數撞名時後面加底線。
local RESERVED={};for word in ('float float2 float3 float4 float4x4 int int2 int3 int4 uint bool half double void if else for while do switch return const out in inout true false struct matrix vector sampler texture'):gmatch('%S+') do RESERVED[word]=true end
function M.identifier(name)
  local id=name:gsub('[^%w_%.]','_'):gsub('^(%d)','_%1')
  return (RESERVED[id] or id:match('^[tvs]%d')) and id..'_' or id
end

local function number(v) if math.type(v)=='integer' then return v..'.0' end return (('%.9g'):format(v):gsub('^(-?%d+)$','%1.0')) end
-- 接腳上寫死的值。
local function literal(pin,json,enums)
  local ty,v=hlsl_type(pin.type),pin.value
  if v==json.null then v=nil end
  if ty=='bool' then return tostring(v==true or v==nil and (pin.text or ''):lower()=='true') end
  if ty=='int' then
    if type(v)=='string' then
      for _,e in ipairs(enums[pin.type] or {}) do if e[2]==v then return tostring(e[1]) end end
      error('列舉 '..pin.type..' 沒有 '..v)
    end
    return ('%d'):format(v or 0)
  end
  if ty=='float' then return number(v or 0) end
  if WIDTH[ty] then
    local parts={}
    for i=1,WIDTH[ty] do parts[i]=number(type(v)=='table' and v[i] or (ty=='float4' and i==4 and pin.type=='Quat4f' and 1 or 0)) end
    return ty..'('..table.concat(parts,', ')..')'
  end
  if ty=='numeric' then
    local text=(pin.text or '0'):gsub('%s','')
    if text:find(',') then
      local parts={};for n in text:gmatch('[^,]+') do parts[#parts+1]=number(tonumber(n:match('[-%d%.eE+]+$')) or 0) end
      return 'float'..#parts..'('..table.concat(parts,', ')..')'
    end
    return text:lower()=='true' and 'true' or text:lower()=='false' and 'false' or number(tonumber(text) or 0)
  end
  return nil
end

-- 引擎的名稱不分大小寫：同一個輸入在開關或參數接腳上可以寫成別的大小寫。都改成介面表的寫法。
local function one_spelling(data)
  if data.one_spelling then return end
  data.one_spelling=true
  local names={}
  for _,v in ipairs(data.variables) do names[v.name:lower()]=names[v.name:lower()] or v.name end
  for _,n in ipairs(data.nodes) do
    local switch=n.class=='NiagaraNodeStaticSwitch' and n.properties.InputParameterName
    if switch then n.properties.InputParameterName=names[switch:lower()] or switch end
    if n.class:match('ParameterMap') then for _,p in ipairs(n.pins) do
      local space,name=p.name:match('^(Module%.)(.+)$')
      if name then p.name=space..(names[name:lower()] or names[p.name:lower()] and names[p.name:lower()]:match('^Module%.(.+)$') or name) end
    end end
  end
end

local converter
function converter(load,path,version,json,want,statements)
  local function run(single)
    local lines,indent,needs,names,counter={},'',{},{},0
    local declared,undo={},{}
    local written={}
    local depth=0
    local function need(what) needs[what]=true end
    local function emit(text) if single then error({fallback=text}) end lines[#lines+1]=indent..text end
    local function fresh(stem) counter=counter+1;return (stem or 't')..counter end
    local function ident(name)
      local id=M.identifier(name)
      if id~=name then names[id]=name end
      return id
    end
    local function keep(value,stem)
      if value.ty=='map' or value.ty=='di' or value.fixed or value.t:match('^t%d+$') or value.t:match('^%-?[%d%.]+$') or value.t=='true' or value.t=='false' then return value end
      if value.ty=='numeric' then value.ty='float' end
      local name=fresh(stem)
      emit(('%s %s = %s;'):format(value.ty,name,value.t))
      return {t=name,ty=value.ty}
    end
    local compile_in,compile_out

    local function open(path_,version_,inputs,label)
      local file=load(path_)
      local data
      for _,v in ipairs(file.versions) do if v.version==(version_ or file.exposed) then data=v end end
      assert(data,path_..' 沒有版本 '..tostring(version_))
      one_spelling(data)
      local enums={}
      for _,e in ipairs(file.enums) do enums[e.name]=e.entries end
      local scope={nodes=data.nodes,enums=enums,memo={},inputs=inputs,locals={},label=label,usage=file.usage,stacks=data.stacks,path=path_}
      for _,n in ipairs(data.nodes) do
        if n.class=='NiagaraNodeParameterMapSet' then for _,p in ipairs(n.pins) do if p['in'] and p.category~='Misc' then written[p.name]=true end end end
      end
      return scope
    end

    local function remember(scope,node,values)
      scope.memo[node]=values
      if depth>0 then undo[#undo+1]={scope,node} end
      return values
    end

    -- 輸入接腳：有連線就編譯來源，否則是寫死的值。
    local compile_raw
    compile_in=function(scope,pin)
      local v,ty=compile_raw(scope,pin),hlsl_type(pin.type)
      -- 純量接到別種純量：引擎會自動轉，這裡寫明。
      if WIDTH[ty]==1 and WIDTH[v.ty]==1 and v.ty~=ty then
        if ty=='int' and v.ty=='float' then return {t='int('..v.t..')',ty=ty,random=v.random} end
        if ty=='bool' then return {t=wrap(v.t)..' != 0',ty=ty,random=v.random} end
      end
      return v
    end
    compile_raw=function(scope,pin)
      if pin.links then return compile_out(scope,pin.links[1][1]+1,pin.links[1][2]+1) end
      local ty=hlsl_type(pin.type)
      if ty=='map' then return {t='',ty='map'} end
      local text=literal(pin,json,scope.enums)
      if text then
        if ty=='numeric' then ty=text:match('^(float%d)%(') or (text=='true' or text=='false') and 'bool' or 'float' end
        return {t=text,ty=ty,literal=true}
      end
      if ty=='NiagaraID' then return {t='NiagaraID(-1, -1)',ty=ty} end
      if ty=='di' then return {t='/* 沒有連線的資料介面 */',ty='di'} end
      need('結構 '..pin.type)
      return {t=pin.type..'()',ty=ty}
    end

    local function default_pin(node,pin)
      local id=map_text(node.properties.PinOutputToPinDefaultPersistentId)[pin.persistent]
      for _,p in ipairs(node.pins) do if id and p.persistent==id then return p end end
    end

    -- 開關與選擇：每個選項的值，和該選項對應哪一組接腳。
    local function option_value(scope,pin,var,kind,index)
      local label=pin.name:sub(#var+5)
      if kind=='Bool' then return label:lower()=='true' and 'true' or 'false' end
      if kind=='Integer' then return label:match('%-?%d+') or tostring(index) end
      local entries=scope.enums[kind]
      for _,e in ipairs(entries or {}) do if e[3]==label or e[2]==label then return tostring(e[1]) end end
      assert(entries and entries[index+1],('列舉 %s 沒有「%s」'):format(kind,label))
      return tostring(entries[index+1][1])
    end
    local function options(scope,node,output,kind)
      local out={}
      for _,p in ipairs(node.pins) do
        if p['in'] and p.name:sub(1,#output.name+4)==output.name..' if ' then out[#out+1]={pin=p,value=option_value(scope,p,output.name,kind,#out)} end
      end
      assert(#out>0,'選擇節點沒有選項：'..node.title)
      return out
    end
    local function choose(selector,kind,list)
      -- 條件是常數，或每個選項都一樣，就不必選。
      local same=true
      for _,o in ipairs(list) do
        if o.value==selector then return o.t end
        same=same and o.t==list[1].t
      end
      if same then return list[1].t end
      local text=list[#list].t
      for i=#list-1,1,-1 do
        local test=kind=='Bool' and (list[i].value=='true' and wrap(selector) or '!'..wrap(selector)) or wrap(selector)..' == '..list[i].value
        text=('(%s ? %s : %s)'):format(test,wrap(list[i].t),i==#list-1 and wrap(text) or text)
      end
      return text
    end

    -- 沿參數圖往上游，不管開關怎麼選都一定會經過的節點；離這個接腳近的在前。
    -- 隔著另一個開關的，只有它的每個選項都經過才算：否則提到外面就變成無條件執行。
    local SWITCH={NiagaraNodeIf=true,NiagaraNodeSelect=true,NiagaraNodeStaticSwitch=true,NiagaraNodeUsageSelector=true}
    local function must_pass(scope,pin)
      -- has 用節點編號查、list 依順序；兩者都是整數，不能放在同一張表。
      if pin.type~='NiagaraParameterMap' or not pin.links then return {has={},list={}} end
      local index=pin.links[1][1]+1
      scope.must=scope.must or {}
      local known=scope.must[index]
      if known then return known end
      local node=scope.nodes[index]
      local out,ups={has={[index]=true},list={index}},{}
      for _,p in ipairs(node.pins) do if p['in'] and p.type=='NiagaraParameterMap' then ups[#ups+1]=must_pass(scope,p) end end
      for n,up in ipairs(ups) do
        if not SWITCH[node.class] or n==1 then
          for _,at in ipairs(up.list) do
            local every=true
            if SWITCH[node.class] then for _,other in ipairs(ups) do every=every and other.has[at] end end
            if every and not out.has[at] then out.has[at]=true;out.list[#out.list+1]=at end
          end
        end
      end
      scope.must[index]=out
      return out
    end
    local function branch(scope,selector,kind,list)
      if single then error({fallback='branch'}) end
      -- 每個分支都必經的上游先執行一次，不在各分支裡重做。
      local common=must_pass(scope,list[1].pin).list
      for n=#common,1,-1 do
        local index,shared=common[n],true
        for i=2,#list do shared=shared and must_pass(scope,list[i].pin).has[index] end
        if shared and not scope.memo[index] then
          for i,p in ipairs(scope.nodes[index].pins) do if not p['in'] and p.type=='NiagaraParameterMap' then compile_out(scope,index,i) break end end
        end
      end
      for i,o in ipairs(list) do
        local test=kind=='Bool' and (o.value=='true' and selector or '!'..wrap(selector)) or wrap(selector)..' == '..o.value
        emit((i==1 and 'if (' or 'else if (')..test..')');emit('{')
        local mark,old=#undo,indent
        indent=indent..'    ';depth=depth+1
        compile_in(scope,o.pin)
        depth=depth-1;indent=old
        -- 分支裡算出的區域變數出了大括號就不存在。
        while #undo>mark do local u=table.remove(undo);u[1].memo[u[2]]=nil end
        emit('}')
      end
      return {t='',ty='map'}
    end

    local function full_name(scope,name)
      if scope.label then
        local space,rest=name:match('^(%w+)%.Module%.(.+)$')
        if space and space~='Local' then return space..'.'..scope.label..'.'..rest end
      end
      return name
    end

    local function local_variable(scope,name,ty)
      local v=scope.locals[name]
      if not v then v={t=fresh('v')..'_'..M.identifier(name:match('([^%.]+)$')),ty=ty};scope.locals[name]=v end
      return v
    end

    local NODE={}
    function NODE.NiagaraNodeReroute(scope,node)
      for _,p in ipairs(node.pins) do if p['in'] then local v=compile_in(scope,p);return function() return v end end end
    end
    function NODE.NiagaraNodeInput(scope,node)
      local pin,name=node.pins[1],field(node.properties.Input,'Name')
      local ty=hlsl_type(pin.type)
      if ty=='map' then return function() return {t='',ty='map'} end end
      if node.interface then local v={t='/* 預設的資料介面 */',ty='di',interface=node.interface};return function() return v end end
      if node.properties.Usage~='Parameter' then need('內建常數 '..name);return function() return {t=ident(name),ty=ty} end end
      local v=scope.inputs(name,pin)
      -- 子函式可以直接寫引擎參數的名字，呼叫的人不必給。
      if not v then assert(name:find('^%w+%.'),'沒有輸入 '..name);declared[name]=pin.type;v={t=ident(name),ty=ty} end
      return function() return v end
    end
    function NODE.NiagaraNodeParameterMapGet(scope,node)
      for _,p in ipairs(node.pins) do if p['in'] and p.type=='NiagaraParameterMap' then compile_in(scope,p) end end
      local out={}
      for i,p in ipairs(node.pins) do
        if not p['in'] and p.links then
          local ty,name=hlsl_type(p.type),p.name
          local space=name:match('^([^%.]+)%.')
          local v
          if scope.locals[name] then
            v={t=scope.locals[name].t,ty=ty}
            if scope.locals[name].many then v=keep(v) end
          elseif space=='Module' then
            v=scope.inputs(name:sub(8),p,function() local d=default_pin(node,p);return d and compile_in(scope,d) end)
          elseif space=='Local' then
            local d=default_pin(node,p)
            v=d and compile_in(scope,d) or {t=literal(p,json,scope.enums),ty=ty}
          else
            local full=full_name(scope,name)
            v={t=ident(full),ty=ty,link=full}
            declared[full]=p.type
            if written[name] and not want then v=keep(v) end
          end
          v.ty=v.ty=='numeric' and ty~='numeric' and ty or v.ty
          out[i]=v
        end
      end
      return function(i) return assert(out[i],'沒有連出的讀取') end
    end
    function NODE.NiagaraNodeParameterMapSet(scope,node)
      local values={}
      for i,p in ipairs(node.pins) do
        if p['in'] and p.category~='Misc' then values[#values+1]={p,compile_in(scope,p)} end
      end
      for _,row in ipairs(values) do
        local p,v=row[1],row[2]
        if p.type~='NiagaraParameterMap' then
          local ty,space=hlsl_type(p.type),p.name:match('^([^%.]+)%.')
          if space=='Local' or space=='Module' then
            -- 資料介面只是換個名字。
            if ty=='di' then scope.locals[p.name]={t=v.t,ty=ty};goto continue end
            local before=scope.locals[p.name]
            local var=local_variable(scope,p.name,ty)
            if depth>0 and not before then
              -- 沒有寫入的那些分支讀到的是原值：模組自己的輸入，或宣告的預設值；都沒有才是 0。
              local first
              if space=='Module' then
                local ok,x=pcall(scope.inputs,p.name:sub(8),p,function() error('沒有預設') end)
                if ok and x and x.t:find('^[%w_%.%-]+$') and x.t~=var.t then first=x.t end
              end
              for _,other in ipairs(first and {} or scope.nodes) do
                if other.class=='NiagaraNodeParameterMapGet' then
                  for _,q in ipairs(other.pins) do
                    local d=not q['in'] and q.name==p.name and default_pin(other,q)
                    if d and not d.links and not first then first=literal(d,json,scope.enums) end
                  end
                end
              end
              if not first then need('分支裡才設定的 '..p.name..'（其他分支當成 0）') end
              table.insert(lines,1,('%s %s = %s;'):format(ty,var.t,first or literal({type=p.type},json,scope.enums) or ty..'()'));var.many=true;before=var
            end
            if before then var.many=true;emit(('%s = %s;'):format(var.t,v.t)) else
              -- 之後還會再寫的話，讀的人要先存起來；先掃一次有沒有第二個寫入點。
              local n=0
              for _,other in ipairs(scope.nodes) do if other.class=='NiagaraNodeParameterMapSet' then for _,q in ipairs(other.pins) do if q['in'] and q.name==p.name then n=n+1 end end end end
              var.many=n>1
              emit(('%s %s = %s;'):format(ty,var.t,v.t))
            end
          else
            local full=full_name(scope,p.name)
            declared[full]=p.type
            emit(('%s = %s;'):format(ident(full),v.t))
          end
        end
        ::continue::
      end
      return function() return {t='',ty='map'} end
    end
    function NODE.NiagaraNodeOp(scope,node)
      local full=node.properties.OpName
      local op=assert(OPS[full:match('::(.+)$')],'不認得的運算 '..full)
      if op.need then need(op.need) end
      local args,widest={},'none'
      local rank={none=0,bool=1,int=2,float=3,float2=4,float3=5,float4=6,float4x4=7}
      for _,p in ipairs(node.pins) do
        if p['in'] and p.category~='Misc' then
          local v=compile_in(scope,p)
          args[#args+1]=v
          if (rank[v.ty] or 0)>(rank[widest] or 0) and (not op.first or #args==1) and not (v.literal and p.type=='NiagaraNumeric' and v.ty=='float') then widest=v.ty end
        end
      end
      if widest=='none' then widest='float' end
      local pattern=op[1]
      local text
      if op.call and #args>2 then
        text=args[1].t
        for i=2,#args do text=('%s(%s, %s)'):format(op.call,text,args[i].t) end
      elseif op.more and #args>2 then
        local parts={};for i,a in ipairs(args) do parts[i]=wrap(a.t) end
        text=table.concat(parts,op.more)
      else
        text=pattern:gsub('{(%d)}',function(n)
          local a=assert(args[tonumber(n)+1],full..' 少了輸入').t
          -- 在函式的引數裡不必再包一層括號。
          return (pattern:find('^%w+%({'..n..'}[,%)]') or pattern:find(', {'..n..'}[,%)]')) and a or wrap(a)
        end)
      end
      if text:find('^clamp%(') and #args==3 and args[2].t=='0.0' and args[3].t=='1.0' then text='saturate('..args[1].t..')' end
      -- 靜態選定之後剩下的常數條件直接算掉。
      local a,c=args[1] and args[1].t,args[2] and args[2].t
      local function flag(x) return x=='true' or x=='false' end
      if full=='Boolean::LogicNot' and flag(a) then text=tostring(a=='false')
      elseif op.out=='bool' and #args==2 then
        if op.more==' && ' then text=(a=='false' or c=='false') and 'false' or a=='true' and c or c=='true' and a or text
        elseif op.more==' || ' then text=(a=='true' or c=='true') and 'true' or a=='false' and c or c=='false' and a or text
        elseif a:match('^%-?%d+$') and c:match('^%-?%d+$') or flag(a) and flag(c) then
          if pattern=='{0} == {1}' then text=tostring(a==c) elseif pattern=='{0} != {1}' then text=tostring(a~=c) end
        end
      end
      local out=op.out or widest
      if (op.all or op.any) and (WIDTH[widest] or 1)>1 then text=(op.all and 'all(' or 'any(')..text..')' end
      if op.random then need((text:match('^[%w_]+'))..'()') end
      for _,p in ipairs(node.pins) do if not p['in'] and p.category~='Misc' then local ty=hlsl_type(p.type);if ty~='numeric' then out=ty end end end
      local v={t=text,ty=out,random=op.random}
      return function() return v end
    end
    function NODE.NiagaraNodeIf(scope,node)
      local test,out=nil,{}
      for _,p in ipairs(node.pins) do if p.persistent==node.properties.ConditionPinGuid then test=compile_in(scope,p) end end
      for i,p in ipairs(node.pins) do
        if not p['in'] and p.links and p.category~='Misc' then
          local list=options(scope,node,p,'Bool')
          local ty=hlsl_type(p.type)
          if ty=='map' then out[i]=branch(scope,test.t,'Bool',list) else
            for _,o in ipairs(list) do local v=compile_in(scope,o.pin);o.t=v.t;ty=ty=='numeric' and v.ty or ty end
            out[i]={t=choose(test.t,'Bool',list),ty=ty}
          end
        end
      end
      return function(i) return out[i] end
    end
    function NODE.NiagaraNodeSelect(scope,node)
      local selector
      for _,p in ipairs(node.pins) do if p['in'] and p.name=='Selector' then selector=p end end
      local value=compile_in(scope,selector)
      local kind=selector.type=='NiagaraBool' and 'Bool' or selector.type=='NiagaraInt32' and 'Integer' or selector.type
      if #value.t>40 and not single then value=keep(value) end
      local out={}
      for i,p in ipairs(node.pins) do
        if not p['in'] and p.links and p.category~='Misc' then
          local list=options(scope,node,p,kind)
          local ty=hlsl_type(p.type)
          for _,o in ipairs(list) do local v=compile_in(scope,o.pin);o.t=v.t;ty=ty=='numeric' and v.ty or ty end
          if ty=='map' then error('選擇節點輸出參數圖') end
          if ty=='di' then need('用選擇節點選資料介面') end
          out[i]={t=choose(value.t,kind,list),ty=ty}
        end
      end
      return function(i) return out[i] end
    end
    function NODE.NiagaraNodeStaticSwitch(scope,node)
      local data=node.properties.SwitchTypeData
      local kind,constant=field(data,'SwitchType'),field(data,'SwitchConstant')
      if kind=='Enum' then kind=assert(data:match(".*%.([%w_]+)'"),'開關沒有列舉') end
      local value
      if constant and constant~='' and constant~='None' then need('編譯常數 '..constant);value={t=ident(constant)}
      else value=scope.inputs(node.properties.InputParameterName,{type=kind=='Bool' and 'NiagaraBool' or kind=='Integer' and 'NiagaraInt32' or kind,switch=true}) end
      assert(value,'沒有開關 '..tostring(node.properties.InputParameterName))
      local out={}
      for i,p in ipairs(node.pins) do
        if not p['in'] and p.links and p.category~='Misc' then
          local list=options(scope,node,p,kind)
          local ty=hlsl_type(p.type)
          local fixed
          for _,o in ipairs(list) do if o.value==value.t then fixed=o end end
          if fixed then out[i]=compile_in(scope,fixed.pin)
          elseif ty=='map' then out[i]=branch(scope,value.t,kind,list)
          else
            for _,o in ipairs(list) do local v=compile_in(scope,o.pin);o.t=v.t;ty=ty=='numeric' and v.ty or ty end
            out[i]={t=choose(value.t,kind,list),ty=ty}
          end
        end
      end
      return function(i) return out[i] end
    end
    function NODE.NiagaraNodeUsageSelector(scope,node)
      local out={}
      for i,p in ipairs(node.pins) do
        if not p['in'] and p.links and p.category~='Misc' then
          local by={}
          for _,q in ipairs(node.pins) do if q['in'] and q.name:sub(1,#p.name+4)==p.name..' if ' then by[q.name:sub(#p.name+5)]=q end end
          local parts={};for name in pairs(by) do parts[#parts+1]=name end
          assert(by.Particle and by.Emitter and by.System,'用途選擇的選項不是 Particle／Emitter／System：'..table.concat(parts,'、'))
          need('依堆疊選擇 Script.Context')
          local list={}
          for index,name in ipairs{'System','Emitter','Particle'} do list[index]={value=tostring(index-1),t=compile_in(scope,by[name]).t} end
          out[i]={t=choose('Script.Context','Integer',list),ty=hlsl_type(p.type)}
        end
      end
      return function(i) return out[i] end
    end
    function NODE.NiagaraNodeSimTargetSelector(scope,node)
      need('編譯常數 Emitter.SimulationTarget')
      local out={}
      for i,p in ipairs(node.pins) do
        if not p['in'] and p.links and p.category~='Misc' then
          local list={}
          for _,q in ipairs(node.pins) do
            local target=q['in'] and ({['CPU VM']='0',['GPU Shader']='1'})[q.name:sub(1,#p.name+4)==p.name..' if ' and q.name:sub(#p.name+5) or '']
            if target then list[#list+1]={value=target,pin=q} end
          end
          assert(#list==2,'模擬位置選擇的選項不是 CPU／GPU')
          local ty=hlsl_type(p.type)
          if ty=='map' then out[i]=branch(scope,'Emitter.SimulationTarget','Integer',list) else
            for _,o in ipairs(list) do o.t=compile_in(scope,o.pin).t end
            out[i]={t=choose('Emitter.SimulationTarget','Integer',list),ty=ty}
          end
        end
      end
      return function(i) return out[i] end
    end
    -- 只在編輯器發訊息，不影響結果。
    function NODE.NiagaraNodeOutputTag(scope,node)
      for _,p in ipairs(node.pins) do if p['in'] and p.type=='NiagaraParameterMap' then compile_in(scope,p) end end
      return function() return {t='',ty='map'} end
    end
    -- 事件的一筆資料寫成 Event.<事件名>.<欄位>；送出與否另外寫 Event.<事件名>.Send。
    local function event_fields(node)
      local event,labels,fields=field(node.properties.DataSet,'Name'),{},{}
      if node.properties.EventName and node.properties.EventName~='' and node.properties.EventName~='None' then event=node.properties.EventName end
      need('事件 '..event)
      for label in (node.properties.VariableFriendlyNames or ''):gmatch('"([^"]*)"') do labels[#labels+1]=label end
      local n=0
      for i,p in ipairs(node.pins) do
        if p.category~='Misc' and not p.name:find('^__') and p.type~='NiagaraParameterMap' then
          n=n+1
          local name='Event.'..event..'.'..(labels[n] or p.name)
          fields[i]=name;declared[name]=p.type
        end
      end
      return event,fields
    end
    function NODE.NiagaraNodeReadDataSet(scope,node)
      for _,p in ipairs(node.pins) do if p['in'] and p.type=='NiagaraParameterMap' then compile_in(scope,p) end end
      local _,fields=event_fields(node)
      return function(i) return fields[i] and {t=ident(fields[i]),ty=hlsl_type(node.pins[i].type)} or {t='',ty='map'} end
    end
    function NODE.NiagaraNodeWriteDataSet(scope,node)
      local event,fields=event_fields(node)
      local values,send={},'true'
      for i,p in ipairs(node.pins) do
        if p['in'] then
          local v=compile_in(scope,p)
          if fields[i] then values[#values+1]={fields[i],v.t} elseif p.name=='__Condition' then send=v.t end
        end
      end
      for _,row in ipairs(values) do emit(('%s = %s;'):format(ident(row[1]),row[2])) end
      declared['Event.'..event..'.Send']='NiagaraBool'
      emit(('Event.%s.Send = %s;'):format(event,send))
      return function() return {t='',ty='map'} end
    end
    function NODE.NiagaraNodeConvert(scope,node)
      local by,out={},{}
      for i,p in ipairs(node.pins) do by[p.id]={p,i} end
      local parts={}
      for a,rest in node.properties.Connections:gmatch('SourcePinId=(%x+)(.-)SourcePinId') do end
      for item in (node.properties.Connections:sub(2)):gmatch('%b()') do
        local from,to=item:match('SourcePinId=(%x+)'),item:match('DestinationPinId=(%x+)')
        local a,b=item:match('SourcePath=(%b())'),item:match('DestinationPath=(%b())')
        parts[to]=parts[to] or {}
        table.insert(parts[to],{from=from,a=a and a:match('"([^"]+)"%)$') or '',b=b and b:match('"([^"]+)"%)$') or ''})
      end
      local cache={}
      local function source(row)
        local p=by[row.from][1]
        local v=cache[row.from]
        if not v then
          v=compile_in(scope,p)
          -- 一個向量被拆開用好幾次，先取名字。
          if not single and not atom(v.t) then v=keep(v) end
          cache[row.from]=v
        end
        if row.a=='' or row.a=='Value' then return v end
        if PART[row.a] and (WIDTH[hlsl_type(p.type)] or 0)>1 then return {t=wrap(v.t)..'.'..PART[row.a],ty='float'} end
        return {t=wrap(v.t)..'.'..row.a,ty=(row.a:find('Dt$') and 'float') or 'int'}
      end
      for i,p in ipairs(node.pins) do
        if not p['in'] and p.links and p.category~='Misc' then
          local rows,ty=parts[p.id] or {},hlsl_type(p.type)
          if #rows==1 and (rows[1].b=='' or rows[1].b=='Value') then
            local v=source(rows[1])
            if WIDTH[ty]==1 and v.ty~=ty and ty~='bool' then v={t=ty..'('..v.t..')',ty=ty} elseif ty=='bool' and v.ty~='bool' then v={t=wrap(v.t)..' != 0',ty=ty} end
            out[i]={t=v.t,ty=ty,random=v.random}
          elseif (WIDTH[ty] or 0)>1 then
            local slot={}
            for _,row in ipairs(rows) do slot[PART[row.b]]=source(row).t end
            local list={}
            for n,c in ipairs{'x','y','z','w'} do if n<=WIDTH[ty] then list[n]=slot[c] or '0.0' end end
            -- 同一個來源照順序取分量：寫成 a.xyz。
            local base,swizzle=nil,''
            for _,t in ipairs(list) do
              local b,c=t:match('^(.*)%.([xyzw])$')
              if not b or base and b~=base then base=nil;break end
              base,swizzle=b,swizzle..c
            end
            local whole=base and #swizzle==#list
            out[i]={t=whole and base..'.'..swizzle or ty..'('..table.concat(list,', ')..')',ty=ty}
          else
            need('結構 '..p.type)
            if #rows==0 then error('空的轉換 '..p.type) end
            local name=fresh('s')
            emit(('%s %s;'):format(ty,name))
            for _,row in ipairs(rows) do
              if ty=='MeshTriCoordinate' and PART[row.b] then emit(('%s.BaryCoord.%s = %s;'):format(name,PART[row.b],source(row).t)) else emit(('%s.%s = %s;'):format(name,row.b,source(row).t)) end
            end
            out[i]={t=name,ty=ty}
          end
        end
      end
      return function(i) return out[i] end
    end
    local function call_interface(scope,node)
      local object,args,outs,out,map={},{},{},{},false
      local name=field(node.properties.Signature,'Name')
      if not name or name=='' or name=='None' then name=node.title end
      local values={}
      for i,p in ipairs(node.pins) do
        if p.category~='Misc' and p['in'] then
          local v=compile_in(scope,p)
          if v.ty=='di' then object[#object+1]=v.t elseif v.ty~='map' then values[#values+1]=v.t else map=true end
        end
      end
      local specifiers={}
      for k,v in (node.properties.FunctionSpecifiers or ''):gmatch('%("([^"]*)", "([^"]*)"%)') do specifiers[#specifiers+1]=k..'="'..v..'"' end
      for i,p in ipairs(node.pins) do
        if p.category~='Misc' and not p['in'] then
          local ty=hlsl_type(p.type)
          if ty=='map' then out[i]={t='',ty='map'} else
            local t=fresh('t')
            if FIELDS[ty] or ty=='MeshTriCoordinate' then need('結構 '..ty) end
            emit(('%s %s;'):format(ty,t));values[#values+1]='out '..t
            out[i]={t=t,ty=ty}
          end
        end
      end
      local fn=M.identifier(name)
      local class=node.properties.Signature and node.pins[1] and ''
      for _,p in ipairs(node.pins) do if p['in'] and p.type:match('^NiagaraDataInterface') then class=p.type:gsub('^NiagaraDataInterface','') break end end
      need(('資料介面函式 %s.%s'):format(class,fn))
      emit(('%s%s%s(%s);'):format(object[1] and object[1]..'.' or '',fn,#specifiers>0 and '<'..table.concat(specifiers,', ')..'>' or '',table.concat(values,', ')))
      return function(i) return out[i] end
    end
    function NODE.NiagaraNodeFunctionCall(scope,node)
      if not node.calls then return call_interface(scope,node) end
      local pins={}
      for _,p in ipairs(node.pins) do if p['in'] and p.category~='Misc' then pins[p.name]=p end end
      for _,p in ipairs(node.pins) do if p['in'] and p.type=='NiagaraParameterMap' then compile_in(scope,p) end end
      local propagated={}
      for name in (node.properties.PropagatedStaticSwitchParameters or ''):gmatch('SwitchParameter=%(Name="([^"]*)"') do propagated[name]=true end
      local given={}
      local callee
      -- 沒接線又不是必填的輸入：引擎不看呼叫端接腳上的值，用子腳本自己的預設（例如 Delta Time 接著 Engine.DeltaTime）。
      local function own_default(name)
        if not pins[name] or pins[name].links then return nil end
        for _,n in ipairs(callee.nodes) do
          if n.class=='NiagaraNodeInput' and field(n.properties.Input,'Name')==name then
            local options=n.properties.ExposureOptions or ''
            if options:find('bExposed=True',1,true) and options:find('bRequired=False',1,true) then
              for _,p in ipairs(n.pins) do if p['in'] then return p end end
              error(node.calls..' 的輸入 '..name..' 沒有預設接腳')
            end
          end
        end
      end
      callee=open(node.calls:match('^[^%.:]+') and (node.calls:match('^([^:]+)%.[^%.]+$')),node.calls_version,function(name,pin,default)
        if given[name] then return given[name] end
        local v
        if pin.switch and propagated[name] then v=scope.inputs(name,{type=pin.type,switch=true,propagated=true}) end
        local own=not v and own_default(name)
        if v then
        elseif own then
          v=compile_in(callee,own)
          if not single and not atom(v.t) then v=keep(v) end
        elseif pins[name] then
          v=compile_in(scope,pins[name])
          local ty=hlsl_type(pins[name].type)
          if ty~='numeric' and ty~='di' and v.ty~='di' then v={t=v.t,ty=ty,random=v.random,literal=v.literal} end
          -- 子腳本裡會用好幾次的算式先取名字。
          if not single and not atom(v.t) then v=keep(v) end
        elseif default then return default()
        elseif pin.switch then
          for _,x in ipairs(callee.variables) do if x.name==name and x.switch_default then
            v={t=pin.type=='NiagaraBool' and tostring(x.switch_default~=0) or tostring(x.switch_default),ty=hlsl_type(pin.type)} end end
        end
        if v and v.random and single then error({fallback='random'}) end
        given[name]=v
        if v and depth>0 then undo[#undo+1]={{memo=given},name} end
        return v
      end,M.identifier(node.title))
      do local file=load(node.calls:match('^([^:]+)%.[^%.]+$'));for _,v in ipairs(file.versions) do if v.version==node.calls_version then callee.variables=v.variables end end end
      local results={}
      for index,n in ipairs(callee.nodes) do
        if n.class=='NiagaraNodeOutput' then
          for _,p in ipairs(n.pins) do if p['in'] and p.category~='Misc' then results[p.name]={p} end end
          for _,p in ipairs(n.pins) do if p['in'] and p.type=='NiagaraParameterMap' then compile_in(callee,p) end end
        end
      end
      return function(i)
        local p=node.pins[i]
        local r=assert(results[p.name],('%s 沒有輸出 %s'):format(node.calls,p.name))
        if not r[2] then
          r[2]=compile_in(callee,r[1])
          local ty=hlsl_type(p.type)
          if ty~='numeric' and r[2].ty~='di' and r[2].ty~='map' then r[2]={t=r[2].t,ty=ty,random=r[2].random} end
        end
        return r[2]
      end
    end
    function NODE.NiagaraNodeCustomHlsl(scope,node)
      local code=node.properties.CustomHlsl:gsub('\r',''):gsub('\\r\\n','\n'):gsub('\\n','\n'):gsub('\\t','\t'):gsub('\\"','"')
      local replace,out,outputs={},{},{}
      for i,p in ipairs(node.pins) do
        if p.category~='Misc' and p['in'] then
          local v=compile_in(scope,p)
          if v.ty~='map' then
            -- 手寫碼可能改寫自己的輸入。
            if not single and v.ty~='di' and code:find('%f[%w_]'..M.identifier(p.name)..'%s*[%+%-%*/]?=[^=]') then local n=fresh();emit(('%s %s = %s;'):format(hlsl_type(p.type),n,v.t));v={t=n,ty=v.ty} elseif not single then v=v.literal and v or keep(v) end
            replace[M.identifier(p.name)]=wrap(v.t)
          end
        end
      end
      for i,p in ipairs(node.pins) do if p.category~='Misc' and not p['in'] and hlsl_type(p.type)~='map' then outputs[#outputs+1]={i,p} elseif not p['in'] then out[i]={t='',ty='map'} end end
      local function substitute(text) return (text:gsub('(%.?)([%a_][%w_]*)',function(dot,word) if dot=='' and replace[word] then return replace[word] end end)) end
      local clean=code:gsub('//[^\n]*',''):gsub('/%*.-%*/','')
      code=clean
      if #outputs==1 then
        local name,expression=clean:match('^%s*([%a_][%w_]*)%s*=%s*([^;=]+);%s*$')
        if name==M.identifier(outputs[1][2].name) then out[outputs[1][1]]={t=substitute(expression:gsub('%s+$','')):gsub('(%w) %(','%1('),ty=hlsl_type(outputs[1][2].type)};return function(i) return out[i] end end
        if not clean:find('[;=]') and clean:find('%S') then out[outputs[1][1]]={t=substitute(clean:match('^%s*(.-)%s*$')),ty=hlsl_type(outputs[1][2].type)};return function(i) return out[i] end end
      end
      need('手寫 HLSL')
      if code:find('#if') then need('GPU 專用的手寫 HLSL') end
      for _,row in ipairs(outputs) do
        local t=fresh('t')
        emit(('%s %s;'):format(hlsl_type(row[2].type),t));replace[M.identifier(row[2].name)]=t;out[row[1]]={t=t,ty=hlsl_type(row[2].type)}
      end
      emit('{')
      for line in (substitute(code)..'\n'):gmatch('([^\n]*)\n') do if line:find('%S') then lines[#lines+1]=(line:find('^%s*#') and '' or indent..'    ')..line:gsub('%s+$','') end end
      emit('}')
      return function(i) return out[i] end
    end

    compile_out=function(scope,index,pin)
      local memo=scope.memo[index]
      if not memo then
        local node=scope.nodes[index]
        local get=assert(NODE[node.class],'不認得的節點 '..node.class)(scope,node)
        memo=remember(scope,index,{get=get,values={}})
      end
      local v=memo.values[pin]
      if not v then
        v=assert(memo.get(pin),'節點沒有這個輸出')
        local links=scope.nodes[index].pins[pin].links
        local uses=links and #links or 0
        if v.random and (uses>1 or not single) then if single then error({fallback='random'}) end v=keep(v)
        elseif uses>1 and not atom(v.t) and v.ty~='map' and v.ty~='di' then
          if single then if #v.t>300 then error({fallback='long'}) end else v=keep(v) end
        elseif single and #v.t>4000 then error({fallback='long'})
        elseif not single and #v.t>160 and v.ty~='di' then v=keep(v) end
        memo.values[pin]=v
      end
      return v
    end

    local root
    if want then
      root=open(path,version,function(name,pin) return {t=ident(name),ty=hlsl_type(pin.type),fixed=true} end)
      return want(root,default_pin,compile_in,lines)
    end
    local switches={}
    for _,v in ipairs(load(path).versions) do if v.version==(version or load(path).exposed) then for _,x in ipairs(v.variables) do switches[x.name]=x.switch_default end end end
    root=open(path,version,function(name,pin)
      local ty=hlsl_type(pin.type)
      -- 往上傳的開關到最外層也沒有人宣告：用宣告它的子腳本自己的預設值。
      if pin.switch and not switches[name] then
        if pin.propagated then return nil end
        -- 腳本自己有這個開關卻沒有宣告成輸入，沒有人能設它。
        need('未宣告的開關 '..name..'（當成 0）')
        return {t=ty=='bool' and 'false' or '0',ty=ty}
      end
      return {t=ident(name),ty=ty,fixed=true}
    end)
    local result
    for _,n in ipairs(root.nodes) do
      if n.class=='NiagaraNodeOutput' then
        for _,p in ipairs(n.pins) do
          if p['in'] and p.category~='Misc' then
            local v=compile_in(root,p)
            if p.type~='NiagaraParameterMap' then result={v,p} end
          end
        end
      end
    end
    if result then
      if single then lines={'return '..result[1].t..';'} else emit('return '..result[1].t..';') end
    end
    return {text=table.concat(lines,'\n'),single=single,needs=needs,names=names,attributes=declared,output=result and result[2].type}
  end
  if want then return run(not statements) end
  local file=load(path)
  if file.usage=='DynamicInput' then
    local ok,out=pcall(run,true)
    if ok then return out end
    if type(out)~='table' then error(out,0) end
  end
  return run(false)
end
function M.convert(load,path,version,json) return converter(load,path,version,json) end

-- 每個「讀參數」節點給各參數的預設值：{名稱|型別={{pin=接腳, hlsl=算式或 nil}}}。寫死的值在 pin.value。
function M.defaults(load,path,version,json)
  return converter(load,path,version,json,function(root,default_pin,compile_in)
    local out={}
    for node_index,node in ipairs(root.nodes) do
      if node.class=='NiagaraNodeParameterMapGet' then
        for _,p in ipairs(node.pins) do
          local d=not p['in'] and p.category~='Misc' and default_pin(node,p)
          if d then
            local row={pin=d}
            if d.links then
              local ok,v=pcall(compile_in,root,d)
              -- 一個運算式寫不完的，整段另外轉一次。
              if not ok and type(v)=='table' then
                local index,name=node_index,p.name
                row.statements=converter(load,path,version,json,function(root2,default2,compile2,lines)
                  local n=root2.nodes[index]
                  for _,q in ipairs(n.pins) do if q.name==name and not q['in'] then local r=compile2(root2,default2(n,q));lines[#lines+1]='return '..r.t..';';return table.concat(lines,'\n') end end
                end,true)
              end
              row.hlsl=ok and v.t or false
              row.why=not ok and (type(v)=='table' and v.fallback or tostring(v)) or nil
              row.link=ok and v.link or nil
              row.interface=ok and v.interface or nil
            end
            local key=p.name..'|'..p.type
            out[key]=out[key] or {};table.insert(out[key],row)
          end
        end
      end
    end
    return out
  end)
end

return M
