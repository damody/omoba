-- Hero spotlight stage for a hero whose abilities cross a long way (A14 前田利家): the usual 240 spacing
-- along y, on a clear run (x -300, y -650 to 1200, 300 or more from every tree and cliff), so a 1400 move stays
-- on flat ground, out of reach of every tower. The death's stand-ins strike whoever comes near, so they
-- stand 800 off that run, where the recorder's LANE_DEATH_AT walks the hero; the ally is off the run too,
-- within sight of the death, so its enemies stay seen once the hero is down. Server-owned recipe data only.
local source=debug.getinfo(1,'S').source:sub(2)
local dir=assert(source:match('^(.*)[/\\]'))
local stage=assert(loadfile(dir..'/moba_hero_spotlight.lua'))()
local places=stage.showcase.placements
places['1']={-300,500}
places['6']={-300,260}
places['2']={-560,130} -- lower left: straight below the stand-in it covered its legs
places['7']={-1000,230}
places['8']={-1000,570}
places['9']={-1120,600}
-- On the run: what stops the stand-in a14 衝擊槍 flies. Held, never striking, so the hero can walk up to it.
places['10']={-300,-250}
stage.showcase.strike_players={7,8,9}
return stage
