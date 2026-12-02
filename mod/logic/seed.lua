-- The one way to get a seed: only beatable layouts come out of here.
--
--   local Seed = require("logic.seed")
--   local world = Seed.world(maps, tilesets, { pokemon = ..., encounters = ... })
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
local Strand = req("logic.strand")

local Seed = {}

Seed.MAX_ATTEMPTS = 2000

-- opts.pokemon / opts.encounters: species and encounter tables (cache shapes);
-- opts.scope: "full" (default) or "johto" (ADR 0007); opts.catalog overrides
-- the catalog (tests); opts.hmFree: the hm_free option (ADR 0014). A layout
-- is a function of (derived seed, scope, hmFree).
function Seed.world(maps, tilesets, opts)
  opts = opts or {}
  return World.build(maps, tilesets, opts.catalog or Catalog,
    { pokemon = opts.pokemon, encounters = opts.encounters }, opts.scope, { hmFree = opts.hmFree == true })
end

Seed.SCOPES = { "full", "johto" }

-- Bumped whenever the catalog or the logic can change the layout a seed
-- gives. Stored beside a save's layout (ADR 0007): a save keeps its stored
-- layout across versions; the version only records which build made it.
Seed.LOGIC_VERSION = "2026-12-01.14"

-- layout for exactly this derived seed (no retry), plus its sweep result
-- The sweep must pass and then the anti-strand check (logic/strand.lua):
-- `beatable` is true only when both hold.
function Seed.try(world, derived, opts)
  local layout, why = Shuffle.run(world, derived)
  if not layout then return nil, { beatable = false, reason = "shuffle: " .. why } end
  local result = Logic.run(world, layout)
  if result.beatable and not (opts and opts.noStrandCheck) then
    local strand = Strand.check(world, result, { stopAtFirst = true, noSafeCenters = true })
    result.strand = strand
    result.strandings = strand.strandings
    if not strand.ok then
      result.beatable = false
      result.reason = "strands: " .. Strand.describe(world, strand.failures[1])
    end
  end
  return layout, result
end

function Seed.beatable(world, input, opts)
  opts = opts or {}
  local cap = opts.maxAttempts or Seed.MAX_ATTEMPTS
  input = math.floor(math.abs(tonumber(input) or 0)) % 4294967296
  local last
  for attempt = 0, cap - 1 do
    local derived = Prng.derive(input, attempt)
    local layout, result = Seed.try(world, derived, opts)
    if layout and result.beatable then
      -- the full check for the proof (the search stopped at the first failure)
      if result.strand and not opts.noStrandCheck then
        result.strand = Strand.check(world, result)
        result.strandings = result.strand.strandings
      end
      result.attempts = attempt + 1
      result.inputSeed = input
      result.seed = derived
      return derived, layout, result
    end
    last = result and result.reason
  end
  error(("no beatable, strand-free layout for seed %d in %d attempts (last failure: %s)")
    :format(input, cap, tostring(last)), 0)
end

-- Plain-data summary used by the mod's exports and the CLIs.
function Seed.summary(world, result)
  local n = 0
  for _ in pairs(result.firstSphere or {}) do n = n + 1 end
  return { spheres = #(result.spheres or {}), keyAreas = n, strandings = result.strandings, scope = world.scope,
    hmFree = world.hmFree }
end

return Seed
