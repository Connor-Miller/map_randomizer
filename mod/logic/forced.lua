-- Static and forced battles for drivers (ADR 0010). The data is
-- catalog.staticBattles; this adds where each one stands in the world's
-- region graph and what level it will be.
--
--   Forced.forMap(world, mapId)  -> the battles that start on their own on
--     that map (a scene or a coord event), each a copy of the catalog row
--     { id, map, x?, y?, species, level, label, forced, escape, flag?,
--       requires? } plus nodes = { world node ids } and region = the first
--     node's region number when the row has a cell.
--     `level` is the vanilla level; the scaled one is
--     Scaling.preview("static", nil, { row }, badges, pokemon) or
--     Forced.levelAt(row, badges).
--   Forced.all(world)            -> every static battle, forced or not
--   Forced.levelAt(row, badges)  -> the level the battle has at that count
--   Forced.guardKeys(maps, guards) -> { [scriptKey] = guard } for
--     catalog.sceneGuards, from the native map tables (scene scripts by
--     scene number, coord events by cell), plus a list of guard ids not found
--   Forced.guardHolds(guard, getFlag) -> true while the guard makes its
--     script wait

local req = ...
if type(req) ~= "function" then req = require end
local Scaling = req("logic.scaling")

local Forced = {}

local function placed(world, row)
  local out = {}
  for k, v in pairs(row) do out[k] = v end
  if row.x and row.y and world and world.nodesAt then
    out.nodes = world.nodesAt(row.map, row.x, row.y)
    local n = out.nodes[1]
    out.region = n and world.nodes[n] and world.nodes[n].region or nil
  end
  return out
end

local function rows(world)
  local catalog = world and world.catalog or req("logic.catalog")
  return catalog.staticBattles or {}
end

function Forced.all(world)
  local out = {}
  for _, row in ipairs(rows(world)) do out[#out + 1] = placed(world, row) end
  return out
end

function Forced.forMap(world, mapId)
  local out = {}
  for _, row in ipairs(rows(world)) do
    if row.forced and row.map == mapId then out[#out + 1] = placed(world, row) end
  end
  return out
end

function Forced.levelAt(row, badges)
  return Scaling.staticLevel(row.species, badges)
end

function Forced.guardKeys(maps, guards)
  local keys, missing = {}, {}
  for _, g in ipairs(guards or {}) do
    local def = maps and maps[g.map]
    local key
    if def and g.scene and type(def.sceneScripts) == "table" then
      for _, s in pairs(def.sceneScripts) do
        if type(s) == "table" and s.sceneId == g.scene then key = s.scriptKey or s.script end
      end
    elseif def and g.x then
      for _, ev in ipairs(def.coordEvents or {}) do
        if ev.x == g.x and ev.y == g.y then key = ev.scriptKey end
      end
    end
    if key ~= nil then keys[key] = g else missing[#missing + 1] = g.id end
  end
  return keys, missing
end

function Forced.guardHolds(g, getFlag)
  return (getFlag(g.flag) == true) ~= g.is
end

return Forced
