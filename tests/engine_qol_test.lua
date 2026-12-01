-- Player QoL (ADR 0015) through gen1recomp's headless Loader with the real
-- Crystal tables: the RETURN WING (registration, delivery, the item.use
-- claim and its refusals), the door log on the real warp.destination
-- dispatch, the level-cap EXP line on battle.exp_award, and the dead-end
-- export after a render.hud frame.
--
--   cd ~/source/repos/gen1recomp && luajit ~/source/repos/map_randomizer/tests/engine_qol_test.lua

local REPO = ((debug.getinfo(1, "S").source:sub(2):match("^(.*)/") or ".")) .. "/.."
local Cache = dofile(REPO .. "/tools/lib/cache.lua")
local f = io.open("src/mods/Loader.lua", "r")
if not f then print("[skip] engine_qol_test: run from the gen1recomp checkout"); os.exit(0) end
f:close()

package.path = "./?.lua;./?/init.lua;" .. package.path
love = love or require("tests.love_stub")
require("src.core.GameVersion").set("crystal")
local FsIo = require("tests.fs_io")
local Loader = require("src.mods.Loader")
local Runtime = require("src.mods.Runtime")
local Mon = require("src.battle.gen2.Mon")

local ok, maps = pcall(Cache.load, "maps")
if not ok then print("[skip] engine_qol_test: " .. tostring(maps)); os.exit(0) end
local data = { gen2Maps = maps, gen2Tilesets = Cache.load("tilesets"), pokemon = Cache.load("pokemon"),
  gen2Encounters = Cache.load("encounters"), moves = Cache.load("moves"), items = Cache.load("items") }

local failures = 0
local function check(cond, msg)
  if cond then print("ok   " .. msg) else failures = failures + 1; print("FAIL " .. msg) end
end

local inner = FsIo.new(".")
if not inner.getInfo("mods/map_randomizer/manifest.json") then
  print("[skip] engine_qol_test: mods/map_randomizer is not linked into the engine checkout"); os.exit(0)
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
-- read by mod.world:getFlag (flag names) once the mod is up
data.gen2Constants = Cache.load("constants")

-- ---- the RETURN WING: a key item, one per save -----------------------------
check(exports.returnItem == "RETURN_WING" and exports.returnItemState == "key item",
  "RETURN WING registered (" .. tostring(exports.returnItemState) .. ")")
local def = data.items.RETURN_WING
check(def and def.pocket == "KEY_ITEM" and def.canToss == false and def.name == "RETURN WING",
  "it sits in Key Items and cannot be tossed")
local sv = { inventory = {}, party = { Mon.new(data, "CYNDAQUIL", 9, {}) } }
Runtime.emit("save.created", { save = sv })
Runtime.emit("save.loaded", { save = sv })
check(sv.inventory.RETURN_WING == 1, "a new save gets one, and a load does not add a second")

-- the save's layout (its seed was stored at save.created), built through the real warp hook
loader.modOptions.map_randomizer = { seed = 12345, scope = "johto" }
local function warpThrough(warp)
  return Runtime.call("warp.destination", function(m, x, y) return m, x, y end, warp.destMap, 0, 0,
    { warp = warp, maps = maps, data = data })
end
-- the first pairable door on Route 30
local doorId, doorWarp
for i, w in ipairs(maps.ROUTE_30.warps) do
  if not doorId then
    warpThrough(w)
    if exports.layout and exports.layout["ROUTE_30#" .. i] then doorId, doorWarp = "ROUTE_30#" .. i, w end
  end
end
check(tostring(exports.status):find("^ready") and doorId, "the save's seed is ready; a Route 30 door is shuffled ("
  .. tostring(doorId) .. ")")

-- ---- the door log ----------------------------------------------------------
local partner = exports.layout[doorId]
local pm, pi = partner:match("^(.-)#(%d+)$")
local found0 = exports.doorLog.found
check(found0 >= 1, "going through a shuffled door logs it (" .. found0 .. ")")
warpThrough(doorWarp)
warpThrough(maps[pm].warps[tonumber(pi)])
check(exports.doorLog.found == found0, "the same door again, and back through its partner: nothing new")
local stored = loader.modSave.map_randomizer.doorLog
check(type(stored) == "table" and stored[1] and exports.doorLog.doors[1].to == exports.layout[stored[1]],
  "stored per save as door ids; the export names the pairing")
check(exports.doorLog.total > 50, "the export counts the layout's pairs (" .. tostring(exports.doorLog.total) .. ")")

-- ---- using the RETURN WING ---------------------------------------------------
local pack = { showMessage = function(self, t) self.msg = t end, exitToField = function(self) self.exited = true end }
local fakeWorld = { map = { id = "ROUTE_30" }, player = { cellX = 5, cellY = 30 }, maps = maps,
  landmarks = Cache.load("landmarks"),
  events = { get = function() return false end } }
local game = { data = data, save = sv, world = fakeWorld, stack = { top = function() return pack end } }
loader.game = game
local function use()
  pack.msg, pack.exited, fakeWorld.queuedFieldMove = nil, nil, nil
  return Runtime.call("item.use", function() return "vanilla" end, game, nil, "RETURN_WING", nil, pack)
end
loader.modSave.map_randomizer.lastCenter = nil
use()
check(pack.msg and pack.msg:find("no safe") and not fakeWorld.queuedFieldMove and not pack.exited,
  "no safe Center yet: refused, with the reason (" .. tostring(pack.msg) .. ")")
local SAFE = exports.safeCenters and exports.safeCenters[1]
loader.modSave.map_randomizer.lastCenter = SAFE
sv.blackoutMap = "VIOLET_CITY"
use()
local q = fakeWorld.queuedFieldMove
check(q and q.action == "teleport" and pack.exited and sv.blackoutMap == SAFE,
  ("used: the engine's Teleport is queued toward %s, the pack closes (%s)"):format(tostring(SAFE), tostring(pack.msg)))
fakeWorld.queuedFieldMove = nil
fakeWorld.map.id = SAFE
Runtime.emit("map.entered", { mapId = SAFE })
check(sv.blackoutMap == "VIOLET_CITY", "on arrival the engine's own whiteout map is put back")
local okW, World = pcall(require, "src.world.gen2.World")
if okW and World.healPoint then
  local t = World.healPoint({ maps = maps, game = { save = { blackoutMap = SAFE } }, landmarks = Cache.load("landmarks") })
  local w1 = maps[SAFE].warps[1]
  check(t and t.map == SAFE and t.x == w1.x and t.y == w1.y, "the Teleport lands inside the Center, on its exit mat")
end
use()
check(pack.msg and pack.msg:find("already") and not fakeWorld.queuedFieldMove, "at that Center already: refused")
fakeWorld.map.id = "WILLS_ROOM"
use()
check(pack.msg and pack.msg:find("LEAGUE"), "in the Elite Four's rooms: refused (" .. tostring(pack.msg) .. ")")
fakeWorld.map.id = "ROUTE_30"
fakeWorld.textbox = {}
use()
check(pack.msg and pack.msg:find("scene"), "while a script's text is up: refused")
fakeWorld.textbox = nil
local function fits(text)
  for line in (tostring(text):gsub("#", "POKé") .. "\n"):gsub("\f", "\n"):gmatch("(.-)\n") do
    if #line:gsub("\195\169", "e") > 18 then return false, line end
  end
  return true
end
for _, mapId in ipairs({ "BATTLE_TOWER_HALLWAY", "FAST_SHIP_1F", SAFE }) do
  fakeWorld.map.id = mapId
  use()
  check(pack.msg and fits(pack.msg), "the refusal fits the box: " .. tostring(pack.msg))
end
loader.modSave.map_randomizer.lastCenter = nil
fakeWorld.map.id = "ROUTE_30"
use()
check(pack.msg and fits(pack.msg), "the no-Center refusal fits the box")
loader.modSave.map_randomizer.lastCenter = SAFE
local other = Runtime.call("item.use", function() return "vanilla" end, game, nil, "POTION", nil, pack)
check(other == "vanilla", "other items pass through")

-- ---- the level cap's EXP line (battle.exp_award) ------------------------------
loader.modOptions.map_randomizer = { seed = 12345, scope = "johto", level_cap = "on" }
local capped, below = Mon.new(data, "CYNDAQUIL", 9, {}), Mon.new(data, "PIDGEY", 5, {})
capped.nickname = "CYNDAQUIL"
local battle = { party = { capped, below }, events = {} }
function battle:emit(ev) self.events[#self.events + 1] = ev end
local paid = {}
local ctx = { battle = battle, recipients = { 1, 2 }, holders = {}, halved = false, participants = 2,
  applyShare = function(mon, split, ...) paid[#paid + 1] = { mon = mon, split = split, n = select("#", ...), announce = (...) } end }
local vanillaRan = false
Runtime.call("battle.exp_award", function() vanillaRan = true end, ctx)
local line = battle.events[1] and battle.events[1].text
check(not vanillaRan and #paid == 2 and paid[1].announce == false and paid[1].n == 1 and paid[2].announce == true,
  "cap on, a mon at it: each recipient paid by the mod, the capped one silently")
check(line == "CYNDAQUIL is at\nthe level cap (9)", "and it says so: " .. tostring(line))
loader.modOptions.map_randomizer = { seed = 12345, scope = "johto", level_cap = "off" }
vanillaRan, paid = false, {}
Runtime.call("battle.exp_award", function() vanillaRan = true end, ctx)
check(vanillaRan and #paid == 0, "cap off: the vanilla award runs")

-- ---- the dead-end export after a frame ------------------------------------------
fakeWorld.map.id = "NEW_BARK_TOWN"
fakeWorld.player = { cellX = 13, cellY = 6 }
fakeWorld.npcs, fakeWorld.camera = {}, { x = 0, y = 0 }
function fakeWorld.zoomScale() return 1 end
game.stack = { top = function() return nil end }
Runtime.emit("map.entered", { mapId = "NEW_BARK_TOWN" })
pcall(Runtime.call, "render.hud", function() end, game, { width = 160, height = 144, gameX = 0, gameY = 0, scale = 1 })
local de = exports.deadEnd
check(de and de.map == "NEW_BARK_TOWN" and de.stuck == false and de.respawn ~= nil,
  ("New Bark: exports.deadEnd = { stuck = %s, respawn = %s }"):format(tostring(de and de.stuck), tostring(de and de.respawn)))

-- ---- TILT: the markers' mirror of the engine's projection ----------------------
do
  local okT, EngineTilt = pcall(require, "src.render.Tilt")
  local Mirror = dofile(REPO .. "/mod/ui/tilt.lua")
  if okT and EngineTilt.groundPoint and EngineTilt.viewGrowth then
    local worst = 0
    for level = 1, 3 do
      EngineTilt.setLevel(level)
      EngineTilt.update(1)
      check(math.abs(EngineTilt.angle - Mirror.angle(level)) < 1e-9, "TILT level " .. level .. ": same angle")
      local a = EngineTilt.angle
      for _, win in ipairs({ { 1024, 768, 1 }, { 1280, 800, 2 } }) do
        local w, h, d = win[1], win[2], win[3]
        local pw, ph = w * d, h * d
        local g = EngineTilt.viewGrowth()
        local gw, gh = math.ceil(pw * g), math.ceil(ph * g)
        for _, foot in ipairs({ { 100, 50 }, { 512, 384 }, { 900, 700 }, { 0, 0 } }) do
          local fx, fy = foot[1], foot[2]
          local sx, sy = EngineTilt.groundPoint(fx * d, fy * d, gw, gh)
          local ex, ey = (sx + (pw - gw) / 2 - fx * d) / d, (sy + (ph - gh) / 2 - fy * d) / d
          local mx, my = Mirror.shift(a, fx, fy, w, h, d)
          worst = math.max(worst, math.abs(ex - mx), math.abs(ey - my))
        end
      end
    end
    EngineTilt.reset()
    check(worst < 1e-6, ("the marker shift matches World:drawTilted's billboard (worst %.2g px)"):format(worst))
  else
    print("[skip] src.render.Tilt not loadable headless")
  end
end

if Loader.endSession then pcall(Loader.endSession) end
-- ---- PERMAREPEL (permarepel.lua, ADR 0018) ----------------------------------
check(exports.permarepelItem == "PERMAREPEL" and exports.permarepelState == "key item",
  "PERMAREPEL registered (" .. tostring(exports.permarepelState) .. ")")
local pdef = data.items.PERMAREPEL
check(pdef and pdef.pocket == "KEY_ITEM" and pdef.canToss == false, "PERMAREPEL sits in Key Items and cannot be tossed")
do
  local rsv = { inventory = {}, party = { Mon.new(data, "CYNDAQUIL", 12, {}) } }
  loader.modSave.map_randomizer = {}
  Runtime.emit("save.created", { save = rsv })
  Runtime.emit("save.loaded", { save = rsv })
  check(rsv.inventory.PERMAREPEL == 1 and exports.permarepel == false and (rsv.repelSteps or 0) == 0,
    "every save gets one, switched off")
  local rpack = { showMessage = function(self, t) self.msg = t end }
  local rgame = { data = data, save = rsv, stack = { top = function() return rpack end } }
  loader.game = rgame
  local claimed = Runtime.call("item.use", function() return "vanilla" end, rgame, nil, "PERMAREPEL", nil, rpack)
  check(claimed ~= "vanilla" and exports.permarepel == true and rsv.repelSteps == 250
    and tostring(rpack.msg):find("ON"), "used from the PACK: on, a full REPEL (" .. tostring(rpack.msg) .. ")")
  check(loader.modSave.map_randomizer.permarepel == true, "the switch is kept with the save")
  -- the engine counts the step after world.stepped; the counter never runs out
  local StepEvents = require("src.world.gen2.StepEvents")
  local wore = false
  for _ = 1, 600 do
    Runtime.emit("world.stepped", { mapId = "ROUTE_30", x = 1, y = 1 })
    if StepEvents.repelStep(rsv) then wore = true end
  end
  check(not wore and rsv.repelSteps >= 249, "600 steps later it has not worn off (" .. tostring(rsv.repelSteps) .. ")")
  -- the engine's own REPEL rule: below the lead's level stays away
  local okW, World = pcall(require, "src.world.gen2.World")
  if okW and World.repelSuppresses then
    local fw = setmetatable({ game = rgame }, { __index = World })
    check(fw:repelSuppresses(11) and not fw:repelSuppresses(12), "a Lv 11 wild stays away from a Lv 12 lead; a Lv 12 one does not")
  end
  -- SELECT reaches the same claim with no PACK on top
  rgame.stack = { top = function() return nil end }
  local said
  rgame.say = function(_, t) said = t end
  Runtime.call("item.use", function() return "vanilla" end, rgame, nil, "PERMAREPEL", nil, nil)
  check(exports.permarepel == false and rsv.repelSteps == 0 and tostring(said):find("OFF"),
    "used again (SELECT): off, the counter cleared (" .. tostring(said) .. ")")
  Runtime.emit("world.stepped", { mapId = "ROUTE_30", x = 1, y = 1 })
  check(rsv.repelSteps == 0, "off: steps no longer refill it")
  local other = Runtime.call("item.use", function() return "vanilla" end, rgame, nil, "POTION", nil, nil)
  check(other == "vanilla", "other items pass through")
  loader.modSave.map_randomizer = {}
end

-- ---- a PACK menu row with no label (packlabel.lua) ---------------------------
-- Gen1WildUI's Modern Bag appends PIN to every item's menu; the engine's
-- submenuLabel raises for an id outside the cart's packSubmenu table.
local PackMenu = require("src.ui.gen2.PackMenu")
local menuScreen = { game = { data = { gen2EventTables = { packSubmenu = { "USE", "GIVE", "TOSS", "SEL", "QUIT" } } } } }
check(PackMenu.submenuLabel(menuScreen, "use") == "USE", "PACK menu: the cart's row keeps its label")
local okPin, pinLabel = pcall(PackMenu.submenuLabel, menuScreen, "PIN")
check(okPin and pinLabel == "PIN", "PACK menu: another mod's PIN row shows as PIN instead of crashing ("
  .. tostring(pinLabel) .. ")")

-- ---- a box name without the game's text (boxname.lua) -----------------------
-- Gen1WildUI's POKEMON BOX calls Boxes.name(save, index) with no data; the
-- engine's defaultName raises for the missing SetDefaultBoxNames.Box text.
local Boxes = require("src.core.gen2.Boxes")
local boxData = { text = { ["SetDefaultBoxNames.Box"] = "BOX" } }
check(Boxes.name({}, 3, boxData) == "BOX3", "box name: the cart's text still names box 3")
check(Boxes.name({ boxNames = { "MINE" } }, 1) == "MINE", "box name: a renamed box keeps its name")
local okBox, boxName = pcall(Boxes.name, {}, 2)
check(okBox and boxName == "BOX2", "box name: no game text reads BOX2 instead of crashing ("
  .. tostring(boxName) .. ")")

print(failures == 0 and "engine_qol_test: all passed" or ("engine_qol_test: %d failure(s)"):format(failures))
os.exit(failures == 0 and 0 or 1)
