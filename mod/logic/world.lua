-- The world graph: every region of every map as a node, every way between
-- them as an edge with a requirement, every door as an open slot.
--
-- Fixed edges (always present, whatever the layout):
--   walk        intra-map region edges (logic/regions.lua), tags mapped to
--               requirements (SURF, CUT, obstacle requirements, ...)
--   connection  map connections (the seamless edge between two outdoor maps)
--   warp        fixed doors: kept vanilla (0xff, one-way, scripted, ...)
--   elevator    an elevator car reaches every floor that has a door into it
--   script      catalog script edges (S.S. Aqua, Magnet Train)
--
-- Door edges come from a layout (logic/shuffle.lua or the vanilla layout):
-- door A paired with B means A's exit regions reach B's arrival regions and
-- the other way round.
--
-- Everything is built in sorted order so the same inputs give the same ids.

local req = ...
if type(req) ~= "function" then req = require end
local Regions = req("logic.regions")
local Doors = req("logic.doors")
local Collision = req("logic.collision")
local Catch = req("logic.catch")

local World = {}

local SIDE = { north = "up", south = "down", west = "left", east = "right" }
local SIDES = { "north", "south", "west", "east" }

-- copy of a map def with some blocks replaced (catalog patches)
local function patchedDef(def, patches)
  local blocks = {}
  for i, b in ipairs(def.blocks) do blocks[i] = b end
  for _, p in ipairs(patches) do
    local bx, by = math.floor(p.x / 2), math.floor(p.y / 2)
    blocks[by * def.width + bx + 1] = p.block
  end
  local out = {}
  for k, v in pairs(def) do out[k] = v end
  out.blocks = blocks
  return out
end

local function sortedKeys(t)
  local out = {}
  for k in pairs(t) do out[#out + 1] = k end
  table.sort(out)
  return out
end

-- data: { pokemon = species table, encounters = encounter tables } (cache
-- shapes; data.pokemon and data.gen2Encounters in the engine)
-- The maps a scope leaves out (catalog.scopes, by landmark). Returns a set
-- (empty for "full").
function World.outOfScope(maps, catalog, scope)
  local spec = catalog.scopes and catalog.scopes[scope or "full"]
  assert(spec, "unknown scope " .. tostring(scope))
  local out = {}
  for id, def in pairs(maps) do
    local l = type(def) == "table" and def.landmark
    if l then
      local outside = spec.outLandmarks and spec.outLandmarks[l] or false
      for _, r in ipairs(spec.outLandmarkRanges or {}) do
        if l >= r[1] and l <= r[2] and not (spec.inLandmarks and spec.inLandmarks[l]) then outside = true end
      end
      if outside then out[id] = true end
    end
  end
  return out, spec
end

-- A Pokemon Center 1F: the Pokecenter tileset, indoors, with stairs to the
-- shared 2F (a real warp: the 2F's own stairs are a 255 return warp, so the
-- 2F is not one). A whiteout the mod points here lands on its first warp, the
-- exit mat (ADR 0009).
function World.isCenter(def)
  if not (type(def) == "table" and def.tileset == "TILESET_POKECENTER" and def.environment == "INDOOR") then
    return false
  end
  for _, w in ipairs(def.warps or {}) do
    if w.destMap == "POKECENTER_2F" and w.destWarp ~= 255 then return true end
  end
  return false
end

-- opts.hmFree: field moves need no learner (logic/catch.lua, ADR 0014)
function World.build(maps, tilesets, catalog, data, scope, opts)
  scope = scope or "full"
  local hmFree = opts and opts.hmFree == true
  local outMaps, scopeSpec = World.outOfScope(maps, catalog, scope)
  local ids = Doors.sortedIds(maps)

  -- catalog obstacles, object obstacles and patches, grouped by map
  local obstacleReq = {}          -- id -> requirement
  local obstaclesByMap = {}       -- map -> list of { x, y, id }
  local patchesByMap = {}
  local scriptedTiles = {}        -- map -> { [warpIndex] = reason }
  local function addObstacle(map, x, y, id, r, pass, boulder)
    obstacleReq[id] = r
    local list = obstaclesByMap[map] or {}
    obstaclesByMap[map] = list
    list[#list + 1] = { x = x, y = y, id = id, pass = pass, boulder = boulder }
  end
  -- maps whose boulders are puzzles pushed into pits (key areas with a
  -- `hole`): the puzzle machinery handles them, so no push search there
  local pitPuzzle = {}
  for _, k in ipairs(catalog.keyAreas or {}) do if k.hole then pitPuzzle[k.map] = true end end

  for _, o in ipairs(catalog.obstacles or {}) do
    local w, h = o.w or 1, o.h or 1
    for dy = 0, h - 1 do
      for dx = 0, w - 1 do addObstacle(o.map, o.x + dx, o.y + dy, o.id, o.req, o.pass) end
    end
  end

  -- rocks and boulders, read off the player's own object lists
  local spriteRule = catalog.objectRules or {}
  -- a rule may name the movement it applies to (only Strength boulders are
  -- SPRITEMOVEDATA_STRENGTH_BOULDER; Ice Path B2F's fallen boulders stand
  -- still and cannot be pushed)
  local function ruleFor(obj)
    local rule = spriteRule[obj.sprite]
    if rule and rule.movement and obj.movement ~= rule.movement then return nil end
    return rule
  end
  for _, mapId in ipairs(ids) do
    for i, obj in ipairs(maps[mapId].objects or {}) do
      local rule = ruleFor(obj)
      if rule then
        addObstacle(mapId, obj.x, obj.y, ("%s:%s@%d,%d"):format(rule.id, mapId, obj.x, obj.y), rule.req, nil,
          rule.id == "boulder" and not pitPuzzle[mapId] or nil)
      end
    end
  end

  for _, p in ipairs(catalog.patches or {}) do
    local list = patchesByMap[p.map] or {}
    patchesByMap[p.map] = list
    list[#list + 1] = p
  end

  local cellGates = {}            -- map -> list of { x, y, id } gated cells
  -- regions per map; a patched map is built opened, with the patched cells
  -- turned into obstacles so the opening carries its requirement
  local info = {}
  for _, mapId in ipairs(ids) do
    local def = maps[mapId]
    local tileset = tilesets[def.tileset]
    local obstacles = obstaclesByMap[mapId] or {}
    local patches = patchesByMap[mapId]
    if patches then
      -- geometry: "open" patches applied, and "close" patches with no req
      -- (closed for good); each gated patch then compares against its other
      -- state and turns the cells that differ into obstacles
      local fixed = {}
      for _, p in ipairs(patches) do
        if p.mode == "open" or not p.req then fixed[#fixed + 1] = p end
      end
      local original = def
      def = patchedDef(original, fixed)
      local opened = Regions.build(def, tileset, nil)
      local extra = {}
      for k, o in ipairs(obstacles) do extra[k] = o end
      for _, p in ipairs(patches) do
        local bx, by = math.floor(p.x / 2) * 2, math.floor(p.y / 2) * 2
        if p.req then
          local id = "patch:" .. p.id
          obstacleReq[id] = p.req
          local other
          if p.mode == "open" then
            local idx = math.floor(p.y / 2) * original.width + math.floor(p.x / 2) + 1
            other = patchedDef(def, { { x = p.x, y = p.y, block = original.blocks[idx] } })
          else
            other = patchedDef(def, { p })
          end
          local closed = Regions.build(other, tileset, nil)
          for dy = 0, 1 do
            for dx = 0, 1 do
              local x, y = bx + dx, by + dy
              local was, now = closed.classAt(x, y), opened.classAt(x, y)
              if now and now ~= was then
                extra[#extra + 1] = { x = x, y = y, id = id }
              end
            end
          end
        end
        for wi, w in ipairs(def.warps or {}) do
          if math.floor(w.x / 2) * 2 == bx and math.floor(w.y / 2) * 2 == by then
            scriptedTiles[mapId] = scriptedTiles[mapId] or {}
            scriptedTiles[mapId][wi] = p.id
          end
        end
      end
      obstacles = extra
    end
    -- a big object covers 2x2 from its own cell (catalog.bigMovements): an
    -- obstacle on that cell gates the whole footprint
    local big = catalog.bigMovements or {}
    local function footprint(obj)
      if not big[obj.movement] then return { { obj.x, obj.y } } end
      return { { obj.x, obj.y }, { obj.x + 1, obj.y }, { obj.x, obj.y + 1 }, { obj.x + 1, obj.y + 1 } }
    end
    do
      local at = {}
      for _, o in ipairs(obstacles) do at[o.x .. "," .. o.y] = o end
      for _, obj in ipairs(maps[mapId].objects or {}) do
        local o = big[obj.movement] and at[obj.x .. "," .. obj.y]
        if o then
          for _, c in ipairs(footprint(obj)) do
            if not at[c[1] .. "," .. c[2]] then
              local copy = { x = c[1], y = c[2], id = o.id, pass = o.pass }
              obstacles[#obstacles + 1] = copy
              at[c[1] .. "," .. c[2]] = copy
            end
          end
        end
      end
    end
    cellGates[mapId] = obstacles
    -- people who never move away are walls (catalog.standingMovements): an
    -- object with no event flag ($ffff: always shown) and a standing
    -- movement stays on his cell whatever happens, unless the catalog gates
    -- that cell (an obstacle) or lists him as one who leaves. Objects with a
    -- flag come and go with the story and stay passable here.
    local walls = {}
    local standing = catalog.standingMovements or {}
    local gated = {}
    for _, o in ipairs(obstacles) do gated[o.x .. "," .. o.y] = true end
    local passable = catalog.npcLeaves and catalog.npcLeaves[mapId] or {}
    for _, obj in ipairs(maps[mapId].objects or {}) do
      local cell = obj.x .. "," .. obj.y
      if standing[obj.movement] and obj.type ~= 1 and (obj.eventFlag == nil or obj.eventFlag == 65535 or obj.eventFlag == -1)
          and not ruleFor(obj) and not gated[cell] and not passable[cell] then
        for _, c in ipairs(footprint(obj)) do walls[#walls + 1] = { x = c[1], y = c[2] } end
      end
    end
    local built = Regions.build(def, tileset, obstacles, walls)
    if built.hasIce then
      -- on ice every object stops a slide, so objects are walls here, except
      -- the ones that come and go (catalog.iceStoppers)
      local stoppers, isStopper = {}, {}
      for _, st in ipairs(catalog.iceStoppers or {}) do
        if st.map == mapId then
          stoppers[#stoppers + 1] = { x = st.x, y = st.y, present = st.present }
          isStopper[st.x .. "," .. st.y] = true
        end
      end
      local solids = {}
      for _, obj in ipairs(maps[mapId].objects or {}) do
        if not ruleFor(obj) and not isStopper[obj.x .. "," .. obj.y] then
          for _, c in ipairs(footprint(obj)) do solids[#solids + 1] = { x = c[1], y = c[2] } end
        end
      end
      built = Regions.build(def, tileset, obstacles, solids, stoppers)
    end
    info[mapId] = built
    info[mapId].def = def
  end

  -- doors, classified against the opened geometry
  local doors = Doors.build(maps, tilesets, { info = info, scripted = scriptedTiles,
    excludedMaps = catalog.excludedMaps, fixedDoors = catalog.fixedDoors,
    fixedGroups = catalog.fixedGroups, outOfScope = outMaps })

  -- nodes
  local nodes, nodeOf = {}, {}
  for _, mapId in ipairs(ids) do
    nodeOf[mapId] = {}
    for r, reg in ipairs(info[mapId].regions) do
      nodes[#nodes + 1] = { map = mapId, region = r, kind = reg.kind, size = reg.size,
        x = reg.x, y = reg.y, obstacle = reg.obstacle }
      nodeOf[mapId][r] = #nodes
    end
  end

  local edges = {}
  local function tagReq(tag)
    if tag == nil then return nil end
    local id = tag:match("^obs:(.*)$")
    if id then return obstacleReq[id] end
    local conds = tag:match("^cond:(.*)$")
    if conds then
      -- a move past ice stoppers (logic/regions.lua): +NAME needs NAME,
      -- -NAME needs not NAME
      local r = {}
      for c in conds:gmatch("[^&]+") do
        if c:sub(1, 1) == "+" then r[#r + 1] = c:sub(2) else r[#r + 1] = { none = c:sub(2) } end
      end
      return #r == 1 and r[1] or r
    end
    return tag
  end
  local function addEdge(a, b, r, kind, note, at, land)
    edges[#edges + 1] = { from = a, to = b, req = r, kind = kind, note = note, at = at, land = land }
  end

  -- walk edges
  for _, mapId in ipairs(ids) do
    for _, e in ipairs(info[mapId].edges) do
      addEdge(nodeOf[mapId][e.from], nodeOf[mapId][e.to], tagReq(e.tag), "walk")
    end
  end

  -- connections
  for _, mapId in ipairs(ids) do
    local def = maps[mapId]
    local here = info[mapId]
    for _, side in ipairs(SIDES) do
      local conn = def.connections and def.connections[side]
      local dest = conn and conn.mapId and info[conn.mapId]
      if dest then
        local dir = SIDE[side]
        local seen = {}
        local off = (conn.offset or 0) * 2
        for _, c in ipairs(here.borders[side]) do
          local x, y
          if dir == "up" then x, y = c.x - off, dest.height - 1
          elseif dir == "down" then x, y = c.x - off, 0
          elseif dir == "left" then x, y = dest.width - 1, c.y - off
          else x, y = 0, c.y - off end
          if x >= 0 and y >= 0 and x < dest.width and y < dest.height then
            local cl = dest.classAt(x, y)
            local r = dest.regionOf(x, y)
            -- the far tile's side-wall arm refuses the step (cliff tops)
            if Collision.armBlocks(dest.collAt(x, y), dir) then cl = nil end
            if cl and cl ~= "hole" and r then
              local need
              local water = cl == "water" or cl == "current" or cl == "fall" or cl == "whirl"
              if water and not c.water then need = "SURF" end
              if cl == "obs" or cl == "cut" then need = nil end
              local a, b = nodeOf[mapId][c.region], nodeOf[conn.mapId][r]
              local sk = a .. ">" .. b
              if not seen[sk] then
                seen[sk] = true
                addEdge(a, b, need, "connection")
              end
            end
          end
        end
      end
    end
  end

  -- per-door exit and arrival nodes
  local function exitNodesOf(mapId, tile)
    local out = {}
    local i = info[mapId]
    for _, r in ipairs(i.exits[tile] or {}) do out[#out + 1] = nodeOf[mapId][r] end
    return out, i.exitGate[tile] and tagReq("obs:" .. i.exitGate[tile]) or nil
  end
  local function arrivalNodesOf(mapId, tile)
    local out = {}
    local i = info[mapId]
    if not i then return out end
    for _, r in ipairs(i.arrivals[tile] or {}) do out[#out + 1] = nodeOf[mapId][r] end
    return out
  end
  for _, d in ipairs(doors.list) do
    local ex, gates, seen = {}, {}, {}
    for _, t in ipairs(d.tiles) do
      local list, gate = exitNodesOf(d.map, t)
      for _, n in ipairs(list) do
        local k = n .. ":" .. tostring(gate)
        if not seen[k] then
          seen[k] = true
          ex[#ex + 1] = n
          gates[#ex] = gate
        end
      end
    end
    d.exitNodes, d.exitReqs = ex, gates
    d.arrivalNodes = arrivalNodesOf(d.map, d.arrivalWarp)
  end

  -- fixed warps (tile by tile: a fixed door keeps each tile's own target)
  local elevators = {}
  for _, e in ipairs(catalog.elevators or {}) do elevators[e] = true end
  local pockets = catalog.pocketMaps or {}
  for _, d in ipairs(doors.list) do
    if not d.pairable and not d.usesReturn and not pockets[d.destMap] and not pockets[d.map] then
      for _, t in ipairs(d.tiles) do
        local w = maps[d.map].warps[t]
        local list, gate = exitNodesOf(d.map, t)
        local arrive = arrivalNodesOf(w.destMap, w.destWarp)
        for _, a in ipairs(list) do
          for _, b in ipairs(arrive) do addEdge(a, b, gate, "warp", d.id) end
        end
      end
    end
  end
  -- elevators: the car's 0xff door reaches every floor door that leads in
  for _, d in ipairs(doors.list) do
    if d.usesReturn and elevators[d.map] then
      for _, floor in ipairs(doors.list) do
        if floor.destMap == d.map and floor.map ~= d.map then
          local list = exitNodesOf(d.map, d.tiles[1])
          local arrive = arrivalNodesOf(floor.map, floor.arrivalWarp)
          for _, a in ipairs(list) do
            for _, b in ipairs(arrive) do addEdge(a, b, nil, "elevator", d.id .. ">" .. floor.map) end
          end
        end
      end
    end
  end

  local function nodesAt(map, x, y)
    local out = {}
    local i = info[map]
    if not i then return out end
    for _, r in ipairs(Regions.standingNear(i, x, y)) do out[#out + 1] = nodeOf[map][r] end
    return out
  end
  World.nodesAt = nodesAt

  -- script edges
  for _, s in ipairs(catalog.scriptEdges or {}) do
    local from = nodesAt(s.from.map, s.from.x, s.from.y)
    local to = nodesAt(s.to.map, s.to.x, s.to.y)
    for _, a in ipairs(from) do
      for _, b in ipairs(to) do
        -- at: the cell the hop starts from (a person to talk to, a door);
        -- land: where it puts the player
        local at, land = { x = s.from.x, y = s.from.y }, { x = s.to.x, y = s.to.y }
        addEdge(a, b, s.req, "script", s.id, at, land)
        if s.twoWay then addEdge(b, a, s.req, "script", s.id, land, at) end
      end
    end
  end

  -- out of scope: no fixed edge into an out-of-scope map is usable (the
  -- doors themselves are out of the pool, see logic/doors.lua)
  if next(outMaps) then
    for _, e in ipairs(edges) do
      if outMaps[nodes[e.to].map] and not outMaps[nodes[e.from].map] then
        e.req = "OUT_OF_SCOPE"
        e.note = (e.note and (e.note .. " ") or "") .. "(out of scope)"
      end
    end
  end

  -- forced moves (checked by logic/strand.lua, not travelled by the sweep)
  local forced = {}
  for _, f in ipairs(catalog.forcedEdges or {}) do
    forced[#forced + 1] = { id = f.id, req = f.req, from = nodesAt(f.from.map, f.from.x, f.from.y),
      to = nodesAt(f.to.map, f.to.x, f.to.y) }
  end

  -- key areas
  local keyAreas, problems = {}, {}
  for _, k in ipairs(catalog.keyAreas or {}) do
    if outMaps[k.map] or (scopeSpec.outKeyAreas and scopeSpec.outKeyAreas[k.id]) then goto nextKeyArea end
    local list
    if k.anywhere then
      list = {}
      for _, n in pairs(nodeOf[k.map] or {}) do list[#list + 1] = n end
      table.sort(list)
    else
      list = nodesAt(k.map, k.x, k.y)
    end
    if #list == 0 then problems[#problems + 1] = "key area " .. k.id .. " has no standing region" end
    keyAreas[#keyAreas + 1] = { id = k.id, map = k.map, x = k.x, y = k.y, nodes = list,
      req = k.req, grants = k.grants or {}, note = k.note, goal = k.id == scopeSpec.goal, optional = k.optional,
      manual = k.manual, label = k.label, panel = k.panel,
      solved = k.solved, sequence = k.sequence, hole = k.hole, done = k.done }
    ::nextKeyArea::
  end

  -- encounter sources and the HM_USER rules (logic/catch.lua)
  local catch = Catch.build(maps, info, nodeOf, data, catalog, outMaps, { hmFree = hmFree })
  local wildNodes = {}
  for _, src in ipairs(catch.sources) do
    keyAreas[#keyAreas + 1] = src
    -- grass, cave and surfing encounters need no item: a player with a
    -- party can always lose one (logic/strand.lua, blackout)
    if src.id:find("^GRASS:") or src.id:find("^WATER:") then
      for _, n in ipairs(src.nodes) do wildNodes[n] = true end
    end
  end
  local outdoorNodes = {}
  for n, node in ipairs(nodes) do
    local env = maps[node.map].environment
    if env == "ROUTE" or env == "TOWN" then outdoorNodes[n] = true end
  end
  -- Pokemon Centers and the nodes a whiteout into each lands on
  local centers = {}
  for _, mapId in ipairs(sortedKeys(maps)) do
    local def = maps[mapId]
    if not outMaps[mapId] and World.isCenter(def) and def.warps[1] then
      centers[#centers + 1] = { map = mapId, nodes = nodesAt(mapId, def.warps[1].x, def.warps[1].y) }
    end
  end
  local derived = {}
  for k, v in pairs(catalog.derived or {}) do derived[k] = v end
  for k, v in pairs(catch.derived) do derived[k] = v end

  local start = nodesAt(catalog.start.map, catalog.start.x, catalog.start.y)
  if #start == 0 then problems[#problems + 1] = "start has no region" end
  for _, f in ipairs(forced) do
    if #f.from == 0 or #f.to == 0 then problems[#problems + 1] = "forced edge " .. f.id .. " has no region" end
  end
  for _, s in ipairs(catalog.scriptEdges or {}) do
    if #nodesAt(s.from.map, s.from.x, s.from.y) == 0 or #nodesAt(s.to.map, s.to.x, s.to.y) == 0 then
      problems[#problems + 1] = "script edge " .. s.id .. " has no region"
    end
  end

  local derivedOrder = sortedKeys(derived)

  return {
    maps = maps, info = info, ids = ids,
    nodes = nodes, nodeOf = nodeOf, edges = edges, forced = forced, cellGates = cellGates,
    wildNodes = wildNodes, outdoorNodes = outdoorNodes, centers = centers,
    doors = doors, keyAreas = keyAreas, start = start,
    derived = derived, derivedOrder = derivedOrder, learners = catch.learners,
    scope = scope, hmFree = hmFree, goal = scopeSpec.goal, outOfScope = outMaps,
    obstacleReq = obstacleReq, problems = problems, catalog = catalog,
    nodesAt = nodesAt, tagReq = tagReq,
  }
end

-- The vanilla layout: each pairable door with its own vanilla partner.
function World.vanillaLayout(world)
  local layout = {}
  for _, d in ipairs(world.doors.list) do
    if d.pairable then layout[d.id] = d.partner.id end
  end
  return layout
end

return World
