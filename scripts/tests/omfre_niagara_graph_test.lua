-- omfre_niagara_graph：用手寫的小圖檢查順序、分支與展開。執行：tools\lua\lua.exe scripts\tests\omfre_niagara_graph_test.lua
local source=debug.getinfo(1,'S').source:sub(2)
package.path=assert(source:match('^(.*)[/\\]tests[/\\]'))..'/?.lua;'..package.path
local json=require('_bootstrap').lib('json')
local graph=require('omfre_niagara_graph')

local function pin(name,input,ty,extra) local p={name=name,['in']=input,type=ty,category='Type',id=name..tostring(input),persistent=''};for k,v in pairs(extra or {}) do p[k]=v end;return p end
local MAP='NiagaraParameterMap'
local function script(usage,nodes,variables) return {usage=usage,exposed='1.0',enums={},versions={{version='1.0',stacks={},variables=variables or {},nodes=nodes}}} end
local function convert(files,path) return graph.convert(function(p) return assert(files[p],p) end,path,nil,json) end
local function check(got,want) if got~=want then error(('要\n%s\n得到\n%s'):format(want,got),2) end end

-- 先讀 Size，寫入新值，再用舊值寫別的屬性：舊值要先存起來。
local files={['/a']=script('Module',{
  {class='NiagaraNodeOutput',pins={pin('OutputMap',true,MAP,{links={{4,1}}})}},
  {class='NiagaraNodeInput',properties={Input='(Name="InputMap")',Usage='Parameter'},pins={pin('Input',false,MAP)}},
  {class='NiagaraNodeParameterMapGet',properties={PinOutputToPinDefaultPersistentId=''},pins={pin('Source',true,MAP,{links={{1,0}}}),pin('Particles.Size',false,'NiagaraFloat',{links={{3,2},{4,2}}}),pin('Module.My Scale',false,'NiagaraFloat',{links={{5,0}}})}},
  {class='NiagaraNodeParameterMapSet',properties={},pins={pin('Source',true,MAP,{links={{1,0}}}),pin('Dest',false,MAP,{links={{4,0}}}),pin('Particles.Size',true,'NiagaraFloat',{links={{5,2}}})}},
  {class='NiagaraNodeParameterMapSet',properties={},pins={pin('Source',true,MAP,{links={{3,1}}}),pin('Dest',false,MAP,{links={{0,0}}}),pin('Particles.Old',true,'NiagaraFloat',{links={{2,1}}})}},
  {class='NiagaraNodeOp',properties={OpName='Numeric::Mul'},pins={pin('A',true,'NiagaraNumeric',{links={{2,2}}}),pin('B',true,'NiagaraNumeric',{links={{2,1}}}),pin('Result',false,'NiagaraNumeric',{links={{3,2}}})}},
})}
local out=convert(files,'/a')
check(out.text,'float t1 = Particles.Size;\nParticles.Size = My_Scale * t1;\nParticles.Old = t1;')
check(out.names.My_Scale,'My Scale')

-- 動態輸入：子函式展開；靜態開關沒給時用宣告的預設；整數接到浮點不必轉、浮點接到整數要截斷。
files={['/d']=script('DynamicInput',{
  {class='NiagaraNodeOutput',pins={pin('Output',true,'NiagaraInt32',{links={{1,2}}})}},
  {class='NiagaraNodeFunctionCall',title='F',calls='/f.f',calls_version='1.0',properties={},pins={pin('X',true,'NiagaraFloat',{value=2.5}),pin('Invert',true,'NiagaraBool',{value=true}),pin('Y',false,'NiagaraFloat',{links={{0,0}}})}},
}),['/f']=script('Function',{
  {class='NiagaraNodeOutput',pins={pin('Y',true,'NiagaraFloat',{links={{1,2}}})}},
  {class='NiagaraNodeStaticSwitch',title='S',properties={InputParameterName='Invert',SwitchTypeData='(SwitchType=Bool,Enum=None,SwitchConstant="")'},
    pins={pin('float if True',true,'NiagaraFloat',{links={{3,1}}}),pin('float if False',true,'NiagaraFloat',{links={{2,0}}}),pin('float',false,'NiagaraFloat',{links={{0,0}}})}},
  {class='NiagaraNodeInput',properties={Input='(Name="X")',Usage='Parameter'},pins={pin('Input',false,'NiagaraFloat',{links={{1,1},{3,0}}})}},
  {class='NiagaraNodeOp',properties={OpName='Numeric::OneMinus'},pins={pin('A',true,'NiagaraNumeric',{links={{2,0}}}),pin('Result',false,'NiagaraNumeric',{links={{1,0}}})}},
},{{name='Invert',type='NiagaraBool',switch_default=0}})}
out=convert(files,'/d')
check(out.text,'return int(1 - 2.5);')
assert(out.single and out.output=='NiagaraInt32')
-- 名稱不分大小寫：開關寫成 invert，一樣是 Invert。
files['/f'].versions[1].nodes[2].properties.InputParameterName='invert'
files['/f'].versions[1].one_spelling=nil
out=convert(files,'/d')
check(out.text,'return int(1 - 2.5);')
files['/d'].versions[1].nodes[2].pins[2]=pin('Unrelated',true,'NiagaraBool')
check(convert(files,'/d').text,'return int(2.5);')

-- 沒接線的輸入：非必填的用子腳本自己的預設，必填的用呼叫端接腳上的值。
local function given(name,exposure,default,to) return {class='NiagaraNodeInput',properties={Input='(Name="'..name..'")',Usage='Parameter',ExposureOptions=exposure},pins={default,pin('Input',false,'NiagaraFloat',{links={to}})}} end
files={['/o']=script('DynamicInput',{
  {class='NiagaraNodeOutput',pins={pin('Output',true,'NiagaraFloat',{links={{1,2}}})}},
  {class='NiagaraNodeFunctionCall',title='G',calls='/g.g',calls_version='1.0',properties={},pins={pin('Delta Time',true,'NiagaraFloat',{value=0}),pin('Rate',true,'NiagaraFloat',{value=3.5}),pin('Y',false,'NiagaraFloat',{links={{0,0}}})}},
}),['/g']=script('Function',{
  {class='NiagaraNodeOutput',pins={pin('Y',true,'NiagaraFloat',{links={{1,2}}})}},
  {class='NiagaraNodeOp',properties={OpName='Numeric::Mul'},pins={pin('A',true,'NiagaraNumeric',{links={{2,1}}}),pin('B',true,'NiagaraNumeric',{links={{3,1}}}),pin('Result',false,'NiagaraNumeric',{links={{0,0}}})}},
  given('Rate','(bExposed=True,bRequired=True,bCanAutoBind=False,bHidden=False)',pin('Default',true,'NiagaraFloat',{value=9.5}),{1,0}),
  given('Delta Time','(bExposed=True,bRequired=False,bCanAutoBind=True,bHidden=False)',pin('Default',true,'NiagaraFloat',{links={{4,0}}}),{1,1}),
  {class='NiagaraNodeInput',properties={Input='(Name="Engine.DeltaTime")',Usage='SystemConstant'},pins={pin('Input',false,'NiagaraFloat',{links={{3,0}}})}},
})}
check(convert(files,'/o').text,'return 3.5 * Engine.DeltaTime;')

-- 外層選 true 一定經過「甲」，選 false 要內層也選中才經過：甲不能提到開關外面。每條路都經過的「前」只執行一次。
local function switch(name,yes,no,to) return {class='NiagaraNodeStaticSwitch',title=name,properties={InputParameterName=name,SwitchTypeData='(SwitchType=Bool,Enum=None,SwitchConstant="")'},
  pins={pin('map if True',true,MAP,{links={{yes,1}}}),pin('map if False',true,MAP,{links={{no,1}}}),pin('map',false,MAP,{links={{to,0}}})}} end
local function set(from,pin_from,name,value,to) return {class='NiagaraNodeParameterMapSet',properties={},pins={pin('Source',true,MAP,{links={{from,pin_from}}}),pin('Dest',false,MAP,{links=to}),pin(name,true,'NiagaraFloat',{value=value})}} end
files={['/s']=script('Module',{
  {class='NiagaraNodeOutput',pins={pin('OutputMap',true,MAP,{links={{4,2}}})}},
  {class='NiagaraNodeInput',properties={Input='(Name="InputMap")',Usage='Parameter'},pins={pin('Input',false,MAP)}},
  set(1,0,'Particles.Before',1.5,{{3,0},{5,1}}),
  set(2,1,'Particles.A',2.5,{{4,0},{5,0}}),
  switch('Outer',3,5,0),
  switch('Inner',3,2,4),
},{{name='Outer',type='NiagaraBool',switch_default=1},{name='Inner',type='NiagaraBool',switch_default=1}})}
files['/s'].versions[1].nodes[5].pins[2].links={{5,2}}
check(convert(files,'/s').text,[[
Particles.Before = 1.5;
if (Outer)
{
    Particles.A = 2.5;
}
else if (!Outer)
{
    if (Inner)
    {
        Particles.A = 2.5;
    }
    else if (!Inner)
    {
    }
}]])
print('omfre_niagara_graph_test ok')
