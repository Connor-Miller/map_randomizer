-- The one way to get a seed: only beatable layouts come out of here.
--
--   local Seed = require("logic.seed")
--   local world = Seed.world(maps, tilesets)           -- once per data set
--   local derived, layout, proof = Seed.beatable(world, inputSeed)
--
-- It tries derived seeds Prng.derive(input, 0), (input, 1), ... and returns
-- the first whose shuffled layout passes the sphere sweep. Attempt 0 is the
-- input itself, so beatable(world, derived) returns the same derived seed.
-- `maps` and `tilesets` are cache-shaped tables (the imported Crystal cache
-- offline, the engine's own data in the mod).

local req = ...
if type(req) ~= "function" then req = require end
local World = req("logic.world")
local Logic = req("logic.logic")
local Shuffle = req("logic.shuffle")
local Prng = req("logic.prng")
local Catalog = req("logic.catalog")

local Seed = {}

Seed.MAX_ATTEMPTS = 2000

function Seed.world(maps, tilesets, catalog)
  return World.build(maps, tilesets, catalog or Catalog)
end

-- layout for exactly this derived seed (no retry), plus its sweep result
function Seed.try(world, derived)
  local layout, why = Shuffle.run(world, derived)
  if not layout then return nil, { beatable = false, reason = "shuffle: " .. why } end
  return layout, Logic.run(world, layout)
end

function Seed.beatable(world, input, opts)
  opts = opts or {}
  local cap = opts.maxAttempts or Seed.MAX_ATTEMPTS
  input = math.floor(math.abs(tonumber(input) or 0)) % 4294967296
  local last
  for attempt = 0, cap - 1 do
    local derived = Prng.derive(input, attempt)
    local layout, result = Seed.try(world, derived)
    if layout and result.beatable then
      result.attempts = attempt + 1
      result.inputSeed = input
      result.seed = derived
      return derived, layout, result
    end
    last = result and result.reason
  end
  error(("no beatable layout for seed %d in %d attempts (last failure: %s)")
    :format(input, cap, tostring(last)), 0)
end

-- Plain-data summary used by the mod's exports and the CLIs.
function Seed.summary(world, result)
  local n = 0
  for _ in pairs(result.firstSphere or {}) do n = n + 1 end
  return { spheres = #(result.spheres or {}), keyAreas = n }
end

return Seed
