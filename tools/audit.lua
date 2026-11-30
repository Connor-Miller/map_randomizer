-- Dev-only catalog audit: objects and coord events that sit in a chokepoint.
--
--   luajit tools/audit.lua            every uncovered chokepoint
--   luajit tools/audit.lua --all      include the ones the catalog covers
--   luajit tools/audit.lua --door-coords  coord events on or next to a warp
--                                     tile whose script moves the player
--                                     (applymovement PLAYER: a push-back off a
--                                     door, like Wise Trio's (7,4)), with the
--                                     catalog obstacle covering the cell, if any
--   luajit tools/audit.lua --groups   objects as the cart places them: every
--                                     permanent object (no event flag) solid
--                                     at once, then each event-flag group on
--                                     top of that; reports the groups that
--                                     split a map's exits (Route 30's battle
--                                     demo is three objects in one column)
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
local groupsMode = arg[1] == "--groups"
local flagNames = constants.eventFlagOrder or {}
local function flagName(f)
  if not f or f == 65535 then return "-" end
  return flagNames[f + 1] or tostring(f)
end

local covered = {}
for _, o in ipairs(catalog.obstacles) do covered[o.map .. ":" .. o.x .. "," .. o.y] = o.id end

if arg[1] == "--door-coords" then
  local scripts = Cache.load("scripts")
  -- does the script (and what it jumps or calls into) walk the player?
  local function movesPlayer(key, seen, depth)
    seen = seen or {}
    if not key or seen[key] or (depth or 0) > 4 then return false end
    seen[key] = true
    for _, r in ipairs(scripts[key] or {}) do
      if r.op == "applymovement" and (r.object or 0) == 0 then return true end
      if r.script and (r.op == "sjump" or r.op == "scall" or r.op == "sdefer" or r.op == "iftrue" or r.op == "iffalse"
          or r.op == "farsjump" or r.op == "farscall") then
        if movesPlayer(r.script, seen, (depth or 0) + 1) then return true end
      end
    end
    return false
  end
  local ids, n = {}, 0
  for id in pairs(maps) do ids[#ids + 1] = id end
  table.sort(ids)
  for _, id in ipairs(ids) do
    local def = maps[id]
    for _, c in ipairs(type(def) == "table" and def.coordEvents or {}) do
      local near, on = false, false
      for _, w in ipairs(def.warps or {}) do
        local d = math.abs(w.x - c.x) + math.abs(w.y - c.y)
        if d == 0 then on = true end
        if d <= 1 then near = true end
      end
      if near and movesPlayer(c.scriptKey) then
        n = n + 1
        local cov = covered[id .. ":" .. c.x .. "," .. c.y]
        print(("%-36s (%2d,%2d) %s scene %s %s%s"):format(id, c.x, c.y, on and "ON a warp " or "next to one",
          tostring(c.sceneId), tostring(c.scriptKey), cov and ("  [catalog " .. cov .. "]") or ""))
      end
    end
  end
  print(n .. " door coord events that move the player")
  return
end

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

-- directed: how many (entrance, exit) pairs are connected, walking with
-- ledges one way. Entrances are warp arrivals and connected borders; exits
-- are warp exit regions and connected borders.
local function directed(info, def)
  local adj = {}
  for _, e in ipairs(info.edges) do
    adj[e.from] = adj[e.from] or {}
    table.insert(adj[e.from], e.to)
  end
  local entrances, exits = {}, {}
  for i, list in pairs(info.exits) do if #list > 0 then exits[#exits + 1] = list end end
  for i, list in pairs(info.arrivals) do if #list > 0 then entrances[#entrances + 1] = list end end
  for side, list in pairs(info.borders) do
    if def.connections and def.connections[side] and #list > 0 then
      local rs = {}
      for _, c in ipairs(list) do rs[#rs + 1] = c.region end
      entrances[#entrances + 1] = rs
      exits[#exits + 1] = rs
    end
  end
  local count = 0
  for _, ent in ipairs(entrances) do
    local seen, queue, head = {}, {}, 1
    for _, r in ipairs(ent) do if not seen[r] then seen[r] = true; queue[#queue + 1] = r end end
    while head <= #queue do
      local r = queue[head]; head = head + 1
      for _, t in ipairs(adj[r] or {}) do if not seen[t] then seen[t] = true; queue[#queue + 1] = t end end
    end
    for _, ex in ipairs(exits) do
      for _, r in ipairs(ex) do if seen[r] then count = count + 1; break end end
    end
  end
  return count
end

local ids = Doors.sortedIds(maps)
local found = 0
if groupsMode then
  signature = function(info, def) return -directed(info, def) end
  for _, id in ipairs(ids) do
    local def = maps[id]
    local ts = tilesets[def.tileset]
    local base = signature(Regions.build(def, ts), def)
    local permanent, groups, order = {}, {}, {}
    for _, o in ipairs(def.objects or {}) do
      local key = id .. ":" .. o.x .. "," .. o.y
      if not catalog.objectRules[o.sprite] and not covered[key] then
        if not o.eventFlag or o.eventFlag == 65535 then
          permanent[#permanent + 1] = { x = o.x, y = o.y }
        else
          local f = flagName(o.eventFlag)
          if not groups[f] then groups[f] = {}; order[#order + 1] = f end
          table.insert(groups[f], { x = o.x, y = o.y })
        end
      end
    end
    local withPermanent = signature(Regions.build(def, ts, nil, permanent), def)
    if withPermanent > base then
      found = found + 1
      print(("%-36s permanent objects split the exits (%d -> %d)"):format(id, base, withPermanent))
    end
    table.sort(order)
    for _, f in ipairs(order) do
      local solid = {}
      for _, c in ipairs(permanent) do solid[#solid + 1] = c end
      local cellsText = {}
      for _, c in ipairs(groups[f]) do solid[#solid + 1] = c; cellsText[#cellsText + 1] = c.x .. "," .. c.y end
      local after = signature(Regions.build(def, ts, nil, solid), def)
      if after > withPermanent then
        found = found + 1
        print(("%-36s %-48s (%s) splits the exits (%d -> %d)"):format(id, f, table.concat(cellsText, " "), withPermanent, after))
      end
    end
  end
  print(found .. " object groups split exits")
  os.exit(0)
end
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
