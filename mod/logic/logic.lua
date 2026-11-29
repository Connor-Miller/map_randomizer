-- The beatability check: a sphere sweep over the world graph.
--
-- Sphere 0 is everything reachable from the start with nothing collected.
-- Each sphere collects every key area that is reachable and whose own
-- requirement holds, adds what they grant (plus derived capabilities such as
-- CUT = HM_CUT + HIVE), and sweeps again. It stops when a sphere collects
-- nothing. The seed is beatable when every key area was collected and the
-- goal is among them.
--
-- The sweep is monotone: once a region has been reached it stays reachable.
-- That is the usual randomizer assumption (you can always walk back, black
-- out to a Pokemon Center, use an Escape Rope or Fly). Logic.stranded
-- reports the regions it would be wrong about.

local req = ...
if type(req) ~= "function" then req = require end
local Req = req("logic.req")

local Logic = {}

-- adjacency for one layout: fixed edges plus the paired doors
function Logic.adjacency(world, layout)
  local adj = {}
  local function add(a, b, r, kind, note)
    local list = adj[a]
    if not list then list = {}; adj[a] = list end
    list[#list + 1] = { to = b, req = r, kind = kind, note = note }
  end
  for _, e in ipairs(world.edges) do add(e.from, e.to, e.req, e.kind, e.note) end
  local byId = world.doors.byId
  for _, d in ipairs(world.doors.list) do
    local target = d.pairable and layout[d.id] and byId[layout[d.id]]
    if target then
      for i, a in ipairs(d.exitNodes) do
        for _, b in ipairs(target.arrivalNodes) do add(a, b, d.exitReqs[i], "door", d.id) end
      end
    end
  end
  return adj
end

local function sweep(world, adj, has, start)
  local seen, queue, head = {}, {}, 1
  for _, s in ipairs(start) do
    if not seen[s] then seen[s] = 0; queue[#queue + 1] = s end
  end
  while head <= #queue do
    local n = queue[head]
    head = head + 1
    local list = adj[n]
    if list then
      for _, e in ipairs(list) do
        if not seen[e.to] and Req.eval(e.req, has) then
          seen[e.to] = n
          queue[#queue + 1] = e.to
        end
      end
    end
  end
  return seen
end
Logic.sweep = sweep

local function grantAll(world, has, grants)
  for _, g in ipairs(grants) do has[g] = true end
  Req.derive(has, world.derived, world.derivedOrder)
end

-- Run the sweep. Returns
--   { beatable, spheres = { { keyAreas = {ids}, newRegions = n } ... },
--     firstSphere = { [keyAreaId] = n }, reached = { node -> parent },
--     has = final state, missing = { { id, why } }, reason }
function Logic.run(world, layout, opts)
  opts = opts or {}
  local adj = opts.adj or Logic.adjacency(world, layout)
  local has = {}
  for _, g in ipairs(world.catalog.initial or {}) do has[g] = true end
  Req.derive(has, world.derived, world.derivedOrder)
  local collected, firstSphere, spheres = {}, {}, {}
  local reached
  local nodeSphere = {}
  local prevCount = 0
  local sphere = 0
  while true do
    reached = sweep(world, adj, has, world.start)
    local count = 0
    for n in pairs(reached) do
      count = count + 1
      if not nodeSphere[n] then nodeSphere[n] = sphere end
    end
    local got = {}
    for _, k in ipairs(world.keyAreas) do
      if not collected[k.id] and Req.eval(k.req, has) then
        for _, n in ipairs(k.nodes) do
          if reached[n] then got[#got + 1] = k; break end
        end
      end
    end
    spheres[#spheres + 1] = { keyAreas = {}, newRegions = count - prevCount, regions = count }
    prevCount = count
    if #got == 0 then
      spheres[#spheres] = nil
      break
    end
    for _, k in ipairs(got) do
      collected[k.id] = true
      firstSphere[k.id] = sphere
      local s = spheres[#spheres].keyAreas
      s[#s + 1] = k.id
    end
    for _, k in ipairs(got) do grantAll(world, has, k.grants) end
    sphere = sphere + 1
    if opts.goalOnly and collected[world.catalog.goal] then break end
  end

  local missing = {}
  local goalReached = collected[world.catalog.goal] == true
  for _, k in ipairs(world.keyAreas) do
    if not collected[k.id] then
      local regionReached = false
      for _, n in ipairs(k.nodes) do if reached[n] then regionReached = true end end
      local why
      if regionReached then
        local lacking = {}
        for _, name in ipairs(Req.names(k.req)) do
          if not has[name] then lacking[#lacking + 1] = name end
        end
        why = "requirement not met: " .. Req.show(k.req) .. " (lacking " .. table.concat(lacking, ", ") .. ")"
      else
        why = "region never reached"
      end
      missing[#missing + 1] = { id = k.id, why = why }
    end
  end
  local beatable = goalReached and #missing == 0
  local reason
  if not beatable then
    if not goalReached then
      reason = "goal " .. world.catalog.goal .. " not reached"
    else
      reason = #missing .. " key area(s) not reached"
    end
    if missing[1] then reason = reason .. "; first: " .. missing[1].id .. " (" .. missing[1].why .. ")" end
  end
  return {
    beatable = beatable, goalReached = goalReached, spheres = spheres,
    firstSphere = firstSphere, reached = reached, has = has, nodeSphere = nodeSphere,
    missing = missing, reason = reason, adj = adj,
  }
end

-- Regions reached in the final state that cannot walk back to the start
-- under that same state. Diagnostic only (the sweep is monotone).
function Logic.stranded(world, result)
  local rev = {}
  for a, list in pairs(result.adj) do
    for _, e in ipairs(list) do
      if Req.eval(e.req, result.has) then
        local r = rev[e.to]
        if not r then r = {}; rev[e.to] = r end
        r[#r + 1] = a
      end
    end
  end
  local back, queue, head = {}, {}, 1
  for _, s in ipairs(world.start) do back[s] = true; queue[#queue + 1] = s end
  while head <= #queue do
    local n = queue[head]
    head = head + 1
    for _, p in ipairs(rev[n] or {}) do
      if not back[p] then back[p] = true; queue[#queue + 1] = p end
    end
  end
  local out = {}
  for n in pairs(result.reached) do
    if not back[n] then out[#out + 1] = n end
  end
  table.sort(out)
  return out
end

return Logic
