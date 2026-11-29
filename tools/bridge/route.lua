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
  local Seed = logicReq("logic.seed")
  local world = worlds[scope]
  if not world then
    world = Seed.world(inp.maps, inp.tilesets, { pokemon = inp.pokemon, encounters = inp.encounters, scope = scope })
    worlds[scope] = world
  end
  local layout, source
  if ex and ex.status == "ready" and type(ex.layout) == "table" and next(ex.layout) and ex.scope == scope then
    layout, source = ex.layout, "mod exports"
  elseif inp.savedSeed then
    local key = scope .. ":" .. inp.savedSeed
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
-- constants/event_flags.asm, engine_flags.asm). Checked against the game's
-- own flag tables at run time; a name the game lacks is reported, not used.
local STORY = {
  POKEGEAR = "ENGINE_POKEGEAR", POKEDEX = "ENGINE_POKEDEX",
  RADIO_CARD = "ENGINE_RADIO_CARD", EXPN_CARD = "ENGINE_EXPN_CARD",
  GAVE_EGG = "EVENT_GAVE_MYSTERY_EGG_TO_ELM",
  ROUTE32_OPEN = "EVENT_GOT_TOGEPI_EGG_FROM_ELMS_AIDE",
  KURT_TALKED = "EVENT_AZALEA_TOWN_SLOWPOKETAIL_ROCKET",
  CLEARED_SLOWPOKE_WELL = "EVENT_CLEARED_SLOWPOKE_WELL",
  BURNED_RIVAL = "EVENT_HOLE_IN_BURNED_TOWER",
  RELEASED_BEASTS = "EVENT_RELEASED_THE_BEASTS",
  MET_FLORIA = "EVENT_MET_FLORIA",
  JASMINE_EXPLAINED = "EVENT_JASMINE_EXPLAINED_AMPHYS_SICKNESS",
  JASMINE_RETURNED = "EVENT_JASMINE_RETURNED_TO_GYM",
  HELP_LANCE = "EVENT_DECIDED_TO_HELP_LANCE",
  ROCKET_PASSWORDS = { "EVENT_LEARNED_SLOWPOKETAIL", "EVENT_LEARNED_RATICATE_TAIL" },
  HAIL_GIOVANNI = "EVENT_LEARNED_HAIL_GIOVANNI",
  CLEARED_ROCKET_HIDEOUT = "EVENT_CLEARED_ROCKET_HIDEOUT",
  CLEARED_RADIO_TOWER = "EVENT_CLEARED_RADIO_TOWER",
  BEAT_CLAIR = "EVENT_BEAT_CLAIR",
  BEAT_ELITE_FOUR = "EVENT_BEAT_ELITE_FOUR",
  MET_MANAGER = "EVENT_MET_MANAGER_AT_POWER_PLANT",
  GRUNT_RAN = "EVENT_MET_ROCKET_GRUNT_AT_CERULEAN_GYM",
  POWER_RESTORED = "EVENT_RESTORED_POWER_TO_KANTO",
  ROCKS_CLEARED = "EVENT_CINNABAR_ROCKS_CLEARED",
  MT_SILVER_OPEN = "EVENT_OPENED_MT_SILVER",
  SNORLAX_AWAKE = "EVENT_FOUGHT_SNORLAX",
  -- RuinsOfAlph*Chamber.asm: the manual Unown puzzles (logic/manual.lua)
  UNOWN_PUZZLE_OMANYTE = "EVENT_SOLVED_OMANYTE_PUZZLE",
  UNOWN_PUZZLE_KABUTO = "EVENT_SOLVED_KABUTO_PUZZLE",
  UNOWN_PUZZLE_AERODACTYL = "EVENT_SOLVED_AERODACTYL_PUZZLE",
  UNOWN_PUZZLE_HO_OH = "EVENT_SOLVED_HO_OH_PUZZLE",
}

-- Manual steps (logic/manual.lua): puzzles the logic counts as solvable once
-- reached. Their grants not yet held are "pending": the route may cross them
-- (has = true), and the step that does is marked manual so travel stops.
local function manualSteps(world)
  local Manual = P.logic.require("logic.manual", true)
  if Manual and Manual.steps then return Manual.steps(world), Manual end
  return {}, nil
end
-- catalog name -> item id where they differ
local ITEM_ALIAS = { SS_TICKET = "S_S_TICKET" }
local BADGES = { "ZEPHYR", "HIVE", "PLAIN", "FOG", "STORM", "MINERAL", "GLACIER", "RISING",
  "BOULDER", "CASCADE", "THUNDER", "RAINBOW", "SOUL", "MARSH", "VOLCANO", "EARTH" }

-- What the player holds now, in the catalog's vocabulary. `assume` adds
-- names on top (an AI that knows it is about to get something).
local function liveHas(world, assume)
  local g = P.game()
  local has, unmapped = {}, {}
  if #((g.save and g.save.party) or {}) > 0 then has.STARTER = true end
  local inv = A.inventory(g)
  for id in pairs(inv) do
    has[id] = true
    if tostring(id):match("_BALL$") then has.BALLS = true end
  end
  for name, id in pairs(ITEM_ALIAS) do if inv[id] then has[name] = true end end
  for _, b in ipairs(BADGES) do
    if A.flag(g, "ENGINE_" .. b .. "BADGE") then has[b] = true end
  end
  for name, flags in pairs(STORY) do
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
  local pending = {}
  for _, step in ipairs((manualSteps(world))) do
    for _, gname in ipairs(step.grants or {}) do
      if not has[gname] then
        has[gname] = true
        pending[gname] = step
      end
    end
  end
  local Req = logicReq("logic.req")
  local order = {}
  for _, name in ipairs(world.derivedOrder) do
    if not name:match("^HM_USER_") then order[#order + 1] = name end
  end
  Req.derive(has, world.derived, order)
  return has, unmapped, pending
end

-- The pending manual step an edge's requirement crosses, or nil.
local function manualOn(req, pending)
  if req == nil or not next(pending) then return nil end
  for _, name in ipairs(logicReq("logic.req").names(req)) do
    local step = pending[name]
    if step then
      local how = name:match("^UNOWN_PUZZLE_") and "solve_puzzle (or by hand: the panel)" or "by hand"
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

local KIND_COST = { walk = 0.05, connection = 1, door = 1, warp = 1, elevator = 2, script = 3 }

-- Cheapest path over the adjacency from any start node to any goal node.
-- usable(edge) decides which edges count. Returns the list of edges, or nil.
local function search(world, adj, start, goals, usable, opts)
  local dist, prev, h = {}, {}, {}
  for _, s in ipairs(start) do
    dist[s] = 0
    heapPush(h, { 0, s })
  end
  local wildCost = opts and opts.avoid_wild and 2 or 0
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
      for _, e in ipairs(adj[n] or {}) do
        if usable(e) then
          local nd = d + (KIND_COST[e.kind] or 1) + ((world.wildNodes[e.to] and e.kind ~= "walk") and wildCost or 0)
          if nd < (dist[e.to] or math.huge) then
            dist[e.to] = nd
            prev[e.to] = { from = n, edge = { from = n, to = e.to, req = e.req, kind = e.kind, note = e.note } }
            heapPush(h, { nd, e.to })
          end
        end
      end
    end
  end
  return nil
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

-- Unbeaten trainers whose line of sight may cover the in-map walk from
-- (ax, ay) to (bx, by): a plain BFS over the map's land cells gives the
-- likely path; a trainer standing still sees `sight` cells the way it
-- faces, a spinner or walker any way.
local function trainersOnWalk(world, map, ax, ay, bx, by)
  local info = world.info[map]
  local def = world.maps[map]
  if not (info and ax and bx) then return {} end
  local W = info.width
  local function key(x, y) return y * W + x end
  -- every object stands in its own cell (people block the walk)
  local blocked = {}
  for _, obj in ipairs(def.objects or {}) do
    if obj.x and obj.y then blocked[key(obj.x, obj.y)] = true end
  end
  local prev, q, head = { [key(ax, ay)] = false }, { { ax, ay } }, 1
  local found = false
  while head <= #q do
    local c = q[head]
    head = head + 1
    if c[1] == bx and c[2] == by then found = true break end
    for _, d in ipairs({ { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } }) do
      local nx, ny = c[1] + d[1], c[2] + d[2]
      local k = key(nx, ny)
      local cl = info.classAt(nx, ny)
      if prev[k] == nil and ((cl == "land" and not blocked[k]) or (nx == bx and ny == by)) then
        prev[k] = key(c[1], c[2])
        q[#q + 1] = { nx, ny }
      end
    end
  end
  local cells = {}
  if found then
    local k = key(bx, by)
    while k do
      cells[k] = true
      k = prev[k]
    end
  end
  local out = {}
  local g = P.game()
  for _, obj in ipairs(def.objects or {}) do
    local t = obj.trainer
    if t and (obj.sight or 0) > 0 and not A.eventById(g, t.event) then
      local facing = A.moveFacing(obj.movement)
      local sees = false
      for k in pairs(cells) do
        local x, y = k % W, math.floor(k / W)
        local dx, dy = x - obj.x, y - obj.y
        local dist = math.abs(dx) + math.abs(dy)
        if (dx == 0 or dy == 0) and dist >= 1 and dist <= obj.sight then
          local dir = dx > 0 and "right" or dx < 0 and "left" or dy > 0 and "down" or "up"
          if facing == "any" or facing == dir then sees = true break end
        end
      end
      if sees then
        local info2 = A.trainerInfo(g, t.class, t.member)
        local pv = P.logic.trainerPreview(info2)
        out[#out + 1] = { x = obj.x, y = obj.y, sight = obj.sight, facing = facing,
          name = info2 and info2.name or json.null, party_levels = pv.levels,
          vanilla_levels = pv.vanilla_levels, scaled = pv.scaled }
      end
    end
  end
  return out
end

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
        needs[#needs + 1] = { map = a.map, need = Req.show(e.req), held = missing == nil,
          at = { x = b.x, y = b.y }, manual = manual }
      end
    else
      local step = { kind = e.kind, from_map = a.map, to_map = b.map, req = e.req and Req.show(e.req) or json.null,
        held = missing == nil, needs_before = needs, manual = manual }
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
      else
        step.note = e.note or json.null
        step.exit = { x = a.x, y = a.y }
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

-- ------------------------------------------------------------------ plan

local function hasNurse(def)
  for _, obj in ipairs((def and def.objects) or {}) do
    if obj.sprite == "SPRITE_NURSE" then return true end
  end
  return false
end

local function goalNodes(world, target)
  local goals, label, keyArea = {}, nil, nil
  if target.nearest == "POKECENTER" then
    for _, mapId in ipairs(world.ids) do
      if hasNurse(world.maps[mapId]) and not world.outOfScope[mapId] then
        for _, n in pairs(world.nodeOf[mapId]) do
          if world.nodes[n].kind == "land" then goals[n] = true end
        end
      end
    end
    label = "nearest Pokemon Center"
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

function R.plan(target, opts)
  opts = opts or {}
  local world, layout, source, scope = context()
  local Logic = logicReq("logic.logic")
  local Req = logicReq("logic.req")
  local g = P.game()
  local map, px, py = A.mapId(g), A.pos(g)
  local start = world.nodesAt(map, px, py)
  if #start == 0 then reject("no_region", ("(%d,%d) on %s is in no region of the logic graph"):format(px, py, map)) end
  local goals, label, keyArea = goalNodes(world, target)
  local has, unmapped, pending = liveHas(world, opts.assume)
  local adj = Logic.adjacency(world, layout)
  local path = search(world, adj, start, goals, function(e) return Req.eval(e.req, has) end, opts)
  local out = { target = label, scope = scope, layout = source, from = { map = map, x = px, y = py } }
  if keyArea then
    out.key_area = { id = keyArea.id, map = keyArea.map, x = keyArea.x or json.null, y = keyArea.y or json.null,
      req = keyArea.req and Req.show(keyArea.req) or json.null,
      req_held = Req.eval(keyArea.req, has), grants = keyArea.grants }
  end
  if not path then
    -- what is in the way: the same search with every requirement waived
    local relaxed = search(world, adj, start, goals, function() return true end, opts)
    out.ok = false
    out.reason = relaxed and "requirements" or "unreachable"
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
      out.missing = missing
      out.steps = steps
      out.final_needs = tail
    end
    if #unmapped > 0 then out.unmapped_flags = unmapped end
    return out
  end
  local steps, tail = buildSteps(world, layout, path, has, px, py, pending)
  out.ok = true
  out.hops = #steps
  out.to_map = #steps > 0 and steps[#steps].to_map or map
  if opts.brief then
    -- one line per hop: { map, door, exit, arrival } (+ warn when a trainer
    -- may see the walk, or a requirement / puzzle stands on the way)
    local short = {}
    for i, st in ipairs(steps) do
      local ex = st.exit ~= json.null and st.exit or nil
      local h = { map = st.from_map, door = st.door or st.kind, to = st.to_map,
        exit = ex and { x = ex.x, y = ex.y, mat = ex.mat ~= json.null and ex.mat or nil, dir = ex.dir } or json.null,
        arrival = st.arrival or (ex and ex.arrive) or json.null }
      local warn = {}
      for _, t in ipairs(st.trainers or {}) do
        warn[#warn + 1] = ("%s L%s at %d,%d"):format(tostring(t.name),
          table.concat(t.party_levels or {}, "/"), t.x, t.y)
      end
      for _, n in ipairs(st.needs_before or {}) do warn[#warn + 1] = "needs " .. tostring(n.need) end
      if st.manual then warn[#warn + 1] = "manual: " .. st.manual.how end
      if #warn > 0 then h.warn = table.concat(warn, "; ") end
      short[i] = h
    end
    out.steps = short
  else
    out.steps = steps
  end
  out.final_needs = tail
  if target.x and target.y then out.final = { x = target.x, y = target.y } end
  if #unmapped > 0 then out.unmapped_flags = unmapped end
  return out
end

-- ------------------------------------------------------------------ travel

-- Carry the plan out one hop at a time, re-planning after every hop (the
-- world may disagree with the static plan: an NPC, a script). Stops on a
-- battle, dialogue, a requirement the player does not hold, or anything
-- unexpected, and says where.
local function compact(step)
  if not step then return json.null end
  return { map = step.from_map, door = step.door or step.kind, to = step.to_map, exit = step.exit,
    arrival = step.arrival or json.null, req = step.req, manual = step.manual }
end

function R.travel(target, opts)
  opts = opts or {}
  local done = {}
  local walkOpts = { on_encounter = opts.on_encounter, hp_guard = opts.hp_guard }
  local function stop(reason, extra)
    local r = P.brief()
    r.ok = reason == "arrived"
    r.reason = reason
    r.hops_done = done
    for k, v in pairs(extra or {}) do r[k] = v end
    return r
  end
  for _ = 1, opts.max_hops or 50 do
    if A.busy(P.game()) then
      return stop("interrupted", { busy_reason = A.busyReason(P.game()) or json.null })
    end
    local low = P.hpLow(opts.hp_guard)
    if low then return stop("hp_low", { hp_low = low }) end
    local plan = R.plan(target, opts)
    if not plan.ok then
      return stop("no_route", { missing = plan.missing or json.null, plan_reason = plan.reason })
    end
    for _, n in ipairs(plan.final_needs or {}) do
      if not n.held then return stop("needs", { need = n }) end
    end
    local step = plan.steps[1]
    if not step then
      if plan.final then
        local w = P.walkTo(plan.final.x, plan.final.y, walkOpts)
        if w.reason == "arrived" or w.reason == "facing_goal" then return stop("arrived", { walk = w }) end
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
      if not n.held then return stop("needs", { need = n, step = compact(step) }) end
    end
    if not step.held then return stop("needs", { need = { need = step.req }, step = compact(step) }) end
    local before = A.mapId(P.game())
    local r
    if step.kind == "connection" and step.exit ~= json.null then
      r = P.crossEdge(step.exit.x, step.exit.y, step.exit.dir, walkOpts)
    elseif (step.kind == "door" or step.kind == "warp") and step.exit ~= json.null then
      r = P.takeWarp(step.exit.x, step.exit.y, walkOpts)
    else
      return stop("manual_step", { step = compact(step),
        note = "this hop is an elevator or a script ride; do it by hand, then call travel_to again" })
    end
    local after = A.mapId(P.game())
    done[#done + 1] = { from = before, to = after, kind = step.kind, door = step.door, exit = step.exit,
      result = r.reason, encounters = r.encounters }
    if after == before then
      -- the hop did not happen: say why (the walk's own reason), not just that
      local cause = r.reason or "hop_failed"
      if cause == "arrived" or cause == "facing_goal" then cause = "hop_failed" end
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
    if A.busy(P.game()) then
      return stop("interrupted", { busy_reason = A.busyReason(P.game()) or json.null })
    end
  end
  return stop("max_hops")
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
  local start = world.nodesAt(map, px, py)
  local has = liveHas(world, opts.assume)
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
    if not world.outOfScope[mapId] then
      for _, obj in ipairs(world.maps[mapId].objects or {}) do
        local t = obj.trainer
        if t and not A.eventById(g, t.event) then
          local best
          for _, n in ipairs(world.nodesAt(mapId, obj.x, obj.y)) do
            if dist[n] and (not best or dist[n] < best) then best = dist[n] end
          end
          if best then
            local info = A.trainerInfo(g, t.class, t.member)
            local pv = P.logic.trainerPreview(info)
            out[#out + 1] = { map = mapId, x = obj.x, y = obj.y, name = info and info.name or json.null,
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
  local shown = {}
  for i = 1, math.min(limit, #out) do shown[i] = out[i] end
  return { count = #out, trainers_left = shown, from = { map = map, x = px, y = py } }
end

return R
