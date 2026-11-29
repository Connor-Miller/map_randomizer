-- Dev-only map inspector for writing the requirements catalog.
--
--   luajit tools/inspect.lua map ROUTE_36        warps, objects (with flag names), coord events, regions
--   luajit tools/inspect.lua grid ROUTE_36       ASCII region map (letters = regions, # wall, ~ water)
--   luajit tools/inspect.lua doors [reason]      doors and why each fixed one is fixed
--
-- Coordinates are map cells (the units of warp_event / object_event).

local Cache = dofile((debug.getinfo(1, "S").source:sub(2):match("^(.*)/") or ".") .. "/lib/cache.lua")
Cache.setup()
local maps = Cache.load("maps")
local tilesets = Cache.load("tilesets")
local constants = Cache.load("constants")
local World = require("logic.world")
local catalog = require("logic.catalog")

local flagNames = constants.eventFlagOrder or {}
local function flagName(f)
  if not f or f == 65535 or f == -1 then return "-" end
  return flagNames[f + 1] or tostring(f)
end

local world = World.build(maps, tilesets, catalog, Cache.worldData())
local cmd, a1 = arg[1], arg[2]

local function regionLetter(r)
  local s = "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789"
  return s:sub((r - 1) % #s + 1, (r - 1) % #s + 1)
end

if cmd == "map" then
  local def = assert(maps[a1], "no map " .. tostring(a1))
  local info = world.info[a1]
  print(("%s %dx%d cells, tileset %s, env %s"):format(a1, info.width, info.height, def.tileset, def.environment))
  for side, c in pairs(def.connections or {}) do print("  conn", side, c.mapId, "offset", c.offset) end
  print("warps:")
  for i, w in ipairs(def.warps or {}) do
    local door = world.doors.byTile[a1][i]
    print(("  %2d (%2d,%2d) -> %s #%d  fires=%s exits{%s} arr{%s}  door %s %s"):format(i, w.x, w.y, w.destMap, w.destWarp,
      tostring(info.fires[i]), table.concat(info.exits[i], ","), table.concat(info.arrivals[i], ","),
      door.id, door.fixed or "pairable"))
  end
  print("objects:")
  for i, o in ipairs(def.objects or {}) do
    print(("  %2d (%2d,%2d) %-22s move=%-3s flag=%s  region{%s}"):format(i, o.x, o.y, tostring(o.sprite), tostring(o.movement),
      flagName(o.eventFlag), table.concat(require("logic.regions").standingNear(info, o.x, o.y), ",")))
  end
  print("coord events:")
  for i, c in ipairs(def.coordEvents or {}) do
    print(("  %2d (%2d,%2d) scene %s %s region %s"):format(i, c.x, c.y, tostring(c.sceneId), tostring(c.scriptKey), tostring(info.regionOf(c.x, c.y))))
  end
  print("bg events:")
  for i, b in ipairs(def.bgEvents or {}) do
    print(("  %2d (%2d,%2d) kind %s %s"):format(i, b.x, b.y, tostring(b.kind), tostring(b.scriptKey)))
  end
  print(("regions: %d"):format(#info.regions))
  for r, reg in ipairs(info.regions) do
    if reg.size > 1 or reg.obstacle then
      print(("  %s=%d %s size %d at (%d,%d) %s"):format(regionLetter(r), r, reg.kind, reg.size, reg.x, reg.y, reg.obstacle or ""))
    end
  end
  print("edges:")
  for _, e in ipairs(info.edges) do
    if e.tag or info.regions[e.from].size > 1 or info.regions[e.to].size > 1 then
      io.write(("%d>%d%s "):format(e.from, e.to, e.tag and ("[" .. e.tag .. "]") or ""))
    end
  end
  print()
elseif cmd == "grid" then
  local info = world.info[a1]
  for y = 0, info.height - 1 do
    local row = {}
    for x = 0, info.width - 1 do
      local cl = info.classAt(x, y)
      local ch
      if not cl then ch = "#"
      elseif cl == "hole" then ch = "@"
      elseif cl == "obs" then ch = "!"
      elseif cl == "cut" then ch = "T"
      elseif cl == "water" or cl == "whirl" or cl == "fall" or cl == "current" then ch = "~"
      else ch = regionLetter(info.regionOf(x, y)) end
      row[#row + 1] = ch
    end
    print(("%3d %s"):format(y, table.concat(row)))
  end
elseif cmd == "doors" then
  for _, d in ipairs(world.doors.list) do
    if (not a1 and d.fixed) or (a1 and d.fixed == a1) then
      print(("%-12s %-40s -> %s"):format(d.fixed, d.id, d.destMap))
    end
  end
else
  print("usage: luajit tools/inspect.lua {map|grid} MAP_ID | doors [reason]")
end
