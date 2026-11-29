-- Collision byte semantics for Crystal, as the seed logic needs them.
--
-- Transcribed from gen1recomp src/core/CollPermissions.lua and
-- src/world/gen2/Permissions.lua (which cite pokecrystal home/map_objects.asm,
-- home/map.asm and engine/overworld/player_movement.asm). Copied rather than
-- required: the mod must not reach into engine modules. Crystal has the
-- side-wall-arms fix on (GameVersion fixes.sideWallArms), so every neighbour
-- arm blocks its own direction.

local Collision = {}

local LAND, WATER, WALL = 0x00, 0x01, 0x0f
Collision.LAND, Collision.WATER, Collision.WALL = LAND, WATER, WALL

-- data/collision/collision_permissions.asm
local TABLE = {
   0,  0,  0,  0,  0,  0,  0, 15,  0,  0,  0,  0,  0,  0,  0, 15,
   0,  0, 15,  0,  0, 15,  0,  0,  0,  0, 15,  0,  0, 15,  0,  0,
   1,  1,  1,  0,  1,  1,  1, 15,  1,  1,  1,  0,  1,  1,  1, 15,
   1,  1,  1,  1,  1,  1,  1,  1,  1,  1,  1,  1,  1,  1,  1,  1,
   0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,
   0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,
   0,  0, 15,  0,  0,  0,  0,  0,  0,  0, 15,  0,  0,  0,  0,  0,
   0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,
  15, 15, 15, 15, 15,  0,  0,  0, 15, 15, 15, 15, 15,  0,  0,  0,
  15, 15, 15, 15, 15, 15, 15, 15, 15, 15, 15, 15, 15, 15, 15, 15,
   0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,
   0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,
   1,  1,  1,  1,  1,  1,  1,  1,  1,  1,  1,  1,  1,  1,  1,  1,
   0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,
   0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,
   0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0,  0, 15,
}

local function perm(c)
  if c == nil or c < 0 then return WALL end
  return TABLE[(c % 256) + 1] or WALL
end
Collision.perm = perm

function Collision.isLand(c) return perm(c) == LAND end
function Collision.isWater(c) return perm(c) == WATER end

local function hi(c) return math.floor((c % 256) / 16) end

function Collision.isLedge(c) return c ~= nil and c >= 0 and hi(c) == 0xa end
function Collision.isIce(c) return c == 0x23 or c == 0x2b end
function Collision.isWhirlpool(c) return c == 0x24 or c == 0x2c end
function Collision.isCutTree(c) return c == 0x12 or c == 0x1a end
-- CheckCounterTile
function Collision.isCounter(c) return c == 0x90 or c == 0x98 end
-- CheckWaterfallTile: COLL_WATERFALL and COLL_CURRENT_DOWN (top of a fall).
function Collision.isWaterfall(c) return c == 0x33 or c == 0x3b end

-- HI_NYBBLE_CURRENT: forced movement, low two bits index right/left/up/down.
local CURRENT_DIR = { [0] = "right", "left", "up", "down" }
function Collision.currentDirection(c)
  if c == nil or c < 0 or hi(c) ~= 0x3 then return nil end
  return CURRENT_DIR[c % 4]
end

-- CheckWarpCollision: COLL_PIT / COLL_PIT_68 and every $7x.
function Collision.isWarp(c)
  if c == nil or c < 0 then return false end
  if c == 0x60 or c == 0x68 then return true end
  return hi(c) == 0x7
end
function Collision.isPit(c) return c == 0x60 or c == 0x68 end

-- CheckDirectionalWarp: carpets warp on a press toward them, so the tile
-- itself is floor.
local CARPET = { [0x70] = "down", [0x76] = "left", [0x78] = "up", [0x7e] = "right" }
function Collision.carpetDirection(c) return CARPET[c] end

-- DoPlayerMovement .warps: arriving on these forces a step down off the tile.
local DOOR_FORCED = { [0x71] = true, [0x79] = true, [0x7a] = true, [0x7b] = true }
function Collision.forcesStepDown(c) return DOOR_FORCED[c] == true end

-- .ledge_table
local LEDGE = {
  [0] = { right = true }, { left = true }, { up = true }, { down = true },
  { down = true, right = true }, { down = true, left = true },
  { up = true, right = true }, { up = true, left = true },
}
function Collision.ledgeFacings(c)
  if not Collision.isLedge(c) then return nil end
  return LEDGE[c % 8]
end

-- Side walls / buoys ($bx, $cx): the standing tile blocks its own direction,
-- and each neighbour arm blocks the direction toward it (Crystal fix).
local SIDE = LEDGE -- same eight rows, read as "may not leave this way"
local function isSide(c)
  if c == nil or c < 0 then return false end
  local h = hi(c)
  return h == 0xb or h == 0xc
end
local ARM = {
  down  = { [0x2] = true, [0x6] = true, [0x7] = true },
  up    = { [0x3] = true, [0x4] = true, [0x5] = true },
  right = { [0x1] = true, [0x5] = true, [0x7] = true },
  left  = { [0x0] = true, [0x4] = true, [0x6] = true },
}
local DELTA = { up = { 0, -1 }, down = { 0, 1 }, left = { -1, 0 }, right = { 1, 0 } }
Collision.DELTA = DELTA
Collision.DIRS = { "up", "down", "left", "right" }

-- The neighbour arm alone: does a side-wall tile `c` refuse a step toward it
-- in direction `dir`? Used across a map connection, where the far tile
-- belongs to the other map.
function Collision.armBlocks(c, dir)
  return isSide(c) and ARM[dir][c % 8] == true
end

-- GetMovementPermissions: may a step `dir` leave (x, y)?
function Collision.stepPermitted(collAt, x, y, dir)
  local here = collAt(x, y)
  if isSide(here) and SIDE[here % 8][dir] then return false end
  for nd, d in pairs(DELTA) do
    local c = collAt(x + d[1], y + d[2])
    if isSide(c) and ARM[nd][c % 8] and nd == dir then return false end
  end
  return true
end

return Collision
