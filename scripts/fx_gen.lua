-- Generated effects: DreamFX text for omfue/DFX/Omoba/VFX/Gen and DreamShader instances for omfue/DShader/Omoba/VFX/Gen,
-- from the specs in scripts/fx_gen/. The layering follows the ALICE effect library (docs/character_pipeline/vfx-generator-pipeline.md).
--
--   tools\lua\lua.exe scripts\fx_gen.lua --write [ID ...]   write the text (all ids when none is given)
--   tools\lua\lua.exe scripts\fx_gen.lua --check            the text on disk is what the specs give
--   tools\lua\lua.exe scripts\fx_gen.lua --list             ids, systems and the cues that play them
--
-- A system with scripts/fx_gen/tuning/<system>.lua gets those values last (fx_gen/tune.lua; the editor service writes them).
-- A tuned path the specs no longer have fails the run and is named.
--
-- Building the assets is dream_assets.lua's (fx build -File=..., shader compile -Source=...; ensure builds anything stale).
-- The cue rows are fx_family.lua --ini's, which reads scripts/fx_gen/registry.lua.
local source = debug.getinfo(1, "S").source:sub(2)
local scripts_dir = assert(source:match("^(.*)[/\\]"))
package.path = scripts_dir .. "/?.lua;" .. package.path
local b = require("_bootstrap")
local path = b.lib("path")
local L = require("fx_gen.lib")
local EFFECTS = require("fx_gen.effects")
local INSTANCES = require("fx_gen.instances")
local HDR = require("fx_gen.hdr_check")
local TUNE = require("fx_gen.tune")
local tints_cache
local function hdr_tints()
  tints_cache = tints_cache or HDR.ini_tints(path.read(path.join(b.root, "omfue/Config/DefaultGame.ini"), true))
  return tints_cache
end

local M = {}
M.DFX = "omfue/DFX/Omoba/VFX/Gen"
M.DSHADER = "omfue/DShader/Omoba/VFX/Gen"

local function sorted(t) local k = {} for n in pairs(t) do k[#k + 1] = n end table.sort(k) return k end

function M.instance_text(name, row)
  local lines = { ("/// @name %sMI_gen_%s"):format(L.GEN, name), ('#pragma instance(Parent = "/Game/Omoba/VFX/Fx/%s")'):format(row.parent), "" }
  for _, k in ipairs(sorted(row.scalars)) do lines[#lines + 1] = ("uniform float %s = %s;"):format(k, ("%.7g"):format(row.scalars[k])) end
  -- row.texture is the parent's Tex; row.textures names any other texture parameters (M_OmFxShape's Noise).
  local tex = {}
  if row.texture then tex.Tex = row.texture end
  for k, v in pairs(row.textures or {}) do tex[k] = v end
  for _, k in ipairs(sorted(tex)) do
    lines[#lines + 1] = ("/// @default /Game/Omoba/VFX/Fx/Textures/%s.%s"):format(tex[k], tex[k])
    lines[#lines + 1] = ("uniform Texture2D %s;"):format(k)
  end
  return table.concat(lines, "\n") .. "\n"
end

-- The colour tints the cues play a system with.
function M.tints(system) return hdr_tints()[system] end

-- file (repo-relative) -> text. `untuned`: what the specs give, without the tuning files.
function M.files(ids, untuned)
  local out, systems, problems = {}, {}, {}
  for _, name in ipairs(sorted(INSTANCES)) do out[M.DSHADER .. "/MI_gen_" .. name .. ".dsi"] = M.instance_text(name, INSTANCES[name]) end
  for _, id in ipairs(ids or sorted(EFFECTS)) do
    local text = assert(EFFECTS[id], "no effect " .. id)(L)
    local name = assert(text:match('System%(Name="[^"]-/([^/"]+)"'), id)
    -- HDR (method 7.6 rule 8): the heroes in hdr_check.CAPPED have every colour over 1.8 scaled down whole.
    local hero = name:match("^NS_gen_([abc]%d%d)") or name:match("^NS_gen_cast_([abc]%d%d)")
    if (hero and HDR.CAPPED[hero]) or HDR.CAPPED_SYSTEMS[name] then text = HDR.cap(text, hdr_tints()[name]) end
    if not untuned then text = TUNE.tuned(b.root, name, text, M.tints(name), problems) end
    systems[name] = true
    out[M.DFX .. "/" .. name .. ".dfs"] = text
  end
  if not ids and not untuned then
    for _, name in ipairs(TUNE.systems(b.root)) do
      if not systems[name] then problems[#problems + 1] = "調校 " .. name .. "：沒有這個生成的特效" end
    end
  end
  if #problems > 0 then error(table.concat(problems, "\n"), 0) end
  return out
end

if (...) ~= "fx_gen" and arg and arg[0] and arg[0]:match("fx_gen%.lua$") then
  local mode, ids = arg[1], {}
  for i = 2, #arg do ids[#ids + 1] = arg[i] end
  if mode == "--write" then
    for file, text in pairs(M.files(#ids > 0 and ids or nil)) do
      local full = path.join(b.root, file)
      local old = path.is_file(full) and path.read(full, true) or nil
      if old ~= text then path.write(full, text, true, true); print("wrote " .. file) end
    end
  elseif mode == "--check" then
    local bad = 0
    for file, text in pairs(M.files()) do
      local full = path.join(b.root, file)
      if not path.is_file(full) or path.read(full, true):gsub("\r\n", "\n") ~= text then print("stale: " .. file); bad = bad + 1 end
    end
    print(bad .. " stale file(s)")
    os.exit(bad == 0 and 0 or 1)
  elseif mode == "--list" then
    local registry = require("fx_gen.registry")
    for _, cue in ipairs(sorted(registry)) do print(cue, registry[cue].system, registry[cue].scale) end
  else
    io.stderr:write("usage: fx_gen.lua --write [ID ...] | --check | --list\n"); os.exit(2)
  end
end
return M
