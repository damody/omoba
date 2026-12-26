-- Read-only rollup of resolved shop rows plus item-event definitions.
assert(_VERSION=='Lua 5.4')
local safe={assert=assert,error=error,pairs=pairs,ipairs=ipairs,next=next,table=table,string=string,math=math,
    tonumber=tonumber,tostring=tostring,type=type,select=select}
local ctx={}
function ctx.include(path)
    return assert(loadfile('scripts/lua_data/'..path,'t',safe))()(ctx)
end
local catalog=ctx.include('templates/moba_items.lua')
local definitions={}
for _,id in ipairs{'pilot_a','pilot_b','batch_I0','batch_I1','batch_I2','batch_I3','batch_I4','batch_I5'} do
    local doc=assert(loadfile('docs/character_pipeline/items/'..id..'.lua','t',safe))()({})
    for _,def in ipairs(doc.items) do
        assert(not definitions[def.id],def.id)
        definitions[def.id]=def
    end
end
local function visit(t,f)
    if type(t)~='table' then return end
    f(t)
    for _,v in pairs(t) do visit(v,f) end
end
local file <close> =assert(io.open('target/codex-night-1226/W14/v3-reports/v3-relock.json','rb'))
local builds=require('tools.lua.lib.json').decode(file:read('a')).item_builds
local goals={}
for _,build in ipairs(builds) do
    for _,id in ipairs(build.items) do goals[id]=(goals[id] or '')..build.role..' ' end
end
local sold,active,paid,charged_restore=0,0,0,0
for _,it in ipairs(catalog) do
    local a,t,c=it.active or {},it.target or {},it.mana_cost or 0
    local function show(reason)
        print(it.id,it.name,a.kind or '-',c,t.shape or 'self',t.team or '-',reason,goals[it.id] or '-')
    end
    if it.test_only then
        if a.kind=='restore_mana' then show('test_only restore '..a.amount) end
    else
        sold=sold+1
        if it.active then active=active+1 end
        if c>0 then paid=paid+1 end
        if (t.shape=='unit' or t.shape=='unit_or_point') and (t.team=='ally' or t.team=='any') then
            show(t.exclude_heroes and 'heroes excluded' or 'check target conditions')
        end
        if a.kind=='restore_mana' or (a.mana or 0)>0 then
            show('native restore '..(a.mana or a.amount))
        end
        visit(a,function(row)
            if row.mana_regen_constant then show('native regen '..row.mana_regen_constant) end
        end)
        local def=assert(definitions['item_'..it.id],it.id)
        local statuses={}
        visit(def.statuses,function(s)
            if s.stats and s.stats.mana_regen then statuses[s.id]=true end
        end)
        visit(def.statuses,function(s)
            if s.aura and statuses[s.aura.status] then statuses[s.id]=true end
        end)
        local instant=a.kind=='restore_mana' or (a.mana or 0)>0
        visit(def.active,function(op)
            if op.op=='restore_mana' or op.op=='set_mana' then
                show(op.op..' '..op.to)
                instant=true
            elseif op.op=='refund' and op.mana then show('mana refund')
            elseif op.op=='apply_status' and statuses[op.status] then show('regen '..op.status) end
        end)
        if c>0 and instant then charged_restore=charged_restore+1 end
        visit(def.passive,function(op)
            if op.op=='set_mana' or op.op=='restore_mana' then show('passive '..op.op) end
        end)
    end
end
print('sold',sold,'active',active,'mana cost >0',paid,'charged instant restore matches',charged_restore)
assert(sold>0 and paid>0 and charged_restore==0,'review item costs and actual transaction path')
