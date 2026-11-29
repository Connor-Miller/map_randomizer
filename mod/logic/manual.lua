-- Manual steps: things the logic treats as always doable once reached (the
-- Unown puzzles, the Goldenrod switch puzzle) but a driver cannot do by
-- walking. A key area with `manual = true` in logic/catalog.lua is one; the
-- names it grants open gates (catalog patches or obstacles) somewhere.
--
-- Pure functions over a world from logic/world.lua (or logic/seed.lua's
-- Seed.world). For the bridge:
--
--   Manual.steps(world)
--     -> { { id, label, map, x, y, panel = { x, y, facing }?, grants, note } }
--   Manual.forRequirement(world, req)
--     -> list of step ids whose grants the requirement mentions
--   Manual.forCell(world, mapId, x, y)
--     -> list of step ids gating that cell: stepping onto it, or taking the
--        warp on it (e.g. RUINS_OF_ALPH_OMANYTE_CHAMBER (3,3), the pit that
--        opens after UNOWN_PUZZLE_OMANYTE)
--   Manual.forRoute(world, cells)
--     -> ordered, de-duplicated list of step ids crossed by a route given as
--        { { map = id, x = n, y = n }, ... } (the cells it steps on, warp
--        tiles included)
--
-- A route that crosses a step needs the step done first: stop there with
-- manual_step and hand over at the step's map and panel.

local req = ...
if type(req) ~= "function" then req = require end
local Req = req("logic.req")

local Manual = {}

local function index(world)
  if world.manualIndex then return world.manualIndex end
  local byName, list = {}, {}
  for _, k in ipairs(world.keyAreas) do
    if k.manual then
      list[#list + 1] = k
      for _, g in ipairs(k.grants or {}) do
        byName[g] = byName[g] or {}
        table.insert(byName[g], k.id)
      end
    end
  end
  -- cell gates: map -> "x,y" -> requirement
  local cells = {}
  for mapId, gates in pairs(world.cellGates or {}) do
    local m = {}
    for _, g in ipairs(gates) do
      local r = world.obstacleReq[g.id]
      if r ~= nil then m[g.x .. "," .. g.y] = r end
    end
    cells[mapId] = m
  end
  world.manualIndex = { byName = byName, list = list, cells = cells }
  return world.manualIndex
end

function Manual.steps(world)
  local out = {}
  for _, k in ipairs(index(world).list) do
    out[#out + 1] = { id = k.id, label = k.label or k.id, map = k.map, x = k.x, y = k.y,
      panel = k.panel, grants = k.grants, note = k.note }
  end
  return out
end

function Manual.forRequirement(world, r)
  local byName = index(world).byName
  local out, seen = {}, {}
  for _, name in ipairs(Req.names(r)) do
    for _, id in ipairs(byName[name] or {}) do
      if not seen[id] then seen[id] = true; out[#out + 1] = id end
    end
  end
  return out
end

function Manual.forCell(world, mapId, x, y)
  local m = index(world).cells[mapId]
  local r = m and m[x .. "," .. y]
  if r == nil then return {} end
  return Manual.forRequirement(world, r)
end

function Manual.forRoute(world, cells)
  local out, seen = {}, {}
  for _, c in ipairs(cells or {}) do
    for _, id in ipairs(Manual.forCell(world, c.map, c.x, c.y)) do
      if not seen[id] then seen[id] = true; out[#out + 1] = id end
    end
  end
  return out
end

return Manual
