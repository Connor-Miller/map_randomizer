-- TILT, for things the mod draws over the world (ADR 0013 amendment).
--
-- The engine's TILT option (src/render/Tilt.lua) draws the ground as a
-- perspective quad and slides each standing sprite onto its foot's projection
-- (World:drawTilted's billboard); a marker rides with its sprite. A mod may
-- not require the engine's Tilt, so its viewGrowth and groundPoint are
-- mirrored here (FOCAL 1, VIEW_MARGIN 0.35, levels OFF/15/35/50 degrees).
-- tests/engine_qol_test.lua checks this against the engine's own module.
-- The 0.25 s ease between levels is not followed.

local Tilt = {}

Tilt.DEGREES = { 15, 35, 50 } -- levels 1..3; 0 is off
local FOCAL, MARGIN = 1.0, 0.35

-- the angle (radians) for a TILT level
function Tilt.angle(level)
  local deg = Tilt.DEGREES[math.floor(tonumber(level) or 0)]
  return deg and math.rad(deg) or 0
end

-- Tilt.viewGrowth: how much bigger the tilted capture is than the window
function Tilt.growth(a)
  if a <= 0 then return 1 end
  local topScale = 1 / (1 + 0.5 * math.sin(a) / FOCAL)
  local base = 1 / (math.cos(a) * topScale)
  return base + MARGIN * (base - 1)
end

-- The shift a flat foot point (fx, fy), in window units, takes under angle
-- `a` in a w x h window at DPI ratio d (World:draw works in pixels, pw =
-- w * d, and draws the grown capture centred), and whether the point is on
-- the ground quad at all (Tilt.onGround; `margin` in pixels, the engine
-- passes 32 * its pixel scale).
function Tilt.shift(a, fx, fy, w, h, d, margin)
  d, margin = d or 1, margin or 32
  if a <= 0 then return 0, 0, true end
  local pw, ph = w * d, h * d
  local g = Tilt.growth(a)
  local gw, gh = math.ceil(pw * g), math.ceil(ph * g)
  local px, py = fx * d, fy * d
  local u, v = px - gw * 0.5, py - gh * 0.5
  local dist = FOCAL * gh
  local k = dist / (dist - v * math.sin(a))
  local sx, sy = gw * 0.5 + u * k, gh * 0.5 + v * math.cos(a) * k
  local onGround = px >= -margin and px <= gw + margin and py >= -margin and py <= gh + margin
  return (sx + (pw - gw) / 2 - px) / d, (sy + (ph - gh) / 2 - py) / d, onGround
end

return Tilt
