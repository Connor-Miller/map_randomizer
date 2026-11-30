-- Optional integration test: load mod/ through gen1recomp's own headless
-- Loader (sandbox, mod:read + load, options, the mods.loaded payload) with
-- the real Crystal tables, then call the real warp.destination dispatch.
--
--   cd ~/source/repos/gen1recomp && luajit ~/source/repos/map_randomizer/tests/engine_hook_test.lua
--
-- It must run from the engine checkout (it requires engine modules; the mod
-- itself never does). It is not an in-game run: World:takeWarp, setMap and
-- the return-warp bookkeeping are not exercised. Skips if the engine or the
-- cache is missing.

local function here()
  return (debug.getinfo(1, "S").source:sub(2):match("^(.*)/") or ".")
end
local REPO = here() .. "/.."
local Cache = dofile(REPO .. "/tools/lib/cache.lua")

local engineOk = io.open("src/mods/Loader.lua", "r")
if not engineOk then
  print("[skip] engine_hook_test: run from the gen1recomp checkout")
  os.exit(0)
end
engineOk:close()

package.path = "./?.lua;./?/init.lua;" .. package.path
love = love or require("tests.love_stub")
local GameVersion = require("src.core.GameVersion")
GameVersion.set("crystal")
local FsIo = require("tests.fs_io")
local Loader = require("src.mods.Loader")
local Runtime = require("src.mods.Runtime")

local ok, maps = pcall(Cache.load, "maps")
if not ok then print("[skip] engine_hook_test: " .. tostring(maps)); os.exit(0) end
local data = { gen2Maps = maps, gen2Tilesets = Cache.load("tilesets"), pokemon = Cache.load("pokemon"),
  gen2Encounters = Cache.load("encounters") }

local failures = 0
local function check(cond, msg)
  if cond then print("ok   " .. msg) else failures = failures + 1; print("FAIL " .. msg) end
end

-- the engine's own filesystem view, listing only this mod (the engine
-- checkout links mods/map_randomizer -> this repo's mod/)
local inner = FsIo.new(".")
if not inner.getInfo("mods/map_randomizer/manifest.json") then
  print("[skip] engine_hook_test: mods/map_randomizer is not linked into the engine checkout")
  os.exit(0)
end
local fs = setmetatable({}, { __index = inner })
function fs.getDirectoryItems(path)
  if path == "mods" then return { "map_randomizer" } end
  return inner.getDirectoryItems(path)
end
function fs.write() return true end

local SEED = 12345
local loader = Loader.new({ generation = 2, fs = fs })
local okLoad, err = pcall(loader.load, loader, data)
check(okLoad, "loader:load ran (" .. tostring(err) .. ")")
for _, e in ipairs(loader.errors or {}) do check(false, "loader error: " .. tostring(e)) end
local mod = loader.mods.map_randomizer
check(mod and mod.state == "loaded", "map_randomizer reached the loaded state (" .. tostring(mod and mod.state) .. ")")

local exports = loader.exports.map_randomizer
check(type(exports) == "table", "mod.exports published")
check(exports and exports.dataSource == "mods.loaded", "the world was built from the mods.loaded payload (" .. tostring(exports and exports.dataSource) .. ")")
-- load() reads options.lua itself, so the seed option is set afterwards; the
-- hook notices the change and rebuilds the layout on the next warp
loader.modOptions.map_randomizer = { seed = SEED }
local function warped(m, x, y) return m, x, y end
local first = maps.ROUTE_30.warps[1]
-- The engine's changeblock edits these very map tables, and a CONTINUE or a
-- checkpoint load in the same session builds a new World that cannot undo
-- the old one's edits. Open the Underground shutters the way a solved switch
-- puzzle leaves them before the mod builds its layout: the logic must still
-- read the cart's own blocks (with the shutters open, seed 12345 pairs about
-- 700 doors differently).
local catalogForTest = dofile(REPO .. "/mod/logic/catalog.lua")
local savedBlocks = {}
for _, p in ipairs(catalogForTest.patches) do
  if p.id:find("^ug_shutter") then
    local def = maps[p.map]
    local i = math.floor(p.y / 2) * def.width + math.floor(p.x / 2) + 1
    if savedBlocks[i] == nil then savedBlocks[i] = def.blocks[i] end
    def.blocks[i] = p.block
  end
end
Runtime.call("warp.destination", warped, first.destMap, 0, 0, { warp = first, maps = maps, data = data })
for i, b in pairs(savedBlocks) do maps.GOLDENROD_UNDERGROUND_SWITCH_ROOM_ENTRANCES.blocks[i] = b end
check(exports and exports.status == "ready", "exports.status is ready after mods.loaded (" .. tostring(exports and exports.status) .. ")")
check(exports and exports.inputSeed == SEED, "exports.inputSeed is the option seed")
check(exports and exports.scope == "full", "exports.scope is full by default")
check(exports and type(exports.seed) == "number", "exports.seed is the derived seed")
check(exports and type(exports.completion) == "table" and #exports.completion == 22, "exports.completion lists 22 goals")
check(exports and exports.summary and exports.summary.strandings == 0, "exports.summary.strandings is 0")

-- the same layout offline
package.path = REPO .. "/mod/?.lua;" .. package.path
local Seed = require("logic.seed")
local world = Seed.world(maps, data.gen2Tilesets, { pokemon = data.pokemon, encounters = data.gen2Encounters })
local derived, layout = Seed.beatable(world, SEED)
check(exports and exports.seed == derived, ("offline and in-mod derived seeds agree (%s vs %s)"):format(tostring(derived), tostring(exports and exports.seed)))
local same = true
for a, b in pairs(layout) do if exports.layout[a] ~= b then same = false end end
check(same, "offline and in-mod layouts agree door for door")

-- fire the real hook dispatch for the first pairable door
local door
for _, d in ipairs(world.doors.list) do if d.pairable then door = d; break end end
local from = maps[door.map].warps[door.tiles[1]]
local target = world.doors.byId[layout[door.id]]
local m, x, y = Runtime.call("warp.destination", warped, from.destMap, maps[from.destMap].warps[from.destWarp].x,
  maps[from.destMap].warps[from.destWarp].y, { warp = from, maps = maps, data = data, destWarp = from.destWarp })
check(m == target.map and x == target.arrivalX and y == target.arrivalY,
  ("%s reroutes to %s (%d,%d), got %s (%s,%s)"):format(door.id, target.map, target.arrivalX, target.arrivalY,
    tostring(m), tostring(x), tostring(y)))

-- and back: the partner door leads to this door's arrival tile
local back = maps[target.map].warps[target.tiles[1]]
local m2, x2, y2 = Runtime.call("warp.destination", warped, back.destMap, 0, 0, { warp = back, maps = maps, data = data })
check(m2 == door.map and x2 == door.arrivalX and y2 == door.arrivalY,
  ("%s leads back to %s (%d,%d), got %s (%s,%s)"):format(target.id, door.map, door.arrivalX, door.arrivalY,
    tostring(m2), tostring(x2), tostring(y2)))

-- the save keeps its seed and scope: a changed option does not reshuffle it
loader.modOptions.map_randomizer = { seed = SEED + 1, scope = "johto" }
Runtime.call("warp.destination", warped, first.destMap, 0, 0, { warp = first, maps = maps, data = data })
check(exports.seed == derived and exports.scope == "full" and exports.inputSeed == SEED,
  "changing the options mid-save keeps the stored seed and scope")

-- a fixed door passes through untouched
local pc = maps.VIOLET_POKECENTER_1F.warps[3] -- stairs to Pokecenter 2F (return map)
local m3, x3, y3 = Runtime.call("warp.destination", warped, pc.destMap, 1, 2, { warp = pc, maps = maps, data = data })
check(m3 == pc.destMap and x3 == 1 and y3 == 2, "a fixed door (Pokemon Center 2F stairs) is left vanilla")

-- the layout lives in the save (ADR 0007)
check(exports.layoutSource == "built", "first build: layoutSource is built")
local bucket = loader.modSave.map_randomizer
local saved = bucket and bucket.savedLayout
local entries = 0
for _ in pairs(saved and saved.layout or {}) do entries = entries + 1 end
check(saved and saved.seed == SEED and saved.scope == "full" and saved.logicVersion ~= nil,
  "the save holds seed, scope and logic version")
check(entries > 0 and entries <= 750, ("the stored layout has %d entries (<= 750)"):format(entries))
local SaveSerializer = require("src.core.SaveSerializer")
local encoded = SaveSerializer.encode({ modData = { map_randomizer = bucket } })
local decoded = SaveSerializer.decode(encoded)
local same = true
for a, b in pairs(saved.layout) do
  if decoded.modData.map_randomizer.savedLayout.layout[a] ~= b then same = false end
end
check(same, ("the engine's save serializer round-trips it (%d bytes)"):format(#encoded))
local firstLayout = {}
for a, b in pairs(exports.layout) do firstLayout[a] = b end

-- reload with other options and a different logic version: the save wins
if Loader.endSession then pcall(Loader.endSession) end
local restored = decoded.modData
restored.map_randomizer.savedLayout.logicVersion = "an-older-build"
-- a second load in one process needs fresh tables (the first load
-- registered its builtins into `data`)
local function freshData()
  local d = { gen2Maps = Cache.load("maps"), gen2Tilesets = Cache.load("tilesets"), pokemon = Cache.load("pokemon"),
    gen2Encounters = Cache.load("encounters") }
  return d, d.gen2Maps, d.gen2Maps.ROUTE_30.warps[1]
end
local data2, maps2, first2 = freshData()
local loader2 = Loader.new({ generation = 2, fs = fs })
local ok2, err2 = pcall(loader2.load, loader2, data2)
loader2.modSave = restored
loader2.modOptions.map_randomizer = { seed = SEED + 7, scope = "johto" }
local exports2 = loader2.exports.map_randomizer
Runtime.call("warp.destination", warped, first2.destMap, 0, 0, { warp = first2, maps = maps2, data = data2 })
local unchanged = exports2.layout ~= nil
for a, b in pairs(firstLayout) do if exports2.layout[a] ~= b then unchanged = false end end
for a, b in pairs(exports2.layout or {}) do if firstLayout[a] ~= b then unchanged = false end end
check(exports2.layoutSource == "save" and exports2.scope == "full" and exports2.inputSeed == SEED and unchanged,
  ("reloaded with new options and logic version: the stored layout is used unchanged (%s, %s, %s)")
    :format(tostring(exports2.layoutSource), tostring(exports2.scope), tostring(exports2.inputSeed)))
-- an old save with only seed and scope is built once, then stored
if Loader.endSession then pcall(Loader.endSession) end
local data3, maps3, first3 = freshData()
local loader3 = Loader.new({ generation = 2, fs = fs })
pcall(loader3.load, loader3, data3)
loader3.modSave = { map_randomizer = { inputSeed = SEED, scope = "full" } }
Runtime.call("warp.destination", warped, first3.destMap, 0, 0, { warp = first3, maps = maps3, data = data3 })
check(loader3.exports.map_randomizer.layoutSource == "built" and loader3.modSave.map_randomizer.savedLayout ~= nil,
  "an old save (seed and scope only) is rebuilt once and its layout stored")

-- CONTINUE (or a bridge checkpoint) after the boot built a layout: the engine
-- swaps mod.save to the loaded save's modData (Game2:adoptSave) and emits
-- save.loaded. The loaded save's stored layout must win over the cached one,
-- even with the same seed and scope (a save from an older build).
local d5, l5 = Seed.beatable(world, SEED + 5)
local one5 = {}
for a, b in pairs(l5) do if a < b then one5[a] = b end end
loader3.modSave = { map_randomizer = { inputSeed = SEED, scope = "full",
  savedLayout = { seed = SEED, derived = d5, scope = "full", logicVersion = "an-older-build", layout = one5 } } }
Runtime.emit("save.loaded", { save = {} })
local ex3 = loader3.exports.map_randomizer
local matches = ex3.layout ~= nil
for a, b in pairs(l5) do if ex3.layout[a] ~= b then matches = false end end
check(ex3.layoutSource == "save" and ex3.seed == d5 and ex3.logicVersion == "an-older-build" and matches,
  ("save.loaded: the loaded save's stored layout replaces the boot's (%s, %s)"):format(tostring(ex3.layoutSource),
    tostring(ex3.logicVersion)))
-- NEW GAME: an empty modData gets a layout of its own, stored at once
loader3.modSave = {}
loader3.modOptions.map_randomizer = { seed = SEED, scope = "full" }
Runtime.emit("save.created", { save = {} })
check(loader3.modSave.map_randomizer and loader3.modSave.map_randomizer.savedLayout
  and loader3.modSave.map_randomizer.savedLayout.seed == SEED and ex3.layoutSource == "built",
  "save.created: a new game stores its layout in its own save")

if Loader.endSession then pcall(Loader.endSession) end
print(failures == 0 and "engine_hook_test: all passed" or ("engine_hook_test: " .. failures .. " failed"))
os.exit(failures == 0 and 0 or 1)
