-- Seeded two-way door pairing that grows one connected, reachable world.
--
-- A uniform random matching strands most one-door rooms in isolated pairs
-- and nearly never reaches the goal. Instead the world is split into islands
-- (what is connected without any pairable door, ignoring requirements), and
-- the layout is grown from the start's island:
--
--   1. Sweep what the player can reach and collect with the layout so far
--      (the same rules as logic/logic.lua).
--   2. Take an open door the player can actually use (its exit region is
--      reached and its exit requirement holds) and pair it with a door of an
--      island not yet placed. That island's other doors join the open set.
--   3. Repeat while islands remain. While the usable open doors are few
--      (Shuffle.LOW or fewer), the next island is one that keeps the
--      frontier open with the state so far: arriving through the drawn door,
--      a walk inside it (requirements as they stand) reaches another of its
--      doors that can be used now, or failing that a key area that grants
--      something new. Only when no island does either, one whose free edges
--      continue to another door; then any. Without this the frontier ran dry
--      in most attempts (every open door behind a requirement whose item sat
--      in an island not yet placed), and the sweep failed.
--   4. Once every island is placed, the leftover open doors pair among
--      themselves at random.
--
-- Every pairable door ends up paired exactly once. Beatability is still
-- decided by logic/logic.lua; logic/seed.lua retries with the next derived
-- seed when this one is not.

local req = ...
if type(req) ~= "function" then req = require end
local Prng = req("logic.prng")
local Req = req("logic.req")

local Shuffle = {}

-- usable open doors at or below which step 3 picks a frontier-keeping island
-- (measured: 1 leaves most attempts dry, 3 is best for both scopes, higher
-- crowds the dead ends into the leftover pairing)
Shuffle.LOW = 3

-- Islands, fixed adjacency and per-door "continues on free edges" facts.
-- Cached on the world (they depend only on the data and the catalog).
function Shuffle.islands(world)
  if world.islands then return world.islands end
  local parent = {}
  for i = 1, #world.nodes do parent[i] = i end
  local function find(a)
    while parent[a] ~= a do
      parent[a] = parent[parent[a]]
      a = parent[a]
    end
    return a
  end
  local adj = {}
  for _, e in ipairs(world.edges) do
    local a, b = find(e.from), find(e.to)
    if a ~= b then parent[a] = b end
    local list = adj[e.from]
    if not list then list = {}; adj[e.from] = list end
    list[#list + 1] = e
  end
  local byRoot, list, doorIsland = {}, {}, {}
  for _, d in ipairs(world.doors.list) do
    if d.pairable then
      local anchor = d.arrivalNodes[1] or d.exitNodes[1]
      local root = anchor and find(anchor) or ("door:" .. d.id)
      local isl = byRoot[root]
      if not isl then
        isl = { doors = {} }
        byRoot[root] = isl
        list[#list + 1] = isl
      end
      isl.doors[#isl.doors + 1] = d.id
      doorIsland[d.id] = isl
    end
  end
  for i, isl in ipairs(list) do isl.index = i end

  -- exit node -> pairable doors leaving from it
  local doorsAtExit = {}
  for _, d in ipairs(world.doors.list) do
    if d.pairable then
      for _, n in ipairs(d.exitNodes) do
        local l = doorsAtExit[n]
        if not l then l = {}; doorsAtExit[n] = l end
        l[#l + 1] = d.id
      end
    end
  end
  -- continues[id]: arriving through this door, free edges lead to the exit
  -- of another pairable door
  local continues = {}
  for _, d in ipairs(world.doors.list) do
    if d.pairable then
      local seen, queue, head, found = {}, {}, 1, false
      for _, n in ipairs(d.arrivalNodes) do
        if not seen[n] then seen[n] = true; queue[#queue + 1] = n end
      end
      while head <= #queue and not found and head < 4000 do
        local n = queue[head]
        head = head + 1
        for _, other in ipairs(doorsAtExit[n] or {}) do
          if other ~= d.id then found = true; break end
        end
        for _, e in ipairs(adj[n] or {}) do
          if e.req == nil and not seen[e.to] then
            seen[e.to] = true
            queue[#queue + 1] = e.to
          end
        end
      end
      continues[d.id] = found
    end
  end

  -- node -> key areas standing there
  local keyAt = {}
  for _, k in ipairs(world.keyAreas) do
    for _, n in ipairs(k.nodes) do
      local l = keyAt[n]
      if not l then l = {}; keyAt[n] = l end
      l[#l + 1] = k
    end
  end

  local startRoot = world.start[1] and find(world.start[1])
  local out = { list = list, doorIsland = doorIsland, startIsland = byRoot[startRoot],
    adj = adj, continues = continues, doorsAtExit = doorsAtExit, keyAt = keyAt }
  world.islands = out
  return out
end

-- Returns layout (door id -> door id, both directions) or nil, reason.
function Shuffle.run(world, seed)
  local rng = Prng.new(seed)
  local I = Shuffle.islands(world)
  local byId = world.doors.byId
  local layout = {}
  local start = I.startIsland
  if not start then return nil, "the start has no pairable door" end

  -- open doors (placed, unpaired), kept as a set plus a sorted rebuild
  local openSet = {}
  local function open(isl, except)
    for _, id in ipairs(isl.doors) do
      if id ~= except then openSet[id] = true end
    end
  end
  open(start)
  local unplaced = {}
  for _, isl in ipairs(I.list) do
    if isl ~= start then unplaced[#unplaced + 1] = isl end
  end

  -- reachability and state, as in logic/logic.lua
  local has = {}
  for _, g in ipairs(world.catalog.initial or {}) do has[g] = true end
  Req.derive(has, world.derived, world.derivedOrder)
  local reached, queue = {}, {}
  local doorEdges = {}  -- node -> list of { to, req }
  local collected = {}
  local function push(n)
    if not reached[n] then reached[n] = true; queue[#queue + 1] = n end
  end
  local function drain()
    local head = 1
    while head <= #queue do
      local n = queue[head]
      head = head + 1
      for _, e in ipairs(I.adj[n] or {}) do
        if not reached[e.to] and Req.eval(e.req, has) then push(e.to) end
      end
      for _, e in ipairs(doorEdges[n] or {}) do
        if not reached[e.to] and Req.eval(e.req, has) then push(e.to) end
      end
    end
    for i = #queue, 1, -1 do queue[i] = nil end
  end
  local function settle()
    while true do
      drain()
      local grew = false
      for _, k in ipairs(world.keyAreas) do
        if not collected[k.id] and Req.eval(k.req, has) then
          for _, n in ipairs(k.nodes) do
            if reached[n] then
              collected[k.id] = true
              for _, g in ipairs(k.grants) do has[g] = true end
              grew = true
              break
            end
          end
        end
      end
      if not grew then return end
      Req.derive(has, world.derived, world.derivedOrder)
      -- more state: sweep again from the start
      reached = {}
      for _, s in ipairs(world.start) do push(s) end
    end
  end
  for _, s in ipairs(world.start) do push(s) end
  settle()

  local function usable(id)
    local d = byId[id]
    for i, n in ipairs(d.exitNodes) do
      if reached[n] and Req.eval(d.exitReqs[i], has) then return true end
    end
    return false
  end
  local function link(a, b)
    layout[a], layout[b] = b, a
    openSet[a], openSet[b] = nil, nil
    for _, pair in ipairs({ { a, b }, { b, a } }) do
      local from, to = byId[pair[1]], byId[pair[2]]
      for i, n in ipairs(from.exitNodes) do
        local l = doorEdges[n]
        if not l then l = {}; doorEdges[n] = l end
        for _, m in ipairs(to.arrivalNodes) do l[#l + 1] = { to = m, req = from.exitReqs[i] } end
        if reached[n] and Req.eval(from.exitReqs[i], has) then
          for _, m in ipairs(to.arrivalNodes) do push(m) end
        end
      end
    end
  end

  -- Arriving through door `id` of an unplaced island with the state so far:
  -- "door" when a walk inside it reaches another of its doors that is usable
  -- now, "grant" when it only reaches a key area that grants something new
  -- (not a MON:), else nil.
  local function keepsOpen(id)
    local d = byId[id]
    local seen, q, head = {}, {}, 1
    for _, n in ipairs(d.arrivalNodes) do
      if not seen[n] then seen[n] = true; q[#q + 1] = n end
    end
    while head <= #q do
      local n = q[head]
      head = head + 1
      for _, other in ipairs(I.doorsAtExit[n] or {}) do
        if other ~= id then
          local o = byId[other]
          for i, m in ipairs(o.exitNodes) do
            if m == n and Req.eval(o.exitReqs[i], has) then return "door" end
          end
        end
      end
      for _, e in ipairs(I.adj[n] or {}) do
        if not seen[e.to] and Req.eval(e.req, has) then seen[e.to] = true; q[#q + 1] = e.to end
      end
    end
    for _, n in ipairs(q) do
      for _, k in ipairs(I.keyAt[n] or {}) do
        if not collected[k.id] and Req.eval(k.req, has) then
          for _, g in ipairs(k.grants) do
            if not has[g] and not g:find("^MON:") then return "grant" end
          end
        end
      end
    end
    return nil
  end

  local function takeAt(list, i)
    local v = list[i]
    list[i] = list[#list]
    list[#list] = nil
    return v
  end

  while #unplaced > 0 do
    local ready, waiting = {}, {}
    for _, d in ipairs(world.doors.list) do
      if openSet[d.id] then
        if usable(d.id) then ready[#ready + 1] = d.id else waiting[#waiting + 1] = d.id end
      end
    end
    local pool = #ready > 0 and ready or waiting
    if #pool == 0 then return nil, "no open door with " .. #unplaced .. " islands left" end
    local a = pool[rng:int(#pool)]
    -- low on usable doors: the island must continue to another door
    local candidates = {}
    if #ready <= Shuffle.LOW then
      local grants = {}
      for i, isl in ipairs(unplaced) do
        for _, id in ipairs(isl.doors) do
          local how = keepsOpen(id)
          if how == "door" then candidates[#candidates + 1] = { i, id }
          elseif how == "grant" then grants[#grants + 1] = { i, id } end
        end
      end
      if #candidates == 0 then candidates = grants end
      if #candidates == 0 then
        for i, isl in ipairs(unplaced) do
          for _, id in ipairs(isl.doors) do
            if I.continues[id] then candidates[#candidates + 1] = { i, id } end
          end
        end
      end
    end
    local isl, b
    if #candidates > 0 then
      local c = candidates[rng:int(#candidates)]
      isl = takeAt(unplaced, c[1])
      b = c[2]
    else
      isl = takeAt(unplaced, rng:int(#unplaced))
      b = isl.doors[rng:int(#isl.doors)]
    end
    open(isl, b)
    link(a, b)
    settle()
  end

  -- leftover open doors pair among themselves
  local rest = {}
  for _, d in ipairs(world.doors.list) do
    if openSet[d.id] then rest[#rest + 1] = d.id end
  end
  rng:shuffle(rest)
  if #rest % 2 == 1 then return nil, "odd number of open doors" end
  for i = 1, #rest, 2 do link(rest[i], rest[i + 1]) end
  return layout
end

return Shuffle
