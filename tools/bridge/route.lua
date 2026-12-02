-- Route planning and travel over the randomized world (bridge `route_to` /
-- `travel_to`).
--
-- The graph is the logic's own: mod/logic/ builds the region graph from the
-- player's map data (logic/world.lua), the running seed's door layout comes
-- from the mod's exports (or is rebuilt from the save's stored seed and
-- scope with logic/seed.lua, as tools/seed.lua does), and requirements are
-- evaluated against what the player holds right now (items, badges, story
-- flags, the party's moves). Dev-only: it reads mod/logic/ straight from the
-- repo, the way `progress` reads completion.lua.
--
-- Loaded by play.lua as `loadfile(route.lua)(P)`.

local P = ...
local A, json = P.A, P.json
local reject = P.reject

local R = {}

-- ------------------------------------------------------------------ logic

local function logicReq(name) return P.logic.require(name) end

local worlds, layouts = {}, {}

-- world, layout, layout source, scope
local function context()
  local inp = A.routeInputs(P.game())
  if not (inp.maps and inp.tilesets) then reject("not_ready", "the game's map tables are not loaded") end
  local ex = inp.exports
  local scope = (ex and ex.scope) or inp.savedScope or "full"
  if scope ~= "johto" then scope = "full" end
  -- hm_free (ADR 0014): the save's value, as the mod publishes it; under it
  -- the logic drops the learner requirement of the seven HM field moves
  -- (the HM and the badge stay), so the planner must build the same world
  local hmFree = ex and ex.hmFree == true or false
  local Seed = logicReq("logic.seed")
  local wkey = scope .. (hmFree and ":hm_free" or "")
  local world = worlds[wkey]
  if not world then
    world = Seed.world(inp.maps, inp.tilesets, { pokemon = inp.pokemon, encounters = inp.encounters, scope = scope,
      hmFree = hmFree })
    worlds[wkey] = world
  end
  local layout, source
  if ex and ex.status == "ready" and type(ex.layout) == "table" and next(ex.layout) and ex.scope == scope then
    layout, source = ex.layout, "mod exports"
  elseif inp.savedSeed then
    local key = wkey .. ":" .. inp.savedSeed
    if not layouts[key] then
      local _, lay = Seed.beatable(world, inp.savedSeed)
      layouts[key] = lay
    end
    layout, source = layouts[key], "rebuilt from the save's seed " .. inp.savedSeed
  else
    layout, source = logicReq("logic.world").vanillaLayout(world), "vanilla (this save has no seed yet)"
  end
  return world, layout, source, scope
end

-- ------------------------------------------------------------------ has

-- Catalog grant -> the flag(s) that mean the player has it (pokecrystal
-- constants/event_flags.asm, engine_flags.asm), checked against the game's
-- own flag tables at run time (a name the game lacks is reported, not used).
-- The table lives with the mod (mod/ui/held.lua,
-- Held.STORY / ITEM_ALIAS / BADGES): the dead-end hint reads the save the
-- same way, so there is one source. Loaded on first use.
local Held
local function held()
  if not Held then Held = P.logic.require("ui.held") end
  return Held
end
local STORY = setmetatable({}, { __index = function(_, k) return held().STORY[k] end })

-- Boulder pushes (catalog key areas granting <PUZZLE>_BOULDER_n): like the
-- manual puzzles, a push the player can make (STRENGTH held) is "pending",
-- so a route through its bridge or ice stop forms and stops there.
local BOULDER_PUZZLES = {
  BLACKTHORN = { map = "BLACKTHORN_GYM_2F", label = "Blackthorn Gym boulders",
    how = "solve_puzzle on BLACKTHORN_GYM_2F (pushes the boulders into the pits; needs STRENGTH)" },
  ICE_PATH = { map = "ICE_PATH_B1F", label = "Ice Path B1F boulders",
    how = "solve_puzzle on ICE_PATH_B1F (pushes its boulders into the holes; they then stop slides on B2F)" },
}

-- Manual steps (logic/manual.lua): puzzles the logic counts as solvable once
-- reached. Their grants not yet held are "pending": the route may cross them
-- (has = true), and the step that does is marked manual so travel stops.
local function manualSteps(world)
  local Manual = P.logic.require("logic.manual", true)
  if Manual and Manual.steps then return Manual.steps(world), Manual end
  return {}, nil
end
-- catalog name -> item id where they differ (held.lua too)
local ITEM_ALIAS = setmetatable({}, { __index = function(_, k) return held().ITEM_ALIAS[k] end })
local function BADGE_LIST() return held().BADGES end

-- What the player holds now, in the catalog's vocabulary. `assume` adds
-- names on top (an AI that knows it is about to get something).
-- strict: leave out the pending manual steps (puzzles not yet done), so
-- the result is what the player can do NOW (trainers_left, healing, black-out
-- checks); plans keep them, to stop at the puzzle with manual_step.
local function liveHas(world, assume, strict)
  local g = P.game()
  local has, unmapped = {}, {}
  if #((g.save and g.save.party) or {}) > 0 then has.STARTER = true end
  local inv = A.inventory(g)
  for id in pairs(inv) do
    has[id] = true
    if tostring(id):match("_BALL$") then has.BALLS = true end
  end
  for name, id in pairs(held().ITEM_ALIAS) do if inv[id] then has[name] = true end end
  for _, b in ipairs(BADGE_LIST()) do
    if A.flag(g, "ENGINE_" .. b .. "BADGE") then has[b] = true end
  end
  for name, flags in pairs(held().STORY) do
    local list = type(flags) == "table" and flags or { flags }
    local all = true
    for _, f in ipairs(list) do
      local v = A.flag(g, f)
      if v == nil then unmapped[#unmapped + 1] = f; all = false elseif not v then all = false end
    end
    if all then has[name] = true end
  end
  -- field moves: HM_USER_<MOVE> means a party Pokemon knows the move now
  -- (the logic's own rule is "could catch one that learns it")
  local known = A.partyMoves(g)
  for _, fm in pairs(world.catalog.fieldMoves or {}) do
    if known[fm.move] then has["HM_USER_" .. fm.move] = true end
  end
  for _, name in ipairs(type(assume) == "table" and assume or {}) do has[tostring(name)] = true end
  local pending, candidates = {}, {}
  local steps, Manual = manualSteps(world)
  for _, step in ipairs(steps) do
    -- the logic's own "is it done?" when it has one (Manual.solved)
    if Manual and type(Manual.solved) == "function" then
      local ok, done = pcall(Manual.solved, world, step.id, function(name) return A.flag(g, name) == true end)
      if ok and done == true then
        for _, gname in ipairs(step.grants or {}) do has[gname] = true end
      end
    end
    candidates[#candidates + 1] = step
  end
  local Req = logicReq("logic.req")
  local order = {}
  for _, name in ipairs(world.derivedOrder) do
    if not name:match("^HM_USER_") then order[#order + 1] = name end
  end
  Req.derive(has, world.derived, order)
  -- a pending manual step is passable for planning only when what it needs
  -- is held now (the key area's req: STRENGTH for Ice Path's boulders);
  -- otherwise its grants stay missing, so a route through it reports the
  -- requirement instead of walking into a pocket to a manual_step
  local reqOf = {}
  for _, k in ipairs(world.keyAreas) do reqOf[k.id] = k.req end
  for _, step in ipairs(candidates) do
    local req = reqOf[step.id]
    if req == nil or Req.eval(req, has) then
      for _, gname in ipairs(step.grants or {}) do
        if not has[gname] then
          if not strict then has[gname] = true end
          pending[gname] = step
        end
      end
    end
  end
  Req.derive(has, world.derived, order)
  local Req0 = Req
  for _, k in ipairs(world.keyAreas) do
    local which = tostring(k.id):match("^(%u+)_BOULDER_%d+$") or tostring(k.id):match("^(ICE_PATH)_BOULDER_%d+$")
    local spec = which and BOULDER_PUZZLES[which]
    if spec and Req0.eval(k.req, has) then
      for _, gname in ipairs(k.grants or {}) do
        if not has[gname] then
          if not strict then has[gname] = true end
          pending[gname] = { id = which .. "_BOULDERS", label = spec.label, map = spec.map, how = spec.how }
        end
      end
    end
  end
  Req.derive(has, world.derived, order)
  return has, unmapped, pending
end

-- The pending manual step an edge's requirement crosses, or nil.
local function manualOn(req, pending)
  if req == nil or not next(pending) then return nil end
  for _, name in ipairs(logicReq("logic.req").names(req)) do
    local step = pending[name]
    if step and step.how then
      return { id = step.id, label = step.label, map = step.map, how = step.how, panel = json.null, note = json.null }
    end
    if step then
      local how = name:match("^UNOWN_PUZZLE_") and "solve_puzzle (or by hand: the panel)"
        or name == "UG_SWITCHES" and "solve_puzzle in the switch room (switches 3, 2, 1 from all off)"
        or "by hand"
      return { id = step.id, label = step.label, map = step.map, panel = step.panel or json.null,
        how = how, note = step.note or json.null }
    end
  end
  return nil
end

-- ------------------------------------------------------------------ search

-- tiny binary heap of { cost, node }
local function heapPush(h, item)
  h[#h + 1] = item
  local i = #h
  while i > 1 do
    local p = math.floor(i / 2)
    if h[p][1] <= h[i][1] then break end
    h[p], h[i] = h[i], h[p]
    i = p
  end
end
local function heapPop(h)
  local top = h[1]
  local last = table.remove(h)
  if #h > 0 then
    h[1] = last
    local i = 1
    while true do
      local l, r, s = i * 2, i * 2 + 1, i
      if l <= #h and h[l][1] < h[s][1] then s = l end
      if r <= #h and h[r][1] < h[s][1] then s = r end
      if s == i then break end
      h[s], h[i] = h[i], h[s]
      i = s
    end
  end
  return top
end

local KIND_COST = { walk = 0.05, connection = 1, door = 1, warp = 1, elevator = 2, script = 3, fly = 3, whiteout = 10 }

-- Cheapest path over the adjacency from any start node to any goal node.
-- usable(edge) decides which edges count. Returns the list of edges, or nil.
-- opts.costOf(edge): extra cost on top of the kind's (an unmet requirement
-- in the relaxed search); opts.extraEdges[node]: edges the adjacency lacks
-- (the whiteout from where you stand to the respawn).
local function search(world, adj, start, goals, usable, opts)
  local dist, prev, h = {}, {}, {}
  for _, s in ipairs(start) do
    dist[s] = 0
    heapPush(h, { 0, s })
  end
  local wildCost = opts and opts.avoid_wild and 2 or 0
  local costOf = opts and opts.costOf
  local extra = opts and opts.extraEdges
  local function edgesOf(n)
    local more = extra and extra[n]
    if not more then return adj[n] or {} end
    local all = {}
    for _, e in ipairs(adj[n] or {}) do all[#all + 1] = e end
    for _, e in ipairs(more) do all[#all + 1] = e end
    return all
  end
  while #h > 0 do
    local item = heapPop(h)
    local d, n = item[1], item[2]
    if d <= (dist[n] or math.huge) then
      if goals[n] then
        local path, cur = {}, n
        while prev[cur] do
          table.insert(path, 1, prev[cur].edge)
          cur = prev[cur].from
        end
        return path, n
      end
      for _, e in ipairs(edgesOf(n)) do
        if usable(e) then
          local nd = d + (KIND_COST[e.kind] or 1) + ((world.wildNodes[e.to] and e.kind ~= "walk") and wildCost or 0)
            + (costOf and costOf(e) or 0)
          if nd < (dist[e.to] or math.huge) then
            dist[e.to] = nd
            prev[e.to] = { from = n, edge = { from = n, to = e.to, req = e.req, kind = e.kind, note = e.note,
              at = e.at, land = e.land, fly = e.fly } }
            heapPush(h, { nd, e.to })
          end
        end
      end
    end
  end
  return nil
end

-- ------------------------------------------------------------------ fly

-- Fly as plan edges. The logic graph has none (the strand proof counts Fly
-- only as a way home), so the planner used to suggest a whiteout or a
-- 19-hop Surf where Fly takes a few presses (johto 101). When FLY can be
-- used now (A.canFly: the STORM badge and a user, which hm_free makes any
-- Pokemon while HM_FLY is in the bag; being indoors only means walking out
-- first), every outdoor node (world.outdoorNodes: ROUTE and TOWN maps, as
-- CheckOutdoorMap) gets an edge to each visited flypoint's landing cell
-- (A.flyPoints). nil when Fly is not usable or nothing is visited.
local function flyDests(world)
  local g = P.game()
  local user, why = A.canFly(g)
  if not user and why ~= "indoors" then return nil end
  local out = {}
  for _, fp in ipairs(A.flyPoints(g)) do
    local nodes = world.nodesAt(fp.map, fp.x, fp.y)
    if #nodes == 0 and world.info[fp.map] then
      local r = world.info[fp.map].regionOf(fp.x, fp.y)
      local n = r and world.nodeOf[fp.map][r]
      if n then nodes = { n } end
    end
    if nodes[1] then out[#out + 1] = { node = nodes[1], fp = fp } end
  end
  return #out > 0 and out or nil
end

-- A copy of the adjacency with the fly edges added (every list another
-- caller walks with pairs() is kept).
local function withFly(world, adj, dests)
  local out = {}
  for k, v in pairs(adj) do out[k] = v end
  for n in pairs(world.outdoorNodes or {}) do
    local list = {}
    for _, e in ipairs(adj[n] or {}) do list[#list + 1] = e end
    for _, d in ipairs(dests) do
      if d.node ~= n then
        list[#list + 1] = { to = d.node, kind = "fly", note = d.fp.spawn, land = { x = d.fp.x, y = d.fp.y },
          fly = { spawn = d.fp.spawn, town = d.fp.name, map = d.fp.map } }
      end
    end
    out[n] = list
  end
  return out
end

-- ------------------------------------------------------------------ steps

local SIDE_OF = { north = "up", south = "down", west = "left", east = "right" }

-- Cells on map `m` (region `r`) that step across the `side` connection into
-- region `to` of the neighbour (the same offset math as logic/world.lua).
local function edgeCells(world, m, r, toNode)
  local def = world.maps[m]
  local here = world.info[m]
  local destMap = world.nodes[toNode].map
  local out = {}
  for side, dir in pairs(SIDE_OF) do
    local conn = def.connections and def.connections[side]
    if conn and conn.mapId == destMap then
      local dest = world.info[destMap]
      local off = (conn.offset or 0) * 2
      for _, c in ipairs(here.borders[side]) do
        if c.region == r then
          local x, y
          if dir == "up" then x, y = c.x - off, dest.height - 1
          elseif dir == "down" then x, y = c.x - off, 0
          elseif dir == "left" then x, y = dest.width - 1, c.y - off
          else x, y = 0, c.y - off end
          if world.nodeOf[destMap][dest.regionOf(x, y) or -1] == toNode then
            out[#out + 1] = { x = c.x, y = c.y, dir = dir, arrive = { x = x, y = y } }
          end
        end
      end
    end
  end
  return out
end

-- The warp tile of door `id` that region `r` of its map can exit through.
local function doorTile(world, doorId, r)
  local door = world.doors.byId[doorId]
  if not door then return nil end
  local info = world.info[door.map]
  local C = logicReq("logic.collision")
  for _, t in ipairs(door.tiles) do
    for _, er in ipairs(info.exits[t] or {}) do
      if er == r then
        local w = world.maps[door.map].warps[t]
        return { x = w.x, y = w.y, warp = t, mat = C.carpetDirection(info.collAt(w.x, w.y)) or json.null }, door
      end
    end
  end
  local w = world.maps[door.map].warps[door.tiles[1]]
  return { x = w.x, y = w.y, warp = door.tiles[1], mat = json.null }, door
end

-- Unbeaten trainers whose line of sight the in-map walk from (ax, ay) to
-- (bx, by) cannot avoid. The walk (play.lua walkTo, A.planPath) steers round
-- sight cells at 40 extra steps each, so this plans the same way over the
-- map's land cells: a trainer standing still sees `sight` cells the way it
-- faces, a spinner or walker any way (it can turn before you pass), and
-- walls do not stop it (the cart's FacingPlayerDistance). Returns the
-- trainers whose sight covers that cheapest path: Sailor Kent on Olivine
-- Lighthouse 4F (7,14), facing left over the only way to the 3F stairs,
-- whom a heal walk from 5F met at 2-28 HP (johto 505).
local SIGHT_COST = 40
local function trainersOnWalk(world, map, ax, ay, bx, by)
  local info = world.info[map]
  local def = world.maps[map]
  if not (info and ax and bx) then return {} end
  local W = info.width
  local function key(x, y) return y * W + x end
  local g = P.game()
  -- every object stands in its own cell (people block the walk)
  local blocked = {}
  for _, obj in ipairs(def.objects or {}) do
    if obj.x and obj.y then blocked[key(obj.x, obj.y)] = true end
  end
  local DIRV = { right = { 1, 0 }, left = { -1, 0 }, down = { 0, 1 }, up = { 0, -1 } }
  local watchers, seenBy = {}, {}
  for _, obj in ipairs(def.objects or {}) do
    local t = obj.trainer
    if t and obj.x and obj.y and (obj.sight or 0) > 0 and not A.eventById(g, t.event) then
      local facing = A.moveFacing(obj.movement)
      watchers[#watchers + 1] = { obj = obj, facing = facing }
      for dir, d in pairs(DIRV) do
        if facing == "any" or facing == dir then
          for k = 1, obj.sight do
            local cx, cy = obj.x + d[1] * k, obj.y + d[2] * k
            if cx >= 0 and cx < W and cy >= 0 then
              local ck = key(cx, cy)
              seenBy[ck] = seenBy[ck] or {}
              seenBy[ck][#watchers] = true
            end
          end
        end
      end
    end
  end
  local dist, prev, h = { [key(ax, ay)] = 0 }, { [key(ax, ay)] = false }, {}
  heapPush(h, { 0, key(ax, ay) })
  local goal, found = key(bx, by), false
  while #h > 0 do
    local top = heapPop(h)
    local d0, k0 = top[1], top[2]
    if d0 <= (dist[k0] or math.huge) then
      if k0 == goal then found = true break end
      local x0, y0 = k0 % W, math.floor(k0 / W)
      for _, d in ipairs({ { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } }) do
        local nx, ny = x0 + d[1], y0 + d[2]
        if nx >= 0 and nx < W and ny >= 0 then
          local k = key(nx, ny)
          if (info.classAt(nx, ny) == "land" and not blocked[k]) or k == goal then
            local nd = d0 + 1 + ((seenBy[k] and k ~= goal) and SIGHT_COST or 0)
            if nd < (dist[k] or math.huge) then
              dist[k], prev[k] = nd, k0
              heapPush(h, { nd, k })
            end
          end
        end
      end
    end
  end
  local out = {}
  if not found then return out end
  local hit = {}
  local k = goal
  while k do
    for i in pairs(seenBy[k] or {}) do hit[i] = true end
    k = prev[k]
  end
  for i, wt in ipairs(watchers) do
    if hit[i] then
      local obj, t = wt.obj, wt.obj.trainer
      local info2 = A.trainerInfo(g, t.class, t.member)
      local pv = P.logic.trainerPreview(info2)
      out[#out + 1] = { x = obj.x, y = obj.y, sight = obj.sight, facing = wt.facing,
        name = info2 and info2.name or json.null, party_levels = pv.levels,
        vanilla_levels = pv.vanilla_levels, scaled = pv.scaled }
    end
  end
  return out
end
R.trainersOnWalk = trainersOnWalk

-- Turn the edge list into steps a player can follow.
local function buildSteps(world, layout, path, has, startX, startY, pending)
  pending = pending or {}
  local Req = logicReq("logic.req")
  local steps = {}
  local needs = {}
  local curX, curY = startX, startY
  for _, e in ipairs(path) do
    local a, b = world.nodes[e.from], world.nodes[e.to]
    local missing
    if e.req ~= nil and not Req.eval(e.req, has) then missing = Req.show(e.req) end
    local manual = manualOn(e.req, pending)
    if e.kind == "walk" then
      if e.req ~= nil then
        -- a pending manual step (a puzzle the logic counts as solvable,
        -- not yet done on the live flags) is NOT held: it is a manual step
        needs[#needs + 1] = { map = a.map, need = Req.show(e.req), held = missing == nil and manual == nil,
          at = { x = b.x, y = b.y }, manual = manual }
      end
    else
      local step = { kind = e.kind, from_map = a.map, to_map = b.map, req = e.req and Req.show(e.req) or json.null,
        held = missing == nil and manual == nil, needs_before = needs, manual = manual }
      for _, n in ipairs(needs) do if n.manual and not step.manual then step.manual = n.manual end end
      needs = {}
      if e.kind == "connection" then
        local cells = edgeCells(world, a.map, a.region, e.to)
        step.exit = cells[1] or json.null
        step.exit_options = #cells
      elseif e.kind == "door" or e.kind == "warp" then
        local tile, door = doorTile(world, e.note, a.region)
        step.door = e.note
        step.exit = tile or json.null
        if e.kind == "door" then
          local target = door and layout[door.id] and world.doors.byId[layout[door.id]]
          step.shuffled_to = target and target.id or json.null
          step.arrival = target and { x = target.arrivalX, y = target.arrivalY } or json.null
        elseif tile then
          local w = world.maps[a.map].warps[tile.warp]
          local dw = w and world.maps[w.destMap] and world.maps[w.destMap].warps[w.destWarp]
          step.arrival = dw and { x = dw.x, y = dw.y } or json.null
        end
      elseif e.kind == "fly" then
        -- FLY from wherever this map's walk ends (outdoors) to the town's
        -- flypoint: travel_to opens the picker and takes that row
        step.exit = json.null
        step.fly = e.fly or { spawn = e.note }
        step.note = ("FLY to %s"):format(tostring(e.fly and e.fly.town or e.note))
        step.arrival = e.land or json.null
      elseif e.kind == "whiteout" then
        -- not a walk: black out (black_out) or use the RETURN WING; you land
        -- at the next respawn (relaxed plans out of a pocket only)
        step.exit = json.null
        step.note = e.note or json.null
        step.arrival = e.land or json.null
      else
        step.note = e.note or json.null
        -- a script hop starts at its own cell (the person to talk to: the
        -- Indigo teleport guy at (1,9)) and lands where the script puts you
        -- (Logic.adjacency drops at/land, so look the edge up in the catalog)
        local at, land = e.at, e.land
        if not at and e.note then
          for _, se in ipairs(world.catalog.scriptEdges or {}) do
            if se.id == e.note then
              if se.from and se.from.map == a.map then at, land = se.from, se.to
              elseif se.twoWay and se.to and se.to.map == a.map then at, land = se.to, se.from end
            end
          end
        end
        step.exit = at and { x = at.x, y = at.y, talk = true } or { x = a.x, y = a.y }
        if land then step.arrival = { x = land.x, y = land.y } end
      end
      local ex = step.exit ~= json.null and step.exit or nil
      step.trainers = trainersOnWalk(world, a.map, curX, curY, ex and ex.x, ex and ex.y)
      step.wild = world.wildNodes[e.from] and true or false
      steps[#steps + 1] = step
      local arr = step.arrival ~= json.null and step.arrival or (ex and ex.arrive) or nil
      curX, curY = arr and arr.x, arr and arr.y
    end
  end
  return steps, needs
end

-- The player's region: standingNear on land, else (surfing) the water
-- region the cell itself is in.
local function startNodes(world, map, x, y)
  local out = world.nodesAt(map, x, y)
  if #out == 0 and world.info[map] then
    local r = world.info[map].regionOf(x, y)
    local n = r and world.nodeOf[map][r]
    if n then out = { n } end
  end
  return out
end

-- What a field-move requirement still needs, in words: the HM, the badge,
-- and who in the party knows it or could learn it.
local function fieldMoveHelp(world, names)
  local out = {}
  local g = P.game()
  for _, name in ipairs(names) do
    local fm = world.catalog.fieldMoves and world.catalog.fieldMoves[name]
    if fm then
      local inv = A.inventory(g)
      local learners = A.learners(g, fm.move)
      local knows, could = {}, {}
      for _, l in ipairs(learners) do
        if l.knows then knows[#knows + 1] = l.name .. " (slot " .. l.slot .. ")"
        else could[#could + 1] = l.name .. " (slot " .. l.slot .. ")" end
      end
      local parts = {}
      if not inv[fm.item] then parts[#parts + 1] = "you don't have " .. fm.item end
      if fm.badge and not A.flag(g, "ENGINE_" .. fm.badge .. "BADGE") then parts[#parts + 1] = "needs the " .. fm.badge .. " badge" end
      -- hm_free: the HM and the badge are all an HM field move needs
      local freed = world.hmFree == true and tostring(fm.item):match("^HM_") ~= nil
      if #knows == 0 and not freed then
        if #could > 0 then parts[#parts + 1] = "nobody knows " .. fm.move .. ": teach " .. fm.item .. " to " .. table.concat(could, " or ")
        else
          local txt = "no party Pokemon can learn " .. fm.move
          -- where to catch one (logic/catch.lua Catch.learnerSources)
          local Catch = P.logic.require("logic.catch", true)
          if Catch and Catch.learnerSources then
            local ok, res = pcall(Catch.learnerSources, world, fm.move)
            if ok and res and res.sources and #res.sources > 0 then
              local some = {}
              for i = 1, math.min(3, #res.sources) do
                local src = res.sources[i]
                some[#some + 1] = ("%s (%s, %s)"):format(src.species, src.method, src.map)
              end
              txt = txt .. ": catch one, e.g. " .. table.concat(some, ", ") .. " (route_to({learner=\"" .. fm.move .. "\"}) lists them all)"
            end
          end
          parts[#parts + 1] = txt
        end
      end
      out[name] = #parts > 0 and table.concat(parts, "; ") or "ready"
    end
  end
  return out
end
R.fieldMoveHelp = fieldMoveHelp

-- A press sequence across a sliding floor (logic/ice.lua Ice.route) with
-- what the player holds now, or nil.
function R.iceRoute(mapId, from, to)
  local Ice = P.logic.require("logic.ice", true)
  if not (Ice and Ice.route) then return nil end
  local world = context()
  if not (world.info[mapId] and world.info[mapId].hasIce) then return nil end
  local has = liveHas(world)
  local ok, dirs = pcall(Ice.route, world, mapId, from, to, has)
  return ok and dirs or nil
end

-- ------------------------------------------------------------------ plan

local function hasNurse(def)
  for _, obj in ipairs((def and def.objects) or {}) do
    if obj.sprite == "SPRITE_NURSE" then return true end
  end
  return false
end

-- Every repeatable heal point. Found by scanning the cart's map scripts for
-- `special HealParty` (the player's own scripts data, every object, bg and
-- coord event): the Pokemon Center nurses, Elm's lab healing machine
-- (ElmsLab.asm ElmsLabHealingMachine, bg_event 2, 1) and the Route 26 heal
-- house (Route26HealHouse.asm, the teacher at 2, 3). The rest of the hits are
-- one-time scenes (the rival in Cherrygrove, Lance in the Rocket base,
-- Proton in the well, Red) or pocket rooms (the S.S. Aqua, the mobile room).
-- Mom does not heal in Crystal.
local EXTRA_HEALS = {
  { map = "ELMS_LAB", x = 2, y = 1, kind = "machine" },
  { map = "ROUTE_26_HEAL_HOUSE", x = 2, y = 3, kind = "heal_house" },
}

function R.healSpots(world, nursesOnly)
  local out = {}
  for _, mapId in ipairs(world.ids) do
    if not world.outOfScope[mapId] then
      for _, obj in ipairs(world.maps[mapId].objects or {}) do
        if obj.sprite == "SPRITE_NURSE" then out[#out + 1] = { map = mapId, x = obj.x, y = obj.y, kind = "nurse" } end
      end
    end
  end
  if not nursesOnly then
    for _, h in ipairs(EXTRA_HEALS) do
      if world.maps[h.map] and not world.outOfScope[h.map] then out[#out + 1] = h end
    end
  end
  return out
end

-- The heal point on a map, for heal(): { map, x, y, kind } or nil.
function R.healSpotOn(mapId)
  local world = context()
  for _, h in ipairs(R.healSpots(world)) do
    if h.map == mapId then return h end
  end
  return nil
end

-- Nodes from which a heal point can be reached with what the player holds
-- (a reverse search over the usable edges).
local function healReach(world, adj, usable)
  local rev = {}
  for from, list in pairs(adj) do
    for _, e in ipairs(list) do
      if usable(e) then
        local l = rev[e.to]
        if not l then l = {}; rev[e.to] = l end
        l[#l + 1] = { from = from, kind = e.kind }
      end
    end
  end
  -- reverse cheapest-path search: dist[n] = hops from n to the nearest heal
  local dist, h = {}, {}
  for _, spot in ipairs(R.healSpots(world)) do
    for _, n in ipairs(world.nodesAt(spot.map, spot.x, spot.y)) do
      if not dist[n] then dist[n] = 0; heapPush(h, { 0, n }) end
    end
  end
  while #h > 0 do
    local item = heapPop(h)
    local d, n = item[1], item[2]
    if d <= (dist[n] or math.huge) then
      for _, back in ipairs(rev[n] or {}) do
        local nd = d + (KIND_COST[back.kind] or 1)
        if nd < (dist[back.from] or math.huge) then
          dist[back.from] = nd
          heapPush(h, { nd, back.from })
        end
      end
    end
  end
  return dist
end

-- Every node reachable from `from` over the usable edges (a forward flood).
local function forwardReach(adj, from, usable)
  local seen, q, head = {}, {}, 1
  for _, n in ipairs(from) do if not seen[n] then seen[n] = true; q[#q + 1] = n end end
  while head <= #q do
    local n = q[head]
    head = head + 1
    for _, e in ipairs(adj[n] or {}) do
      if not seen[e.to] and usable(e) then seen[e.to] = true; q[#q + 1] = e.to end
    end
  end
  return seen
end

-- The next whiteout's landing as graph nodes, with a label.
local function respawnNodes(world)
  local nr = A.nextRespawn(P.game())
  if not (nr and nr.map and nr.x and world.info[nr.map]) then return {}, nr end
  local nodes = world.nodesAt(nr.map, nr.x, nr.y)
  if #nodes == 0 then
    local r = world.info[nr.map].regionOf(nr.x, nr.y)
    local n = r and world.nodeOf[nr.map][r]
    if n then nodes = { n } end
  end
  if #nodes == 0 then
    -- the exit mat itself is a warp tile: the Center's own floor
    for _, n in pairs(world.nodeOf[nr.map] or {}) do nodes[#nodes + 1] = n; break end
  end
  return nodes, nr
end
R.respawnNodes = respawnNodes

-- Can the player at (map, x, y) still reach a heal point without blacking
-- out? (talk_to's one-way warning)
function R.healReachableAt(mapId, x, y)
  local world, layout = context()
  local Logic, Req = logicReq("logic.logic"), logicReq("logic.req")
  local has = liveHas(world, nil, true)
  local dist = healReach(world, Logic.adjacency(world, layout), function(e) return Req.eval(e.req, has) end)
  local best
  for _, n in ipairs(world.nodesAt(mapId, x, y)) do
    if dist[n] and (not best or dist[n] < best) then best = dist[n] end
  end
  return best ~= nil, best
end

-- Steps on map `m` from (ax, ay) to the goal (bx, by) over the logic's own
-- cells (land, cut trees, obstacles, water: an estimate of the walk), or to
-- talking range of it with `talk` (next to it, or across one solid cell: a
-- counter). nil when the BFS finds no way.
local LANDISH = { land = true, cut = true, obs = true, water = true, whirl = true, fall = true, current = true }
local function walkSteps(world, m, ax, ay, bx, by, talk)
  local info = world.info[m]
  if not (info and ax and ay and bx and by) then return nil end
  local W = info.width
  local function done(x, y)
    if x == bx and y == by then return true end
    if not talk then return false end
    local dx, dy = math.abs(x - bx), math.abs(y - by)
    return (dx + dy == 1) or (dx + dy == 2 and (dx == 0 or dy == 0))
  end
  local dist, q, head = { [ay * W + ax] = 0 }, { { ax, ay } }, 1
  while head <= #q do
    local c = q[head]
    head = head + 1
    local d = dist[c[2] * W + c[1]]
    if done(c[1], c[2]) then return d end
    for _, o in ipairs({ { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } }) do
      local nx, ny = c[1] + o[1], c[2] + o[2]
      local k = ny * W + nx
      if dist[k] == nil and nx >= 0 and ny >= 0 and nx < W and (LANDISH[info.classAt(nx, ny) or ""]
          or (nx == bx and ny == by)) then
        dist[k] = d + 1
        q[#q + 1] = { nx, ny }
      end
    end
  end
  return nil
end

-- How many steps the walk to the nearest heal point takes from here (the
-- same plan heal({go}) follows): each hop's walk to its exit, then the walk
-- from the last arrival to talking range of the nurse, machine or teacher.
-- nil when there is no plan or a walk can't be measured. heal({go}) uses it
-- to decide whether a poisoned Pokemon makes it without a potion (it used
-- the last two Potions one hop from the Route 26 heal house, johto 303).
function R.stepsToHeal(nearest)
  local plan = R.plan({ nearest = nearest or "HEAL" }, { brief = false })
  if not (plan and plan.ok) then return nil end
  local world = context()
  local g = P.game()
  local map, x, y = A.mapId(g), A.pos(g)
  local total = 0
  for _, st in ipairs(plan.steps or {}) do
    local ex = st.exit ~= json.null and st.exit or nil
    if not ex then return nil end
    local n = walkSteps(world, map, x, y, ex.x, ex.y)
    if not n then return nil end
    total = total + n + 1
    local arr = (st.arrival ~= json.null and st.arrival) or ex.arrive
    if not arr then return nil end
    map, x, y = st.to_map, arr.x, arr.y
  end
  local spot
  for _, h in ipairs(R.healSpots(world, nearest == "POKECENTER")) do
    if h.map == map then spot = h end
  end
  if not spot then return nil end
  local n = walkSteps(world, map, x, y, spot.x, spot.y, true)
  return n and (total + n) or nil
end

-- A toll on the way: the Route 43 Gate's Rockets take 1000 (all you have,
-- if less) from anyone walking through while they stand there (their
-- objects are visible: Route43Gate.asm's shakedown scene). travel_to pays it
-- (the scene is read out and the money change reported).
local TOLLS = { ROUTE_43_GATE = { cost = 1000, sprite = "SPRITE_ROCKET", who = "the Rockets in the Route 43 Gate" } }
-- The ways the player can face on arriving through a plan step: a carpet is
-- pressed toward its edge, a warp tile is stepped onto from a floor cell
-- beside it, a connection keeps the walking direction, and a door that
-- forces a step down off the arrival tile turns you down. nil = unknown.
local function arrivalFacings(world, st)
  local ex = st.exit ~= json.null and st.exit or nil
  if not ex or ex.talk then return nil end
  local C = logicReq("logic.collision")
  local out = {}
  local arr = st.arrival ~= json.null and st.arrival or nil
  local dinfo = world.info[st.to_map]
  if arr and dinfo and C.forcesStepDown(dinfo.collAt(arr.x, arr.y)) then return { down = true } end
  if st.kind == "connection" then
    if ex.dir then out[ex.dir] = true return out end
    return nil
  end
  if ex.mat and ex.mat ~= json.null then out[ex.mat] = true return out end
  local info = world.info[st.from_map]
  if not info then return nil end
  for _, dir in ipairs(C.DIRS) do
    local d = C.DELTA[dir]
    local c = info.collAt(ex.x - d[1], ex.y - d[2])
    if (C.isLand(c) or C.isWater(c)) and not C.isWarp(c) then out[dir] = true end
  end
  return next(out) and out or nil
end
local function tollOn(world, mapId, st, rearmed)
  local t = TOLLS[mapId]
  if not t then return nil end
  -- Route43Gate's shakedown (Route43GateRocketTakeoverScript) reads
  -- VAR_FACING: only a player facing up or down on arrival is stopped
  local faces = st and arrivalFacings(world, st)
  if faces and not faces.up and not faces.down then return nil end
  local g = P.game()
  local present = false
  for _, obj in ipairs((world.maps[mapId] and world.maps[mapId].objects) or {}) do
    if obj.sprite == t.sprite and A.objectVisible(g, obj.eventFlag) then present = true end
  end
  if not present then return nil end
  -- Route43Gate's shakedown is a scene script: armed at scene 0, and the
  -- payment sets it to 1 (the noop scene); no charge while it is not armed.
  -- Route 43's own NEWMAP callback (Route43CheckIfRocketsScene) re-arms it
  -- every time Route 43 loads while the hideout stands, so a plan that
  -- enters Route 43 before the gate pays again (`rearmed`): johto 202 was
  -- charged twice on one line
  local scenes = g.world and g.world.mapScenes
  local scene = type(scenes) == "table" and scenes[mapId] or nil
  if scene ~= nil and scene ~= 0 and not rearmed then return nil end
  local money = A.money(g) or 0
  local pay = math.min(t.cost, money)
  return { map = mapId, cost = t.cost, money = money, affordable = money >= t.cost,
    text = ("toll: %s take %d (you have %d%s; travel_to pays it, and it is charged again each time the way "
      .. "passes Route 43 first)"):format(t.who, t.cost, money,
      money >= t.cost and "" or ("; they take all %d"):format(pay)) }
end

-- Forced battles a hop runs into (a scene that starts a battle you cannot run
-- from, like Tin Tower 1F's Suicune). The logic owns this data; read it from
-- mod/logic when it is there (logic/forced.lua with forMap(world, map), or
-- catalog.forcedBattles rows { map, species, level, ... }), else nothing.
local function forcedOn(world, mapId)
  local rows = {}
  local F = P.logic.require("logic.forced", true)
  if F and type(F.forMap) == "function" then
    local ok, r = pcall(F.forMap, world, mapId)
    if ok and type(r) == "table" then rows = r end
  elseif type(world.catalog.forcedBattles) == "table" then
    for _, b in ipairs(world.catalog.forcedBattles) do
      if b.map == mapId then rows[#rows + 1] = b end
    end
  end
  local out = {}
  for _, b in ipairs(rows) do
    -- `flag`: the battle is done. `requires`: a scene guard (ADR 0010) holds
    -- the battle back until that flag is set, so it can't fire yet.
    local done = b.flag and A.flag(P.game(), b.flag)
    local held = b.requires and not A.flag(P.game(), b.requires)
    if not done and not held then
      out[#out + 1] = { species = b.species, level = P.logic.staticLevel(b), vanilla_level = b.level,
        escape = b.escape == true or b.canRun == true }
    end
  end
  return out
end

-- The Rocket Hideout B1F security cameras (TeamRocketBaseB1F.asm): five
-- coord_event pairs that call Rocket grunts down on you until the secret
-- switch, a BGEVENT_READ at (19,11) read from (19,12), sets
-- EVENT_TURNED_OFF_SECURITY_CAMERAS and every EVENT_SECURITY_CAMERA_n. They
-- stand nowhere the logic models, and johto 505 and 606 fired three to five
-- of them before reading the switch by hand. Once the base is cleared
-- (EVENT_TEAM_ROCKET_BASE_POPULATION) they do nothing. The first pair,
-- (24,2)/(24,3), fills the corridor from the Mahogany Mart stairs, so a first
-- visit meets it whatever the way; the switch turns the other four off.
local CAMERA_SWITCH = { id = "ROCKET_B1F_CAMERAS", map = "TEAM_ROCKET_BASE_B1F", x = 19, y = 11,
  off = "EVENT_TURNED_OFF_SECURITY_CAMERAS", cleared = "EVENT_TEAM_ROCKET_BASE_POPULATION",
  label = "the security camera switch (TEAM_ROCKET_BASE_B1F)",
  how = "stand at (19,12), face up and press A (talk_to 19,11): \"A secret switch! Better press it.\" turns the "
    .. "cameras off (EVENT_TURNED_OFF_SECURITY_CAMERAS); until then each camera cell calls Rocket grunts down" }
R.CAMERA_SWITCH = CAMERA_SWITCH

-- Are the B1F cameras still on (on that map, base not cleared, switch not read)?
function R.camerasOn()
  local g = P.game()
  return A.mapId(g) == CAMERA_SWITCH.map and not A.flag(g, CAMERA_SWITCH.off) and not A.flag(g, CAMERA_SWITCH.cleared)
end

-- What a key area's own requirement lacks: the names it mentions that are
-- not held (RADIO_CARD during the takeover, (not TAKEOVER | CLEARED_RADIO_TOWER):
-- CLEARED_RADIO_TOWER). A gate that only closes (MART_MAHOGANY's
-- not HELP_LANCE) has no name to fetch, so it is named as it reads.
local function keyAreaMissing(keyArea, has)
  local Req = logicReq("logic.req")
  local missing = {}
  for _, name in ipairs(Req.names(keyArea.req)) do if not has[name] then missing[#missing + 1] = name end end
  if #missing == 0 then missing[1] = Req.show(keyArea.req) end
  return missing
end
R.keyAreaMissing = keyAreaMissing

local function goalNodes(world, target)
  local goals, label, keyArea = {}, nil, nil
  if target.nearest == "POKECENTER" or target.nearest == "HEAL" then
    for _, h in ipairs(R.healSpots(world, target.nearest == "POKECENTER")) do
      for _, n in ipairs(world.nodesAt(h.map, h.x, h.y)) do goals[n] = true end
    end
    label = target.nearest == "HEAL" and "nearest heal point" or "nearest Pokemon Center"
  elseif target.nearest == "WILD" then
    for n in pairs(world.wildNodes) do goals[n] = true end
    label = "nearest wild area"
  elseif target.key_area then
    for _, k in ipairs(world.keyAreas) do
      if k.id == target.key_area then keyArea = k end
    end
    if not keyArea then
      local ids = {}
      for _, k in ipairs(world.keyAreas) do if not k.optional then ids[#ids + 1] = k.id end end
      reject("bad_request", "unknown key area " .. target.key_area .. " (have " .. table.concat(ids, ", ") .. ")")
    end
    for _, n in ipairs(keyArea.nodes) do goals[n] = true end
    label = keyArea.id .. " (" .. keyArea.map .. ")"
  else
    if not world.nodeOf[target.map] then reject("bad_request", "unknown map " .. tostring(target.map)) end
    if target.x and target.y then
      for _, n in ipairs(world.nodesAt(target.map, target.x, target.y)) do goals[n] = true end
    else
      for _, n in pairs(world.nodeOf[target.map]) do
        if world.nodes[n].kind == "land" then goals[n] = true end
      end
    end
    label = target.map
  end
  if next(goals) == nil then reject("bad_request", "the target has no standing region") end
  return goals, label, keyArea
end

-- Inside the Elite Four (a member's room, not the Indigo Center): each
-- room's entrance is sealed behind you once you walk in (WillsRoom.asm and
-- the others changeblock the door shut on entry), which the logic graph
-- does not model, and the Indigo Center's scene clears every
-- EVENT_BEAT_ELITE_4_* flag. So no walk leads out, and the RETURN WING or a
-- whiteout ends the league run. Plans for anything outside the chain say
-- so instead of routing through the sealed door.
local LEAGUE_CENTER = "INDIGO_PLATEAU_POKECENTER_1F"
local function inLeagueRoom(m) return P.inLeague ~= nil and P.inLeague(m) and m ~= LEAGUE_CENTER end
R.inLeagueRoom = inLeagueRoom
R.LEAGUE_NOTE = "you are inside the Elite Four: each room's door locks behind you, so no walk leads out, and the only "
  .. "way on is the next room (league_next). Leaving by the RETURN WING or a whiteout ends this league run (the Indigo "
  .. "Center clears the beaten members). Heal with items between rooms (use_item; level_to_cap's candy gives a "
  .. "fainted Pokemon its level-up HP back when the cap has risen)"

function R.plan(target, opts)
  opts = opts or {}
  local world, layout, source, scope = context()
  local Logic = logicReq("logic.logic")
  local Req = logicReq("logic.req")
  local g = P.game()
  local map, px, py = A.mapId(g), A.pos(g)
  if inLeagueRoom(map) and not (target.key_area == "ELITE_FOUR" or (target.map and P.inLeague(target.map))) then
    return { ok = false, reason = "in_league", scope = scope, layout = source, from = { map = map, x = px, y = py },
      target = target.map or target.key_area or target.nearest or json.null, note = R.LEAGUE_NOTE }
  end
  local start = startNodes(world, map, px, py)
  if #start == 0 then reject("no_region", ("(%d,%d) on %s is in no region of the logic graph"):format(px, py, map)) end
  local goals, label, keyArea = goalNodes(world, target)
  local has, unmapped, pending = liveHas(world, opts.assume)
  local adj = Logic.adjacency(world, layout)
  local flyTo = opts.fly ~= false and flyDests(world) or nil
  if flyTo then adj = withFly(world, adj, flyTo) end
  -- avoid: maps the route must not enter (a puzzle you'd rather go round)
  local avoidMap = {}
  for _, m in ipairs(type(opts.avoid) == "table" and opts.avoid or {}) do avoidMap[tostring(m)] = true end
  local function allowed(e) return not avoidMap[world.nodes[e.to].map] end
  local out_skipped, out_noreturn, out_respawn_returns
  -- A Strength boulder that only stands in the way (Slowpoke Well B1F, Union
  -- Cave B1F: Manual.boulders kind "path") goes back to its cell every time
  -- the map loads, so each crossing is another solve_puzzle stop (three in
  -- one johto 202 run). Such a walk edge (req STRENGTH) costs like 6 doors.
  local strengthMemo = {}
  local function boulderCost(e)
    if e.kind ~= "walk" or e.req == nil then return 0 end
    local c = strengthMemo[e.req]
    if c == nil then
      c = 0
      for _, name in ipairs(Req.names(e.req)) do if name == "STRENGTH" then c = 6 end end
      strengthMemo[e.req] = c
    end
    return c
  end
  local planOpts = { avoid_wild = opts.avoid_wild, costOf = boulderCost }
  local path, reached = search(world, adj, start, goals, function(e) return allowed(e) and Req.eval(e.req, has) end, planOpts)
  -- the nearest heal point: prefer one the route to which never takes a
  -- one-way step you cannot come back from (a ledge into a pocket with a
  -- Center in it, Mt. Mortar 1F -> Cianwood PC), when there is one
  -- "can you come back" is judged on what you can do NOW: pending puzzles
  -- (not yet solved) don't count as a way back
  local strictHas = liveHas(world, opts.assume, true)
  if path and (target.nearest == "POKECENTER" or target.nearest == "HEAL") then
    -- the heal you can come BACK from: from the heal point, can you walk to
    -- where you are now (with what you hold now)? A Center past a one-way
    -- drop (Victory Road's, from Blackthorn Gym 2F) heals you somewhere you
    -- can't return from. Take the nearest one you can come back from; if
    -- there is none, keep the nearest and say so.
    local usableNow = function(e) return allowed(e) and Req.eval(e.req, strictHas) end
    -- "back" = back to where you stand (a node of it): the Cianwood PC
    -- pocket reaches the bottom of Mt. Mortar 1F, but not the part above the
    -- drop you came from
    local startSet = {}
    for _, n in ipairs(start) do startSet[n] = true end
    local function comesBack(node)
      local seen = forwardReach(adj, { node }, usableNow)
      for n in pairs(startSet) do if seen[n] then return true end end
      return false
    end
    if not comesBack(reached) then
      local goals2, skipped = {}, {}
      for k, v in pairs(goals) do goals2[k] = v end
      local cur, curReached = path, reached
      local found = false
      for _ = 1, 16 do
        goals2[curReached] = nil
        skipped[#skipped + 1] = world.nodes[curReached] and world.nodes[curReached].map or "?"
        if not next(goals2) then break end
        cur, curReached = search(world, adj, start, goals2, function(e) return allowed(e) and Req.eval(e.req, has) end, planOpts)
        if not cur then break end
        if comesBack(curReached) then found = true break end
      end
      if found then
        path, reached = cur, curReached
        out_skipped = skipped
      else
        out_noreturn = true
        -- does a whiteout bring you back instead?
        local rn = respawnNodes(world)
        if #rn > 0 then
          local seen = forwardReach(adj, rn, usableNow)
          for n in pairs(startSet) do if seen[n] then out_respawn_returns = true break end end
        end
      end
    end
  end
  local out = { target = label, scope = scope, layout = source, from = { map = map, x = px, y = py } }
  if out_skipped and #out_skipped > 0 then
    out.skipped_heal = out_skipped
    out.note_heal = "nearer heal points skipped: from them there is no way back to here"
  end
  if out_noreturn then
    out.no_return = true
    out.note_heal = "no heal point lets you come back here (" .. tostring(map) .. ") afterwards: this one is the nearest"
      .. (out_respawn_returns and "; the respawn does lead back (return_home with the RETURN WING, or black_out)" or "")
    out.respawn_returns = out_respawn_returns or false
  end
  if keyArea then
    out.key_area = { id = keyArea.id, map = keyArea.map, x = keyArea.x or json.null, y = keyArea.y or json.null,
      req = keyArea.req and Req.show(keyArea.req) or json.null,
      req_held = Req.eval(keyArea.req, has), grants = keyArea.grants }
  end
  if not path then
    out.ok = false
    -- cut off in a pocket? The next whiteout's landing, and whether you can
    -- walk there from here with what you hold
    local rnodes, nr = respawnNodes(world)
    local okEdge = function(e) return allowed(e) and Req.eval(e.req, has) end
    local respawnHere = false
    if #rnodes > 0 then
      local here = forwardReach(adj, start, okEdge)
      for _, n in ipairs(rnodes) do if here[n] then respawnHere = true end end
    end
    -- what is in the way: the same search with every requirement waived,
    -- but each unmet one costs as much as a long detour, so the plan shown
    -- needs the fewest things you lack; and from a pocket a whiteout (to the
    -- respawn) is one more way out. Waiving everything at the same cost
    -- named the nearest gates (CUT, SURF from Goldenrod Gym) instead of the
    -- one the way on really needs (CLEARED_SLOWPOKE_WELL after a blackout),
    -- and from Kurt's House, where no edge at all leads on, nothing.
    local extraEdges
    if #rnodes > 0 and not respawnHere then
      local land = nr and nr.x and { x = nr.x, y = nr.y } or nil
      extraEdges = {}
      for _, sn in ipairs(start) do
        local list = {}
        for _, rn in ipairs(rnodes) do
          list[#list + 1] = { to = rn, kind = "whiteout", land = land,
            note = ("black out or use the RETURN WING: you land at %s"):format(tostring(nr and nr.map)) }
        end
        extraEdges[sn] = list
      end
    end
    local relaxedOpts = { avoid_wild = opts.avoid_wild, extraEdges = extraEdges,
      costOf = function(e) return (e.req ~= nil and not Req.eval(e.req, has)) and 50 or 0 end }
    local relaxed = search(world, adj, start, goals, function(e) return allowed(e) end, relaxedOpts)
    local viaWhiteout = relaxed ~= nil and relaxed[1] ~= nil and relaxed[1].kind == "whiteout"
    out.reason = relaxed and "requirements" or "unreachable"
    -- the goal after a whiteout: straight away (fromRespawn), or once the
    -- missing names are held (viaWhiteout)
    if #rnodes > 0 and not respawnHere then
      local fromRespawn = search(world, adj, rnodes, goals, okEdge, opts)
      if fromRespawn or viaWhiteout then
        -- only when black_out can really lose a battle from here
        local how = P.blackoutFeasible and P.blackoutFeasible() or nil
        -- or wild Pokemon elsewhere in the pocket (black_out works on the map
        -- you stand on: walk there first)
        local wildMap, wildHops
        if not how then
          -- the NEAREST wild area you can walk to now (no pending puzzles,
          -- nothing assumed), not just any node the plan's graph touches
          local strict = liveHas(world, nil, true)
          local goalsW = {}
          for n in pairs(world.wildNodes) do
            if world.nodes[n] and world.nodes[n].map ~= map then goalsW[n] = true end
          end
          local wpath, wnode = search(world, adj, start, goalsW, function(e) return allowed(e) and Req.eval(e.req, strict) end, opts)
          if wpath and wnode then
            wildMap, wildHops = world.nodes[wnode].map, #wpath
            how = "wild"
          end
        end
        out.respawn = nr
        if wildMap then out.blackout_map, out.blackout_hops = wildMap, wildHops end
        local after
        if fromRespawn then
          after = ("the route is %d hops"):format(#fromRespawn)
        else
          local names, seenN = {}, {}
          for _, e in ipairs(relaxed) do
            if e.req ~= nil and not Req.eval(e.req, has) then
              for _, name in ipairs(Req.names(e.req)) do
                if not has[name] and not seenN[name] then seenN[name] = true; names[#names + 1] = name end
              end
            end
          end
          after = ("the way on still needs %s (see missing and steps)"):format(table.concat(names, ", "))
        end
        -- the mod's RETURN WING goes to the same safe Center with no battle
        -- and no money lost: suggest it first when it is in the bag
        local ex = A.exportsOf(P.game())
        local wing = ex and type(ex.returnItem) == "string" and ex.returnItem or nil
        if wing and A.inventoryCount(P.game(), wing) > 0 and nr and nr.source == "last safe Center" then
          out.hint = "return_home"
          out.note = ("no way from here with what you hold; the %s takes you to %s (no battle, no money lost), "
            .. "from where %s: return_home (or use_item %s)"):format(wing, tostring(nr.map), after, wing)
          out.blackout_alternative = how and "blackout_only" or "stuck"
        elseif how then
          out.hint = "blackout_only"
          out.note = ("no way from here with what you hold, but after a whiteout (respawn: %s) %s. "
            .. "Black out (black_out does it, losing to a %s Pokemon%s), or get what is missing"):format(tostring(nr.map),
            after, how == "wild" and "wild" or "trainer's",
            wildMap and (" on " .. wildMap .. ": go there first, black_out works on the map you stand on") or "")
        else
          out.hint = "stuck"
          out.note = ("no way from here with what you hold, and no wild Pokemon or unbeaten trainer you can reach to "
            .. "black out against: this is a softlock; reload a checkpoint (after a whiteout the respawn %s would lead on)")
            :format(tostring(nr.map))
        end
      end
    end
    if relaxed then
      local steps, tail = buildSteps(world, layout, relaxed, has, px, py, pending)
      local missing, seen = {}, {}
      for _, e in ipairs(relaxed) do
        if e.req ~= nil and not Req.eval(e.req, has) then
          for _, name in ipairs(Req.names(e.req)) do
            if not has[name] and not seen[name] then seen[name] = true; missing[#missing + 1] = name end
          end
        end
      end
      -- the key area's own requirement counts too, not only the gates on
      -- the way (RADIO_CARD during the takeover behind a gate: both)
      if keyArea and keyArea.req ~= nil and not Req.eval(keyArea.req, has) then
        for _, name in ipairs(keyAreaMissing(keyArea, has)) do
          if not seen[name] then seen[name] = true; missing[#missing + 1] = name end
        end
        out.key_area_missing = keyAreaMissing(keyArea, has)
      end
      out.missing = missing
      if viaWhiteout then out.via_whiteout = true end
      local help = fieldMoveHelp(world, missing)
      if next(help) then out.help = help end
      out.steps = opts.brief and R.briefSteps(steps) or steps
      out.final_needs = tail
    elseif keyArea and keyArea.req ~= nil and not Req.eval(keyArea.req, has) then
      out.key_area_missing = keyAreaMissing(keyArea, has)
      out.missing = out.key_area_missing
    end
    if #unmapped > 0 then out.unmapped_flags = unmapped end
    return out
  end
  -- a key area you can walk to whose own requirement is not held (JASMINE
  -- before JASMINE_RETURNED): the walk is there, the battle or gift is not.
  -- Say what is missing instead of ok (travel_to stops, no_route)
  if keyArea and keyArea.req ~= nil and not Req.eval(keyArea.req, has) then
    local missing = keyAreaMissing(keyArea, has)
    local steps0, tail0 = buildSteps(world, layout, path, has, px, py, pending)
    out.ok = false
    out.reason = "key_area_requirements"
    out.missing = missing
    out.note = ("you can walk to %s (%d hops), but %s needs %s first; with assume you can plan past it"):format(
      tostring(keyArea.map), #steps0, tostring(keyArea.id), Req.show(keyArea.req))
    local help = fieldMoveHelp(world, missing)
    if next(help) then out.help = help end
    out.steps = opts.brief and R.briefSteps(steps0) or steps0
    out.final_needs = tail0
    if #unmapped > 0 then out.unmapped_flags = unmapped end
    return out
  end
  local steps, tail = buildSteps(world, layout, path, has, px, py, pending)
  -- one-way warnings: an edge out of the region set that can still reach a
  -- heal point into one that cannot (a ledge, a hole, a one-way door)
  local usable = function(e) return Req.eval(e.req, has) end
  local hdist = healReach(world, adj, usable)
  local warns = {}
  local startCan = false
  for _, n in ipairs(start) do if hdist[n] then startCan = true end end
  if not startCan and has.STARTER then
    -- grants you can still pick up from here count (Burned Tower B1F: the
    -- beasts' scene opens the ladder up), so add every key area within
    -- reach whose requirement holds, until nothing new is granted
    local has2 = {}
    for k, v in pairs(has) do has2[k] = v end
    local order = {}
    for _, name in ipairs(world.derivedOrder or {}) do if not name:match("^HM_USER_") then order[#order + 1] = name end end
    local grew = false
    for _ = 1, 12 do
      local seen = Logic.sweep(world, adj, has2, start)
      local added = false
      for _, ka in ipairs(world.keyAreas or {}) do
        if Req.eval(ka.req, has2) then
          for _, n in ipairs(ka.nodes or {}) do
            if seen[n] then
              for _, gname in ipairs(ka.grants or {}) do
                if not has2[gname] then has2[gname] = true; added = true end
              end
              break
            end
          end
        end
      end
      if not added then break end
      grew = true
      Req.derive(has2, world.derived, order)
    end
    if grew then
      local hdist2 = healReach(world, adj, function(e) return Req.eval(e.req, has2) end)
      for _, n in ipairs(start) do if hdist2[n] then startCan = true end end
    end
  end
  if not startCan and has.STARTER then
    warns[#warns + 1] = "already cut off: no heal point is reachable from here without blacking out"
  end
  local function oneWay(e)
    for _, back in ipairs(adj[e.to] or {}) do
      if back.to == e.from and usable(back) then return false end
    end
    return true
  end
  -- a one-way edge into a pocket: from where it lands you can never get back
  -- to where you were (a heal inside the pocket, Cianwood PC after the Mt.
  -- Mortar drop, does not make it safe). Leaving then needs a whiteout.
  local backMemo = {}
  local function noWayBack(e)
    if not oneWay(e) then return false end
    local seen = backMemo[e.to]
    if not seen then
      seen = forwardReach(adj, { e.to }, function(e2) return Req.eval(e2.req, strictHas) end)
      backMemo[e.to] = seen
    end
    return not seen[e.from]
  end
  local respawnLabel
  local function respawnText()
    if respawnLabel == nil then
      local _, nr = respawnNodes(world)
      respawnLabel = nr and nr.map or "unknown"
    end
    return respawnLabel
  end
  local idx = 1
  local groupIdx, groupCount = {}, {}
  for _, e in ipairs(path) do
    local da, db = hdist[e.from], hdist[e.to]
    local w
    if e.kind == "fly" then
      -- (a flight lands at a town: no ledge, and Fly is the way back)
    elseif da and not db then
      w = "no heal point is reachable after it without blacking out"
    elseif da and noWayBack(e) then
      w = ("no way back from there: leaving needs a whiteout (next respawn: %s)%s"):format(respawnText(),
        db and "; a heal point inside is reachable" or "")
    elseif da and db and db - da >= 4 and oneWay(e) then
      w = ("the nearest heal goes from %d to %d hops and there is no way straight back"):format(
        math.floor(da + 0.5), math.floor(db + 0.5))
    end
    if w then
      local a, b = world.nodes[e.from], world.nodes[e.to]
      w = ("one-way %s on %s to (%d,%d) %s: %s"):format(e.kind == "walk" and "drop" or e.kind, a.map,
        b.x, b.y, b.map, w)
      -- one warning per map and kind: a floor of ledges (Tin Tower 5F) is one
      -- pocket, not eight
      local gk = a.map .. "|" .. e.kind
      if groupIdx[gk] then
        groupCount[gk] = groupCount[gk] + 1
      else
        warns[#warns + 1] = w
        groupIdx[gk], groupCount[gk] = #warns, 0
      end
      if steps[idx] then steps[idx].cut_off = w end
    end
    if e.kind ~= "walk" then idx = idx + 1 end
  end
  for gk, n in pairs(groupCount) do
    if n > 0 then warns[groupIdx[gk]] = warns[groupIdx[gk]] .. (" (and %d more like it on this map)"):format(n) end
  end
  local rearmed, tolls = false, 0
  for i, st in ipairs(steps) do
    local f = forcedOn(world, st.to_map)
    if #f > 0 then st.forced = f end
    local toll = tollOn(world, st.to_map, st, rearmed)
    if toll then
      st.toll = toll
      tolls = tolls + 1
      toll.hop = i
      -- (the same words each re-plan: travel_to shows a warning once)
      warns[#warns + 1] = toll.text
    end
    -- loading Route 43 re-arms the gate for any later hop into it
    if st.to_map == "ROUTE_43" then rearmed = true end
  end
  if tolls > 1 then warns[#warns + 1] = ("this route pays the Route 43 Gate toll %d times"):format(tolls) end
  -- a key area whose grants change the world on the way out (Pryce's badge
  -- is the 7th: TAKEOVER puts Rockets in Goldenrod's way): from where you
  -- win it, can you still get back to where you set out? If not, say so
  if keyArea and keyArea.grants and reached then
    local has2 = {}
    for k, v in pairs(has) do has2[k] = v end
    local newly = {}
    for _, gname in ipairs(keyArea.grants) do has2[gname] = true end
    local order = {}
    for _, name in ipairs(world.derivedOrder or {}) do if not name:match("^HM_USER_") then order[#order + 1] = name end end
    Req.derive(has2, world.derived, order)
    for k in pairs(has2) do if not has[k] then newly[#newly + 1] = k end end
    table.sort(newly)
    if #newly > 0 then
      local before = forwardReach(adj, { reached }, function(e) return Req.eval(e.req, has) end)
      local after = forwardReach(adj, { reached }, function(e) return Req.eval(e.req, has2) end)
      local backBefore, backAfter = false, false
      for _, n in ipairs(start) do
        if before[n] then backBefore = true end
        if after[n] then backAfter = true end
      end
      local nb, na = 0, 0
      for _ in pairs(before) do nb = nb + 1 end
      for _ in pairs(after) do na = na + 1 end
      -- cut off: no way back to where you set out, or most of the world
      -- you could reach from there is gone (Pryce: the takeover seals the
      -- Mahogany Gym pocket even when you start inside it)
      local shrank = nb > 0 and na < nb / 2
      if (backBefore and not backAfter) or shrank then
        local _, nr = respawnNodes(world)
        local takeover = false
        for _, n in ipairs(newly) do if n == "TAKEOVER" then takeover = true end end
        local w = ("winning %s grants %s, which changes the world%s: afterwards %s, and leaving needs the RETURN WING "
          .. "or a whiteout (both go to the next respawn: %s)"):format(tostring(keyArea.id), table.concat(newly, ", "),
          takeover and " (it starts the Rocket takeover; Goldenrod closes, as the mod's gym warning says)" or "",
          (backBefore and not backAfter) and ("there is no way back from " .. tostring(keyArea.map) .. " to " .. tostring(map))
            or ("only %d of the %d areas you could reach from there still can be"):format(na, nb),
          nr and tostring(nr.map) or "unknown")
        warns[#warns + 1] = w
        out.after_win = { grants = newly, cut_off = true, reach_before = nb, reach_after = na, takeover = takeover }
      else
        -- not cut off by it (a gym that is a pocket already: Cianwood Gym,
        -- where the mod's dead_end.warning is null too, johto 505), but a win
        -- that starts the takeover still closes Goldenrod: say so
        for _, n in ipairs(newly) do
          if n == "TAKEOVER" then
            warns[#warns + 1] = ("winning %s grants %s: it starts the Rocket takeover (Goldenrod closes)")
              :format(tostring(keyArea.id), table.concat(newly, ", "))
            out.after_win = { grants = newly, cut_off = false, reach_before = nb, reach_after = na, takeover = true }
          end
        end
      end
    end
  end
  local boulderMaps, bmSeen = {}, {}
  for _, e in ipairs(path) do
    local m = world.nodes[e.from] and world.nodes[e.from].map
    if boulderCost(e) > 0 and m and not bmSeen[m] then bmSeen[m] = true; boulderMaps[#boulderMaps + 1] = m end
  end
  if #boulderMaps > 0 then
    warns[#warns + 1] = ("Strength boulders on %s: they go back every time the map loads, so travel_to stops there "
      .. "(manual_step: solve_puzzle) on each visit; avoid: [map] plans round them"):format(table.concat(boulderMaps, ", "))
  end
  -- the Rocket Hideout B1F cameras, still on, on the way (R.CAMERA_SWITCH)
  if not A.flag(g, CAMERA_SWITCH.off) and not A.flag(g, CAMERA_SWITCH.cleared) then
    local via = map == CAMERA_SWITCH.map
    for _, st in ipairs(steps) do if st.from_map == CAMERA_SWITCH.map then via = true end end
    if via then
      warns[#warns + 1] = ("security cameras on %s call Rocket grunts down until the secret switch is read; "
        .. "travel_to reads it first (%s)"):format(CAMERA_SWITCH.map, CAMERA_SWITCH.how)
    end
  end
  local flights = {}
  for _, st in ipairs(steps) do if st.kind == "fly" then flights[#flights + 1] = st.note end end
  if #flights > 0 then
    warns[#warns + 1] = ("uses Fly: %s (travel_to flies; fly: false plans without it)"):format(table.concat(flights, ", "))
    out.uses_fly = true
  end
  if #warns > 0 then out.warn = warns end
  out.ok = true
  out.hops = #steps
  out.to_map = #steps > 0 and steps[#steps].to_map or map
  if opts.brief then
    out.steps = R.briefSteps(steps)
  else
    out.steps = steps
  end
  out.final_needs = tail
  if target.x and target.y then out.final = { x = target.x, y = target.y } end
  -- a key area: all the way to its cell (its person: stand by and face them)
  if keyArea and keyArea.x and keyArea.y then out.final = { x = keyArea.x, y = keyArea.y } end
  if #unmapped > 0 then out.unmapped_flags = unmapped end
  return out
end

-- one line per hop: { map, door, exit, arrival } (+ warn when a trainer may
-- see the walk, or a requirement / puzzle / one-way drop stands on the way)
function R.briefSteps(steps)
  do
    local short = {}
    for i, st in ipairs(steps) do
      local ex = st.exit ~= json.null and st.exit or nil
      local h = { map = st.from_map, door = st.door or (st.kind == "fly" and st.note) or st.kind, to = st.to_map,
        exit = ex and { x = ex.x, y = ex.y, mat = ex.mat ~= json.null and ex.mat or nil, dir = ex.dir } or json.null,
        arrival = st.arrival or (ex and ex.arrive) or json.null }
      local warn = {}
      for _, t in ipairs(st.trainers or {}) do
        warn[#warn + 1] = ("%s L%s at %d,%d"):format(tostring(t.name),
          table.concat(t.party_levels or {}, "/"), t.x, t.y)
      end
      for _, n in ipairs(st.needs_before or {}) do
        warn[#warn + 1] = (n.held and "uses " or "needs ") .. tostring(n.need)
      end
      if st.manual then warn[#warn + 1] = "manual: " .. st.manual.how end
      if st.cut_off then warn[#warn + 1] = "CUT OFF: " .. st.cut_off end
      if st.toll then warn[#warn + 1] = st.toll.text end
      if #warn > 0 then h.warn = table.concat(warn, "; ") end
      if st.forced then h.forced = st.forced end
      short[i] = h
    end
    return short
  end
end

-- ------------------------------------------------------------------ travel

-- Carry the plan out one hop at a time, re-planning after every hop (the
-- world may disagree with the static plan: an NPC, a script). Stops on a
-- battle, dialogue, a requirement the player does not hold, or anything
-- unexpected, and says where.
local puzzleFor

-- The cell solve_puzzle aims at: the walk's own goal, unless a person
-- stands on it (a key area's leader, Chuck at (4,1)); then a free cell next
-- to it. A warp tile is a good target, the solver walks onto ladders and
-- doors: Union Cave B1F's ladder (3,11) is the goal, and the old
-- "standable" rule (plain floor, no warp tile) moved it to (2,11), from
-- which no push sequence exists (full 4242, travel_to(SABRINA)).
function R.puzzleGoal(g, goal)
  if not goal then return nil end
  if A.npcAt(g, goal.x, goal.y) then
    local nx, ny = A.standableNear(g, goal.x, goal.y)
    return { x = nx, y = ny }
  end
  return goal
end
local function world0() return (context()) end

-- A walk that failed on a puzzle map: the puzzle, as a manual step. The
-- logic counts these as walkable (Blackthorn Gym's bridges once STRENGTH is
-- held, Ice Path B2F's ice); the bridge knows better once the walk fails.
local PUZZLE_MAPS = {
  BLACKTHORN_GYM_1F = { id = "BLACKTHORN_BOULDERS", label = "Blackthorn Gym boulders",
    how = "solve_puzzle (pushes the three boulders on 2F into the pits; needs STRENGTH)",
    done = { "EVENT_BOULDER_IN_BLACKTHORN_GYM_1", "EVENT_BOULDER_IN_BLACKTHORN_GYM_2", "EVENT_BOULDER_IN_BLACKTHORN_GYM_3" } },
  BLACKTHORN_GYM_2F = { id = "BLACKTHORN_BOULDERS", label = "Blackthorn Gym boulders",
    how = "solve_puzzle (needs STRENGTH)",
    done = { "EVENT_BOULDER_IN_BLACKTHORN_GYM_1", "EVENT_BOULDER_IN_BLACKTHORN_GYM_2", "EVENT_BOULDER_IN_BLACKTHORN_GYM_3" } },
  ICE_PATH_B1F = { id = "ICE_PATH_B1F", label = "Ice Path B1F boulders",
    how = "solve_puzzle (pushes the boulders into the holes; needs STRENGTH)",
    done = { "EVENT_BOULDER_IN_ICE_PATH_1", "EVENT_BOULDER_IN_ICE_PATH_2", "EVENT_BOULDER_IN_ICE_PATH_3",
      "EVENT_BOULDER_IN_ICE_PATH_4" } },
  ICE_PATH_B2F_MAHOGANY_SIDE = { id = "ICE_PATH_B2F", label = "Ice Path B2F sliding ice",
    how = "by hand (slide cell by cell; boulders pushed down from B1F make stops), or route_to with avoid" },
  ICE_PATH_B2F_BLACKTHORN_SIDE = { id = "ICE_PATH_B2F", label = "Ice Path B2F sliding ice",
    how = "by hand, or route_to with avoid" },
}
puzzleFor = function(r)
  if not (r and (r.reason == "no_path" or r.reason == "blocked" or r.reason == "timeout")) then return nil end
  local map = A.mapId(P.game())
  -- a Strength boulder puzzle on this map (logic/manual.lua Manual.boulders,
  -- or any boulder standing in the walk's way): push them aside toward the
  -- walk's goal
  local Manual = P.logic.require("logic.manual", true)
  local known = false
  if Manual and Manual.boulders then
    local ok, list = pcall(Manual.boulders, world0(), map)
    known = ok and type(list) == "table" and #list > 0
  end
  local npc = r.blocked_by_npc
  -- a person in the way (Eusine on Burned Tower B1F) is not a puzzle, even
  -- on a map with boulders: the walk's own reason says who
  if npc and npc.sprite ~= "SPRITE_BOULDER" then return nil end
  if r.goal then
    local goal = R.puzzleGoal(P.game(), r.goal)
    if goal.x ~= r.goal.x or goal.y ~= r.goal.y then r = setmetatable({ goal = goal }, { __index = r }) end
  end
  if (known or (npc and npc.sprite == "SPRITE_BOULDER")) and r.goal and not PUZZLE_MAPS[map] then
    return { id = map .. ":boulders", label = "Strength boulders on " .. map, map = map,
      how = ("solve_puzzle({x=%d, y=%d}) pushes the boulders aside (needs STRENGTH)"):format(r.goal.x, r.goal.y),
      target = r.goal }
  end
  local p = PUZZLE_MAPS[map]
  if not p then return nil end
  if p.done then
    local all = true
    for _, f in ipairs(p.done) do if not A.flag(P.game(), f) then all = false end end
    if all then return nil end
  end
  return { id = p.id, label = p.label, map = A.mapId(P.game()), how = p.how }
end

-- Doors a bg_event opens: the Rocket Hideout's password doors. Read with the
-- password(s) known, the script changeblocks the floor open and sets the
-- flag (TeamRocketBaseB3F.asm TeamRocketBaseB3FLockedDoor at (10,9)/(11,9),
-- TeamRocketBaseB2F.asm TeamRocketBaseB2FLockedDoor at (14,12)/(15,12)).
-- The logic counts them open once the requirement is held (catalog patches
-- rocket_b3f_door / rocket_b2f_door); the walker has to read them, or it
-- stops next to the wall with no_path (johto 202, travel_to(HAIL_GIOVANNI)).
local LOCKED_DOORS = {
  TEAM_ROCKET_BASE_B3F = { x = 10, y = 9, opened = "EVENT_OPENED_DOOR_TO_GIOVANNIS_OFFICE", req = "ROCKET_PASSWORDS",
    label = "Giovanni's office door (TEAM_ROCKET_BASE_B3F)", how = "face the door at (10,9) from (10,10) and press A "
      .. "(talk_to 10,9); it opens once both passwords are known (ROCKET_PASSWORDS: the two grunts, each talked to again after the battle)" },
  TEAM_ROCKET_BASE_B2F = { x = 14, y = 12, opened = "EVENT_OPENED_DOOR_TO_ROCKET_HIDEOUT_TRANSMITTER", req = "HAIL_GIOVANNI",
    label = "the transmitter room door (TEAM_ROCKET_BASE_B2F)", how = "face the door at (14,12) from (14,13) and press A "
      .. "(talk_to 14,12); it opens once HAIL GIOVANNI is known (the Murkrow on B3F)" },
}
R.LOCKED_DOORS = LOCKED_DOORS


-- Ilex Forest's Farfetch'd (IlexForest.asm): HM01 comes from the charcoal
-- master once it is herded back (EVENT_HERDED_FARFETCHD), which no walk does.
local ILEX_HERD = { id = "ILEX_FARFETCHD", label = "Ilex Forest Farfetch'd", map = "ILEX_FOREST",
  how = "solve_puzzle on ILEX_FOREST herds it (talks to it from the side each spot needs) and takes HM01 from the "
    .. "charcoal master; by hand: talk to it at (14,31), then from (15,24) facing down, from (15,28) facing down, "
    .. "and from (11,35) facing left" }
R.ILEX_HERD = ILEX_HERD

local function compact(step)
  if not step then return json.null end
  return { map = step.from_map, door = step.door or step.kind, to = step.to_map, exit = step.exit,
    arrival = step.arrival or json.null, req = step.req, manual = step.manual }
end

R.shownWarns = {}
function R.resetWarns() R.shownWarns = {} end

function R.travel(target, opts)
  opts = opts or {}
  local done = {}
  local walkOpts = { on_encounter = opts.on_encounter, hp_guard = opts.hp_guard }
  -- warnings already shown by an earlier travel_to this session are not
  -- repeated (route_to always gives the full list); a checkpoint_load resets
  local warns, seenWarn, scenes, sceneCount = {}, R.shownWarns, {}, {}
  local tollsPaid = {}
  local talks, talkedTo = {}, {}
  local money0 = A.money(P.game())
  local function stop(reason, extra)
    local r = P.brief()
    r.ok = reason == "arrived"
    r.reason = reason
    r.hops_done = done
    local m1 = A.money(P.game())
    if money0 and m1 and m1 ~= money0 then r.money_change = m1 - money0 end
    if #warns > 0 then r.warn = warns end
    if #scenes > 0 then r.scenes = scenes end
    if #tollsPaid > 0 then r.tolls_paid = tollsPaid end
    if #talks > 0 then r.talked = talks end
    for k, v in pairs(extra or {}) do r[k] = v end
    return r
  end
  -- a person the logic lists as a talk blocker (catalog.talkBlockers:
  -- Eusine below Burned Tower B1F's only way to the ladder) stands in the
  -- walk's way: talk to him once (he leaves), then go on. true = talked.
  local function talkBlocker(w)
    local npc = w and type(w.blocked_by_npc) == "table" and w.blocked_by_npc or nil
    if not npc then return false end
    local Manual = P.logic.require("logic.manual", true)
    if not (Manual and Manual.talkBlockers) then return false end
    local ok, list = pcall(Manual.talkBlockers, world0(), A.mapId(P.game()))
    for _, b in ipairs(ok and list or {}) do
      if b.x == npc.x and b.y == npc.y and not talkedTo[b.id] and not (b.gone and A.flag(P.game(), b.gone)) then
        talkedTo[b.id] = true
        local t = P.talkTo(b.x, b.y, { on_encounter = walkOpts.on_encounter, hp_guard = walkOpts.hp_guard })
        talks[#talks + 1] = { id = b.id, label = b.label, pages = t.pages or {}, reason = t.reason }
        P.settle(240, 8)
        return t.talked_to ~= nil and not A.busy(P.game())
      end
    end
    return false
  end
  -- a password door the route goes through (LOCKED_DOORS) still shut on
  -- this map: read it once when the requirement is held (true = opened);
  -- otherwise say how, as a manual step
  local doorTried = {}
  local function lockedDoor()
    local map = A.mapId(P.game())
    local d = LOCKED_DOORS[map]
    if not d or doorTried[map] or A.flag(P.game(), d.opened) then return false end
    doorTried[map] = true
    local has = liveHas(world0(), nil, true)
    if not has[d.req] then
      return false, { id = map .. ":door", label = d.label, map = map, how = d.how }
    end
    local t = P.talkTo(d.x, d.y, { on_encounter = walkOpts.on_encounter, hp_guard = walkOpts.hp_guard, max_presses = 20 })
    talks[#talks + 1] = { id = map .. ":door", label = d.label, pages = t.pages or {}, reason = t.reason }
    P.settle(240, 8)
    if A.flag(P.game(), d.opened) then return true end
    return false, { id = map .. ":door", label = d.label, map = map, how = d.how }
  end
  -- the B1F security cameras still on: read the secret switch before
  -- walking on (once per call; a camera that fires on the way is a battle
  -- like any other, and the next travel_to tries again). Returns true when
  -- the cameras are off now; false, manual when the switch could not be read
  local cameraTried = false
  local function cameraSwitch()
    if cameraTried or not R.camerasOn() then return false end
    cameraTried = true
    local c = CAMERA_SWITCH
    local t = P.talkTo(c.x, c.y, { dirs = { up = true }, on_encounter = walkOpts.on_encounter,
      hp_guard = walkOpts.hp_guard, max_presses = 10 })
    talks[#talks + 1] = { id = c.id, label = c.label, pages = t.pages or {}, reason = t.reason }
    P.settle(120, 8)
    if A.flag(P.game(), c.off) then return true end
    if A.busy(P.game()) then return false end  -- a camera fired: the loop reads it out
    return false, { id = c.id, label = c.label, map = c.map, how = c.how }
  end
  -- A coord_event scene that took over (Route 32's "Wait up!"): read it out
  -- when it asks nothing, and carry on. Returns true to continue.
  local function scene()
    if opts.auto_scenes == false then return false end
    -- a script still on its way (a trainer walking over, a scene's first
    -- steps): let it put up its text, or its battle, first
    P.settle(240, 2)
    local g = P.game()
    if A.battleState(g) or A.battleStarting(g) then return false end
    local x, y = A.pos(g)
    local key = tostring(A.mapId(g)) .. ":" .. tostring(x) .. "," .. tostring(y)
    sceneCount[key] = (sceneCount[key] or 0) + 1
    if sceneCount[key] > 2 then
      return false, { reason = "scene_loop", pages = { "the scene at " .. key .. " keeps sending you back: it likely needs a story step first" } }
    end
    local mBefore = A.money(g)
    local call = A.phoneCall(g)
    local d = P.advanceDialogue({ max_presses = 40 })
    if d.reason ~= "done" then return false, d end
    P.settle(200, 8)
    local entry = { map = A.mapId(P.game()), x = x, y = y, pages = d.pages, phone = call and call.caller or nil }
    local mAfter = A.money(P.game())
    if mBefore and mAfter and mAfter ~= mBefore then
      entry.money_change = mAfter - mBefore  -- a toll (Route 43 Gate) or a gift
      if TOLLS[entry.map] and mAfter < mBefore then
        entry.toll_paid = mBefore - mAfter
        tollsPaid[#tollsPaid + 1] = { map = entry.map, paid = mBefore - mAfter }
      end
    end
    scenes[#scenes + 1] = entry
    return true
  end
  for _ = 1, opts.max_hops or 50 do
    if P.timeUp() then return stop("time_budget") end
    if A.busy(P.game()) and not A.battleState(P.game()) then
      local go, d = scene()
      if not go then
        if A.battleState(P.game()) or A.battleStarting(P.game()) then
          P.awaitBattle()
          return stop("battle", { dialogue = d and d.pages or nil, battle = A.battle(P.game()) })
        end
        return stop(d and (d.reason == "choice" or d.reason == "scene_loop") and d.reason or "interrupted",
          { busy_reason = A.busyReason(P.game()) or json.null, dialogue = d and d.pages or nil })
      end
    end
    if A.busy(P.game()) then
      return stop("interrupted", { busy_reason = A.busyReason(P.game()) or json.null })
    end
    local low = P.hpLow(opts.hp_guard)
    if low then return stop("hp_low", { hp_low = low }) end
    -- a pocket room (the shared POKECENTER_2F, the trade rooms) has no edge
    -- in the logic graph: leave by its return door first, then plan
    local here = A.mapId(P.game())
    local pockets = world0().catalog and world0().catalog.pocketMaps or {}
    if pockets[here] and not (type(target) == "table" and target.map == here) then
      local w1 = A.warps(P.game())[1]
      if w1 then
        local r = P.takeWarp(w1.x, w1.y, walkOpts)
        done[#done + 1] = { from = here, to = A.mapId(P.game()), kind = "pocket_exit", result = r.reason }
        if A.mapId(P.game()) == here then return stop(r.reason or "hop_failed", { walk = r }) end
        goto continue
      end
    end
    if not opts.ignore_puzzles then
      local off, cam = cameraSwitch()
      if off or A.busy(P.game()) then goto continue end
      if cam then return stop("manual_step", { manual = cam, note = "the cameras are still on: " .. cam.how }) end
    end
    local plan = R.plan(target, opts)
    for _, w in ipairs(plan.warn or {}) do
      if not seenWarn[w] then seenWarn[w] = true; warns[#warns + 1] = w end
    end
    if not plan.ok then
      return stop("no_route", { missing = plan.missing or json.null, plan_reason = plan.reason,
        hint = plan.hint, note = plan.note, via_whiteout = plan.via_whiteout })
    end
    -- a puzzle still to do further along (the Blackthorn boulders, needed
    -- on 1F after the 2F holes): stop on its map, or before a one-way hop,
    -- rather than walking into a pocket
    -- (stop on its map, or at the LAST one-way hop before it: earlier
    -- one-way hops on the way there are part of getting to it)
    local ahead, aheadIdx
    local stepsList = plan.steps or {}
    for i, st in ipairs(stepsList) do
      if not ahead and st.manual then ahead, aheadIdx = st.manual, i end
      for _, n in ipairs(st.needs_before or {}) do if not ahead and n.manual then ahead, aheadIdx = n.manual, i end end
    end
    for _, n in ipairs(plan.final_needs or {}) do if not ahead and n.manual then ahead, aheadIdx = n.manual, #stepsList + 1 end end
    local first = stepsList[1]
    local lastOneWay
    if ahead then
      for i = 1, (aheadIdx or 1) - 1 do if stepsList[i].cut_off then lastOneWay = i end end
    end
    if ahead and not opts.ignore_puzzles and (ahead.map == A.mapId(P.game()) or (first and first.cut_off and lastOneWay == 1)) then
      return stop("manual_step", { manual = ahead, step = first and compact(first) or json.null,
        note = "the route needs " .. tostring(ahead.label) .. " first: " .. tostring(ahead.how)
          .. "; then call travel_to again" })
    end
    for _, n in ipairs(plan.final_needs or {}) do
      -- (a puzzle needed on the final walk stops only once the hops are
      -- done; before that, the `ahead` rule above decides)
      if not n.held and n.manual and not opts.ignore_puzzles and #(plan.steps or {}) == 0 then
        return stop("manual_step", { manual = n.manual, need = n })
      end
      if not n.held and not n.manual then return stop("needs", { need = n, help = fieldMoveHelp(world0(), { n.need }) }) end
    end
    local step = plan.steps[1]
    if not step then
      if plan.final and A.hiddenItemAt(P.game(), plan.final.x, plan.final.y) then
        -- a hidden item (Cerulean Gym's Machine Part): face it and press A
        local t = P.talkTo(plan.final.x, plan.final.y, { on_encounter = walkOpts.on_encounter,
          max_frames = walkOpts.max_frames, hp_guard = walkOpts.hp_guard })
        if t.talked_to then
          return stop("arrived", { hidden_item = { x = plan.final.x, y = plan.final.y, found = t.ok,
            pages = t.pages or {}, from = t.talked_to.from } })
        end
        return stop(t.reason or "hop_failed", { walk = t })
      end
      if plan.final then
        if type(target) == "table" and target.key_area == "ILEX_CUT" and A.mapId(P.game()) == ILEX_HERD.map
            and not A.flag(P.game(), "EVENT_HERDED_FARFETCHD") and not opts.ignore_puzzles then
          return stop("manual_step", { manual = ILEX_HERD,
            note = "HM01 comes after herding the Farfetch'd: " .. ILEX_HERD.how })
        end
        local w = P.walkTo(plan.final.x, plan.final.y, walkOpts)
        if w.reason == "arrived" or w.reason == "facing_goal" then return stop("arrived", { walk = w }) end
        if talkBlocker(w) then goto continue end
        if w.reason == "no_path" then
          local opened, door = lockedDoor()
          if opened then goto continue end
          if door then return stop("manual_step", { manual = door, walk = w }) end
        end
        local manual = puzzleFor(w)
        if manual then return stop("manual_step", { manual = manual, walk = w }) end
        return stop(w.reason, { walk = w })
      end
      return stop("arrived")
    end
    if step.manual and not opts.ignore_puzzles then
      return stop("manual_step", { manual = step.manual, step = compact(step),
        note = "this hop needs " .. tostring(step.manual.label) .. " first: " .. tostring(step.manual.how)
          .. "; then call travel_to again" })
    end
    for _, n in ipairs(step.needs_before or {}) do
      if not n.held and not n.manual then return stop("needs", { need = n, step = compact(step), help = fieldMoveHelp(world0(), { n.need }) }) end
    end
    if not step.held and not step.manual then
      return stop("needs", { need = { need = step.req }, step = compact(step), help = fieldMoveHelp(world0(), { step.req }) })
    end
    local before = A.mapId(P.game())
    local r
    if step.kind == "connection" and step.exit ~= json.null then
      r = P.crossEdge(step.exit.x, step.exit.y, step.exit.dir, walkOpts)
    elseif (step.kind == "door" or step.kind == "warp") and step.exit ~= json.null then
      r = P.takeWarp(step.exit.x, step.exit.y, walkOpts)
    elseif step.kind == "fly" and step.fly then
      r = P.flyTo(step.fly.spawn)
    elseif step.kind == "elevator" then
      r = P.rideElevator(step.to_map)
    elseif step.kind == "script" and step.exit ~= json.null and step.exit.talk then
      -- talk to whoever runs the ride (the Indigo teleport guy), say yes,
      -- and let the script carry you
      r = P.talkTo(step.exit.x, step.exit.y, { answers = { "yes", "yes" }, max_presses = 40 })
      P.settle(600, 12)
      if A.busy(P.game()) then P.advanceDialogue({ max_presses = 30 }); P.settle(400, 12) end
    else
      return stop("manual_step", { step = compact(step),
        note = "this hop is an elevator or a script ride; do it by hand, then call travel_to again" })
    end
    local after = A.mapId(P.game())
    done[#done + 1] = { from = before, to = after, kind = step.kind, door = step.door, exit = step.exit,
      result = r.reason, encounters = r.encounters }
    -- a same-map warp (GOLDENROD_UNDERGROUND #4 -> #3) leaves the map id
    -- alone; takeWarp says "warped" from the jump in position
    local hopped = after ~= before or r.reason == "warped"
    if not hopped and r.reason == "interrupted" then
      local go = scene()
      if go then goto continue end
    end
    if not hopped then
      -- the hop did not happen: say why (the walk's own reason), not just that
      local cause = r.reason or "hop_failed"
      if cause == "arrived" or cause == "facing_goal" then cause = "hop_failed" end
      if talkBlocker(r) then goto continue end
      if cause == "no_path" then
        local opened, door = lockedDoor()
        if opened then goto continue end
        if door then return stop("manual_step", { manual = door, step = compact(step), walk = r }) end
      end
      local manual = puzzleFor(r)
      if manual and not opts.ignore_puzzles then
        return stop("manual_step", { manual = manual, step = compact(step), walk = r })
      end
      local note
      if cause == "no_path" then
        note = "the logic counts this exit as reachable on foot from here; something it does not model is in the way "
          .. "(a standing NPC or scene object; see walk.around)"
      end
      return stop(cause, { hop_failed = true, step = compact(step), walk = r, hp_low = r.hp_low,
        trainer = r.trainer, battle = r.battle, note = note })
    end
    if after ~= step.to_map then
      return stop("unexpected_map", { expected = step.to_map, step = compact(step) })
    end
    if r.reason == "battle" or r.reason == "trainer" then
      return stop(r.reason, { step = compact(step), walk = r })
    end
    ::continue::
  end
  return stop("max_hops")
end

-- ------------------------------------------------------------------ grant audit

-- The hole each boulder on `map` must go down, keyed by the boulder's start
-- cell "x,y" (logic/manual.lua Manual.boulders: a stone table matches one
-- boulder to one hole, Ice Path B1F). Empty when the logic has none.
function R.boulderHoles(map)
  local out = {}
  local Manual = P.logic.require("logic.manual", true)
  if not (Manual and Manual.boulders) then return out end
  local ok, list = pcall(Manual.boulders, world0(), map)
  if not (ok and type(list) == "table") then return out end
  for _, p in ipairs(list) do
    for _, b in ipairs(p.boulders or {}) do
      if b.hole then out[b.x .. "," .. b.y] = { x = b.hole.x, y = b.hole.y, done = b.done } end
    end
  end
  return out
end

-- Where to catch something, from the logic's own encounter sources (the
-- optional key areas Catch.build makes: GRASS:<map>, WATER:<map>,
-- FISH_<ROD>:<map>, each with `species` and region nodes):
--   { catch = SPECIES }   every source of that species
--   { learner = MOVE }    every source of a species whose family learns the
--                         move (Catch.learnerSources: "where can I catch a
--                         Waterfall user"), plus whether the starter's does
--   { wild_here = true }  the sources on this map
-- Each comes with the door hops to it with what you hold now (strict: no
-- pending puzzles), or reachable = false and what is missing.
function R.catchFinder(opts)
  local world, layout = context()
  local Logic, Req = logicReq("logic.logic"), logicReq("logic.req")
  local g = P.game()
  local map, px, py = A.mapId(g), A.pos(g)
  local start = startNodes(world, map, px, py)
  local strict = liveHas(world, opts.assume, true)
  local adj = Logic.adjacency(world, layout)
  local rows = {}
  local starter
  if opts.learner then
    local Catch = P.logic.require("logic.catch", true)
    if not (Catch and Catch.learnerSources) then reject("unsupported", "this logic has no Catch.learnerSources") end
    local ok, res = pcall(Catch.learnerSources, world, tostring(opts.learner):upper())
    if not ok then reject("internal", tostring(res)) end
    starter = res.starter
    for _, src in ipairs(res.sources or {}) do rows[#rows + 1] = { species = src.species, map = src.map, method = src.method, source = src.source } end
  else
    local want = opts.catch and tostring(opts.catch):upper() or nil
    for _, k in ipairs(world.keyAreas) do
      if k.species and tostring(k.id):find(":") then
        local kind, m = tostring(k.id):match("^([%w_]+):(.+)$")
        local method = kind == "GRASS" and "grass" or kind == "WATER" and "water"
          or (kind and kind:find("^FISH_") and ("fish " .. kind:sub(6))) or kind
        if opts.wild_here and m == map then
          rows[#rows + 1] = { map = m, method = method, source = k.id, species = k.species }
        elseif want then
          for _, sp in ipairs(k.species) do
            if sp == want then rows[#rows + 1] = { species = sp, map = m, method = method, source = k.id } end
          end
        end
      end
    end
  end
  local byId = {}
  for _, k in ipairs(world.keyAreas) do byId[k.id] = k end
  local usable = function(e) return Req.eval(e.req, strict) end
  -- the encounter odds, from the game's own tables (data.gen2Encounters):
  -- grass has a rate and a seven-slot table per time of day (slot odds 30,
  -- 30, 20, 10, 5, 4, 1 %), water one rate and three slots (60, 30, 10 %)
  local enc = A.routeInputs(g).encounters or {}
  local GRASS = { 30, 30, 20, 10, 5, 4, 1 }
  local WATER = { 60, 30, 10 }
  local function oddsOf(r)
    local method, m = r.method, r.map
    local species = r.species
    if type(species) == "table" then species = nil end
    local function slotsPct(slots, chances)
      local pct, lo, hi = 0, nil, nil
      for i, sl in ipairs(slots or {}) do
        if not species or sl.species == species then
          pct = pct + (chances[i] or 0)
          lo = math.min(lo or sl.level, sl.level)
          hi = math.max(hi or sl.level, sl.level)
        end
      end
      return pct, lo, hi
    end
    if method == "grass" and enc.grass and enc.grass[m] then
      local row = enc.grass[m]
      local by = {}
      for tod, slots in pairs(row.slots or {}) do
        local pct, lo, hi = slotsPct(slots, GRASS)
        local rate = row.rates and row.rates[tod]
        by[tostring(tod)] = { slot_pct = pct, rate = rate or json.null,
          rate_pct = rate and math.floor(rate * 1000 / 256 + 0.5) / 10 or json.null,
          levels = lo and { lo, hi } or json.null }
      end
      return by
    elseif method == "water" and enc.water and enc.water[m] then
      local row = enc.water[m]
      local pct, lo, hi = slotsPct(row.slots, WATER)
      return { any = { slot_pct = pct, rate = row.rate or json.null,
        rate_pct = row.rate and math.floor(row.rate * 1000 / 256 + 0.5) / 10 or json.null,
        levels = lo and { lo, hi } or json.null } }
    end
    return nil
  end
  for _, r in ipairs(rows) do
    local odds = oddsOf(r)
    if odds then r.odds = odds end
    local k0 = byId[r.source]
    local n0 = k0 and k0.nodes and k0.nodes[1]
    local nd = n0 and world.nodes[n0]
    if nd and nd.x and nd.y and not (nd.x == 0 and nd.y == 0) then r.at = { x = nd.x, y = nd.y } end
  end
  for _, r in ipairs(rows) do
    local k = byId[r.source]
    local goals = {}
    for _, n in ipairs((k and k.nodes) or {}) do goals[n] = true end
    local path = next(goals) and search(world, adj, start, goals, usable, {}) or nil
    -- reachable = you can walk there now; catching there may still need
    -- something (k.req: CAN_CATCH = Poke Balls, a rod for fishing): needs
    if k and k.req and not Req.eval(k.req, strict) then
      local nd2, seen2 = {}, {}
      for _, nm in ipairs(Req.names(k.req)) do if not strict[nm] and not seen2[nm] then seen2[nm] = true; nd2[#nd2 + 1] = nm end end
      r.needs = nd2
    end
    if path then
      r.reachable, r.hops = true, #path
    else
      r.reachable = false
      local relaxed = next(goals) and search(world, adj, start, goals, function() return true end, {}) or nil
      local missing, seen = {}, {}
      for _, e in ipairs(relaxed or {}) do
        if e.req ~= nil and not Req.eval(e.req, strict) then
          for _, nm in ipairs(Req.names(e.req)) do if not strict[nm] and not seen[nm] then seen[nm] = true; missing[#missing + 1] = nm end end
        end
      end
      r.missing = missing
    end
  end
  table.sort(rows, function(a, b)
    if a.reachable ~= b.reachable then return a.reachable end
    return (a.hops or math.huge) < (b.hops or math.huge)
  end)
  local limit = opts.limit or 20
  local shown = {}
  for i = 1, math.min(limit, #rows) do shown[i] = rows[i] end
  local reachableCount = 0
  for _, r in ipairs(rows) do if r.reachable then reachableCount = reachableCount + 1 end end
  local out = { from = { map = map, x = px, y = py }, sources = shown, count = #rows, reachable_count = reachableCount }
  if opts.learner then out.learner, out.starter_family_learns = tostring(opts.learner):upper(), starter end
  if opts.catch then out.catch = tostring(opts.catch):upper() end
  -- this map's encounter cells you can walk to now, nearest first
  -- (A.encounterCells: grass, a cave or dungeon floor, water with SURF)
  if opts.wild_here or opts.catch then
    local fm = A.fieldMoveOpts(g)
    local reach = A.reachable(g, { surf = fm.surf })
    local cells = {}
    for _, c in ipairs(A.encounterCells(g, { water = fm.surf })) do
      if reach[c.y * 4096 + c.x] then
        cells[#cells + 1] = { x = c.x, y = c.y, d = math.abs(c.x - px) + math.abs(c.y - py),
          water = A.isWater(A.map(g), c.x, c.y) or nil }
      end
    end
    table.sort(cells, function(a, b) return a.d < b.d end)
    local near = {}
    for i = 1, math.min(8, #cells) do near[i] = { x = cells[i].x, y = cells[i].y, water = cells[i].water } end
    out.cells_here = near
    out.cells_here_count = #cells
  end
  out.note = "odds: per time of day (morn/day/nite) for grass, slot_pct = the species' share of encounters, rate / rate_pct = the map's encounter rate (out of 256 per step); needs = what catching there still takes (CAN_CATCH = Poke Balls, a rod); at = a cell in the source's region; cells_here = encounter cells on this map you can walk to"
  return out
end

function R.grantAudit()
  local world = context()
  local g = P.game()
  local items = g.data and g.data.items or {}
  local badge = {}
  for _, b in ipairs(BADGE_LIST()) do badge[b] = true end
  local manualGrant = {}
  for _, st in ipairs((manualSteps(world))) do
    for _, n in ipairs(st.grants or {}) do manualGrant[n] = st.id end
  end
  local rows, unmapped, seen = {}, {}, {}
  local function add(name, from)
    if seen[name] then return end
    seen[name] = true
    local how
    if name == "STARTER" then how = "party size > 0"
    elseif name == "BALLS" then how = "any *_BALL in the bag"
    elseif badge[name] then how = "ENGINE_" .. name .. "BADGE"
    elseif STORY[name] then
      local f = STORY[name]
      how = type(f) == "table" and table.concat(f, " + ") or f
    elseif items[name] or items[ITEM_ALIAS[name] or ""] then how = "item " .. (ITEM_ALIAS[name] or name)
    elseif name:match("^MON:") then how = "not read (encounter source; HM users come from the party)"
    elseif manualGrant[name] then how = "manual step " .. manualGrant[name] .. " (Manual.solved)"
    end
    rows[#rows + 1] = { grant = name, key_area = from, read_as = how or json.null }
    if not how then unmapped[#unmapped + 1] = name end
  end
  for _, k in ipairs(world.keyAreas) do
    for _, n in ipairs(k.grants or {}) do add(n, k.id) end
  end
  table.sort(rows, function(a, b) return a.grant < b.grant end)
  table.sort(unmapped)
  local noMon = {}
  for _, n in ipairs(unmapped) do if not n:match("^MON:") then noMon[#noMon + 1] = n end end
  local out = {}
  for _, r in ipairs(rows) do if not tostring(r.grant):match("^MON:") then out[#out + 1] = r end end
  return { grants = out, unmapped = noMon }
end

-- ------------------------------------------------------------------ trainers left

-- Every unbeaten trainer the player can reach with what they hold now,
-- nearest first (by door hops), with the levels scaling will give them.
-- Object visibility flags are not checked (a trainer that only appears
-- during a story beat is listed too).
function R.trainersLeft(opts)
  opts = opts or {}
  local world, layout = context()
  local Logic = logicReq("logic.logic")
  local Req = logicReq("logic.req")
  local g = P.game()
  local map, px, py = A.mapId(g), A.pos(g)
  local start = startNodes(world, map, px, py)
  local has = liveHas(world, opts.assume, true)
  local adj = Logic.adjacency(world, layout)
  local dist, h = {}, {}
  for _, n in ipairs(start) do dist[n] = 0; heapPush(h, { 0, n }) end
  while #h > 0 do
    local item = heapPop(h)
    local d, n = item[1], item[2]
    if d <= (dist[n] or math.huge) then
      for _, e in ipairs(adj[n] or {}) do
        if Req.eval(e.req, has) then
          local nd = d + (KIND_COST[e.kind] or 1)
          if nd < (dist[e.to] or math.huge) then dist[e.to] = nd; heapPush(h, { nd, e.to }) end
        end
      end
    end
  end
  local out = {}
  for _, mapId in ipairs(world.ids) do
    if not world.outOfScope[mapId] and (not opts.map or opts.map == mapId) then
      for _, obj in ipairs(world.maps[mapId].objects or {}) do
        local t = obj.trainer
        -- spawned (its object flag), unbeaten, and reachable below
        if t and not A.eventById(g, t.event) and A.objectVisible(g, obj.eventFlag) then
          local best
          for _, n in ipairs(world.nodesAt(mapId, obj.x, obj.y)) do
            if dist[n] and (not best or dist[n] < best) then best = dist[n] end
          end
          if best then
            local info = A.trainerInfo(g, t.class, t.member)
            local pv = P.logic.trainerPreview(info)
            out[#out + 1] = { map = mapId, x = obj.x, y = obj.y, name = info and info.name or json.null,
              levels = pv.levels, vanilla_levels = pv.vanilla_levels, hops = math.floor(best + 0.5) }
            -- on this map, one who walks about may stand elsewhere now
            -- (talk_to on x, y follows them there)
            local npc = mapId == map and A.npcByHome(g, obj.x, obj.y)
            if npc and npc.cellX and (npc.cellX ~= obj.x or npc.cellY ~= obj.y) then
              out[#out].now = { x = npc.cellX, y = npc.cellY }
            end
          end
        end
        -- Red is a script, not a trainer object (SilverCaveRoom3.asm:
        -- loadtrainer RED, RED1); he stands there until beaten
        if not t and obj.sprite == "SPRITE_RED" and mapId == "SILVER_CAVE_ROOM_3" and A.objectVisible(g, obj.eventFlag) then
          local best
          for _, n in ipairs(world.nodesAt(mapId, obj.x, obj.y)) do
            if dist[n] and (not best or dist[n] < best) then best = dist[n] end
          end
          local tdata = g.data and (g.data.trainers or g.data.gen2Trainers)
          local cls = tdata and tdata.classes and tdata.classes.RED
          local info = best and cls and cls.index and A.trainerInfo(g, cls.index, 1)
          if info then
            local pv = P.logic.trainerPreview(info)
            out[#out + 1] = { map = mapId, x = obj.x, y = obj.y,
              name = (tostring(info.name or "RED"):gsub("<PK><MN>", "PKMN")),
              levels = pv.levels, vanilla_levels = pv.vanilla_levels, hops = math.floor(best + 0.5) }
          end
        end
      end
    end
  end
  table.sort(out, function(a, b)
    if a.hops ~= b.hops then return a.hops < b.hops end
    return a.map < b.map
  end)
  local limit = opts.limit or 40
  local shown, blocked = {}, {}
  -- each one shown is checked with route_to's own plan, so the list never
  -- names a trainer route_to would refuse (it moves to `blocked`, with what
  -- is missing)
  local t0 = os.clock()
  for i = 1, #out do
    if #shown >= limit then break end
    local t = out[i]
    local ok, plan = true, nil
    if os.clock() - t0 < 5 then
      ok, plan = pcall(R.plan, { map = t.map, x = t.x, y = t.y }, { assume = opts.assume, brief = true })
    end
    -- a puzzle on the way (manual_step) blocks it too; and on this map the
    -- walk itself must exist (talk_to: a free cell next to them, or across a
    -- counter)
    local manual
    if ok and plan and plan.ok then
      for _, st in ipairs(plan.steps or {}) do
        if not manual and st.warn and tostring(st.warn):find("manual:") then manual = st.warn end
      end
      for _, n in ipairs(plan.final_needs or {}) do if not manual and n.manual then manual = n.manual.how end end
    end
    local walkable = true
    if t.map == map then
      walkable = false
      local g2 = P.game()
      for _, d in pairs(A.DELTA) do
        local cx, cy = t.x + d[1], t.y + d[2]
        if not walkable and A.planPath(g2, cx, cy, {}) then walkable = true end
        -- across a counter (CheckFacingObject doubles the reach)
        local map2 = A.map(g2)
        if not walkable and map2 and A.isCounter(map2, cx, cy) and A.planPath(g2, cx + d[1], cy + d[2], {}) then
          walkable = true
        end
      end
      if math.abs(px - t.x) + math.abs(py - t.y) == 1 then walkable = true end
    end
    if ok and plan and plan.ok == false then
      t.missing = plan.missing or json.null
      t.reason = plan.reason
      blocked[#blocked + 1] = t
    elseif manual then
      t.reason, t.manual = "manual_step", manual
      blocked[#blocked + 1] = t
    elseif not walkable then
      t.reason = "no_path"
      t.note = "on this map, but no cell next to them can be walked to from here"
      blocked[#blocked + 1] = t
    else
      if plan and plan.hops then t.hops = plan.hops end
      shown[#shown + 1] = t
    end
  end
  local r = { count = #out - #blocked, trainers_left = shown, from = { map = map, x = px, y = py } }
  if #blocked > 0 then r.blocked = blocked end
  return r
end

return R
