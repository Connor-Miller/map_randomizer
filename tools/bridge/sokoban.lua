-- A small Sokoban solver for STRENGTH boulder puzzles (Blackthorn Gym 2F).
-- Pure Lua, no engine reads: the caller describes the floor.
--
--   local Sokoban = dofile("tools/bridge/sokoban.lua")
--   local pushes = Sokoban.solve({
--     floor = function(x, y) return bool end,   -- standable, not a pit
--     pits = { { x, y }, ... },                   -- a boulder pushed in falls
--     boulders = { { x, y, want = bool }, ... },  -- want: must end in a pit
--     player = { x, y },
--   })
--   -> list of { x, y, dir, boulder } pushes (stand at x, y, push dir), or nil
--
-- Breadth-first over push moves: a state is the boulder positions plus the
-- player's reachable area (named by its smallest cell). The goal is every
-- `want` boulder gone into a pit. Other boulders may be pushed (or dropped)
-- to make way.

local Sokoban = {}

local DIRS = { { "up", 0, -1 }, { "down", 0, 1 }, { "left", -1, 0 }, { "right", 1, 0 } }

function Sokoban.solve(spec, limit)
  limit = limit or 200000
  local floor = spec.floor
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
        local nx, ny = c[1] + d[2], c[2] + d[3]
        local nk = k(nx, ny)
        if not seen[nk] and not occ[nk] and not pit[nk] and floor(nx, ny) then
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
  local function done(bs)
    for _, b in ipairs(bs) do if b.want and b.x then return false end end
    return true
  end

  local start = {}
  for i, b in ipairs(spec.boulders) do start[i] = { x = b.x, y = b.y, want = b.want } end
  local _, m0 = reach(start, spec.player.x, spec.player.y)
  local q = { { bs = start, px = spec.player.x, py = spec.player.y, path = {} } }
  local seenStates = { [key(start, m0)] = true }
  local head = 1
  while head <= #q and head <= limit do
    local s = q[head]
    head = head + 1
    if done(s.bs) then return s.path end
    local area = reach(s.bs, s.px, s.py)
    local occ = {}
    for _, b in ipairs(s.bs) do if b.x then occ[k(b.x, b.y)] = true end end
    for i, b in ipairs(s.bs) do
      if b.x then
        for _, d in ipairs(DIRS) do
          local sx, sy = b.x - d[2], b.y - d[3]       -- stand here
          local tx, ty = b.x + d[2], b.y + d[3]       -- boulder goes here
          if area[k(sx, sy)] then
            local into = pit[k(tx, ty)]
            if into or (floor(tx, ty) and not occ[k(tx, ty)]) then
              local nbs = {}
              for j, o in ipairs(s.bs) do nbs[j] = { x = o.x, y = o.y, want = o.want } end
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
  return nil
end

return Sokoban
