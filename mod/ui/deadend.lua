-- The dead-end hint (ADR 0015): is the player standing somewhere no way
-- leads back from? Pure Lua over the logic world (logic/world.lua) and one
-- layout's adjacency (Logic.adjacency).
--
-- The notion is logic/strand.lua's "get back to the start", asked of the
-- player's real state instead of the names a proof may assume: from the
-- player's own region(s), under what they hold now (ui/held.lua), walking and
-- collecting the key areas met on the way, can they reach the start (New
-- Bark)? Fly counts as a way back (outdoors, with FLY). A blackout is the
-- remedy the hint offers, not a way back on foot.
--
-- { none = X } gates are read against the live state (the Goldenrod Rockets
-- stand while TAKEOVER holds and the tower is not cleared).

local req = ...
if type(req) ~= "function" then req = require end
local Req = req("logic.req")

local DeadEnd = {}

local function copy(t)
  local out = {}
  for k, v in pairs(t) do out[k] = v end
  return out
end

-- every node reachable from `from` over edges whose requirement holds
function DeadEnd.sweep(adj, from, has)
  local seen, queue, head = {}, {}, 1
  for _, s in ipairs(from) do
    if not seen[s] then seen[s] = true; queue[#queue + 1] = s end
  end
  while head <= #queue do
    local n = queue[head]
    head = head + 1
    for _, e in ipairs(adj[n] or {}) do
      if not seen[e.to] and Req.eval(e.req, has) then
        seen[e.to] = true
        queue[#queue + 1] = e.to
      end
    end
  end
  return seen
end

-- From `nodes` under `has`: { stuck, home, fly, blackout, reached }.
--   home      the start is reachable, walking and collecting on the way
--   fly       an outdoor region is reachable and the player has FLY
--   blackout  a wild-battle region is reachable (losing one lands on the
--             next whiteout's Center)
-- `order`: the derived names to recompute after a collection (Held.order).
function DeadEnd.compute(world, adj, nodes, has, order)
  local out = { stuck = false, home = false, fly = false, blackout = false, reached = 0 }
  if not nodes or #nodes == 0 then out.unknown = true; return out end
  local start = {}
  for _, s in ipairs(world.start) do start[s] = true end
  local state = copy(has)
  local taken = {}
  local seen
  for _ = 1, 64 do
    seen = DeadEnd.sweep(adj, nodes, state)
    for n in pairs(seen) do
      if start[n] then out.home = true end
      if world.wildNodes[n] then out.blackout = true end
      if state.FLY and world.outdoorNodes[n] then out.fly = true end
    end
    if out.home or out.fly then break end
    local grew = false
    for _, k in ipairs(world.keyAreas) do
      if not taken[k.id] and Req.eval(k.req, state) then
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
    if not grew then break end
    Req.derive(state, world.derived, order or world.derivedOrder)
  end
  for _ in pairs(seen) do out.reached = out.reached + 1 end
  out.stuck = not (out.home or out.fly)
  return out
end

-- What winning a key area here would do to the way back (the bridge's
-- after-win check, tools/bridge/route.lua): grant `grants` on top of `has`
-- and compare plain reach from `nodes` before and after.
-- Returns { newly = { names }, cutOff, homeBefore, homeAfter, before, after }.
function DeadEnd.afterWin(world, adj, nodes, has, grants, order)
  local has2 = copy(has)
  for _, g in ipairs(grants or {}) do has2[g] = true end
  Req.derive(has2, world.derived, order or world.derivedOrder)
  local newly = {}
  for k in pairs(has2) do if not has[k] then newly[#newly + 1] = k end end
  table.sort(newly)
  local out = { newly = newly, cutOff = false, before = 0, after = 0 }
  if #newly == 0 or not nodes or #nodes == 0 then return out end
  local before = DeadEnd.sweep(adj, nodes, has)
  local after = DeadEnd.sweep(adj, nodes, has2)
  for _, s in ipairs(world.start) do
    if before[s] then out.homeBefore = true end
    if after[s] then out.homeAfter = true end
  end
  for _ in pairs(before) do out.before = out.before + 1 end
  for _ in pairs(after) do out.after = out.after + 1 end
  -- cut off: no way back any more, or most of what was reachable is gone
  -- (the takeover seals the Mahogany Gym pocket even when you start inside it)
  out.cutOff = (out.homeBefore and not out.homeAfter) or (out.before > 0 and out.after < out.before / 2) or false
  return out
end

function DeadEnd.has(list, name)
  for _, v in ipairs(list or {}) do if v == name then return true end end
  return false
end

return DeadEnd
