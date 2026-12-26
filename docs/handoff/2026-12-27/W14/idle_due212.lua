-- Isolated release option. Preserve the ordinary Move draw, keep a copy of
-- the displaced Back only for this idle order. No knowledge of future waves.
local attach,release=assert(loadfile("target/codex-night-1226/W14/idle_pending.lua"))("adapter")
local _,project=assert(loadfile("target/codex-night-1226/W14/around193.lua"))("adapter")
local _,members=dofile("target/codex-night-1226/W18/trace18-shared.lua")
local function counts(missing)
  local q=1024
  local offset=missing==-6749 and 1 or missing==-6043 and -1 or 0
  local units={{101,-5563*q,-2493*q,0,2,2,1},{102,-7229*q,-2493*q,0,2,2,1},
    {103,-6396*q+offset,-3133*q+735137+(missing=="both" and 1 or 0),0,2,2,1}}
  local out={}
  for _,tx in ipairs{-6749,-6043} do
    local ids=members(units,tx,2)
    local _,n=ids:gsub("%d+","")
    assert(n==((tx==missing or missing=="both") and 1 or 2))
    out[tx]=n
  end
  return out
end
return function(k,px,py,a,b,ix,iy,away,first,step,dist,leg,walk,hypothetical)
  if k<267 or k>274 then return end
  local x,y=step(px,py,a,b,k)
  local function margin(sx,sy,tower)
    local dx=math.tointeger((tower and math.abs(sx-tower) or math.min(math.abs(sx+6749),math.abs(sx+6043)))*1024)
    local dy=math.tointeger((sy+3133)*1024)
    return dx*dx+dy*dy-839680*839680
  end
  local function preview(u,v,n,speed,tower)
    local sx,sy=x,y
    local m=dist(x,y,-6749,-3133)
    local raw=margin(x,y,tower)
    local entry,steps=nil,0
    for t=k+1,k+n do
      if dist(sx,sy,u,v)<=0.75 then break end
      steps=steps+1
      if speed then
        local gx,gy=first(sx,sy,u,v)
        local d=dist(sx,sy,gx,gy)
        local travel=(t*1024//60-(t-1)*1024//60)*math.tointeger(speed*1024)//1024
        if d*1024<=travel then sx,sy=gx,gy else
          sx=sx+(math.modf((gx-sx)*1024/d)*travel//1024)/1024
          sy=sy+(math.modf((gy-sy)*1024/d)*travel//1024)/1024
        end
      else sx,sy=step(sx,sy,u,v,t) end
      m=math.min(m,dist(sx,sy,-6749,-3133))
      raw=math.min(raw,margin(sx,sy,tower))
      if raw<=0 then entry=entry or t-k end
    end
    return m,dist(sx,sy,-6749,-3133),entry,dist(sx,sy,u,v)<=0.75,raw,steps
  end
  local function inspect(u,v,n,speed,tower)
    if margin(x,y,tower)<=0 then return "inside" end
    if margin(u,v,tower)<=0 then return "goal" end
    local _,_,_,done,raw=preview(u,v,n,speed,tower)
    if raw<=0 then return "path" end
    return done and "clear" or "unknown"
  end
  -- Scale the distance budget with current speed in the offline model.
  -- A bound is a diagnostic limit only. Never promote exhaustion to clear.
  local function paced(u,v,n,speed,tower)
    if speed<=0 then return "unknown" end
    return inspect(u,v,math.min(256,math.ceil(n*350/speed)),speed,tower)
  end
  local fallback={}
  if k==267 then
    for _,dy in ipairs{-80,-81,-104} do
      local u,v=ix+31,iy+dy
      local m,last,entry=preview(u,v,32)
      assert(preview(u,v,8)>820 and inspect(u,v,32)==(dy==-80 and "clear" or "goal"))
      assert(entry==({[-81]=12,[-104]=10})[dy])
      print("case edge",dy,m,last,entry,dist(u,v,-6749,-3133))
    end
  end
  for _,dx in ipairs{-149,-96,-95} do
    local u,v=ix+dx,iy+12
    local fx,fy=first(x,y,u,v)
    local m=preview(u,v,288-k)
    local function choose(inherited,same,queued,covered,valid,speed,uncovered,delay)
      speed=speed or 350
      local p={kind="Move",origin="fidget",target="Move",due=k}
      local old={kind="Back",hero=10,line=90,target="Back"}
      attach(p,inherited and old or nil,{hero=10,line=90})
      local at={hero=10,line=same and 90 or 91,queued=queued,towers={},
                valid_back=valid,ground=true,credit=24+k-234,tick=k,free=248}
      local positions={A=-6043,B=-6749}
      local count=counts(not covered and (uncovered or -6749))
      if delay then
        p.due=k-1
        assert(not release(p,{tick=k-1,free=248,credit=39},error) and p.back)
        at.credit=40
      end
      for id,tx in pairs(positions) do
        local gap,_,_,along,len=project(px,py,a,b,tx)
        at.towers[id]={id=id,tick=k,wave=count[tx],
                       cross=len>60 and len<=1300 and along>0 and gap<=880}
      end
      return release(p,at,function(target,id)
        if target=="Move" then return paced(u,v,64,speed,positions[id]) end
        fallback[speed]=fallback[speed] or paced(away[1],away[2],128,speed)
        return fallback[speed]
      end)
    end
    local key=choose(true,true,false,false,true)
    if k==271 and dx==-96 then
      for _,speed in ipairs{175,350} do
        local _,_,entry=preview(u,v,60,speed,-6749)
        assert(k+entry==(speed==175 and 282 or 277))
        assert(choose(true,true,false,false,true,speed,-6749,true)=="Back")
        assert(choose(true,true,false,false,true,speed,-6043,true)=="Move")
      end
    end
    for _,args in ipairs{{false,true,false,false,true},{true,false,false,false,true},
        {true,true,true,false,true},{true,true,false,true,true},{true,true,false,false,false}} do
      assert(choose(table.unpack(args))=="Move")
    end
    print("case idle212",k,dx,fx,fy,m,key)
    assert((key=="Back")== (m<=820))
    if k==270 then
      if dx==-96 then
        for _,speed in ipairs{100,133,140} do
          local selected,why=choose(true,true,false,false,true,speed)
          local _,_,at=preview(u,v,40,speed,-6749)
          assert(at==({[100]=22,[133]=17,[140]=16})[speed])
          assert(selected=="Move" and why=="back_unknown")
          local _,_,_,done,r,steps=preview(away[1],away[2],420,speed)
          local _,_,_,other,delta,count=preview(hypothetical[1],hypothetical[2],420,speed)
          assert(done and other and r>0 and delta>0 and steps>256)
          print("case limited",speed,at,selected,why,steps,count,hypothetical[1],hypothetical[2])
        end
        local m,last,entry=preview(u,v,8)
        assert(m<=820 and last>820 and entry==7 and dist(u,v,-6749,-3133)>860)
        print("case edge",dx,m,last,entry)
        for _,speed in ipairs{350,300,280,246,245,240,201,200,175} do
          local early=preview(u,v,8,speed)
          local minimum,final,at,_,raw=preview(u,v,60,speed)
          if speed==245 then assert(minimum==820 and not at and raw==1530577) end
          if speed==246 then assert(at==9 and raw<0) end
          if speed==200 then assert(raw>0) elseif speed==201 then assert(raw<0) end
          if speed==350 then assert(early==m) end
          if speed==175 then
            assert(at==13 and inspect(u,v,8,speed)=="unknown" and inspect(u,v,60,speed)=="path")
            assert(inspect(away[1],away[2],128,speed)=="unknown")
            assert(paced(away[1],away[2],128,speed)=="clear")
            assert(paced(u,v,64,0)=="unknown")
          elseif speed==240 then assert(inspect(u,v,60,speed)=="clear") end
          local sent=choose(true,true,false,false,true,speed)
          dofile("target/codex-night-1226/W14/idle_dice.lua")(choose,speed,at and "Back" or "Move")
          assert(choose(true,true,false,false,true,speed,-6043)=="Move")
          assert(choose(true,true,false,false,true,speed,"both")==sent)
          assert(choose(true,true,false,true,true,speed)=="Move")
          assert(sent==(at and "Back" or "Move"))
          print("case release",speed,at,raw,sent,fallback[speed])
          print("case edge speed",speed,early,minimum,final,at,raw)
        end
      end
      assert(py*1024==-2386368 and y*1024==-2392668)
      assert((key=="Move")== (dx==-95))
      if dx==-95 then assert(fx==u and fy==v) else assert(fx==-6528 and fy==-2368) end
      local sx,sy=x,y
      local tx,ty,rx,ry,entry
      for t=271,304 do
        local d=dist(sx,sy,-6749,-3133)
        if t==276 or t==288 then
          local cx,cy=leg(sx,sy)
          local gx,gy=walk(sx,sy,cx,cy,2,1)
          assert(d<=(t==276 and 860 or 940) and dist(sx,sy,-6043,-3133)>880)
          assert(not tx or dist(tx,ty,gx,gy)<=140)
          local r=sx+math.modf((sx+6749)*1024/d)*192/1024
          local s=sy+math.modf((sy+3133)*1024/d)*192/1024
          local nx,ny=walk(sx,sy,r,s,2,1)
          local hx,hy=first(sx,sy,gx,gy)
          local ox,oy=first(sx,sy,r,s)
          print("case proof",dx,t,hx,hy,ox,oy,(hx-sx)*(sx+6749)+(hy-sy)*(sy+3133))
          assert(nx==r and ny==s and (not rx or dist(rx,ry,nx,ny)<=140))
          for _,tower in ipairs{-6043,-6749} do
            assert(dist(nx,ny,tower,-3133)>940)
            assert((ox-sx)*(sx-tower)+(oy-sy)*(sy+3133)>0)
          end
          print("case radial",dx,t,nx,ny,nx==r and ny==s,rx and dist(rx,ry,nx,ny))
          rx,ry=nx,ny
          print("case next",dx,t,d,dist(sx,sy,-6043,-3133),gx,gy,tx and dist(tx,ty,gx,gy))
          tx,ty=gx,gy
        end
        if t>=292 and d<=820 then entry=t;break end
        if t==292 then
          local ax,ay=sx,sy
          local minimum=d
          for j=292,316 do
            ax,ay=step(ax,ay,rx,ry,j)
            minimum=math.min(minimum,dist(ax,ay,-6749,-3133),dist(ax,ay,-6043,-3133))
          end
          print("case radial min",dx,d,minimum,dist(ax,ay,-6749,-3133))
          assert(minimum>820 and dist(ax,ay,-6749,-3133)>940)
        end
        if t<=291 then
          if dist(sx,sy,u,v)>0.75 then sx,sy=step(sx,sy,u,v,t) end
        else sx,sy=step(sx,sy,tx,ty,t) end
      end
      assert(entry==({[-149]=296,[-96]=301,[-95]=303})[dx])
    end
  end
end
