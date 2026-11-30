-- Dev-only: generate a beatable seed and print its spoiler.
--
--   luajit tools/seed.lua [seed] [--scope full|johto] [--doors] [--vanilla]
--
-- seed      input seed (default: from the clock). The printed derived seed
--           reproduces the same layout as an input.
-- --scope   full (default: goal Red) or johto (goal Champion Lance; Kanto and
--           post-league areas stay vanilla and out of the pool; ADR 0007)
-- --doors   also list every door pairing (door -> door, both ends)
-- --vanilla check the unshuffled layout instead (the calibration run)
-- --needs-learner  hm_free off: a field move needs a party mon that learns it
--           (default: hm_free on, the HM and its badge are enough; ADR 0014)

local Cache = dofile((debug.getinfo(1, "S").source:sub(2):match("^(.*)/") or ".") .. "/lib/cache.lua")
Cache.setup()
local Seed = require("logic.seed")
local World = require("logic.world")
local Logic = require("logic.logic")
local Doors = require("logic.doors")
local Strand = require("logic.strand")
local Completion = require("logic.completion")

local needsLearner
local input, showDoors, vanilla, scope = nil, nil, nil, "full"
local i = 1
while i <= #arg do
  local a = arg[i]
  if a == "--doors" then showDoors = true
  elseif a == "--vanilla" then vanilla = true
  elseif a == "--scope" then i = i + 1; scope = arg[i]
  elseif a == "--needs-learner" then needsLearner = true
  elseif tonumber(a) then input = tonumber(a)
  else io.stderr:write("unknown argument " .. a .. "\n"); os.exit(2) end
  i = i + 1
end
if scope ~= "full" and scope ~= "johto" then io.stderr:write("--scope must be full or johto\n"); os.exit(2) end
input = input or (os.time() % 4294967296)

local t0 = os.clock()
local wd = Cache.worldData()
wd.scope = scope
wd.hmFree = not needsLearner
local world = Seed.world(Cache.load("maps"), Cache.load("tilesets"), wd)
for _, p in ipairs(world.problems) do print("catalog problem: " .. p) end
local derived, layout, result
if vanilla then
  layout = World.vanillaLayout(world)
  result = Logic.run(world, layout)
  result.strand = Strand.check(world, result)
  result.strandings = result.strand.strandings
  if not result.strand.ok then result.beatable = false; result.reason = "strands" end
else
  local ok, a, b, c = pcall(Seed.beatable, world, input)
  if not ok then io.stderr:write(tostring(a) .. "\n"); os.exit(1) end
  derived, layout, result = a, b, c
end
local elapsed = os.clock() - t0

local counts = Doors.counts(world.doors)
print(("map_randomizer %s"):format(vanilla and "vanilla layout (calibration)" or "seed"))
if not vanilla then
  print(("  input seed   %d"):format(input))
  print(("  derived seed %d  (attempt %d)"):format(derived, result.attempts))
end
print(("  scope        %s (goal %s)"):format(scope, world.goal))
print(("  field moves  %s"):format(world.hmFree and "badge only (hm_free)" or "needs a learner"))
print(("  beatable     %s%s"):format(tostring(result.beatable), result.reason and ("  -- " .. result.reason) or ""))
print(("  doors        %d: %d pairable (%d pairs), %d fixed"):format(counts.total, counts.pairable, counts.pairable / 2, counts.fixed))
local reasons = {}
for k, v in pairs(counts.reasons) do reasons[#reasons + 1] = k .. " " .. v end
table.sort(reasons)
print("  fixed by     " .. table.concat(reasons, ", "))
local nKey = 0
for _ in pairs(result.firstSphere) do nKey = nKey + 1 end
local required, sources, gotSources = 0, 0, 0
for _, k in ipairs(world.keyAreas) do
  if k.optional then
    sources = sources + 1
    if result.sourceSphere[k.id] then gotSources = gotSources + 1 end
  else
    required = required + 1
  end
end
print(("  spheres      %d   key areas %d/%d   optional sources used %d/%d   (%.2fs)"):format(#result.spheres, nKey,
  required, gotSources, sources, elapsed))
print(("  strandings   %d   (%d regions checked, %d one-way edges in use, %d forced moves checked)"):format(
  result.strandings or 0, result.strand.checkedRegions, #Strand.oneWayEdges(world, result), #result.strand.forced))
for _, f in ipairs(result.strand.failures) do print("  STRANDS " .. Strand.describe(world, f)) end
print()
print("Spheres")
for i, s in ipairs(result.spheres) do
  print(("  %2d  %s"):format(i - 1, table.concat(s.keyAreas, ", ")))
end
print()
print("Completion (first sphere each is possible)")
for _, c in ipairs(Completion.spheres(result, scope)) do
  io.write(("  %-15s %s\n"):format(c.label, c.sphere and ("sphere " .. c.sphere) or "-"))
end
print()
print("Key areas")
for _, k in ipairs(world.keyAreas) do
  if k.optional then goto continue end
  local s = result.firstSphere[k.id]
  print(("  %-20s sphere %-3s %-34s grants %s"):format(k.id, s and tostring(s) or "-",
    k.map .. (k.x and ("(" .. k.x .. "," .. k.y .. ")") or ""), table.concat(k.grants, " ")))
  ::continue::
end
for _, m in ipairs(result.missing) do print("  MISSING " .. m.id .. ": " .. m.why) end
if showDoors then
  print()
  print("Doors (door -> door; each pair is two-way)")
  local seen = {}
  for _, d in ipairs(world.doors.list) do
    local b = layout[d.id]
    if b and not seen[d.id] then
      seen[d.id], seen[b] = true, true
      print(("  %-44s <-> %s"):format(d.id, b))
    end
  end
end
