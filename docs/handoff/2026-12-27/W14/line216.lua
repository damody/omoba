-- Conditional only: hold_the_line reached without any earlier priority.
local w="target/codex-night-1226/W14/"
local dueCheck=(...=="due") and dofile(w.."back_due.lua")
local later,_,_,early=assert(loadfile(w.."corner155.lua"))("late")
local walk,project=assert(loadfile(w.."around193.lua"))("adapter")
local _,_,dist,leg,step,first=assert(loadfile(w.."late_escape.lua"))("samples")
local team=dofile("scripts/lua_data/templates/nobu_map.lua")({}).teams.badguys
local lane=team.lanes.bot.waypoints
local len={0}
for i=2,#lane do len[i]=len[i-1]+dist(lane[i-1][1],lane[i-1][2],lane[i][1],lane[i][2]) end
local function locate(x,y)
  local at,off=0,math.huge
  for i=2,#lane do
    local a,b=table.unpack(lane[i-1])
    local dx,dy=lane[i][1]-a,lane[i][2]-b
    local f=math.min(1024,math.max(0,math.floor(((x-a)*dx+(y-b)*dy)*1024/(dx^2+dy^2))))
    local d=dist(x,y,a+dx*f/1024,b+dy*f/1024)
    if d<off then at,off=len[i-1]+math.floor((len[i]-len[i-1])*f)/1024,d end
  end
  return at,off
end
local function point(p)
  for i=2,#lane do
    if p<=len[i] then
      local frac=math.floor((p-len[i-1])*1024/(len[i]-len[i-1]))/1024
      local a,b=table.unpack(lane[i-1])
      return a+(lane[i][1]-a)*frac,b+(lane[i][2]-b)*frac
    end
  end
end
local tower=0
for _,list in ipairs{team.towers,team.general_towers} do
  for _,t in ipairs(list) do
    local s,off=locate(table.unpack(t.position))
    if off<=900 then tower=math.max(tower,s) end
  end
end
local rows={}
for t=213,217 do
  rows[#rows+1]={early,t}
  if t>=216 then rows[#rows+1]={later,t} end
end
for _,sample in ipairs(rows) do
  local path,t=table.unpack(sample)
  local x,y=table.unpack(path[t])
  local own,offset=locate(x,y)
  local base=math.max(tower-150,math.min(own,math.floor(len[#len]*512)/1024+150))
  for _,tx in ipairs{-6749,-6043} do
    local at,d=locate(tx,-3133)
    if d<=900 then base=math.min(base,at-1120) end
  end
  local u,v=point(base)
  assert(dist(x,y,u,v)>1500 and own-locate(u,v)>1300 and offset<800)
  local a,b=point(own-1150)
  local c,d=leg(x,y)
  assert(c==a and d==b)
  -- B disclosed, A optional. A already out of vision in some cases.
  local z,r=walk(x,y,c,d,2,0)
  assert(z==c and r==d)
  local ax,ay=walk(x,y,c,d,0,0)
  assert(ax==z and ay==r)
  local ex,ey=table.unpack(path[218])
  local distance=dist(ex,ey,z,r)
  local function blocked(tx,visible,wave)
    local nearest,_,_,along=project(ex,ey,z,r,tx)
    return visible and distance>60 and distance<=1300 and along>0 and nearest<=880 and wave<2
  end
  for _,tx in ipairs{-6043,-6749} do
    assert(blocked(tx,true,0) and blocked(tx,true,1) and not blocked(tx,true,2) and not blocked(tx,false,0))
  end
  for mask=0,3 do
    for a=0,2 do for b=0,2 do
      local veto=blocked(-6043,mask&1~=0,a) or blocked(-6749,mask&2~=0,b)
      assert(veto==((mask&1~=0 and a<2) or (mask&2~=0 and b<2)))
    end end
  end
  print("case line",path==early and "C13+" or "C12",t,z,r,distance)
  -- Empty pending, no reveal by other sources after the towers leave vision.
  local due=t+18
  local sx,sy=table.unpack(path[due])
  for rethink=t+10,t+14 do
    local rx,ry=table.unpack(path[rethink])
    local a,b=leg(rx,ry)
    assert(dist(a,b,z,r)<140)
    assert(dist(rx,ry,-6043,-3133)>1000)
    if path==later then
      local cx,cy=walk(rx,ry,a,b,2,0)
      print("case cached",rethink,dist(rx,ry,-6749,-3133),cx,cy,dist(cx,cy,z,r))
      assert(cx==a and cy==b)
    end
    assert(dist(sx,sy,a,b)<1300)
    local gap,_,_,along=project(sx,sy,a,b,-6749)
    assert(gap<=880 and along>0)
    local px,py=table.unpack(path[due+1])
    local fx,fy=first(px,py,a,b)
    if rethink==t+12 then
      local visible,enter,latch
      local backX,backY,idleX,idleY
      local alternatives={}
      for k=due+1,315 do
        local d=dist(px,py,-6749,-3133)
        if d<=1000 then visible=visible or k end
        if d<=860 then latch=latch or k end
        if path==later and t==216 and (k%12==0 or k>=262 and k<=266) then
          local nx,ny=leg(px,py)
          local aa,bb=nx,ny
          if visible and k>=visible+1 then aa,bb=walk(px,py,nx,ny,k>=264 and 0 or 2,0) end
          local diff=dist(a,b,aa,bb)
          if k==264 then
            idleX,idleY=px,py
            dofile(w.."shared208.lua")(px,py,base,locate,point,dist,project,walk,a,b)
          end
          if k<276 then
            assert(dist(px,py,u,v)>1500 and (diff<=140)==(k<266))
            if k>=252 then
              local oldGap,_,_,oa=project(px,py,a,b,-6749)
              local newGap,_,_,na=project(px,py,aa,bb,-6749)
              assert(oldGap<=880 and newGap<=880 and oa>0 and na>0 and dist(px,py,aa,bb)<=1300)
              local d=dist(px,py,a,b)
              local x=px-math.modf((a-px)*1024/d)/2
              local y=py-math.modf((b-py)*1024/d)/2
              local tx,ty=walk(px,py,x,y,k==252 and 2 or 0,0)
              assert(tx==x and ty==y)
              local gx,gy=first(px,py,x,y)
              assert((gx-px)*(a-px)+(gy-py)*(b-py)<0)
              if k==252 or k==264 then backX,backY=x,y end
              alternatives[k]={x,y}
              print("case back",k,x,y,gx,gy)
            end
          end
          print("case active",k,d,dist(px,py,-6043,-3133),aa,bb,diff)
        end
        if backX and k>=267 and k<=275 then
          if dueCheck then dofile(w.."idle_due212.lua")(k,px,py,a,b,idleX,idleY,alternatives[252],first,step,dist,leg,walk,alternatives[264]) end
          for _,dy in ipairs{-145,-70,70} do
            local tx,ty=walk(idleX,idleY,idleX,idleY+dy,2,2)
            assert(ty==idleY+dy and dist(idleX,idleY,tx,ty)>=70)
            local x,y=step(px,py,a,b,k)
            local minimum=dist(x,y,-6749,-3133)
            local firstIn=minimum<=820 and k+1 or nil
            for s=k+1,288 do
              if dist(x,y,tx,ty)>0.75 then x,y=step(x,y,tx,ty,s) end
              local gap=dist(x,y,-6749,-3133)
              minimum=math.min(minimum,gap)
              if gap<=820 then firstIn=firstIn or s+1 end
            end
            if k==267 or k>=274 then print("case idle",dy,k,firstIn,minimum) end
            assert(firstIn==((dy<0 or k==275) and 276 or nil))
            local outward=alternatives[252]
            local function retain(active,pending,queued,contact)
              return active and pending=="Back" and not queued and not contact and
                     dist(tx,ty,-6749,-3133)<=820
            end
            assert(retain(true,"Back",false,false)==(dy<0))
            assert(not retain(false,"Back",false,false) and not retain(true,"Line",false,false))
            assert(not retain(true,"Back",true,false) and not retain(true,"Back",false,true))
            local hx,hy=first(idleX,idleY,table.unpack(outward))
            assert((hx-idleX)*(a-idleX)+(hy-idleY)*(b-idleY)<0)
          end
          if dueCheck then dueCheck(k,px,py,a,b,backX,backY,dist,project) end
          local function crosses(tx,gx,gy)
            local gap,_,_,along=project(px,py,gx,gy,tx)
            return along>0 and gap<=880
          end
          for _,rethink in ipairs{252,262,263,264,265,266} do
            local mx,my=table.unpack(alternatives[rethink])
            assert(crosses(-6749,a,b) and not crosses(-6749,mx,my) and not crosses(-6043,mx,my))
            assert((a-px)*(mx-px)+(b-py)*(my-py)<0)
            if rethink==252 then
              local x,y=step(px,py,a,b,k)
              local smallest=dist(x,y,-6749,-3133)
              for s=k+1,288 do
                x,y=step(x,y,mx,my,s)
                smallest=math.min(smallest,dist(x,y,-6749,-3133))
              end
              assert((smallest>820)==(k<=274))
            end
          end
          local x,y=step(px,py,a,b,k)
          local minimum=dist(x,y,-6749,-3133)
          for s=k+1,288 do
            x,y=step(x,y,backX,backY,s)
            minimum=math.min(minimum,dist(x,y,-6749,-3133))
          end
          print("case back minimum",minimum)
          assert((minimum>820)==(k<=274))
        end
        if d<=820 then enter=k;break end
        px,py=step(px,py,a,b,k)
      end
      assert(visible and enter and visible<enter and latch+15>enter)
      print("case fresh",path==early and "C13+" or "C12",t,rethink,due,a,b,fx,fy,visible,latch,enter)
    end
  end
end
for draw=0,1023 do
  local ms=(360*(660+draw*1160//1000)+999)//1000
  assert(((ms*60+999)//1000<=22)==(draw<=307))
end
for _,path in ipairs{early,later} do
  for t=213,219 do
    local x,y=table.unpack(path[t])
    assert((dist(x,y,-6749,-3133)>1000)==(path==early and t>=216))
    print("case view",path==early and "C13+" or "C12",t,dist(x,y,-6043,-3133),dist(x,y,-6749,-3133))
  end
end
