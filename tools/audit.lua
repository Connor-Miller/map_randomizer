-- Dev-only catalog audit: objects and coord events that sit in a chokepoint.
--
--   luajit tools/audit.lua            every uncovered chokepoint
--   luajit tools/audit.lua --all      include the ones the catalog covers
--
-- For each object (and each coord_event cell) it makes that cell solid and
-- checks whether the map's exits (warp tiles and connection borders) fall
-- into more groups than before. A standing NPC in a one-cell corridor is a
-- permanent wall to the cart; if the catalog does not name it, either it is
-- harmless (it walks, it vanishes, the trigger does not push you back) or the
-- catalog is too loose. Review the list after any catalog change.

local Cache = dofile((debug.getinfo(1, "S").source:sub(2):match("^(.*)/") or ".") .. "/lib/cache.lua")
Cache.setup()
local maps = Cache.load("maps")
local tilesets = Cache.load("tilesets")
local constants = Cache.load("constants")
local Regions = require("logic.regions")
local Doors = require("logic.doors")
local catalog = require("logic.catalog")

local showAll = arg[1] == "--all"
local flagNames = constants.eventFlagOrder or {}
local function flagName(f)
  if not f or f == 65535 then return "-" end
  return flagNames[f + 1] or tostring(f)
end

local covered = {}
for _, o in ipairs(catalog.obstacles) do covered[o.map .. ":" .. o.x .. "," .. o.y] = o.id end

-- exit classes: exits (warp tiles, connected border sides) joined when some
-- region-graph component holds both; the count of classes is the signature
local function signature(info, def)
  local parent = {}
  local function find(a)
    while parent[a] ~= a do a = parent[a] end
    return a
  end
  local function union(a, b)
    a, b = find(a), find(b)
    if a ~= b then parent[a] = b end
  end
  for r = 1, #info.regions do parent["r" .. r] = "r" .. r end
  for _, e in ipairs(info.edges) do union("r" .. e.from, "r" .. e.to) end
  local exits = {}
  for i, list in pairs(info.exits) do
    if #list > 0 then
      local id = "w" .. i
      parent[id] = id
      exits[#exits + 1] = id
      for _, r in ipairs(list) do union(id, "r" .. r) end
    end
  end
  for side, list in pairs(info.borders) do
    if def.connections and def.connections[side] and #list > 0 then
      local id = "b" .. side
      parent[id] = id
      exits[#exits + 1] = id
      for _, c in ipairs(list) do union(id, "r" .. c.region) end
    end
  end
  local classes, count = {}, 0
  for _, id in ipairs(exits) do
    local g = find(id)
    if not classes[g] then classes[g] = true; count = count + 1 end
  end
  return count
end

local ids = Doors.sortedIds(maps)
local found = 0
for _, id in ipairs(ids) do
  local def = maps[id]
  local ts = tilesets[def.tileset]
  local base = signature(Regions.build(def, ts), def)
  local cells = {}
  for i, o in ipairs(def.objects or {}) do
    local rule = catalog.objectRules[o.sprite]
    if not rule then
      cells[#cells + 1] = { x = o.x, y = o.y, what = ("object %d %s move=%s flag=%s"):format(i, tostring(o.sprite),
        tostring(o.movement), flagName(o.eventFlag)) }
    end
  end
  for i, c in ipairs(def.coordEvents or {}) do
    cells[#cells + 1] = { x = c.x, y = c.y, what = ("coord %d scene %s %s"):format(i, tostring(c.sceneId), tostring(c.scriptKey)) }
  end
  -- adjacent pairs too: two NPCs side by side close a two-wide corridor
  local n = #cells
  for i = 1, n do
    for j = i + 1, n do
      local a, b = cells[i], cells[j]
      if math.abs(a.x - b.x) <= 1 and math.abs(a.y - b.y) <= 1 and not (a.x == b.x and a.y == b.y) then
        cells[#cells + 1] = { x = a.x, y = a.y, x2 = b.x, y2 = b.y, what = "pair " .. a.what .. " + (" .. b.x .. "," .. b.y .. ") " .. b.what }
      end
    end
  end
  for _, c in ipairs(cells) do
    local key = id .. ":" .. c.x .. "," .. c.y
    if c.x2 and covered[id .. ":" .. c.x2 .. "," .. c.y2] then key = id .. ":" .. c.x2 .. "," .. c.y2 end
    if showAll or not covered[key] then
      local solid = { { x = c.x, y = c.y } }
      if c.x2 then solid[2] = { x = c.x2, y = c.y2 } end
      local after = signature(Regions.build(def, ts, nil, solid), def)
      if after > base then
        found = found + 1
        print(("%-36s (%2d,%2d) %s%s"):format(id, c.x, c.y, c.what, covered[key] and ("  [catalog " .. covered[key] .. "]") or ""))
      end
    end
  end
end
print(found .. " chokepoint cells")
