-- Validate W18 draw18 rows for one fidget borrowing a Back deadline.
return function(rows,player,entity,proposal,waits,sent)
  local expected={{proposal,"idle",3},{proposal,"propose",2}}
  for _,tick in ipairs(waits) do expected[#expected+1]={tick,"release",0} end
  expected[#expected+1]={sent,"release",1}
  assert(#rows==#expected,"draw rows incomplete")
  local last
  for i,row in ipairs(rows) do
    local pid,actor,tick,phase,before,after=row:match(
      "draw18 pid=(%d+) entity=(.-) decision=(%d+) phase=(%a+) before=(%d+) after=(%d+)$")
    local e=expected[i]
    assert(tonumber(pid)==player and actor==entity and tonumber(tick)==e[1] and phase==e[2],"draw row identity")
    before,after=tonumber(before),tonumber(after)
    assert(after-before==e[3],"draw count")
    -- Thinking can consume draws between decision ticks.
    if last then assert(before>=last and (i~=2 or before==last),"draw counter continuity") end
    last=after
  end
  return last
end
