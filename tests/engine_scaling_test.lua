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
  gen2Encounters = Cache.load("encounters"), moves = Cache.load("moves"), items = Cache.load("items"),
  gen2Trainers = Cache.load("trainers") }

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
check(outC[1].species == "DRAGONAIR" and outC[2].species == "KINGDRA", "and never devolves (Dragonair, Kingdra)")

-- the rival at 0 badges fields his Cherrygrove team (ADR 0008 amendment):
-- full 4242 put Mt. Moon's rival (Sneasel, Golbat, Magneton, Gengar,
-- Alakazam, Meganium) at the only exit of the start, and a scaled Gastly is
-- immune to everything Totodile and Cyndaquil know at the cap
local function roster(class, id)
  for _, t in pairs(data.gen2Trainers.classes[class].trainers) do
    if t.id == id then
      local out = {}
      for i, m in ipairs(t.party) do out[i] = Mon.new(data, m.species, m.level, {}) end
      return out
    end
  end
end
for _, starter in ipairs({ "CHIKORITA", "CYNDAQUIL", "TOTODILE" }) do
  local moon = roster("RIVAL2", "RIVAL2_1_" .. starter)
  local outR = Runtime.call("trainer.party", function(_, _, p) return p end, "RIVAL2", "RIVAL2_1_" .. starter, moon)
  local names = {}
  for i, m in ipairs(outR) do Mon.refreshStats(m, data); names[i] = m.species .. " " .. m.level end
  check(#outR == 1 and outR[1].species == starter and outR[1].level == 6 and outR[1].hp == outR[1].maxHp,
    ("Mt. Moon rival (%s) at 0 badges: the counter-starter alone at Lv 6 (%s)"):format(starter, table.concat(names, ", ")))
end
local cherry = roster("RIVAL1", "RIVAL1_1_TOTODILE")
local outCh = Runtime.call("trainer.party", function(_, _, p) return p end, "RIVAL1", "RIVAL1_1_TOTODILE", cherry)
check(#outCh == 1 and outCh[1].species == "TOTODILE" and outCh[1].level == 6, "the Cherrygrove rival is unchanged at 0 badges")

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
check(fish and fish.level <= 6 and fish.species == "GYARADOS", ("a Lv 40 Gyarados on the line comes out a low Gyarados, never devolved (%s %s)")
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

-- level cap and candies (ADR 0012), at 0 badges: next required opponent is
-- the first gym, ace Lv 9
local ItemEffects = require("src.core.gen2.ItemEffects")
check(exports.superCandy == "key item", "SUPER CANDY registered as a key item (" .. tostring(exports.superCandy) .. ")")
local candyDef = data.items and data.items.SUPER_RARE_CANDY
check(candyDef and candyDef.pocket == "KEY_ITEM" and candyDef.canToss == false,
  "SUPER CANDY sits in the Key Items pocket and cannot be tossed")
loader.modOptions.map_randomizer = { level_cap = "on" }
local function expGain(mon, amount)
  return Runtime.call("exp.gain", function() return amount end, { defeatedDef = data.pokemon.PIDGEY, level = 5,
    isTrainer = false, participants = 1, traded = false, mon = mon, halved = false, luckyEgg = false })
end
local capped = Mon.new(data, "CYNDAQUIL", 9, {})
check(expGain(capped, 500) == 0, "at the cap (Lv 9): 0 EXP")
check(exports.levelCap == 9 and exports.levelCapOn == true, "exports.levelCap is 9 at 0 badges, levelCapOn true")
local below = Mon.new(data, "CYNDAQUIL", 7, {})
local room = Mon.experienceForLevel(Mon.growthFor(data, data.pokemon.CYNDAQUIL.growthRate), 9) - below.experience
local got = expGain(below, 100000)
check(got == room, ("below the cap: EXP stops at Lv 9 (%s of %d)"):format(tostring(got), room))
local over = Mon.new(data, "CYNDAQUIL", 15, {})
check(expGain(over, 500) == 0 and over.level == 15, "above the cap: keeps Lv 15, gains nothing")
-- RARE CANDY: refused at the cap, a normal level below it
local fakeGame = { save = { party = {} }, tails = {} }
function fakeGame:afterRareCandy(mon, result, onDone)
  self.tails[#self.tails + 1] = { mon = mon, learned = result.learned, level = mon.level }
  if onDone then onDone() end
end
local r1 = ItemEffects.useOnMon("RARE_CANDY", capped, data, { game = fakeGame })
check(r1.used == false and capped.level == 9, "RARE CANDY at the cap: refused, candy kept (" .. tostring(r1.text) .. ")")
local r2 = ItemEffects.useOnMon("RARE_CANDY", below, data, { game = fakeGame })
Runtime.emit("screen.popped", { state = { screenId = "Gen2PartyMenu" } })
check(r2.used == true and below.level == 8 and #fakeGame.tails == 1, "RARE CANDY below the cap: Lv 7 -> 8, then the engine's learn/evolve tail")
-- SUPER CANDY: the party goes to the cap, one level at a time
local a, b = Mon.new(data, "CYNDAQUIL", 5, {}), Mon.new(data, "PIDGEY", 3, {})
fakeGame.save.party, fakeGame.tails = { a, b, over }, {}
local r3 = ItemEffects.useWithoutTarget("SUPER_RARE_CANDY", data, { game = fakeGame })
Runtime.emit("screen.popped", { state = { screenId = "TextBox" } })
check(r3.used and r3.keep and a.level == 9 and b.level == 9 and over.level == 15,
  ("SUPER CANDY: Lv 5 and Lv 3 rise to the cap 9, Lv 15 untouched, item kept (%s %s %s)"):format(a.level, b.level, over.level))
check(#fakeGame.tails == (9 - 5) + (9 - 3), "one engine level-up tail per level (" .. #fakeGame.tails .. ")")
local learnedTackle = false
for _, t in ipairs(fakeGame.tails) do for _, m in ipairs(t.learned or {}) do if m == "SMOKESCREEN" then learnedTackle = t.level end end end
check(learnedTackle == 6, "Cyndaquil is offered Smokescreen at Lv 6 on the way (" .. tostring(learnedTackle) .. ")")
check(a.experience == Mon.experienceForLevel(Mon.growthFor(data, data.pokemon.CYNDAQUIL.growthRate), 9)
  and a.maxHp == Mon.stats(data.pokemon.CYNDAQUIL.baseStats, a.dvs, 9, a.statExp).hp,
  "the levels match the engine's own experience curve and stat formula")
-- an evolution on the way puts a new record in the slot (EvolutionAnim
-- writes party[index]); the next levels must follow it, and no other slot
-- may change (a fake evolution at Lv 6 here)
local first, pidgey = Mon.new(data, "CYNDAQUIL", 15, {}), Mon.new(data, "PIDGEY", 4, {})
local evoGame = { save = { party = { first, pidgey } } }
function evoGame:afterRareCandy(mon, _, onDone)
  if mon.species == "PIDGEY" and mon.level >= 6 then
    for i, m in ipairs(self.save.party) do
      if m == mon then
        local evolved = {}
        for k, v in pairs(mon) do evolved[k] = v end
        evolved.species = "PIDGEOTTO"
        self.save.party[i] = evolved
      end
    end
  end
  if onDone then onDone() end
end
ItemEffects.useWithoutTarget("SUPER_RARE_CANDY", data, { game = evoGame })
Runtime.emit("screen.popped", { state = { screenId = "TextBox" } })
local p1, p2 = evoGame.save.party[1], evoGame.save.party[2]
check(p1 == first and p1.species == "CYNDAQUIL" and p1.level == 15 and p2.species == "PIDGEOTTO" and p2.level == 9,
  ("an evolution mid-way: the evolved record keeps rising, slot 1 untouched (%s %s, %s %s)"):format(p1.species, p1.level,
    p2.species, p2.level))
local r4 = ItemEffects.useWithoutTarget("SUPER_RARE_CANDY", data, { game = fakeGame })
check(r4.used and r4.keep and tostring(r4.text):find("already"), "SUPER CANDY again: the team is already there (" .. tostring(r4.text) .. ")")
-- cap off: the SUPER CANDY does nothing and says why (ADR 0012)
loader.modOptions.map_randomizer = { level_cap = "off" }
local low = Mon.new(data, "CYNDAQUIL", 4, {})
fakeGame.save.party, fakeGame.tails = { low }, {}
local rOff = ItemEffects.useWithoutTarget("SUPER_RARE_CANDY", data, { game = fakeGame })
Runtime.emit("screen.popped", { state = { screenId = "TextBox" } })
check(rOff.used and rOff.keep and tostring(rOff.text):find("LEVEL CAP") and low.level == 4 and #fakeGame.tails == 0,
  "cap off: SUPER CANDY raises nothing and asks for LEVEL CAP (" .. tostring(rOff.text) .. ")")
loader.modOptions.map_randomizer = { level_cap = "on" }
-- Day Care (ADR 0012): a mon that grew past the cap there comes back at the
-- cap, with the engine's experience and stats for that level and the moves
-- the Day Care gave it. Breeding.withdraw is the engine's own.
local Breeding = require("src.core.gen2.Breeding")
local stay = Mon.new(data, "CYNDAQUIL", 6, {})
local keep = Mon.new(data, "PIDGEY", 20, {})
local dcSave = { party = { stay, keep }, player = { money = 100000 } }
Breeding.deposit(data, dcSave, "man", 1)
Breeding.side(dcSave, "man").mon.experience = Mon.experienceForLevel(Mon.growthFor(data, data.pokemon.CYNDAQUIL.growthRate), 20)
local dcScreen = { screenId = "Gen2DayCareMenu", save = dcSave }
Runtime.emit("screen.pushed", { state = dcScreen })
local _, back = Breeding.withdraw(data, dcSave, "man")
local grownMoves = {}
for _, m in ipairs(back.moves or {}) do grownMoves[#grownMoves + 1] = m.id end
check(back.level == 20, "the Day Care grew Cyndaquil to Lv 20")
Runtime.emit("screen.popped", { state = dcScreen })
local backMoves = {}
for _, m in ipairs(back.moves or {}) do backMoves[#backMoves + 1] = m.id end
local want = Mon.new(data, "CYNDAQUIL", 9, { dvs = back.dvs })
check(back.level == 9 and back.experience == want.experience and back.maxHp == want.maxHp and back.hp == back.maxHp
  and back.stats.attack == want.stats.attack and back.stats.speed == want.stats.speed,
  ("withdrawn above the cap: Lv 9 with Lv 9 experience and stats (Lv %s, exp %s/%s, HP %s/%s)"):format(back.level,
    tostring(back.experience), tostring(want.experience), tostring(back.maxHp), tostring(want.maxHp)))
check(table.concat(backMoves, ",") == table.concat(grownMoves, ","), "and keeps the moves it came back with (" .. table.concat(backMoves, ",") .. ")")
check(keep.level == 20, "a party mon that was already there is left alone (Pidgey Lv 20)")
loader.modOptions.map_randomizer = { level_cap = "off" }
Breeding.deposit(data, dcSave, "lady", 1)
Runtime.emit("screen.pushed", { state = dcScreen })
local _, offBack = Breeding.withdraw(data, dcSave, "lady")
Runtime.emit("screen.popped", { state = dcScreen })
check(offBack and offBack.level == 20, "cap off: the Day Care's levels stand")
loader.modOptions.map_randomizer = { level_cap = "on" }
-- delivery: once into a scaling save
local candySave = { inventory = {} }
Runtime.emit("save.created", { save = candySave })
Runtime.emit("save.loaded", { save = candySave })
check(candySave.inventory.SUPER_RARE_CANDY == 1, "a new save gets one SUPER CANDY, and a load does not add a second")

-- difficulty (ADR 0017), through the real hook dispatch at 0 badges (cap 9)
loader.modOptions.map_randomizer = { difficulty = "hard" }
local moonH = Runtime.call("trainer.party", function(_, _, p) return p end, "RIVAL2", "RIVAL2_1_TOTODILE",
  roster("RIVAL2", "RIVAL2_1_TOTODILE"))
local hn, hOk = {}, #moonH == 4
for i, m in ipairs(moonH) do
  Mon.refreshStats(m, data)
  hn[i] = tostring(m.species) .. " " .. tostring(m.level)
  if not (m.level >= 7 and m.level <= 9 and m.hp == m.maxHp and m.maxHp > 0 and #(m.moves or {}) > 0) then hOk = false end
  local d = data.pokemon[m.species]
  for _, t in ipairs(d and d.types or {}) do if t == "GHOST" then hOk = false end end
end
check(hOk and moonH[1].species == "TOTODILE",
  "hard: the Mt. Moon rival at 0 badges fields 4, Lv 7-9, full HP, no Ghost (" .. table.concat(hn, ", ") .. ")")
local falkH = Runtime.call("trainer.party", function(_, _, p) return p end, "FALKNER", "FALKNER1", roster("FALKNER", "FALKNER1"))
check(#falkH == 4 and falkH[2].level == 9, "hard: Falkner at 0 badges fields 4 with his ace at 9 (" .. #falkH .. ")")
local hl, hh = 99, 0
for _ = 1, 40 do
  local enc = Runtime.call("encounter.roll", function() return { species = "GIRAFARIG", level = 26 } end, {},
    { mapId = "ROUTE_36", terrain = "grass", kind = "wild", data = data })
  hl, hh = math.min(hl, enc.level), math.max(hh, enc.level)
end
check(hl >= 7 and hh <= 9, ("hard: wild rolls at 0 badges land in 7..9 (saw %d..%d)"):format(hl, hh))
local suiH = runStatic("SUICUNE", 40)
check(suiH and suiH.level == 9, "hard: a static legendary at the cap (9)")
check(runStatic("SUDOWOODO", 20).level == 8, "hard: a static non-legendary one under the cap (8)")
loader.modOptions.map_randomizer = { difficulty = "medium" }
local natM = Runtime.call("trainer.party", function(_, _, p) return p end, "PSYCHIC_T", "NATHAN", nathan())
check(natM[1].level == 5, "medium at 0 badges plays as easy (no previous cap): Nathan Lv " .. natM[1].level)
loader.modOptions.map_randomizer = {}

-- off: vanilla levels
loader.modOptions.map_randomizer = { scaling = "off" }
local offSave = { inventory = {} }
Runtime.emit("save.created", { save = offSave })
check(offSave.inventory.SUPER_RARE_CANDY == nil, "scaling off: no SUPER CANDY is handed out")
local r5 = ItemEffects.useWithoutTarget("SUPER_RARE_CANDY", data, { game = fakeGame })
check(tostring(r5.text):find("SCALING"), "scaling off: SUPER CANDY says it does nothing (" .. tostring(r5.text) .. ")")
local offMon = Mon.new(data, "CYNDAQUIL", 30, {})
check(expGain(offMon, 500) == 500, "scaling off: no level cap on EXP")
local r6 = ItemEffects.useOnMon("RARE_CANDY", offMon, data, { game = fakeGame })
check(r6.used and offMon.level == 31, "scaling off: RARE CANDY works as vanilla")
-- the save.created events above wrote into this loader's one mod save; the
-- whiteout checks below start from a clean one
loader.modSave.map_randomizer = {}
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
check(exports.inputSeed == 12345 and exports.scope == "johto", "johto seed 12345 is built (derived " .. tostring(exports.seed) .. ")")
-- the safe set depends on the layout (it changes with LOGIC_VERSION); the
-- checks below take any safe Center and Olivine's, cut off on this seed
local SAFE = (exports.safeCenters or {})[1]
-- an unsafe Center on this layout, if there is one (Olivine's was, on the
-- segment 3 layout)
local UNSAFE
for _, id in ipairs({ "OLIVINE_POKECENTER_1F", "AZALEA_POKECENTER_1F", "CIANWOOD_POKECENTER_1F", "ECRUTEAK_POKECENTER_1F",
    "MAHOGANY_POKECENTER_1F", "BLACKTHORN_POKECENTER_1F", "GOLDENROD_POKECENTER_1F", "VIOLET_POKECENTER_1F",
    "CHERRYGROVE_POKECENTER_1F", "ROUTE_32_POKECENTER_1F", "INDIGO_PLATEAU_POKECENTER_1F" }) do
  if not safeSet[id] and not UNSAFE then UNSAFE = id end
end
check(SAFE ~= nil and UNSAFE ~= nil,
  "exports.safeCenters: some Centers are safe respawns, " .. tostring(UNSAFE) .. " is not (" ..
  table.concat(exports.safeCenters or {}, ",") .. ")")
-- no safe Center yet: the drop, a heal at Olivine, a whiteout -> home
Runtime.emit("map.entered", { mapId = "RUINS_OF_ALPH_OUTSIDE" })
Runtime.emit("map.entered", { mapId = UNSAFE })
check(exports.unsafeCenter == UNSAFE, "healing at an unsafe Center is reported as not moving the respawn")
local cut = { blackoutMap = "OLIVINE_CITY" }
Runtime.emit("world.blacked_out", { save = cut })
check(cut.blackoutMap == nil and exports.lastWhiteout == "home",
  "drop, heal in the cut-off area, whiteout: the player goes home, not to the unsafe Center (" .. tostring(cut.blackoutMap) .. ")")
-- a safe Center, then the unsafe one: the safe one is kept
Runtime.emit("map.entered", { mapId = SAFE })
Runtime.emit("map.entered", { mapId = "ROUTE_33" })
Runtime.emit("map.entered", { mapId = UNSAFE })
local save = { blackoutMap = "ROUTE_36" }
Runtime.emit("world.blacked_out", { save = save })
check(save.blackoutMap == SAFE, "a whiteout lands in the last safe Center, " .. tostring(SAFE) .. " (" ..
  tostring(save.blackoutMap) .. ")")
-- the engine's own healPoint then lands inside it, on its first warp (the exit mat)
local okWorld, World = pcall(require, "src.world.gen2.World")
if okWorld and World.healPoint then
  local fake = { maps = maps, game = { save = save },
    landmarks = Cache.load("landmarks") }
  local target = World.healPoint(fake)
  local w1 = maps[SAFE].warps[1]
  check(target and target.map == SAFE and target.x == w1.x and target.y == w1.y,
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

-- badges in any order: level scaling counts every gym leader's EVENT_BEAT_*
-- flag, whichever gym it is. Pryce first (the vanilla 7th) is one badge:
-- the next gym fought is the 2nd (ace 16), and the cap follows.
do
  local Events = require("src.world.gen2.Events")
  local FlagIds = require("src.core.gen2.FlagIds")
  data.gen2Constants = data.gen2Constants or Cache.load("constants")
  local ids = FlagIds.events(data.gen2Constants)
  local function holding(flags)
    local ev = Events.new()
    for _, name in ipairs(flags) do ev:set(ids[name], true) end
    loader.game.world = { map = { id = "MAHOGANY_TOWN" }, player = { cellX = 5, cellY = 5 }, events = ev, mapScenes = {} }
    loader.game.save = loader.game.save or { modData = {} }
    Runtime.emit("map.entered", { mapId = "MAHOGANY_TOWN" })
  end
  local function falkner()
    local p = { Mon.new(data, "PIDGEY", 7, {}), Mon.new(data, "PIDGEOTTO", 9, {}) }
    local o = Runtime.call("trainer.party", function(_, _, q) return q end, "FALKNER", "FALKNER1", p)
    return o[#o].level
  end
  loader.modOptions.map_randomizer = { level_cap = "on" }
  holding({ "EVENT_BEAT_PRYCE" })
  check(exports.levelCap == 16 and falkner() == 16,
    ("Pryce's badge alone counts as one: cap 16, Falkner's ace 16 (%s, %s)"):format(tostring(exports.levelCap), falkner()))
  holding({ "EVENT_BEAT_PRYCE", "EVENT_BEAT_BLAINE" })
  check(exports.levelCap == 20 and falkner() == 20,
    ("Pryce + Blaine (a Kanto gym) count as two: cap 20 (%s, %s)"):format(tostring(exports.levelCap), falkner()))
  holding({ "EVENT_BEAT_CLAIR", "EVENT_BEAT_JANINE", "EVENT_BEAT_MORTY", "EVENT_BEAT_BLUE", "EVENT_BEAT_CHUCK" })
  check(exports.levelCap == 34, "any five gyms: the 6th gym's cap, 34 (" .. tostring(exports.levelCap) .. ")")
  loader.game.world = nil
  loader.modOptions.map_randomizer = {}
end

if Loader.endSession then pcall(Loader.endSession) end
print(failures == 0 and "engine_scaling_test: all passed" or ("engine_scaling_test: " .. failures .. " failed"))
os.exit(failures == 0 and 0 or 1)
