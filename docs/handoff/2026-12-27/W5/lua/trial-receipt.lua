local repo = require('tools.lua.lib.platform').repo_root:gsub(string.char(92), '/')
-- 僅解析同一個 trial.jsonl，外部提供獨立程序身分與核圖函式。絕不填補缺失的啟動與退出證據。
local json=require('tools.lua.lib.json')
local tags={'result.tab.totals','result.tab.score','result.leave'}
local function nat(x)return math.type(x)=='integer' and x>=0 end
local function array(t,n)
 assert(type(t)=='table' and #t==n)
 for k in pairs(t)do assert(nat(k) and k>0 and k<=n)end
end
return function(pin,read_line,hash_frame)
 local client=pin['unreal-p1']
 assert(pin.run:match('^[A-Za-z0-9]+$') and #pin.run<=32 and nat(pin.session) and pin.session>0)
 assert(nat(client.pid) and client.pid>0 and client.creation_token:match('^[1-9]%d+$'))
 local root=repo..'/target/codex-night-1226/W5/offscreen-'..pin.run..'/frames/'
 local serial,observed=0,0
 local function bound(r)
  assert(r.run==pin.run and r.session==pin.session and r.pid==client.pid and r.creation_token==client.creation_token,'wrong instance')
 end
 local function stamp(r,kind)
  bound(r)
  assert(r.kind==kind and r.serial==serial+1 and nat(r.observed_ms) and r.observed_ms>=observed,kind)
  serial,observed=r.serial,r.observed_ms
 end
 local function row(kind)
  local line=assert(read_line(),'missing '..kind)
  assert(type(line)=='string' and #line<=65536)
  local r=json.decode(line)
  stamp(r,kind)
  return r
 end
 local b=row('begin')
 assert(b.before_advance==true and b.pilot=='lane_v0' and b.size[1]==1280 and b.size[2]==720)
 array(b.size,2)
 local out={frames={},actions={},close={}}
 local phase,prev,first,damage,ids=1
 while phase<=3 do
  local seq=#out.frames+1
  assert(seq<=315)
  local prior=observed
  local f=row('frame')
  assert(f.seq==seq and f.file==root..seq..'.png' and f.ready==true and f.saved_layout==f.layout and f.uncovered==true and f.settled_hud==true)
  assert(f.reconnecting==false and f.terminated==false and f.players==10 and f.sha256==nil)
  assert(nat(f.layout) and f.layout>0 and f.advance==f.layout and nat(f.tick) and nat(f.authority))
  assert(nat(f.captured_ms) and f.captured_ms>=prior and f.captured_ms<=observed)
  assert(f.winner==1 or f.winner==2)
  assert(f.page==(phase==2 and 'damage' or 'score'))
  array(f.ids,10)
  for i,v in ipairs(f.ids)do assert(nat(v) and v>(f.ids[i-1] or 0))end
  ids=ids or table.concat(f.ids,',');assert(ids==table.concat(f.ids,','))
  local g=f.geometry
  bound(g)
  assert(g.layout==f.layout and g.advance==f.advance and g.seq==seq and g.page==f.page and g.map_id=='nobu')
  assert(g.mode=='direct' and g.touch==false and g.width==1280 and g.height==720 and g.units=='logical' and g.scale==1)
  assert(g.score==(phase~=2) and g.damage==(phase==2))
  for _,key in ipairs(tags)do
   local n=g.nodes[key];assert(n.visible==true and n.enabled==true);array(n.rect,4);array(n.clip,4)
  end
  if prev then
   assert(f.advance>prev.advance and f.tick>=prev.tick and f.authority>=prev.authority and f.winner==prev.winner)
   local dt=f.captured_ms-prev.captured_ms
   local dense=prev.captured_ms-first<10000 or f.page=='damage' or prev.page=='damage'
   assert(dt>0 and dt<=(dense and 250 or 1000),'capture gap')
  else
   first=f.captured_ms;out.tick=f.tick;out.winner=f.winner
  end
  f.sha256=hash_frame(f.file)
  assert(type(f.sha256)=='string' and #f.sha256==64 and f.sha256:match('^[0-9a-f]+$'))
  out.frames[seq]=f;prev=f
  if phase==2 then damage=damage or f.captured_ms end
  if f.captured_ms-(phase==2 and damage or first)>=(phase==3 and 60000 or 3000) then
   local a=row('action')
   assert(a.action_count==1 and a.tag==tags[phase] and a.source==f.serial and a.advance==f.advance+1 and a.layout==f.layout and a.clean==true and a.early==false)
   array(a.events,3)
   local r=g.nodes[a.tag].rect
   for i,kind in ipairs{'move','down','up'} do
    local e=a.events[i];stamp(e,kind)
    assert(e.laid==f.page and e.source==a.source and e.advance==a.advance and e.layout==a.layout and e.hit==a.tag)
    assert(e.button==(i==1 and 'none' or 'left') and e.x==r[1]+r[3]/2 and e.y==r[2]+r[4]/2)
    assert(e.action==(i==3 and (phase==3 and 'Leave' or 'Totals') or 'none'))
    assert(e.selected==(i==3 and (phase==1 and 'damage' or 'score') or f.page))
   end
   out.actions[phase]=a;phase=phase+1
  end
 end
 for i,kind in ipairs{'settled','closed','returned'}do out.close[i]=row(kind)end
 assert(out.close[1].advance==out.actions[3].advance and out.close[3].scope=='play_offscreen' and read_line()==nil)
 out.final_file=prev.file;out.leave_count=1;out.next_count=0
 return out
end
