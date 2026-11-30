-- Doors: the pairing unit for the shuffle (CONTEXT.md).
--
-- A door is a run of warp tiles on one map that lead to the same destination
-- map and touch each other (both tiles of a mat, both tiles of a gate's
-- opening). Every door is classified as pairable or fixed. A fixed door keeps
-- its vanilla destination and the logic counts it as a fixed edge.
--
-- Reasons a door is fixed (see docs/logic.md for the list in prose):
--
--   return        a tile uses destWarp 0xff (the remembered return warp)
--   return_map    the door is on, or leads to, a map that depends on 0xff
--                 (Pokemon Center 2F, the link rooms, the elevators); the
--                 hook cannot fix the return bookkeeping, so they stay vanilla
--   one_way       a pit/hole, or a door that never fires (arrival-only floor)
--                 or whose partner never fires
--   asymmetric    the vanilla partner does not point back at this door
--   no_partner    the destination warp is out of range
--   out_of_scope  on, or leading to, a map the chosen scope leaves out (ADR 0007)
--   excluded      on a map the catalog keeps out of the pool (catalog.excludedMaps)
--   partner_fixed the vanilla partner is fixed for one of the reasons above
--   scripted      named in catalog.fixedDoors, or a tile sits in a block a map script changes (a hidden
--                 staircase): arriving there before the change would put the
--                 player inside a wall

local req = ...
if type(req) ~= "function" then req = require end
local C = req("logic.collision")

local Doors = {}

local RETURN = 0xff

local function collAt(def, tileset, x, y)
  local bx, by = math.floor(x / 2), math.floor(y / 2)
  if bx < 0 or by < 0 or bx >= def.width or by >= def.height then return 0xff end
  local id = def.blocks[by * def.width + bx + 1] or 0
  local q = tileset and tileset.collision and tileset.collision[id + 1]
  if not q then return 0xff end
  return q[(y % 2) * 2 + (x % 2) + 1] or 0xff
end

local function sortedIds(maps)
  local ids = {}
  for id, def in pairs(maps) do
    if type(def) == "table" and def.warps then ids[#ids + 1] = id end
  end
  table.sort(ids)
  return ids
end
Doors.sortedIds = sortedIds

-- Build every door. Returns { list = {door...}, byId = {id -> door},
-- byTile = {map -> {warpIndex -> door}} }.
-- opts.info[map].fires (from logic/regions.lua, opened geometry) overrides the
-- raw collision read; opts.scripted[map][warp] and opts.excludedMaps[map]
-- (map -> reason) fix doors for scripted reasons.
function Doors.build(maps, tilesets, opts)
  opts = opts or {}
  local excludedMaps = opts.excludedMaps or {}
  local scripted = opts.scripted or {}
  local fixedDoors = opts.fixedDoors or {}
  -- fixedGroups: map-id prefix -> reason; a door whose map and destination
  -- both start with the prefix stays vanilla
  local fixedGroups = opts.fixedGroups or {}
  local function sameGroup(a, b)
    for prefix in pairs(fixedGroups) do
      if a:sub(1, #prefix) == prefix and b:sub(1, #prefix) == prefix then return true end
    end
    return false
  end
  local outOfScope = opts.outOfScope or {}
  local list, byId, byTile = {}, {}, {}
  local ids = sortedIds(maps)
  for _, mapId in ipairs(ids) do
    local def = maps[mapId]
    local tileset = tilesets[def.tileset]
    local warps = def.warps or {}
    byTile[mapId] = {}
    local assigned = {}
    for i = 1, #warps do
      if not assigned[i] then
        -- flood over touching tiles with the same destination map
        local group, queue = { i }, { i }
        assigned[i] = true
        local head = 1
        while head <= #queue do
          local a = warps[queue[head]]
          head = head + 1
          for j = 1, #warps do
            local b = warps[j]
            if not assigned[j] and b.destMap == a.destMap
                and math.abs(a.x - b.x) + math.abs(a.y - b.y) == 1 then
              assigned[j] = true
              group[#group + 1] = j
              queue[#queue + 1] = j
            end
          end
        end
        table.sort(group)
        local door = {
          id = mapId .. "#" .. group[1],
          map = mapId,
          tiles = group,
          destMap = warps[group[1]].destMap,
          fires = false,
          pit = false,
          usesReturn = false,
        }
        for _, t in ipairs(group) do
          local w = warps[t]
          local c = collAt(def, tileset, w.x, w.y)
          local mi = opts.info and opts.info[mapId]
          if mi then
            if mi.fires[t] then door.fires = true end
            c = mi.collAt(w.x, w.y)
          elseif C.isWarp(c) then
            door.fires = true
          end
          if C.isPit(c) then door.pit = true end
          if scripted[mapId] and scripted[mapId][t] then door.scripted = scripted[mapId][t] end
          if w.destWarp == RETURN then door.usesReturn = true end
          byTile[mapId][t] = door
        end
        list[#list + 1] = door
        byId[door.id] = door
      end
    end
  end

  -- vanilla partner: the door holding the first tile's destination warp
  for _, door in ipairs(list) do
    local w = maps[door.map].warps[door.tiles[1]]
    local dest = maps[door.destMap]
    if not door.usesReturn and dest and byTile[door.destMap] then
      door.partner = byTile[door.destMap][w.destWarp]
      door.arriveWarp = w.destWarp
    end
  end

  -- maps that depend on the remembered return warp
  local returnMaps = {}
  for _, door in ipairs(list) do
    if door.usesReturn then returnMaps[door.map] = true end
  end
  Doors.returnMaps = returnMaps

  for _, door in ipairs(list) do
    local reason
    local p = door.partner
    if outOfScope[door.map] or outOfScope[door.destMap] then
      reason = "out_of_scope"
    elseif door.usesReturn then
      reason = "return"
    elseif returnMaps[door.map] or returnMaps[door.destMap] then
      reason = "return_map"
    elseif excludedMaps[door.map] or excludedMaps[door.destMap] then
      reason = "excluded"
    elseif door.scripted or (p and p.scripted) or fixedDoors[door.id] or (p and fixedDoors[p.id]) then
      reason = "scripted"
    elseif door.destMap and sameGroup(door.map, door.destMap) then
      reason = "group"
    elseif not p then
      reason = "no_partner"
    elseif door.pit or p.pit or not door.fires or not p.fires then
      reason = "one_way"
    elseif p.partner ~= door then
      reason = "asymmetric"
    end
    door.fixed = reason
    door.pairable = reason == nil
  end
  -- a pairable door whose partner is fixed would lose its way back
  for _, door in ipairs(list) do
    if door.pairable and not door.partner.pairable then
      door.fixed, door.pairable = "partner_fixed", false
    end
  end

  -- arrival tile: where vanilla sends a player INTO this door, i.e. the warp
  -- its partner names; it is the tile the hook routes to when this door is
  -- somebody's new destination.
  for _, door in ipairs(list) do
    local p = door.partner
    if p and p.partner == door then
      door.arrivalWarp = p.arriveWarp
    else
      door.arrivalWarp = door.tiles[1]
    end
    local aw = maps[door.map].warps[door.arrivalWarp]
    door.arrivalX, door.arrivalY = aw.x, aw.y
  end

  return { list = list, byId = byId, byTile = byTile }
end

function Doors.counts(doors)
  local out = { total = 0, pairable = 0, fixed = 0, reasons = {} }
  for _, d in ipairs(doors.list) do
    out.total = out.total + 1
    if d.pairable then
      out.pairable = out.pairable + 1
    else
      out.fixed = out.fixed + 1
      out.reasons[d.fixed] = (out.reasons[d.fixed] or 0) + 1
    end
  end
  return out
end

return Doors
