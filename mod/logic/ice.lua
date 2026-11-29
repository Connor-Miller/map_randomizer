-- Ice for drivers: where one press goes on a sliding floor, and a press
-- sequence between two cells. Built on logic/regions.lua's cell moves, so it
-- is the same model the seed logic uses (ADR 0011):
--   a step onto ice slides until the first non-ice floor, a wall, an object,
--   or a warp tile (which fires); a stopper (catalog.iceStoppers, Ice Path
--   B2F's fallen boulders) stops it only while it is there.
--
--   Ice.maps(world)                       -> sorted ids of maps with ice
--   Ice.moves(world, mapId, x, y, has?)   -> { { dir, x, y, warp?, req } }
--     every press from (x, y): where it ends (warp = the warp index it fires)
--     and what it needs (a requirement, logic/req.lua). With `has`, only the
--     moves whose requirement holds.
--   Ice.route(world, mapId, from, to, has) -> { "up", "left", ... } or nil
--     the fewest presses from `from` ({ x, y }) to `to` ({ x, y } or
--     { warp = i }), using only moves whose requirement holds under `has`
--     (a set of names, e.g. { ICE_PATH_BOULDER_1 = true }; a name the player
--     does not hold makes its "-NAME" moves the ones that apply)

local req = ...
if type(req) ~= "function" then req = require end
local Req = req("logic.req")

local Ice = {}

function Ice.maps(world)
  local out = {}
  for id, info in pairs(world.info) do if info.hasIce then out[#out + 1] = id end end
  table.sort(out)
  return out
end

function Ice.moves(world, mapId, x, y, has)
  local info = world.info[mapId]
  if not info then return {} end
  local out = {}
  for _, m in ipairs(info.movesFrom(x, y)) do
    local r = world.tagReq(m.tag)
    if not has or Req.eval(r, has) then
      out[#out + 1] = { dir = m.dir, x = m.x, y = m.y, warp = m.warp, req = r }
    end
  end
  return out
end

function Ice.route(world, mapId, from, to, has)
  local info = world.info[mapId]
  if not info then return nil end
  has = has or {}
  local function k(x, y) return y * info.width + x end
  local prev, queue, head = { [k(from.x, from.y)] = false }, { { x = from.x, y = from.y } }, 1
  while head <= #queue do
    local c = queue[head]
    head = head + 1
    for _, m in ipairs(Ice.moves(world, mapId, c.x, c.y, has)) do
      local done = (to.warp and m.warp == to.warp) or (not to.warp and not m.warp and m.x == to.x and m.y == to.y)
      if done then
        local path, at = { m.dir }, c
        while prev[k(at.x, at.y)] do
          local p = prev[k(at.x, at.y)]
          table.insert(path, 1, p.dir)
          at = p.from
        end
        return path
      end
      if not m.warp and prev[k(m.x, m.y)] == nil then
        prev[k(m.x, m.y)] = { from = c, dir = m.dir }
        queue[#queue + 1] = { x = m.x, y = m.y }
      end
    end
  end
  return nil
end

return Ice
