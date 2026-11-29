-- Per-map regions and the intra-map edges between them.
--
-- A region is a strongly connected set of cells under free movement: every
-- cell can walk to every other without help. Edges between regions carry a
-- tag naming what crossing them needs:
--
--   nil         free (a ledge drop or a current is a free, one-way edge)
--   SURF        land to water
--   WHIRLPOOL   water onto a whirlpool tile
--   WATERFALL   climbing a waterfall tile upward
--   CUT         onto a cut tree
--   obs:<id>    onto a catalog obstacle (a rock, boulder, guard, ...)
--
-- Warp tiles whose collision fires (doors, stairs, caves, pits, ladders,
-- panels) are holes: stepping onto one leaves the map. Carpets are floor that
-- warps on a press, so they belong to the region they sit in. A warp_event on
-- plain floor never fires (CheckWarpTile reads the collision), so it is an
-- arrival spot only. Same rules as gen1recomp tools/goldwalk/mapgraph.lua.
--
-- Input is one cache-shaped map def plus its tileset (needs `collision`, a
-- list of 4-byte quads indexed by block id + 1) and an optional list of
-- obstacle cells { x, y, id }. Output is plain data, deterministic.

local req = ...
if type(req) ~= "function" then req = require end
local C = req("logic.collision")

local Regions = {}

local DIRS, DELTA = C.DIRS, C.DELTA

local function makeGrid(def, tileset)
  local W, H = def.width * 2, def.height * 2
  local coll = {}
  local quads = tileset and tileset.collision or {}
  for by = 0, def.height - 1 do
    for bx = 0, def.width - 1 do
      local id = def.blocks[by * def.width + bx + 1] or 0
      local q = quads[id + 1]
      for i = 0, 3 do
        local cx, cy = bx * 2 + (i % 2), by * 2 + math.floor(i / 2)
        coll[cy * W + cx + 1] = q and q[i + 1] or 0xff
      end
    end
  end
  return W, H, coll
end

-- Region kinds, from the class of the cells inside.
local KIND = { land = "land", water = "water", whirl = "water", fall = "water",
               current = "water", cut = "obstacle", obs = "obstacle" }

-- `solids` is an optional list of { x, y } cells that are walls for this
-- build (objects on ice maps: a trainer stops a slide).
function Regions.build(def, tileset, obstacles, solids)
  local W, H, coll = makeGrid(def, tileset)
  local function key(x, y) return y * W + x + 1 end
  local function inb(x, y) return x >= 0 and y >= 0 and x < W and y < H end
  local function collAt(x, y)
    if not inb(x, y) then return 0xff end
    return coll[key(x, y)]
  end

  local warpAt = {}
  for i, w in ipairs(def.warps or {}) do
    if inb(w.x, w.y) then
      local k = key(w.x, w.y)
      warpAt[k] = warpAt[k] or i
    end
  end
  local obsAt = {}
  for _, o in ipairs(obstacles or {}) do
    if inb(o.x, o.y) then obsAt[key(o.x, o.y)] = o.id end
  end

  local solidAt = {}
  for _, o in ipairs(solids or {}) do
    if inb(o.x, o.y) then solidAt[key(o.x, o.y)] = true end
  end
  -- class of a cell, or nil when it can never be stood on
  local class = {}
  for y = 0, H - 1 do
    for x = 0, W - 1 do
      local k = key(x, y)
      local c = coll[k]
      local cl
      if solidAt[k] then
        cl = nil
      elseif warpAt[k] and C.isWarp(c) and not C.carpetDirection(c) then
        cl = "hole"
      elseif obsAt[k] then
        cl = "obs"
      elseif C.isCutTree(c) then
        cl = "cut"
      elseif C.isLand(c) then
        cl = "land"
      elseif C.isWater(c) then
        if C.isWhirlpool(c) then cl = "whirl"
        elseif C.isWaterfall(c) then cl = "fall"
        elseif C.currentDirection(c) then cl = "current"
        else cl = "water" end
      end
      class[k] = cl
    end
  end
  local function cls(x, y)
    if not inb(x, y) then return nil end
    return class[key(x, y)]
  end
  local LANDISH = { land = true, cut = true, obs = true }
  local WATERISH = { water = true, whirl = true, fall = true, current = true }

  local function enterTag(fromCl, toCl, k, dir)
    if toCl == "cut" then return "CUT" end
    if toCl == "obs" then return "obs:" .. obsAt[k] end
    if toCl == "land" then return false end
    if toCl == "water" or toCl == "current" then
      if WATERISH[fromCl] then return false end
      return "SURF"
    end
    if toCl == "whirl" then return WATERISH[fromCl] and "WHIRLPOOL" or nil end
    if toCl == "fall" then
      if not WATERISH[fromCl] then return nil end
      return dir == "up" and "WATERFALL" or false
    end
    return nil
  end

  -- Out-edges of one cell: list of { tokey, tag|false }.
  local function stepsFrom(x, y)
    local out = {}
    local here = cls(x, y)
    if not here or here == "hole" then return out end
    local hereColl = collAt(x, y)
    local dirs = DIRS
    if here == "fall" then
      dirs = { "down", "up" }
    elseif here == "current" then
      dirs = { C.currentDirection(hereColl) }
    end
    local hop = LANDISH[here] and C.ledgeFacings(hereColl)
    for _, dir in ipairs(dirs) do
      local d = DELTA[dir]
      local nx, ny = x + d[1], y + d[2]
      local ncl = cls(nx, ny)
      local permitted = C.stepPermitted(collAt, x, y, dir)
      local tag
      if permitted and ncl and ncl ~= "hole" then
        tag = enterTag(here, ncl, key(nx, ny), dir)
        if here == "fall" and dir == "up" and tag == false then tag = "WATERFALL" end
        -- leaving an obstacle needs its requirement too: a player who
        -- arrives behind a guard (a staircase whose step-down lands on him)
        -- must not walk through him
        if here == "obs" and tag == false then tag = "obs:" .. obsAt[key(x, y)] end
      end
      if tag ~= nil then
        -- ice: a step onto ice keeps sliding until the next step is refused
        if ncl == "land" and C.isIce(collAt(nx, ny)) then
          while C.isIce(collAt(nx, ny)) do
            local sx, sy = nx + d[1], ny + d[2]
            if C.stepPermitted(collAt, nx, ny, dir) and cls(sx, sy) == "land" then
              nx, ny = sx, sy
            else
              break
            end
          end
        end
        out[#out + 1] = { key(nx, ny), tag }
      elseif hop and hop[dir] then
        local hx, hy = x + d[1] * 2, y + d[2] * 2
        if cls(hx, hy) == "land" then out[#out + 1] = { key(hx, hy), false } end
      end
    end
    return out
  end

  -- Build cell adjacency once.
  local adj = {}
  local cells = {}
  for y = 0, H - 1 do
    for x = 0, W - 1 do
      local k = key(x, y)
      local cl = class[k]
      if cl and cl ~= "hole" then
        cells[#cells + 1] = k
        adj[k] = stepsFrom(x, y)
      end
    end
  end

  -- Tarjan over free edges, iterative. Obstacle cells never merge with their
  -- neighbours: an obstacle is crossed, not stood in, so each one is its own
  -- region and the tag sits on the edge into it.
  local index, low, onStack, comp = {}, {}, {}, {}
  local stack, nextIndex, ncomp = {}, 0, 0
  local function freeNext(k)
    local list = {}
    if class[k] == "obs" or class[k] == "cut" then return list end
    for _, e in ipairs(adj[k]) do
      local t = e[1]
      if e[2] == false and class[t] ~= "obs" and class[t] ~= "cut" then
        list[#list + 1] = t
      end
    end
    return list
  end
  for _, root in ipairs(cells) do
    if not index[root] then
      local work = { { root, freeNext(root), 1 } }
      index[root], low[root] = nextIndex, nextIndex
      nextIndex = nextIndex + 1
      stack[#stack + 1] = root
      onStack[root] = true
      while #work > 0 do
        local frame = work[#work]
        local v, succ, i = frame[1], frame[2], frame[3]
        if i <= #succ then
          frame[3] = i + 1
          local w = succ[i]
          if not index[w] then
            index[w], low[w] = nextIndex, nextIndex
            nextIndex = nextIndex + 1
            stack[#stack + 1] = w
            onStack[w] = true
            work[#work + 1] = { w, freeNext(w), 1 }
          elseif onStack[w] then
            if index[w] < low[v] then low[v] = index[w] end
          end
        else
          work[#work] = nil
          if #work > 0 then
            local p = work[#work][1]
            if low[v] < low[p] then low[p] = low[v] end
          end
          if low[v] == index[v] then
            ncomp = ncomp + 1
            repeat
              local w = stack[#stack]
              stack[#stack] = nil
              onStack[w] = nil
              comp[w] = ncomp
            until w == v
          end
        end
      end
    end
  end

  -- Number regions in cell order so ids are stable.
  local renumber, regions = {}, {}
  for _, k in ipairs(cells) do
    local c = comp[k]
    if not renumber[c] then
      local x, y = (k - 1) % W, math.floor((k - 1) / W)
      regions[#regions + 1] = { x = x, y = y, size = 0,
        kind = KIND[class[k]] or "land",
        obstacle = class[k] == "obs" and obsAt[k] or (class[k] == "cut" and "CUT" or nil) }
      renumber[c] = #regions
    end
    local r = renumber[c]
    comp[k] = r
    regions[r].size = regions[r].size + 1
  end

  -- Region edges, deduplicated by (from, to, tag).
  local edges, seen = {}, {}
  for _, k in ipairs(cells) do
    local a = comp[k]
    for _, e in ipairs(adj[k]) do
      local b = comp[e[1]]
      local tag = e[2] or nil
      if a ~= b or tag then
        if a ~= b then
          local sk = a .. ">" .. b .. ">" .. tostring(tag)
          if not seen[sk] then
            seen[sk] = true
            edges[#edges + 1] = { from = a, to = b, tag = tag }
          end
        end
      end
    end
  end

  local function regionOf(x, y)
    if not inb(x, y) then return nil end
    return comp[key(x, y)]
  end

  -- Which regions can take warp i out, and where arriving on it lands you.
  local exits, arrivals, fires, exitGate = {}, {}, {}, {}
  for i, w in ipairs(def.warps or {}) do
    local c = collAt(w.x, w.y)
    local list, set = {}, {}
    local function add(r) if r and not set[r] then set[r] = true; list[#list + 1] = r end end
    fires[i] = false
    if inb(w.x, w.y) and C.isWarp(c) then
      fires[i] = true
      -- an obstacle on a warp tile gates the exit (a changeblock that reveals
      -- stairs, say) rather than the floor
      if obsAt[key(w.x, w.y)] then exitGate[i] = obsAt[key(w.x, w.y)] end
      if C.carpetDirection(c) then
        add(regionOf(w.x, w.y))
      else
        for _, dir in ipairs(DIRS) do
          local d = DELTA[dir]
          local px, py = w.x - d[1], w.y - d[2]
          local pc = cls(px, py)
          if pc and pc ~= "hole" and C.stepPermitted(collAt, px, py, dir) then
            add(regionOf(px, py))
          end
        end
      end
    end
    exits[i] = list
    local alist, aset = {}, {}
    local function addA(r) if r and not aset[r] then aset[r] = true; alist[#alist + 1] = r end end
    if inb(w.x, w.y) then
      local here = cls(w.x, w.y)
      if C.forcesStepDown(c) and LANDISH[cls(w.x, w.y + 1) or ""] and cls(w.x, w.y + 1) ~= "cut" then
        addA(regionOf(w.x, w.y + 1))
      elseif here == "hole" or (here == nil) then
        for _, dir in ipairs(DIRS) do
          local d = DELTA[dir]
          local nx, ny = w.x + d[1], w.y + d[2]
          local nc = cls(nx, ny)
          if (nc == "land" or nc == "obs") and C.stepPermitted(collAt, w.x, w.y, dir) then
            addA(regionOf(nx, ny))
          end
        end
      else
        addA(regionOf(w.x, w.y))
      end
    end
    arrivals[i] = alist
  end

  -- Border cells, for map connections: { x, y, region, water }.
  local borders = { north = {}, south = {}, west = {}, east = {} }
  local function addBorder(side, x, y, dir)
    local cl = cls(x, y)
    if cl and cl ~= "hole" and C.stepPermitted(collAt, x, y, dir) then
      local b = borders[side]
      b[#b + 1] = { x = x, y = y, region = comp[key(x, y)], water = WATERISH[cl] == true }
    end
  end
  for x = 0, W - 1 do
    addBorder("north", x, 0, "up")
    addBorder("south", x, H - 1, "down")
  end
  for y = 0, H - 1 do
    addBorder("west", 0, y, "left")
    addBorder("east", W - 1, y, "right")
  end

  local hasIce = false
  for k = 1, W * H do if C.isIce(coll[k]) then hasIce = true; break end end

  return {
    id = def.id, width = W, height = H, hasIce = hasIce,
    regions = regions, edges = edges,
    exits = exits, arrivals = arrivals, fires = fires, exitGate = exitGate,
    borders = borders,
    regionOf = regionOf,
    classAt = cls,
    collAt = collAt,
  }
end

-- The region a player talking to (x, y) stands in: the cell itself if it is
-- floor, else any floor neighbour (an NPC or a sign occupies its own cell).
-- Returns a list, since a counter or a wall can have floor on two sides.
function Regions.standingNear(info, x, y)
  local out, set = {}, {}
  local function add(cx, cy)
    local cl = info.classAt(cx, cy)
    if cl == "land" then
      local r = info.regionOf(cx, cy)
      if r and not set[r] then set[r] = true; out[#out + 1] = r end
    end
  end
  add(x, y)
  local onFloor = #out > 0
  for _, dir in ipairs(DIRS) do
    local d = DELTA[dir]
    if not onFloor then add(x + d[1], y + d[2]) end
    -- counters double the A-press reach (CheckFacingObject), so a clerk
    -- behind one is talked to from the shop floor
    if C.isCounter(info.collAt(x + d[1], y + d[2])) then add(x + 2 * d[1], y + 2 * d[2]) end
  end
  return out
end

return Regions
