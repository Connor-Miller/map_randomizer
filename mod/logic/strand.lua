-- The anti-strand check: a player can never get stuck where the sweep
-- assumes they can come back. Run on every layout that passes the sweep; a
-- layout that fails it is rejected (logic/seed.lua).
--
-- The sweep (logic/logic.lua) is monotone: once reached, a region counts as
-- reachable for good. That holds if a player standing anywhere the sweep
-- reaches can walk back to the start, because from the start they can re-walk
-- any path they took before (their state only grows). So the check is:
--
--   necessary(n)  the names x (items, flags, capabilities) such that region n
--                 is unreachable from the start under the final state without
--                 x (x forbidden, derived capabilities recomputed, every
--                 { none = ... } gate relaxed to open so reach is
--                 over-approximated). Any player standing at n holds all of
--                 necessary(n): with fewer names their reach is a subset.
--   check         from n, under initial + necessary(n) closed under derived
--                 capabilities, with { none = ... } gates closed (they may be
--                 shut when the player is there), walking and collecting the
--                 key areas met on the way, the player reaches the start.
--
-- When that fails for a region, every used edge a -> n into it must pass the
-- per-edge rule instead: from n, under initial + necessary(a) + necessary(n) +
-- the names e's requirement definitely needs, the player reaches a (or the
-- start). Sound by induction along the player's own trajectory: each step they
-- took can be walked back with the state they held then, and states only grow. Forced one-time moves that
-- bypass the warp hook (the Slowpoke Well ride to Kurt's house, the closed
-- Ecruteak Gym, the Hall of Fame trip home; catalog.forcedEdges) are checked
-- the same way from their landing, with the source's necessary names plus the
-- move's own requirement.
--
-- Two ways back need no walking: blacking out (where wild battles happen and
-- the player has a party; it lands on a safe Center or home) and Fly
-- (outdoors, with FLY); see `escapes`. `safeCenters` in the result lists the
-- Centers that walk home without blacking out; the mod only remembers those
-- as the whiteout landing (ADR 0009).
--
-- Limits: conservative. It rejects a layout when the way back needs one of
-- several alternatives no single name pins down, even if every real player
-- would hold one. Escape Rope, Dig and Teleport are not counted (the player
-- may not carry them). A { none = ... } gate on a path the player re-walks later (the
-- Goldenrod Rockets during the takeover) is not re-checked.

local req = ...
if type(req) ~= "function" then req = require end
local Req = req("logic.req")

local Strand = {}

local function sweep(adj, start, has, noneMode, blockedName)
  local seen, queue, head = {}, {}, 1
  for _, s in ipairs(start) do
    if not seen[s] then seen[s] = true; queue[#queue + 1] = s end
  end
  while head <= #queue do
    local n = queue[head]
    head = head + 1
    for _, e in ipairs(adj[n] or {}) do
      if not seen[e.to] and Req.eval(e.req, has, noneMode) then
        seen[e.to] = true
        queue[#queue + 1] = e.to
      end
    end
  end
  return seen
end

-- Everything a player who never holds `forbid` could reach: the sweep's
-- collection fixpoint from the initial state, with `forbid` never granted or
-- derived and every { none = ... } gate open (an over-approximation, which
-- keeps the necessary sets sound). Incremental: edges refused for want of a
-- name wait in `pending` and are retried only when the state grows.
local function reachWithout(world, adj, forbid)
  local has = {}
  for _, g in ipairs(world.catalog.initial or {}) do if g ~= forbid then has[g] = true end end
  Req.derive(has, world.derived, world.derivedOrder, forbid)
  local reached, queue, head, pending = {}, {}, 1, {}
  local function push(n) if not reached[n] then reached[n] = true; queue[#queue + 1] = n end end
  for _, s in ipairs(world.start) do push(s) end
  local taken = {}
  while true do
    while head <= #queue do
      local n = queue[head]
      head = head + 1
      for _, e in ipairs(adj[n] or {}) do
        if not reached[e.to] then
          if Req.eval(e.req, has, "relax") then push(e.to) else pending[#pending + 1] = e end
        end
      end
    end
    local grew = false
    for _, k in ipairs(world.keyAreas) do
      if not taken[k.id] and Req.eval(k.req, has, "relax") then
        for _, n in ipairs(k.nodes) do
          if reached[n] then
            taken[k.id] = true
            for _, g in ipairs(k.grants) do
              if g ~= forbid and not has[g] then has[g] = true; grew = true end
            end
            break
          end
        end
      end
    end
    if not grew then return reached end
    Req.derive(has, world.derived, world.derivedOrder, forbid)
    local still = {}
    for _, e in ipairs(pending) do
      if not reached[e.to] then
        if Req.eval(e.req, has, "relax") then push(e.to) else still[#still + 1] = e end
      end
    end
    pending = still
  end
end

-- the names any player at a node must hold: node -> list
local function necessaryTable(world, result)
  local candidates = {}
  for name in pairs(result.has) do
    if not name:find("^MON:") then candidates[#candidates + 1] = name end
  end
  table.sort(candidates)
  local missing = {}
  for _, x in ipairs(candidates) do
    local reach = reachWithout(world, result.adj, x)
    for n in pairs(result.reached) do
      if not reach[n] then
        local l = missing[n]
        if not l then l = {}; missing[n] = l end
        l[#l + 1] = x
      end
    end
  end
  return missing
end

-- for tools and tests: node -> the names any player standing there holds
Strand.necessary = necessaryTable

-- from `from`, under state `has` (none gates closed), walking and collecting
-- key areas on the way, does the player reach a node in `target`?
local function canReach(world, adj, from, target, has, mode)
  local state = {}
  for k, v in pairs(has) do state[k] = v end
  local taken = {}
  while true do
    local seen = sweep(adj, from, state, mode or "strict")
    for n in pairs(target) do if seen[n] then return true end end
    local grew = false
    for _, k in ipairs(world.keyAreas) do
      if not taken[k.id] and Req.eval(k.req, state, mode or "strict") then
        for _, n in ipairs(k.nodes) do
          if seen[n] then
            taken[k.id] = true
            for _, g in ipairs(k.grants) do
              if not state[g] then state[g] = true; grew = true end
            end
            break
          end
        end
      end
    end
    if not grew then return false end
    Req.derive(state, world.derived, world.derivedOrder)
  end
end

local function showReq(r)
  if r == nil then return "-" end
  return Req.show(r)
end

-- one-way edges the sweep uses: no reverse edge with the same requirement
function Strand.oneWayEdges(world, result)
  local out, cache = {}, {}
  local function key(r)
    if r == nil then return "-" end
    local k = cache[r]
    if not k then k = showReq(r); cache[r] = k end
    return k
  end
  local nodes = {}
  for n in pairs(result.reached) do nodes[#nodes + 1] = n end
  table.sort(nodes)
  for _, a in ipairs(nodes) do
    for _, e in ipairs(result.adj[a] or {}) do
      local b = e.to
      if b ~= a and result.reached[b] and Req.eval(e.req, result.has) then
        local k = key(e.req)
        local trivial = false
        for _, back in ipairs(result.adj[b] or {}) do
          if back.to == a and key(back.req) == k then trivial = true; break end
        end
        if not trivial then out[#out + 1] = { from = a, to = b, req = k, kind = e.kind, note = e.note } end
      end
    end
  end
  return out
end

-- names that can open or close a { none = X } window: X and what derives it
local function windowNames(world, adj)
  local noneNames = {}
  local function scan(r)
    if type(r) ~= "table" then return end
    if r.none then noneNames[r.none] = true; return end
    for _, sub in ipairs(r.any or r.count or r) do scan(sub) end
  end
  for _, list in pairs(adj) do for _, e in ipairs(list) do scan(e.req) end end
  local flip = {}
  local function add(name, depth)
    if flip[name] or depth > 4 then return end
    flip[name] = true
    local d = world.derived[name]
    for _, n in ipairs(Req.names(d)) do add(n, depth + 1) end
  end
  for n in pairs(noneNames) do add(n, 0) end
  return flip, next(noneNames) ~= nil
end

-- Returns { ok, strandings = n, checkedRegions = n, checkedEdges = n,
--           forced = { ... }, failures = { { node, why } },
--           safeCenters = { map ids, sorted } }.
function Strand.check(world, result, opts)
  opts = opts or {}
  local adj = result.adj
  local missing = necessaryTable(world, result)
  local rev = {}
  for a, list in pairs(adj) do
    for _, e in ipairs(list) do
      local l = rev[e.to]
      if not l then l = {}; rev[e.to] = l end
      l[#l + 1] = { to = a, req = e.req, kind = e.kind }
    end
  end
  local startSet = {}
  for _, s in ipairs(world.start) do startSet[s] = true end

  -- { none = X } windows: where can a player be while one is shut?
  local flip, anyNone = windowNames(world, adj)
  -- reach with every none-gated edge shut, whatever its alternatives
  local function hasNone(r)
    if type(r) ~= "table" then return false end
    if r.none then return true end
    for _, sub in ipairs(r.any or r.count or r) do if hasNone(sub) then return true end end
    return false
  end
  local shut = {}
  for a, list in pairs(adj) do
    local l = {}
    for _, e in ipairs(list) do if not hasNone(e.req) then l[#l + 1] = e end end
    shut[a] = l
  end
  local inWindow = sweep(shut, world.start, result.has)
  local function modeFor(n)
    if not anyNone or inWindow[n] then return "strict" end
    local comp = sweep(shut, { n }, result.has)
    for _, k in ipairs(world.keyAreas) do
      for _, g in ipairs(k.grants) do
        if flip[g] then
          for _, m in ipairs(k.nodes) do if comp[m] then return "strict" end end
        end
      end
    end
    return "relax"
  end

  local backCache, stateCache = {}, {}
  local function stateFor(names)
    table.sort(names)
    local skey = table.concat(names, ",")
    local has = stateCache[skey]
    if not has then
      has = {}
      for _, g in ipairs(names) do has[g] = true end
      Req.derive(has, world.derived, world.derivedOrder)
      stateCache[skey] = has
    end
    return has, skey
  end
  -- Ways back that need no walking:
  --   blackout: wild battles here and a party (STARTER) -> respawn inside
  --             the last SAFE Pokemon Center entered, or at home. A Center is
  --             safe when it is proven to get back to the start without
  --             blacking out (phase 1 below), and the mod only remembers safe
  --             ones (ADR 0009). So the landing always walks home, whatever
  --             Center the player healed at last. (Counting any Center was
  --             circular: a Center in a cut-off area "escaped" by blacking out
  --             into itself.)
  --   Fly:      outdoors with FLY -> New Bark Town (its fly point is set at
  --             the start)
  local function escapes(n, has, blackout)
    if blackout and world.wildNodes[n] and has.STARTER then return true end
    if world.outdoorNodes[n] and has.FLY then return true end
    return false
  end
  local function returns(n, names, mode, blackout)
    local has, skey = stateFor(names)
    if escapes(n, has, blackout) then return true end
    local ck = mode .. "|" .. skey
    local back = backCache[ck]
    if not back then
      back = sweep(rev, world.start, has, mode)
      backCache[ck] = back
    end
    if back[n] then return true end
    return canReach(world, adj, { n }, startSet, has, mode)
  end
  local function namesAt(list)
    local names = {}
    for _, g in ipairs(world.catalog.initial or {}) do names[#names + 1] = g end
    for _, l in ipairs(list) do for _, g in ipairs(l) do names[#names + 1] = g end end
    return names
  end

  -- safe: proven to get back to the start. Seeded with the regions that walk
  -- (or black out, or fly) to the start under their own necessary names, then
  -- grown to a fixpoint: a region is safe if, under its names, it reaches a
  -- safe region, or if every used edge into it leads back to its source or to
  -- a safe region under that edge's names. Sound: anyone standing on a safe
  -- region holds that region's necessary names, so its guarantee applies.
  -- Phase 1 runs without the blackout escape and without the per-edge rule:
  -- what it proves walks (or flies) home outright, so a Center it proves is a
  -- safe respawn. Phase 2 adds both (the blackout lands on a safe Center or
  -- home) and grows the same set further.
  local nodes = {}
  for n in pairs(result.reached) do nodes[#nodes + 1] = n end
  table.sort(nodes)
  -- `abs`: proven to get home on its own (the start; walking or flying home;
  -- blacking out; reaching another `abs` region). `safe` adds the regions the
  -- per-edge rule proves, which only holds for a player who came in over one
  -- of the checked edges, so those are never a target for another region: a
  -- pocket entered over a one-way drop, whose only other door leads to a room
  -- that is "safe" because it can walk back into the pocket, proves nothing
  -- (johto 4242, Blackthorn Gym 1F and the Dance Theater).
  local safe, abs, modes = {}, {}, {}
  for _, s0 in ipairs(world.start) do safe[s0] = true; abs[s0] = true end
  local checked, edgeChecks = 0, 0
  for _, n in ipairs(nodes) do modes[n] = modeFor(n) end
  local lastFail, walkTried = {}, {}
  local function grow(blackout)
    for _, n in ipairs(nodes) do
      if not safe[n] then
        local names = namesAt({ missing[n] or {} })
        if blackout and escapes(n, stateFor(names), true) then
          safe[n] = true; abs[n] = true
        elseif not walkTried[n] then
          walkTried[n] = true
          checked = checked + 1
          if returns(n, names, modes[n], false) then safe[n] = true; abs[n] = true end
        end
      end
    end
    local changed = true
    while changed do
      changed = false
      for _, n in ipairs(nodes) do
        if not safe[n] then
          local mode = modes[n]
          local has = stateFor(namesAt({ missing[n] or {} }))
          if canReach(world, adj, { n }, abs, has, mode) then
            safe[n] = true; abs[n] = true; changed = true
          elseif blackout then
            -- the per-edge rule leans on the player's own trajectory: the
            -- source was safe for them, by any means, blackout included. So
            -- it may not prove a Center safe in phase 1 (a cut-off area
            -- entered over a one-way edge is "safe" only by blacking out).
            -- every used way in must lead home (to an `abs` region) or back
            -- to where the player came from, under the names they hold for
            -- having come that way. If every way in leads home, the region
            -- is `abs` itself: whoever stands there came in one of those
            -- ways and holds what that way needs.
            local ok, any, allHome = true, false, true
            for _, e in ipairs(rev[n] or {}) do
              local a = e.to
              if a ~= n and result.reached[a] and Req.eval(e.req, result.has) then
                any = true
                edgeChecks = edgeChecks + 1
                local hasE = stateFor(namesAt({ missing[n] or {}, missing[a] or {}, Req.definite(e.req) }))
                local home = escapes(n, hasE, blackout) or canReach(world, adj, { n }, abs, hasE, mode)
                if not home then
                  allHome = false
                  if not canReach(world, adj, { n }, { [a] = true }, hasE, mode) then
                    ok = false
                    lastFail[n] = "entered from " .. Strand.node(world, a) .. " [" .. Req.show(e.req) ..
                      "], cannot get back there or to a safe region"
                    break
                  end
                end
              end
            end
            if ok and any then
              safe[n] = true; changed = true
              if allHome then abs[n] = true end
            end
          end
        end
      end
    end
  end
  -- a Center is a safe respawn when every node its whiteout lands on is safe
  -- without blacking out. opts.noSafeCenters skips phase 1 (the seed search
  -- only needs ok; phase 2 alone reaches the same fixpoint)
  local safeCenters
  if not opts.noSafeCenters then
    grow(false)
    safeCenters = {}
    for _, c in ipairs(world.centers or {}) do
      local ok = #c.nodes > 0
      for _, n in ipairs(c.nodes) do if not safe[n] then ok = false end end
      if ok then safeCenters[#safeCenters + 1] = c.map end
    end
  end
  grow(true)
  local failures = {}
  for _, n in ipairs(nodes) do
    if not safe[n] then
      failures[#failures + 1] = { node = n, why = lastFail[n] or "cannot get back to a safe region" }
      if opts.stopAtFirst then break end
    end
  end

  local forced = {}
  for _, f in ipairs(world.forced or {}) do
    for _, a in ipairs(f.from) do
      if result.reached[a] then
        local possible
        if type(f.req) == "table" and f.req.none then
          possible = true
          for _, x in ipairs(missing[a] or {}) do if x == f.req.none then possible = false end end
        else
          possible = Req.eval(f.req, result.has)
        end
        if possible then
          for _, t in ipairs(f.to) do
            -- the move skips whatever normally leads to `t`, so only the
            -- source's names hold; back to the source or any safe region
            local hasF = stateFor(namesAt({ missing[a] or {}, Req.definite(f.req) }))
            local tset = { [a] = true }
            for k in pairs(abs) do tset[k] = true end
            local ok = escapes(t, hasF, true) or canReach(world, adj, { t }, tset, hasF, modeFor(t))
            forced[#forced + 1] = { id = f.id, from = a, to = t, ok = ok }
            if not ok then
              failures[#failures + 1] = { node = t, why = "forced move " .. f.id .. " lands where the start is out of reach" }
            end
          end
        end
        break
      end
    end
  end
  local states = 0
  for _ in pairs(backCache) do states = states + 1 end
  return { ok = #failures == 0, strandings = #failures, checkedRegions = checked, checkedEdges = edgeChecks,
    forced = forced, failures = failures, distinctStates = states, safeCenters = safeCenters, modes = modes }
end

-- "MAP.rN" for reports
function Strand.node(world, n)
  local nd = world.nodes[n]
  return ("%s.r%d"):format(nd.map, nd.region)
end
function Strand.describe(world, rec)
  if rec.node then return Strand.node(world, rec.node) .. ": " .. rec.why end
  return ("%s -> %s [%s] %s%s"):format(Strand.node(world, rec.from), Strand.node(world, rec.to), rec.req or "-",
    rec.kind or "", rec.note and (" " .. rec.note) or "")
end

return Strand
