-- A small Sokoban solver for STRENGTH boulder puzzles (Blackthorn Gym 2F).
-- Pure Lua, no engine reads: the caller describes the floor.
--
--   local Sokoban = dofile("tools/bridge/sokoban.lua")
--   local pushes = Sokoban.solve({
--     floor = function(x, y) return bool end,   -- standable, not a pit
--     move = function(x, y, dir) return nx, ny end,  -- optional: where one
--                       -- press takes the player (ledges, ice, step rules),
--                       -- nil when it can't; replaces floor/walk for walking
--     walk = function(x, y) return bool end,    -- optional: where the player
--                       -- can go besides floor (water, with SURF); never a
--                       -- boulder's cell
--     pits = { { x, y }, ... },                   -- a boulder pushed in falls
--     boulders = { { x, y, want = bool, hole = { x, y } }, ... },
--                       -- want: must end in a pit; hole (optional): the one
--                       -- pit this boulder drops down (a stone table); it
--                       -- cannot enter any other pit
--     player = { x, y },
--     target = { x, y },                          -- optional, see below
--     one = bool,       -- optional: stop once any `want` boulder is in a pit
--     only = i,         -- optional: push boulder i alone (the rest stay put)
--     tick = function() return stop end,  -- optional: called every 100
--                                         -- states; true aborts (nil, "stopped")
--   })
--   -> list of { x, y, dir, boulder } pushes (stand at x, y, push dir), or
--      nil plus "unsolvable" / "limit" / "stopped"
--
-- Breadth-first over push moves: a state is the boulder positions plus the
-- player's reachable area (named by its smallest cell). The goal is every
-- `want` boulder gone into a pit; with `target`, the goal is instead that the
-- player can walk to the target cell (a "path" puzzle: Cianwood Gym's row,
-- Union Cave B1F). Other boulders may be pushed (or dropped) to make way.

local Sokoban = {}

local DIRS = { { "up", 0, -1 }, { "down", 0, 1 }, { "left", -1, 0 }, { "right", 1, 0 } }

function Sokoban.solve(spec, limit)
  limit = limit or 200000
  local floor = spec.floor
  local walk = spec.walk
  local move = spec.move
  local pit = {}
  for _, p in ipairs(spec.pits) do pit[p[2] * 256 + p[1]] = true end
  local function k(x, y) return y * 256 + x end

  -- state: list of boulders { x, y, want } (gone = nil), player cell
  local function reach(bs, px, py)
    local occ = {}
    for _, b in ipairs(bs) do if b.x then occ[k(b.x, b.y)] = true end end
    local seen, q, head = { [k(px, py)] = true }, { { px, py } }, 1
    local minKey = k(px, py)
    while head <= #q do
      local c = q[head]
      head = head + 1
      for _, d in ipairs(DIRS) do
        local nx, ny
        if move then
          nx, ny = move(c[1], c[2], d[1])
        else
          nx, ny = c[1] + d[2], c[2] + d[3]
          if not (floor(nx, ny) or (walk and walk(nx, ny))) then nx = nil end
        end
        local nk = nx and k(nx, ny)
        if nx and not seen[nk] and not occ[nk] and not pit[nk] then
          seen[nk] = true
          if nk < minKey then minKey = nk end
          q[#q + 1] = { nx, ny }
        end
      end
    end
    return seen, minKey
  end
  local function key(bs, minKey)
    local parts = {}
    for i, b in ipairs(bs) do parts[i] = b.x and (b.x .. "," .. b.y) or "-" end
    return table.concat(parts, ";") .. "|" .. minKey
  end
  local target = spec.target
  local wantLeft0 = 0
  for _, b in ipairs(spec.boulders) do if b.want then wantLeft0 = wantLeft0 + 1 end end
  local function done(bs, area)
    if target then return area[k(target.x, target.y)] == true end
    local left = 0
    for _, b in ipairs(bs) do if b.want and b.x then left = left + 1 end end
    if spec.one then return left < wantLeft0 end
    return left == 0
  end

  local start = {}
  for i, b in ipairs(spec.boulders) do start[i] = { x = b.x, y = b.y, want = b.want, hole = b.hole } end
  local _, m0 = reach(start, spec.player.x, spec.player.y)
  local q = { { bs = start, px = spec.player.x, py = spec.player.y, path = {} } }
  local seenStates = { [key(start, m0)] = true }
  local head = 1
  while head <= #q and head <= limit do
    if spec.tick and head % 100 == 0 and spec.tick() then return nil, "stopped" end
    local s = q[head]
    head = head + 1
    local area = reach(s.bs, s.px, s.py)
    if done(s.bs, area) then return s.path end
    local occ = {}
    for _, b in ipairs(s.bs) do if b.x then occ[k(b.x, b.y)] = true end end
    for i, b in ipairs(s.bs) do
      if b.x and (not spec.only or spec.only == i) then
        for _, d in ipairs(DIRS) do
          local sx, sy = b.x - d[2], b.y - d[3]       -- stand here
          local tx, ty = b.x + d[2], b.y + d[3]       -- boulder goes here
          -- push from land: a surfing player cannot use STRENGTH
          if area[k(sx, sy)] and floor(sx, sy) then
            local into = pit[k(tx, ty)] and (not b.hole or (b.hole.x == tx and b.hole.y == ty))
            if into or (floor(tx, ty) and not occ[k(tx, ty)]) then
              local nbs = {}
              for j, o in ipairs(s.bs) do nbs[j] = { x = o.x, y = o.y, want = o.want, hole = o.hole } end
              if into then nbs[i].x, nbs[i].y = nil, nil else nbs[i].x, nbs[i].y = tx, ty end
              -- the player stays where they pushed from (Gen 2 boulders
              -- move, the pusher does not)
              local _, mk = reach(nbs, sx, sy)
              local kk = key(nbs, mk)
              if not seenStates[kk] then
                seenStates[kk] = true
                local path = {}
                for n, p in ipairs(s.path) do path[n] = p end
                path[#path + 1] = { x = sx, y = sy, dir = d[1], boulder = i, from = { b.x, b.y } }
                q[#q + 1] = { bs = nbs, px = sx, py = sy, path = path }
              end
            end
          end
        end
      end
    end
  end
  return nil, head > limit and "limit" or "unsolvable"
end

return Sokoban
