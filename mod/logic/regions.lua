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
-- `stoppers` is an optional list of { x, y, present = "+NAME" | "-NAME" }:
-- objects on ice that are there only some of the time (Ice Path B2F's
-- boulders, there once pushed down from B1F: "+ICE_PATH_BOULDER_1"). A move
-- that meets one branches: it stops in front of it ("present" holds) or slides
-- on through ("present" fails). The tag of such a move is
-- "cond:<c1>&<c2>..." with each c "+NAME" (needs NAME) or "-NAME" (needs not
-- NAME); logic/world.lua turns it into a requirement.
function Regions.build(def, tileset, obstacles, solids, stoppers)
  local W, H, coll = makeGrid(def, tileset)
  local function key(x, y) return y * W + x + 1 end
  local slide -- defined below, once the cell classes are known
  local unpack = table.unpack or unpack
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
  local obsAt, obsPass, obsBoulder = {}, {}, {}
  for _, o in ipairs(obstacles or {}) do
    if inb(o.x, o.y) then obsAt[key(o.x, o.y)] = o.id; obsPass[key(o.x, o.y)] = o.pass; obsBoulder[key(o.x, o.y)] = o.boulder end
  end

  local solidAt = {}
  for _, o in ipairs(solids or {}) do
    if inb(o.x, o.y) then solidAt[key(o.x, o.y)] = true end
  end
  local stopAt = {}
  for _, o in ipairs(stoppers or {}) do
    if inb(o.x, o.y) then stopAt[key(o.x, o.y)] = o.present end
  end
  local function negate(c) return (c:sub(1, 1) == "+" and "-" or "+") .. c:sub(2) end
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

  -- Strength boulders that cannot be pushed through from one side. A
  -- boulder is an obstacle cell crossed with STRENGTH, but on the cart it
  -- moves ahead of the player and may jam in a corner: Whirl Island B1F's at
  -- (23,26) clears only from the south (johto 101 AI run). For each side a
  -- player can step onto the boulder from, a small push search (player and
  -- this one boulder; other obstacles, cut trees and water are walls; within
  -- BOULDER_RADIUS of it) asks whether the player can reach floor on another
  -- side of it. When not, that entry is no edge at all. Conservative: a
  -- crossing that needs another boulder moved first, a ledge hop or a swim
  -- counts as impossible. Boulders pushed into pits (Blackthorn Gym 2F, Ice
  -- Path B1F) are the puzzle machinery's (obstacles without `boulder`).
  local BOULDER_RADIUS = 7
  local boulderBlock = {}
  do
    -- floor components with every obstacle as a wall: the sides of a boulder
    local side = {}
    local function floor(x, y) return cls(x, y) == "land" end
    local nside = 0
    for y = 0, H - 1 do
      for x = 0, W - 1 do
        if floor(x, y) and not side[key(x, y)] then
          nside = nside + 1
          local q, h = { { x, y } }, 1
          side[key(x, y)] = nside
          while h <= #q do
            local cx, cy = q[h][1], q[h][2]; h = h + 1
            for _, dir in ipairs(DIRS) do
              local d = DELTA[dir]
              local nx, ny = cx + d[1], cy + d[2]
              if floor(nx, ny) and not side[key(nx, ny)] and C.stepPermitted(collAt, cx, cy, dir) then
                side[key(nx, ny)] = nside
                q[#q + 1] = { nx, ny }
              end
            end
          end
        end
      end
    end
    for k in pairs(obsBoulder) do
      do
        local bx, by = (k - 1) % W, math.floor((k - 1) / W)
        local function near(x, y) return math.abs(x - bx) <= BOULDER_RADIUS and math.abs(y - by) <= BOULDER_RADIUS end
        local function open(x, y) return floor(x, y) or (x == bx and y == by) end
        for _, dir in ipairs(DIRS) do
          local d = DELTA[dir]
          local px, py = bx - d[1], by - d[2]
          if floor(px, py) and C.stepPermitted(collAt, px, py, dir) then
            local home = side[key(px, py)]
            -- BFS over (player, boulder) positions
            local function sk(ax, ay, qx, qy) return ax .. "," .. ay .. ":" .. qx .. "," .. qy end
            local seen = { [sk(px, py, bx, by)] = true }
            local q, h, ok = { { px, py, bx, by } }, 1, false
            while h <= #q and not ok do
              local ax, ay, qx, qy = q[h][1], q[h][2], q[h][3], q[h][4]; h = h + 1
              for _, e in ipairs(DIRS) do
                local ed = DELTA[e]
                local nx, ny = ax + ed[1], ay + ed[2]
                local nqx, nqy = qx, qy
                local legal = near(nx, ny) and C.stepPermitted(collAt, ax, ay, e)
                if legal and nx == qx and ny == qy then
                  -- push: the boulder needs floor ahead (its own start cell
                  -- is floor once it has left it)
                  nqx, nqy = qx + ed[1], qy + ed[2]
                  if cls(nqx, nqy) == "hole" and C.isPit(collAt(nqx, nqy)) and C.stepPermitted(collAt, qx, qy, e) then
                    -- it falls through a pit and is gone from this floor
                    nqx, nqy = -1, -1
                  else
                    legal = near(nqx, nqy) and open(nqx, nqy) and C.stepPermitted(collAt, qx, qy, e)
                  end
                elseif legal then
                  legal = open(nx, ny)
                end
                if legal then
                  local s = sk(nx, ny, nqx, nqy)
                  if not seen[s] then
                    seen[s] = true
                    local there = side[key(nx, ny)]
                    if there and there ~= home then ok = true break end
                    q[#q + 1] = { nx, ny, nqx, nqy }
                  end
                end
              end
            end
            if not ok then
              boulderBlock[k] = boulderBlock[k] or {}
              boulderBlock[k][dir] = true
            end
          end
        end
      end
    end
  end

  local function enterTag(fromCl, toCl, k, dir)
    if toCl == "cut" then return "CUT" end
    if toCl == "obs" then
      -- a guard that pushes you on in the direction you came (`pass`) is free
      -- that way
      if obsPass[k] == dir then return false end
      -- a boulder that jams when pushed from this side: no way across
      if boulderBlock[k] and boulderBlock[k][dir] then return nil end
      return "obs:" .. obsAt[k]
    end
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

  -- A slide that has just stepped onto ice at (nx, ny), moving `dir`: it
  -- runs while the cell underfoot is ice and the next step is allowed,
  -- ending on the first non-ice floor, in front of a wall or object, or in a
  -- warp tile (the step fires it, as on the cart). A stopper on the way
  -- branches (see Regions.build). Appends { tokey, tag } or
  -- { warp = i, tag } to `out`; `conds` are the conditions so far.
  local slideWarps = {}
  local function tagOf(conds, base)
    if #conds == 0 then return base end
    return "cond:" .. table.concat(conds, "&")
  end
  slide = function(out, x0, y0, nx, ny, d, dir, conds, base)
    while C.isIce(collAt(nx, ny)) do
      local sx, sy = nx + d[1], ny + d[2]
      if not C.stepPermitted(collAt, nx, ny, dir) then break end
      local sk = key(sx, sy)
      local scl = cls(sx, sy)
      if stopAt[sk] and scl == "land" then
        local here = { unpack(conds) }
        here[#here + 1] = stopAt[sk]
        out[#out + 1] = { key(nx, ny), tagOf(here, base), dir }
        conds = { unpack(conds) }
        conds[#conds + 1] = negate(stopAt[sk])
        nx, ny = sx, sy
      elseif scl == "land" then
        nx, ny = sx, sy
      elseif scl == "hole" and inb(sx, sy) then
        local list = slideWarps[key(x0, y0)] or {}
        slideWarps[key(x0, y0)] = list
        list[#list + 1] = { x = sx, y = sy, tag = tagOf(conds, base), dir = dir }
        return out
      else
        break
      end
    end
    out[#out + 1] = { key(nx, ny), tagOf(conds, base), dir }
    return out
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
        if here == "obs" and tag == false and obsPass[key(x, y)] ~= dir and obsPass[key(x, y)] ~= "out" then
          tag = "obs:" .. obsAt[key(x, y)]
        end
      end
      if tag ~= nil and stopAt[key(nx, ny)] and tag == false then
        -- a step into a cell where a stopper may stand: blocked while it is
        -- there, a step onto ice (a slide) while it is not
        local conds = { negate(stopAt[key(nx, ny)]) }
        out = slide(out, x, y, nx, ny, d, dir, conds)
      elseif tag ~= nil then
        -- ice: a step onto ice keeps sliding until the next step is refused
        if ncl == "land" and C.isIce(collAt(nx, ny)) then
          out = slide(out, x, y, nx, ny, d, dir, {}, tag)
        else
          out[#out + 1] = { key(nx, ny), tag, dir }
        end
      elseif hop and hop[dir] then
        local hx, hy = x + d[1] * 2, y + d[2] * 2
        if cls(hx, hy) == "land" then out[#out + 1] = { key(hx, hy), false, dir } end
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
      -- (`pass = "out"`: a cell you may not walk onto but may stand on, like
      -- a door tile a coord event pushes you off, gates only the walk in)
      if obsAt[key(w.x, w.y)] and obsPass[key(w.x, w.y)] ~= "out" then exitGate[i] = obsAt[key(w.x, w.y)] end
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
    -- a slide that runs into the warp tile takes it too (no stopper on the
    -- way; one with a stopper is left out, see slideWarps)
    if fires[i] then
      local extra = {}
      for startKey, hits in pairs(slideWarps) do
        for _, h in ipairs(hits) do
          if h.x == w.x and h.y == w.y and not h.tag then extra[#extra + 1] = comp[startKey] end
        end
      end
      table.sort(extra)
      for _, r in ipairs(extra) do add(r) end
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

  -- Cell moves for drivers (logic/ice.lua): from (x, y), one press of each
  -- direction ends where? { { dir, x, y, tag } } plus { dir, warp = i, tag }
  -- for a slide that ends in a warp tile. tag: nil free, else as on edges.
  local function movesFrom(x, y)
    local k = inb(x, y) and key(x, y)
    local out = {}
    for _, e in ipairs(k and adj[k] or {}) do
      local t = e[1] - 1
      out[#out + 1] = { dir = e[3], x = t % W, y = math.floor(t / W), tag = e[2] or nil }
    end
    for _, h in ipairs(k and slideWarps[k] or {}) do
      out[#out + 1] = { dir = h.dir, warp = warpAt[key(h.x, h.y)], x = h.x, y = h.y, tag = h.tag or nil }
    end
    -- a plain step onto a warp tile next to (x, y)
    local here = k and class[k]
    if here and here ~= "hole" then
      for _, dir in ipairs(DIRS) do
        local d = DELTA[dir]
        local nx, ny = x + d[1], y + d[2]
        if cls(nx, ny) == "hole" and C.stepPermitted(collAt, x, y, dir) then
          out[#out + 1] = { dir = dir, warp = warpAt[key(nx, ny)], x = nx, y = ny }
        end
      end
    end
    return out
  end

  return {
    id = def.id, width = W, height = H, hasIce = hasIce, movesFrom = movesFrom,
    regions = regions, edges = edges,
    exits = exits, arrivals = arrivals, fires = fires, exitGate = exitGate,
    borders = borders,
    regionOf = regionOf,
    classAt = cls,
    collAt = collAt,
    -- obstacle cell key -> { [dir] = true }: boulder sides that jam
    boulderBlocks = boulderBlock,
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
