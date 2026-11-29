-- Manual steps: things the logic treats as always doable once reached (the
-- Unown puzzles, the Goldenrod switch puzzle) but a driver cannot do by
-- walking. A key area with `manual = true` in logic/catalog.lua is one; the
-- names it grants open gates (catalog patches or obstacles) somewhere.
--
-- Pure functions over a world from logic/world.lua (or logic/seed.lua's
-- Seed.world). For the bridge:
--
--   Manual.steps(world)
--     -> { { id, label, map, x, y, panel = { x, y, facing }?, grants, note,
--            solved, sequence? } }
--        solved: the event flag(s) that mean the step is done, as a
--        requirement over flag names (a name, a list = all, { any = ... })
--        sequence: for the switch puzzle, the switches in order
--        { reset = text, { flag, x, y, facing, label }, ... }
--   Manual.solved(world, id, getFlag) -> true / false (nil: unknown id or no
--     solved flags). getFlag(name) -> true when the event flag is set.
--     UG_SWITCHES is solved when the shutters on the path from the switches
--     to the warehouse door are open (EVENT_DOOR_<n>_OPEN), whatever order
--     the switches were flipped in.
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
--   Manual.talkBlockers(world, mapId?) -> catalog.talkBlockers rows (on that
--     map): { id, map, x, y, gone, talkFrom = { { x, y, facing } }, label }.
--     A person in a passage who leaves once talked to; the logic counts the
--     cell as open. Skip a row once getFlag(row.gone) is set.
--
--   Manual.boulders(world, mapId?) -> the Strength boulder puzzles, one per
--     map: { id, map, kind, boulders, note? }
--       kind "hole": boulders that must go down a hole to change the floor
--         below (Ice Path B1F, Blackthorn Gym 2F). Each boulder is
--         { x, y, hole = { x, y }, done = flag, grants = { names } }:
--         x, y its start cell, done the event flag set when it has fallen.
--       kind "path": boulders that only stand in the way (Cianwood Gym,
--         Union Cave B1F, Mt. Mortar, ...). Each is { x, y, req }: the logic
--         needs req (STRENGTH) to cross its cell. No flag marks them done;
--         the engine puts them back when the map reloads.
--     note: catalog.boulderNotes (push order and the like).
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
      panel = k.panel, grants = k.grants, note = k.note, solved = k.solved, sequence = k.sequence }
  end
  return out
end

function Manual.solved(world, id, getFlag)
  for _, k in ipairs(index(world).list) do
    if k.id == id then
      if k.solved == nil then return nil end
      local has = {}
      for _, name in ipairs(Req.names(k.solved)) do has[name] = getFlag(name) == true end
      return Req.eval(k.solved, has) == true
    end
  end
  return nil
end

function Manual.boulders(world, mapId)
  local byMap, order = {}, {}
  local function puzzle(map, kind)
    local key = map .. "|" .. kind
    local p = byMap[key]
    if not p then
      p = { id = map .. (kind == "hole" and ":holes" or ":path"), map = map, kind = kind, boulders = {},
        note = world.catalog.boulderNotes and world.catalog.boulderNotes[map] or nil }
      byMap[key] = p
      order[#order + 1] = key
    end
    return p
  end
  for _, k in ipairs(world.keyAreas) do
    if k.hole and (mapId == nil or k.map == mapId) then
      local p = puzzle(k.map, "hole")
      p.boulders[#p.boulders + 1] = { x = k.x, y = k.y, hole = k.hole, done = k.done, grants = k.grants, id = k.id }
    end
  end
  local inHole = {}
  for _, p in pairs(byMap) do
    for _, b in ipairs(p.boulders) do inHole[p.map .. "@" .. b.x .. "," .. b.y] = true end
  end
  for map, gates in pairs(world.cellGates or {}) do
    if mapId == nil or map == mapId then
      for _, g in ipairs(gates) do
        if g.id:find("^boulder:") and not inHole[map .. "@" .. g.x .. "," .. g.y] then
          local p = puzzle(map, "path")
          p.boulders[#p.boulders + 1] = { x = g.x, y = g.y, req = world.obstacleReq[g.id] }
        end
      end
    end
  end
  table.sort(order)
  local out = {}
  for _, key in ipairs(order) do
    local p = byMap[key]
    table.sort(p.boulders, function(a, b) if a.y ~= b.y then return a.y < b.y end return a.x < b.x end)
    out[#out + 1] = p
  end
  return out
end

function Manual.talkBlockers(world, mapId)
  local out = {}
  for _, b in ipairs(world.catalog and world.catalog.talkBlockers or {}) do
    if mapId == nil or b.map == mapId then out[#out + 1] = b end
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
