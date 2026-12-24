-- 特效調校覆寫（scripts/fx_gen/tune.lua、scripts/fx_tuning.lua）。
package.path='scripts/?.lua;'..package.path
local TUNE=require('fx_gen.tune')
local GEN=require('fx_gen')
local cli=require('fx_tuning')
local b=require('_bootstrap')
local path=b.lib('path')

local dir=assert(os.getenv('TEMP') or os.getenv('TMPDIR') or '/tmp')..'/fx_tuning_test_'..os.time()..'_'..math.random(1,1000000)
path.mkdir_p(dir)
TUNE.DIR=path.absolute(dir)

local same=TUNE.same
local function find(text,want) for _,n in ipairs(TUNE.nodes(text)) do if n.path==want then return n end end error('沒有 '..want) end

-- 每個生成的特效都讀得完；路徑不重複；把每個值原樣寫回去，讀到的值不變。
local files,systems,count=GEN.files(nil,true),{},0
for file,text in pairs(files) do
  local system=file:match('/(NS_gen_[%w_]+)%.dfs$')
  if system then
    systems[system]=text
    local values,nodes={},TUNE.nodes(text)
    for _,n in ipairs(nodes) do
      assert(values[n.path]==nil,system..' 路徑重複：'..n.path)
      values[n.path]=n.kind=='literal' and {value=n.value,expr=n.expr} or n.value
    end
    local again,problems=TUNE.apply(text,values,GEN.tints(system))
    assert(#problems==0,system..'：'..(problems[1] and problems[1].path..problems[1].reason or ''))
    for i,n in ipairs(TUNE.nodes(again)) do assert(n.path==nodes[i].path and same(n.value,nodes[i].value),system..' '..n.path) end
    count=count+#nodes
  end
end
assert(count>100000,'可以調的值太少：'..count)

-- 三個特效各調壽命、大小、數量：只有那三個值變，其餘位元組相同。
local checked=0
local names={} for name in pairs(systems) do names[#names+1]=name end table.sort(names)
for _,name in ipairs(names) do
  if checked==3 then break end
  local text,values,edits=systems[name],{},{}
  for _,n in ipairs(TUNE.nodes(text)) do
    local want=n.path:match('InitializeParticle%.Lifetime$') and 'life' or n.path:match('Particles%.SpriteSize#1$') and 'size' or n.path:match('SpawnCount$') and 'count'
    if want and not edits[want] and n.kind~='vector' then
      edits[want]=n
      values[n.path]=want=='count' and n.value+3 or n.value*1.5
    end
  end
  if edits.life and edits.size and edits.count then
    checked=checked+1
    path.write(TUNE.file(b.root,name),TUNE.serialize(name,values,text),true,true)
    local problems={}
    local tuned=TUNE.tuned(b.root,name,text,GEN.tints(name),problems)
    assert(#problems==0,problems[1])
    for _,n in pairs(edits) do assert(same(find(tuned,n.path).value,values[n.path]),name..' '..n.path) end
    -- 把三個值換回去就要和原文逐位元組相同。
    local list={} for _,n in pairs(edits) do list[#list+1]=find(tuned,n.path); list[#list].old=text:sub(n.from,n.to) end
    table.sort(list,function(x,y) return x.from>y.from end)
    for _,n in ipairs(list) do tuned=tuned:sub(1,n.from-1)..n.old..tuned:sub(n.to+1) end
    assert(tuned==text,name..'：動到別的位元組')
    -- fx_gen 產生的就是這份；不套調校時和原來相同。
    assert(GEN.files({cli.ids()[name]})[GEN.DFX..'/'..name..'.dfs']~=text)
    assert(cli.spec(name)==text)
    -- 寫出的調校檔讀回來再寫一次相同。
    assert(TUNE.serialize(name,TUNE.read(b.root,name),text)==path.read(TUNE.file(b.root,name),true))
    os.remove(TUNE.file(b.root,name))
  end
end
assert(checked==3)

-- 拒絕的情況。
local name,text='NS_gen_a04e_ice_path',systems.NS_gen_a04e_ice_path
local LIFE='NE_Frost1/ParticleSpawn/V2/InitializeParticle.Lifetime'
local SIZE='NE_Frost1/ParticleUpdate/Particles.SpriteSize#3'
local function reason(values)
  local _,problems=TUNE.apply(text,values,GEN.tints(name))
  assert(#problems==1,#problems)
  return problems[1].reason,problems[1].orphan
end
assert(reason({[LIFE]='long'}):find('數字',1,true))
assert(reason({[LIFE]=0/0}):find('數字',1,true) and reason({[LIFE]=math.huge}):find('數字',1,true))
assert(reason({['NE_Frost1/EmitterUpdate/SpawnBurst_Instantaneous.SpawnCount']=1.5}):find('整數',1,true))
assert(reason({[SIZE]=-1}):find('負',1,true))
assert(reason({['User.Tint']={1,1,1}}):find('4 個',1,true))
assert(reason({['NE_Frost1/Settings.LocalSpace']=1}):find('true',1,true))
assert(reason({['NE_Frost1/Settings.SimTarget']='CPU; Evil = 1'}):find('列舉',1,true))
assert(reason({['NE_Frost1/ParticleUpdate/Particles.Color#2']=9.0}):find('上限',1,true))
local why,orphan=reason({['NE_Gone/ParticleSpawn/V2/InitializeParticle.Lifetime']=1.0})
assert(why:find('沒有這個值',1,true) and orphan)
why,orphan=reason({[SIZE]={value=300.0,expr='float2(#, #) * User.Scale'}})
assert(why:find('運算式',1,true) and orphan)

-- 修改：設成規格的值等於清掉；清除、整份換掉。
path.write(TUNE.file(b.root,name),TUNE.serialize(name,{[LIFE]=2.5,[SIZE]=300.0},text),true,true)
local r=cli.render(name,{set={[LIFE]=1.0,['User.Scale']=90.0},clear={}})
assert(r.current.values[LIFE]==2.5 and r.edited.values[LIFE]==nil and r.edited.values['User.Scale']==90.0 and r.edited.values[SIZE].value==300.0)
r=cli.render(name,{clear={LIFE,SIZE}})
assert(next(r.edited.values)==nil and r.edited.text==text and r.edited.tuning==b.lib('json').null)
assert(cli.render(name,{replace=''}).edited.text==text)
assert(cli.render(name,{replace=TUNE.file(b.root,name),set={}}).edited.text==r.current.text)

-- 孤兒與沒有的特效：生成失敗，指名那一列；--list 也列出來。
path.write(TUNE.file(b.root,name),TUNE.serialize(name,{['NE_Gone/Settings.LocalSpace']=true},text),true,true)
path.write(TUNE.file(b.root,'NS_gen_nothing'),'return { system = "NS_gen_nothing", values = {} }\n',true,true)
local ok,message=pcall(GEN.files)
assert(not ok and message:find('NE_Gone/Settings.LocalSpace',1,true) and message:find('NS_gen_nothing',1,true),message)
local listed=cli.list()
assert(#listed==2 and listed[1].problems[1].orphan and #listed[2].problems==1)
-- 調校檔不能執行別的東西。
path.write(TUNE.file(b.root,name),'os.exit(3)\n',true,true)
assert(not pcall(TUNE.read,b.root,name))
os.remove(TUNE.file(b.root,name)) os.remove(TUNE.file(b.root,'NS_gen_nothing'))
assert(#TUNE.systems(b.root)==0)
require('lfs').rmdir(TUNE.DIR)
print(('fx_tuning_test ok：%d 個特效、%d 個可以調的值'):format(#names,count))
