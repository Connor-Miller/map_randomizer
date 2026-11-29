-- Optional integration test for level scaling: load mod/ through gen1recomp's
-- headless Loader with the real Crystal tables, then call the real
-- encounter.roll, encounter.fishing and trainer.party dispatch the battle
-- code uses (src/world/gen2/World.lua, src/battle/gen2/Battle.lua), with a
-- real Gen 2 Mon built the way Trainers.lua builds one.
--
--   cd ~/source/repos/gen1recomp && luajit ~/source/repos/map_randomizer/tests/engine_scaling_test.lua
--
-- No world is loaded, so mod.world:getFlag answers nothing: 0 badges.

local REPO = ((debug.getinfo(1, "S").source:sub(2):match("^(.*)/") or ".")) .. "/.."
local Cache = dofile(REPO .. "/tools/lib/cache.lua")
local f = io.open("src/mods/Loader.lua", "r")
if not f then print("[skip] engine_scaling_test: run from the gen1recomp checkout"); os.exit(0) end
f:close()

package.path = "./?.lua;./?/init.lua;" .. package.path
love = love or require("tests.love_stub")
require("src.core.GameVersion").set("crystal")
local FsIo = require("tests.fs_io")
local Loader = require("src.mods.Loader")
local Runtime = require("src.mods.Runtime")
local Mon = require("src.battle.gen2.Mon")

local ok, maps = pcall(Cache.load, "maps")
if not ok then print("[skip] engine_scaling_test: " .. tostring(maps)); os.exit(0) end
local data = { gen2Maps = maps, gen2Tilesets = Cache.load("tilesets"), pokemon = Cache.load("pokemon"),
  gen2Encounters = Cache.load("encounters"), moves = Cache.load("moves"), items = Cache.load("items") }

local failures = 0
local function check(cond, msg)
  if cond then print("ok   " .. msg) else failures = failures + 1; print("FAIL " .. msg) end
end

local inner = FsIo.new(".")
if not inner.getInfo("mods/map_randomizer/manifest.json") then
  print("[skip] engine_scaling_test: mods/map_randomizer is not linked into the engine checkout"); os.exit(0)
end
local fs = setmetatable({}, { __index = inner })
function fs.getDirectoryItems(path)
  if path == "mods" then return { "map_randomizer" } end
  return inner.getDirectoryItems(path)
end
function fs.write() return true end

local loader = Loader.new({ generation = 2, fs = fs })
-- the callback layer reads species and moves from the live game's data
loader.game = { data = data }
local okLoad, err = pcall(loader.load, loader, data)
check(okLoad and loader.mods.map_randomizer and loader.mods.map_randomizer.state == "loaded",
  "map_randomizer loads (" .. tostring(err) .. ")")
local exports = loader.exports.map_randomizer
check(exports.scaling and exports.scaling.curve and exports.scaling.curve[0] == 4, "exports.scaling.curve published")
check(exports.levelFor and exports.levelFor[0] and exports.levelFor[0].center == 4, "exports.levelFor published")

-- trainer.party: Psychic Nathan (Ruins of Alph), GIRAFARIG Lv 26
local function nathan()
  local mon = Mon.new(data, "GIRAFARIG", 26, { dvs = { attack = 9, defense = 8, speed = 8, special = 8 } })
  return { mon }
end
local party = nathan()
local beforeMoves = {}
for _, m in ipairs(party[1].moves or {}) do beforeMoves[#beforeMoves + 1] = tostring(type(m) == "table" and (m.id or m.move or m[1]) or m) end
local out = Runtime.call("trainer.party", function(_, _, p) return p end, "PSYCHIC_T", "NATHAN", party)
local mon = out[1]
for _, m in ipairs(out) do Mon.refreshStats(m, data) end
local moveNames = {}
for _, m in ipairs(mon.moves or {}) do moveNames[#moveNames + 1] = tostring(type(m) == "table" and (m.id or m.move or m[1]) or m) end
print("  Nathan before: GIRAFARIG 26 " .. table.concat(beforeMoves, ","))
print(("  Nathan after:  %s %d %s hp %s/%s"):format(tostring(mon.species), mon.level, table.concat(moveNames, ","),
  tostring(mon.hp), tostring(mon.maxHp)))
check(mon.level == 5, "Lv 26 Girafarig at 0 badges comes out at the curve's trainer ace (5), got " .. tostring(mon.level))
local psybeam = false
for _, n in ipairs(moveNames) do if n == "PSYBEAM" or n == "AGILITY" or n == "BATON_PASS" or n == "CRUNCH" then psybeam = true end end
check(not psybeam and #moveNames > 0, "no move above Lv 5 survives (" .. table.concat(moveNames, ",") .. ")")
check(mon.hp == mon.maxHp, "full HP at the new level")

-- a gym leader at 0 badges plays like the first gym (ace 9)
local clair = {
  Mon.new(data, "DRAGONAIR", 37, {}), Mon.new(data, "KINGDRA", 40, {}),
}
local outC = Runtime.call("trainer.party", function(_, _, p) return p end, "CLAIR", "CLAIR1", clair)
for _, m in ipairs(outC) do Mon.refreshStats(m, data) end
print(("  Clair at 0 badges: %s %d, %s %d"):format(tostring(outC[1].species), outC[1].level, tostring(outC[2].species), outC[2].level))
check(outC[2].level == 9 and outC[1].level == 6, "Clair's team keeps its spread with the ace at 9")
check(outC[1].species == "DRATINI" and outC[2].species == "HORSEA", "and devolves to fit (Dratini, Horsea)")

-- encounter.roll: a Lv 26 wild roll at 0 badges lands in 4 +/- 2
local lows, highs = 99, 0
for _ = 1, 50 do
  local enc = Runtime.call("encounter.roll", function() return { species = "GIRAFARIG", level = 26 } end, {},
    { mapId = "ROUTE_36", terrain = "grass", kind = "wild", data = data })
  if enc.level < lows then lows = enc.level end
  if enc.level > highs then highs = enc.level end
end
check(lows >= 2 and highs <= 6, ("wild Lv 26 rolls land in 2..6 at 0 badges (saw %d..%d)"):format(lows, highs))
local fish = Runtime.call("encounter.fishing", function() return { species = "GYARADOS", level = 40 } end, "SUPER_ROD",
  "ROUTE_26", {}, { data = data })
check(fish and fish.level <= 6 and fish.species == "MAGIKARP", ("a Lv 40 Gyarados on the line comes out a low Magikarp (%s %s)")
  :format(tostring(fish and fish.species), tostring(fish and fish.level)))

-- static battles (ADR 0010): TinTower1F's `loadwildmon SUICUNE, 40 /
-- startbattle`, run through the real gen2 Vm, so the script.command hook
-- sees the decoded row the way it does in game
local Vm = require("src.script.gen2.Vm")
local function runStatic(species, level)
  local idx = data.pokemon[species].index
  local row = { op = "loadwildmon", species = idx, level = level, args = { idx, level } }
  local fought
  local vm = Vm.new({ static = { row, { op = "startbattle" }, { op = "end" } } }, {}, nil, {
    startBattle = function(_, wild, done) fought = wild; done("win") end,
    mapId = function() return "TIN_TOWER_1F" end,
  })
  vm:start("static")
  return fought, row
end
local fought, row = runStatic("SUICUNE", 40)
print(("  Tin Tower Suicune at 0 badges: species index %s, Lv %s"):format(tostring(fought and fought.species),
  tostring(fought and fought.level)))
check(fought and fought.species == data.pokemon.SUICUNE.index and fought.level == 9,
  "a Lv 40 static Suicune at 0 badges is fought at the next gym's ace (9)")
check(row.level == 40, "the cart's own script row is left at 40")
local sudo = runStatic("SUDOWOODO", 20)
check(sudo and sudo.level == 8, "a non-legendary static (Sudowoodo 20) is the curve + 4 (8), got " ..
  tostring(sudo and sudo.level))
local okWorld2, World2 = pcall(require, "src.world.gen2.World")
if okWorld2 and World2.startScriptedBattle then
  -- and the battle the World builds from that pair is a real Lv 9 Suicune
  local built
  local fake = setmetatable({ game = { data = data }, scriptVars = {} }, { __index = World2 })
  function fake:battleType() return nil end
  function fake:startBattle(opts) built = opts.wild; return true end
  fake:startScriptedBattle(nil, fought, function() end)
  check(built and built.species == "SUICUNE" and built.level == 9 and built.maxHp and built.maxHp < 40,
    ("World:startScriptedBattle builds a Lv 9 Suicune (hp %s)"):format(tostring(built and built.maxHp)))
end

-- scene fix: Route 43 Gate's shakedown steps the player down (PlayerStepsIn)
-- when they face down; from the bottom warps that leaves the map at (4,8)
local function gateStep(y)
  loader.game.world = { map = { id = "ROUTE_43_GATE" }, player = { cellX = 4, cellY = y, facing = "down" } }
  local moved = false
  local vm = Vm.new({ shake = { { op = "applymovement", object = 0, movement = "in" }, { op = "end" } },
    movements = { ["in"] = { 0x04 } } }, {}, nil, {
    applyMovement = function(_, _, done) moved = true; done() end,
    mapId = function() return "ROUTE_43_GATE" end,
  })
  vm:start("shake")
  loader.game.world = nil
  return moved
end
check(gateStep(7) == false, "Route 43 Gate: no step-in from the bottom warps (it would leave the map)")
check(gateStep(0) == true, "Route 43 Gate: the step-in still runs from the top warps")

-- off: vanilla levels
loader.modOptions.map_randomizer = { scaling = "off" }
local offFought = runStatic("SUICUNE", 40)
check(offFought and offFought.level == 40, "scaling off leaves the static Suicune at 40")
local vanilla = Runtime.call("trainer.party", function(_, _, p) return p end, "PSYCHIC_T", "NATHAN", nathan())
check(vanilla[1].level == 26, "scaling off leaves Nathan at 26")
local wildOff = Runtime.call("encounter.roll", function() return { species = "GIRAFARIG", level = 26 } end, {}, { data = data })
check(wildOff.level == 26, "scaling off leaves wild levels alone")

-- whiteouts (ADR 0009): the last SAFE Pokemon Center entered wins over the
-- engine's stored outdoor map and over blackoutmod. Johto seed 12345, the
-- segment 3 stranding: the player dropped off the Ruins ledge (12,30) before
-- talking to Kurt, healed at Olivine's Center inside the cut-off area, and a
-- whiteout landed there with Kurt out of reach. Olivine's Center is not a
-- safe respawn on this seed, so healing there must not move the landing.
loader.modOptions.map_randomizer = { scaling = "off", seed = 12345, scope = "johto" }
do
  local w1 = maps.ROUTE_30.warps[1]
  Runtime.call("warp.destination", function(m, x, y) return m, x, y end, w1.destMap, 0, 0,
    { warp = w1, maps = maps, data = data })
end
local safeSet = {}
for _, id in ipairs(exports.safeCenters or {}) do safeSet[id] = true end
check(exports.seed == 12345 and exports.scope == "johto", "johto seed 12345 is built (" .. tostring(exports.seed) .. ")")
check(safeSet.AZALEA_POKECENTER_1F and not safeSet.OLIVINE_POKECENTER_1F,
  "exports.safeCenters: Azalea's Center is a safe respawn, Olivine's (cut off) is not (" ..
  table.concat(exports.safeCenters or {}, ",") .. ")")
-- no safe Center yet: the drop, a heal at Olivine, a whiteout -> home
Runtime.emit("map.entered", { mapId = "RUINS_OF_ALPH_OUTSIDE" })
Runtime.emit("map.entered", { mapId = "OLIVINE_POKECENTER_1F" })
check(exports.unsafeCenter == "OLIVINE_POKECENTER_1F", "healing at Olivine's Center is reported as not moving the respawn")
local cut = { blackoutMap = "OLIVINE_CITY" }
Runtime.emit("world.blacked_out", { save = cut })
check(cut.blackoutMap == nil and exports.lastWhiteout == "home",
  "drop, heal in the cut-off area, whiteout: the player goes home, not to Olivine (" .. tostring(cut.blackoutMap) .. ")")
-- a safe Center, then the unsafe one: the safe one is kept
Runtime.emit("map.entered", { mapId = "AZALEA_POKECENTER_1F" })
Runtime.emit("map.entered", { mapId = "ROUTE_33" })
Runtime.emit("map.entered", { mapId = "OLIVINE_POKECENTER_1F" })
local save = { blackoutMap = "ROUTE_36" }
Runtime.emit("world.blacked_out", { save = save })
check(save.blackoutMap == "AZALEA_POKECENTER_1F", "a whiteout lands in the last safe Center, Azalea's (" ..
  tostring(save.blackoutMap) .. ")")
-- the engine's own healPoint then lands inside it, on its first warp (the exit mat)
local okWorld, World = pcall(require, "src.world.gen2.World")
if okWorld and World.healPoint then
  local fake = { maps = maps, game = { save = save },
    landmarks = Cache.load("landmarks") }
  local target = World.healPoint(fake)
  local w1 = maps.AZALEA_POKECENTER_1F.warps[1]
  check(target and target.map == "AZALEA_POKECENTER_1F" and target.x == w1.x and target.y == w1.y,
    ("World.healPoint lands inside the Center at its exit mat (%s %s,%s)"):format(tostring(target and target.map),
      tostring(target and target.x), tostring(target and target.y)))
  local fresh = { blackoutMap = "CHERRYGROVE_CITY" }
  loader.modSave.map_randomizer.lastCenter = nil
  Runtime.emit("world.blacked_out", { save = fresh })
  local home = World.healPoint({ maps = maps, game = { save = fresh }, landmarks = Cache.load("landmarks") })
  check(fresh.blackoutMap == nil and home and home.map == "PLAYERS_HOUSE_2F",
    "no Center yet: blackoutmod is cleared and the whiteout goes home (" .. tostring(home and home.map) .. ")")
else
  print("[skip] World.healPoint not loadable headless: " .. tostring(World))
end

if Loader.endSession then pcall(Loader.endSession) end
print(failures == 0 and "engine_scaling_test: all passed" or ("engine_scaling_test: " .. failures .. " failed"))
os.exit(failures == 0 and 0 or 1)
