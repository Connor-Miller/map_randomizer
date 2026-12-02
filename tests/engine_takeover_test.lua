-- The Radio Tower takeover guard (mod/takeover.lua, ADR 0016) through
-- gen1recomp's headless Loader: real mod.world flag reads and writes over the
-- engine's own gen2 Events store, on a stand-in overworld that keeps engine
-- flags, map scenes and the special phone call the way World does.
--
--   cd ~/source/repos/gen1recomp && luajit ~/source/repos/map_randomizer/tests/engine_takeover_test.lua

local REPO = ((debug.getinfo(1, "S").source:sub(2):match("^(.*)/") or ".")) .. "/.."
local Cache = dofile(REPO .. "/tools/lib/cache.lua")
local f = io.open("src/mods/Loader.lua", "r")
if not f then print("[skip] engine_takeover_test: run from the gen1recomp checkout"); os.exit(0) end
f:close()

package.path = "./?.lua;./?/init.lua;" .. package.path
love = love or require("tests.love_stub")
require("src.core.GameVersion").set("crystal")
local FsIo = require("tests.fs_io")
local Loader = require("src.mods.Loader")
local Runtime = require("src.mods.Runtime")
local Events = require("src.world.gen2.Events")
local FlagIds = require("src.core.gen2.FlagIds")

local ok, maps = pcall(Cache.load, "maps")
if not ok then print("[skip] engine_takeover_test: " .. tostring(maps)); os.exit(0) end
local data = { gen2Maps = maps, gen2Tilesets = Cache.load("tilesets"), pokemon = Cache.load("pokemon"),
  gen2Encounters = Cache.load("encounters"), moves = Cache.load("moves"), items = Cache.load("items") }

local failures = 0
local function check(cond, msg)
  if cond then print("ok   " .. msg) else failures = failures + 1; print("FAIL " .. msg) end
end

local inner = FsIo.new(".")
if not inner.getInfo("mods/map_randomizer/manifest.json") then
  print("[skip] engine_takeover_test: mods/map_randomizer is not linked into the engine checkout"); os.exit(0)
end
local fs = setmetatable({}, { __index = inner })
function fs.getDirectoryItems(path)
  if path == "mods" then return { "map_randomizer" } end
  return inner.getDirectoryItems(path)
end
function fs.write() return true end

local loader = Loader.new({ generation = 2, fs = fs })
loader.game = { data = data }
local okLoad, err = pcall(loader.load, loader, data)
check(okLoad and loader.mods.map_randomizer and loader.mods.map_randomizer.state == "loaded",
  "map_randomizer loads (" .. tostring(err) .. ")")
local exports = loader.exports.map_randomizer
data.gen2Constants = Cache.load("constants")
local ids = FlagIds.events(data.gen2Constants)

-- a stand-in overworld: the engine's Events, engine flags by name
local world
local function fresh(badges, flags)
  local ev = Events.new()
  -- InitializeEventsScript sets the takeover Rockets' flag (they hide)
  ev:set(ids.EVENT_RADIO_TOWER_ROCKET_TAKEOVER, true)
  for name, v in pairs(flags or {}) do ev:set(ids[name], v) end
  local engine = {}
  for _, b in ipairs(badges) do engine["ENGINE_" .. b .. "BADGE"] = true end
  world = {
    map = { id = "VERMILION_GYM" }, player = { cellX = 5, cellY = 5 }, events = ev, mapScenes = {},
    engineFlagId = function(_, name) return name end,
    engineFlag = function(_, name) return engine[name] == true end,
    setEngineFlag = function(_, name, v) engine[name] = v and true or nil end,
    setSpecialCall = function(self, id) self.call = id end,
    specialCall = function(self) return self.call or 0 end,
    rebuildPeople = function(self) self.rebuilt = (self.rebuilt or 0) + 1 end,
  }
  loader.game.world = world
  -- mod.world's flag reads need a save to stand on
  loader.game.save = loader.game.save or { modData = {} }
  exports.takeoverGuard.fired = 0
  return world
end
local function ev(name) return world.events:get(ids[name]) end
local function setUpLikeTheScript()
  return world:engineFlag("ENGINE_ROCKETS_IN_RADIO_TOWER") and ev("EVENT_GOLDENROD_CITY_CIVILIANS")
    and ev("EVENT_RADIO_TOWER_BLACKBELT_BLOCKS_STAIRS") and not ev("EVENT_RADIO_TOWER_ROCKET_TAKEOVER")
    and not ev("EVENT_USED_THE_CARD_KEY_IN_THE_RADIO_TOWER") and ev("EVENT_MAHOGANY_TOWN_POKEFAN_M_BLOCKS_EAST")
    and world.mapScenes.MAHOGANY_TOWN == 1 and world.call == 4
end

-- 1. the 7th badge is Kanto's (Koga's Soul Badge): no gym script checks, the
--    guard starts the takeover on the next event (here, leaving the gym)
fresh({ "ZEPHYR", "HIVE", "PLAIN", "BOULDER", "THUNDER", "RAINBOW" })
Runtime.emit("map.entered", { mapId = "VERMILION_GYM" })
check(exports.takeoverGuard.fired == 0 and ev("EVENT_RADIO_TOWER_ROCKET_TAKEOVER"), "six badges: nothing happens")
world:setEngineFlag("ENGINE_SOULBADGE", true)
Runtime.emit("map.entered", { mapId = "FUCHSIA_CITY" })
check(exports.takeoverGuard.fired == 1 and setUpLikeTheScript(),
  "a Kanto 7th badge: the guard makes RadioTowerRocketsScript's changes (Rockets out, Mahogany scene, the call)")
check(world.rebuilt == 1, "and refreshes the people on the map")
Runtime.emit("flag.changed", { name = 1, value = true })
Runtime.emit("map.entered", { mapId = "ROUTE_15" })
check(exports.takeoverGuard.fired == 1, "idempotent: later events find it set up")

-- 2. the 7th badge is a takeover gym's (Pryce): the cart's own script runs,
--    engine flag first; every flag.changed inside it finds it set up
fresh({ "ZEPHYR", "HIVE", "PLAIN", "FOG", "STORM", "MINERAL" })
world:setEngineFlag("ENGINE_GLACIERBADGE", true)
-- RadioTowerRocketsScript, in its own order (each setevent emits flag.changed)
world:setEngineFlag("ENGINE_ROCKETS_IN_RADIO_TOWER", true)
world.events:set(ids.EVENT_GOLDENROD_CITY_CIVILIANS, true)
world.events:set(ids.EVENT_RADIO_TOWER_BLACKBELT_BLOCKS_STAIRS, true)
world.events:set(ids.EVENT_RADIO_TOWER_ROCKET_TAKEOVER, false)
world.events:set(ids.EVENT_MAHOGANY_TOWN_POKEFAN_M_BLOCKS_EAST, true)
Runtime.emit("map.entered", { mapId = "MAHOGANY_TOWN" })
check(exports.takeoverGuard.fired == 0 and world.call == nil,
  "a vanilla Johto 7th (Pryce): the cart does it, the guard does nothing")

-- 3. a save already stuck (nine badges, no takeover) repairs on load
fresh({ "ZEPHYR", "HIVE", "PLAIN", "FOG", "BOULDER", "THUNDER", "RAINBOW", "VOLCANO", "SOUL" })
Runtime.emit("save.loaded", { save = {} })
check(exports.takeoverGuard.fired >= 1 and setUpLikeTheScript(), "a stuck save repairs itself on load")

-- 4. the tower already cleared: nothing to start
fresh({ "ZEPHYR", "HIVE", "PLAIN", "FOG", "STORM", "MINERAL", "GLACIER" }, { EVENT_CLEARED_RADIO_TOWER = true })
Runtime.emit("map.entered", { mapId = "GOLDENROD_CITY" })
check(exports.takeoverGuard.fired == 0 and ev("EVENT_RADIO_TOWER_ROCKET_TAKEOVER"),
  "after the tower is cleared the guard leaves the Rockets gone")

-- the Azalea well Rocket (ADR 0020): Kurt sends him off only before the
-- well is cleared; with the well cleared first the guard does it
local function rocketGone() return ev("EVENT_AZALEA_TOWN_SLOWPOKETAIL_ROCKET") == true end
fresh({}, { EVENT_RADIO_TOWER_ROCKET_TAKEOVER = true })
exports.orderGuards.well_rocket.fired = 0
Runtime.emit("map.entered", { mapId = "AZALEA_TOWN" })
check(exports.orderGuards.well_rocket.fired == 0 and not rocketGone(), "well not cleared: the Rocket stays")
fresh({}, { EVENT_CLEARED_SLOWPOKE_WELL = true })
exports.orderGuards.well_rocket.fired = 0
Runtime.emit("map.entered", { mapId = "AZALEA_TOWN" })
check(exports.orderGuards.well_rocket.fired == 1 and rocketGone() and world.rebuilt == 1,
  "well cleared without Kurt: the guard sends the Rocket off and refreshes the people")
Runtime.emit("flag.changed", { name = 1, value = true })
check(exports.orderGuards.well_rocket.fired == 1, "idempotent")
fresh({}, { EVENT_CLEARED_SLOWPOKE_WELL = true, EVENT_AZALEA_TOWN_SLOWPOKETAIL_ROCKET = true })
exports.orderGuards.well_rocket.fired = 0
Runtime.emit("save.loaded", { save = {} })
check(exports.orderGuards.well_rocket.fired == 0 and rocketGone(), "Kurt already sent him: nothing to do")
fresh({})
exports.orderGuards.well_rocket.fired = 0
world.events:set(ids.EVENT_CLEARED_SLOWPOKE_WELL, true)
Runtime.emit("flag.changed", { name = ids.EVENT_CLEARED_SLOWPOKE_WELL, value = true })
check(exports.orderGuards.well_rocket.fired == 1 and rocketGone(), "the moment the well is cleared (flag.changed) the Rocket goes")

-- PROF. ELM after the ZEPHYRBADGE (ADR 0022): his branch, transcribed from
-- ElmsLab.asm ElmCheckGotEggAgain, run through the engine's script VM
local Vm = require("src.script.gen2.Vm")
local function talkToElm(badge, flags, egg)
  fresh(badge and { "ZEPHYR" } or {}, flags)
  loader.game.save = { modData = {}, inventory = { MYSTERY_EGG = egg and 1 or nil } }
  local branch
  local scripts = {
    elm = {
      { op = "checkevent", event = ids.EVENT_GOT_TOGEPI_EGG_FROM_ELMS_AIDE }, { op = "iftrue", script = "waiting" },
      { op = "checkflag", flag = "ENGINE_ZEPHYRBADGE" }, { op = "iftrue", script = "aide" },
      { op = "checkevent", event = ids.EVENT_GAVE_MYSTERY_EGG_TO_ELM }, { op = "iftrue", script = "studying" },
      { op = "checkevent", event = ids.EVENT_GOT_MYSTERY_EGG_FROM_MR_POKEMON }, { op = "iftrue", script = "theft" },
      { op = "end" },
    },
    waiting = { { op = "end" } }, aide = { { op = "end" } }, studying = { { op = "end" } },
    theft = { { op = "setevent", event = ids.EVENT_GAVE_MYSTERY_EGG_TO_ELM }, { op = "end" } },
  }
  local vm = Vm.new(scripts, {}, world.events, {
    mapId = function() return "ELMS_LAB" end,
    getEngineFlag = function(f) return world:engineFlag(f) end,
  })
  vm:start("elm")
  for _ = 1, 50 do if not vm.busy then break end; vm:update(1 / 60) end
  return ev("EVENT_GAVE_MYSTERY_EGG_TO_ELM") == true
end
local GOT = { EVENT_GOT_MYSTERY_EGG_FROM_MR_POKEMON = true }
exports.elmEggFix.skipped = 0
check(talkToElm(false, GOT, true) and exports.elmEggFix.skipped == 0, "no badge: Elm takes the egg as on the cart")
check(talkToElm(true, GOT, true) and exports.elmEggFix.skipped == 1,
  "with the ZEPHYRBADGE: the badge check is skipped and Elm takes the egg")
check(not talkToElm(true, GOT, false), "with the badge but no egg in the bag: the cart's aide line (nothing taken)")
check(not talkToElm(true, {}, true), "before Mr. Pokemon's egg: the cart's aide line")
local given = talkToElm(true, { EVENT_GOT_MYSTERY_EGG_FROM_MR_POKEMON = true, EVENT_GAVE_MYSTERY_EGG_TO_ELM = true }, true)
check(given and exports.elmEggFix.skipped == 1, "egg already given: the badge check runs as on the cart")

-- order guards (ADR 0023)
local function guardRun(id, badges, flags, call)
  fresh(badges or {}, flags)
  if call then world.call = call end
  exports.orderGuards[id].fired = 0
  Runtime.emit("map.entered", { mapId = "ROUTE_36" })
  return exports.orderGuards[id].fired
end
-- card key: the tower cleared before the warehouse director was met
loader.game.save = { modData = {}, inventory = {} }
check(guardRun("card_key", {}, { EVENT_CLEARED_RADIO_TOWER = true }) == 1 and ev("EVENT_RECEIVED_CARD_KEY")
  and ev("EVENT_GOLDENROD_DEPT_STORE_B1F_LAYOUT_1") and not ev("EVENT_GOLDENROD_DEPT_STORE_B1F_LAYOUT_2")
  and ev("EVENT_USED_THE_CARD_KEY_IN_THE_RADIO_TOWER") and loader.game.save.inventory.CARD_KEY == 1,
  "card_key: tower cleared without the director: CARD KEY given, B1F layout 1, the 3F shutter open")
check(guardRun("card_key", {}, { EVENT_CLEARED_RADIO_TOWER = true, EVENT_RECEIVED_CARD_KEY = true }) == 0,
  "card_key: the director already gave it: nothing")
check(guardRun("card_key", {}, {}) == 0, "card_key: tower not cleared: nothing")
-- Floria: not met, still hidden (Goldenrod City never entered)
check(guardRun("floria", {}, { EVENT_FLORIA_AT_SUDOWOODO = true }) == 1 and not ev("EVENT_FLORIA_AT_SUDOWOODO"),
  "floria: Route 36 before Goldenrod: Floria stands at Sudowoodo")
check(guardRun("floria", {}, { EVENT_FLORIA_AT_SUDOWOODO = true, EVENT_MET_FLORIA = true }) == 0 and ev("EVENT_FLORIA_AT_SUDOWOODO"),
  "floria: already met (she went back to the shop): left hidden")
-- Elm's aide: Falkner beaten, the assistant call overwritten
local AIDE = { EVENT_BEAT_FALKNER = true, EVENT_ELMS_AIDE_IN_VIOLET_POKEMON_CENTER = true }
check(guardRun("elms_aide", { "ZEPHYR" }, AIDE, 3) == 0, "elms_aide: the assistant call still pending: wait for it")
check(guardRun("elms_aide", { "ZEPHYR" }, AIDE, 4) == 1 and not ev("EVENT_ELMS_AIDE_IN_VIOLET_POKEMON_CENTER")
  and ev("EVENT_ELMS_AIDE_IN_LAB"), "elms_aide: the call overwritten: the aide is in the Violet Pokemon Center")
check(guardRun("elms_aide", { "ZEPHYR" }, { EVENT_BEAT_FALKNER = true, EVENT_ELMS_AIDE_IN_VIOLET_POKEMON_CENTER = true,
  EVENT_GOT_TOGEPI_EGG_FROM_ELMS_AIDE = true }, 0) == 0, "elms_aide: the egg already given: nothing")
-- the takeover guard leaves a pending call alone
fresh({ "ZEPHYR", "HIVE", "PLAIN", "BOULDER", "THUNDER", "RAINBOW", "SOUL" })
world.call = 3
exports.takeoverGuard.fired = 0
Runtime.emit("map.entered", { mapId = "FUCHSIA_CITY" })
check(exports.takeoverGuard.fired == 1 and world.call == 3, "the takeover guard does not overwrite a pending call (Elm's aide)")

if Loader.endSession then pcall(Loader.endSession) end
print(failures == 0 and "engine_takeover_test: all passed" or ("engine_takeover_test: " .. failures .. " failed"))
os.exit(failures == 0 and 0 or 1)
