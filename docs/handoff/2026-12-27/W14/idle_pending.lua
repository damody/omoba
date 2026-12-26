-- V2 functional model. Keys are immutable tokens in these tests.
-- Stamp on the specific newly proposed Move, never on a destination alone.
local function attach(new,prior,at)
  new.back=nil
  if new.kind=="Move" and new.origin=="fidget" and not at.queued
     and prior and prior.kind=="Back" and prior.hero==at.hero
     and prior.line==at.line and at.line and not at.followed then
    new.back={order=prior,hero=at.hero,line=at.line}
  end
end
local function release(p,at,inspect)
  if not p or at.tick<p.due or at.tick<at.free or at.credit<40 then return nil,"wait" end
  local b=p.back
  p.back=nil
  if b and p.kind=="Move" and p.origin=="fidget" and at.hero==b.hero
     and not at.queued and at.line==b.line and at.valid_back
     and at.ground and not at.contact then
    local hazard,reason=false,"no_exposed_crossing"
    for id,t in pairs(at.towers) do
      if t.id~=id or t.tick~=at.tick then return p.target,"stale" end
      if t.cross and t.wave<2 then
        local risk=inspect(p.target,id)
        if risk=="unknown" or risk=="inside" then reason="move_"..risk
        elseif reason=="no_exposed_crossing" then reason="move_clear" end
        if risk=="goal" or risk=="path" then hazard=true end
      end
    end
    if hazard then
      for id in pairs(at.towers) do
        local status=inspect(b.order.target,id)
        if status~="clear" then return p.target,"back_"..status end
      end
      return b.order.target,"reroute"
    end
    return p.target,reason
  end
  return p.target,"ineligible"
end
if ...=="adapter" then return attach,release end
local function read(path)
  local file <close> =assert(io.open(path))
  return file:read("a")
end
assert(read("omb/src/state/core.rs"):find("controllers.merge_inputs.-build_canonical_accepted_inputs_with_fog"))
assert(read("omoba-core/src/runtime/native/simulation_driver.rs"):find("self.dispatcher.dispatch%(world%);.-drain_pending_moves%(world%)"))
local a={hero=10,line=90,credit=39,tick=270,free=270,ground=true,valid_back=true,
         towers={B={id="B",tick=271,wave=1,cross=true}}}
local old={kind="Back",hero=10,line=90,target="away"}
local m={kind="Move",origin="fidget",target="idle",due=270}
local function check(target)return target=="idle" and "path" or "clear" end
attach(m,old,a)
assert(not release(m,a,error) and m.back)
a.tick=271;a.credit=40
assert(release(m,a,check)=="away" and not m.back)
for k,v in pairs{hero=11,line=91,queued=true,ground=false,towers={},valid_back=false,contact=true} do
  attach(m,old,a)
  local save=a[k];a[k]=v
  assert(release(m,a,error)=="idle" and not m.back)
  a[k]=save
end
for _,row in ipairs{{id="A",tick=271,cross=true,wave=1},{id="B",tick=270,cross=true,wave=1},
                     {id="B",tick=271,cross=false,wave=1},{id="B",tick=271,cross=true,wave=2}} do
  attach(m,old,a)
  local save=a.towers.B;a.towers.B=row
  assert(release(m,a,error)=="idle")
  a.towers.B=save
end
attach(m,old,a)
m.origin="leave_tower"
attach(m,m,a)
assert(not m.back and release(m,a,error)=="idle")
m.origin="fidget"
attach(m,old,a)
assert(release(m,a,function()return "unknown" end)=="idle")
attach(m,old,a)
assert(release(m,a,function()return "path" end)=="idle")
attach(m,old,a)
local goal,reason=release(m,a,function()return "inside" end)
assert(goal=="idle" and reason=="move_inside")
a.towers.A={id="A",tick=271,cross=false,wave=2}
attach(m,old,a)
goal,reason=release(m,a,function(target,id)
  if target=="idle" then return "path" end
  return id=="A" and "inside" or "clear"
end)
assert(goal=="idle" and reason=="back_inside")
print("pending generation, replacement, credit, coverage and snapshot checks passed")
