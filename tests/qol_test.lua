-- Player QoL (ADR 0015) over the imported Crystal cache: the held-state
-- reader, the dead-end check, the door log and the scene markers.
--
--   luajit tests/qol_test.lua        (or tests/run.sh)

local REPO = (debug.getinfo(1, "S").source:sub(2):match("^(.*)/tests/[^/]*$")) or "."
local Cache = dofile(REPO .. "/tools/lib/cache.lua")
Cache.setup()

local ok, maps = pcall(Cache.load, "maps")
if not ok then print("[skip] qol_test: " .. tostring(maps)); os.exit(0) end
local tilesets = Cache.load("tilesets")
local scripts = Cache.load("scripts")
local Seed = require("logic.seed")
local WorldLib = require("logic.world")
local Logic = require("logic.logic")
local Interest = require("logic.interest")
local Held = require("ui.held")
local DeadEnd = require("ui.deadend")
local DoorLog = require("ui.doorlog")
local Scenes = require("ui.scenes")

local failures = 0
local function check(cond, msg)
  if cond then print("ok   " .. msg) else failures = failures + 1; print("FAIL " .. msg) end
end

local world = Seed.world(maps, tilesets, Cache.worldData())
local layout = WorldLib.vanillaLayout(world)
local adj = Logic.adjacency(world, layout)
local order = Held.order(world)

-- ---- held state ------------------------------------------------------------
print("-- held")
do
  local flags = { ENGINE_ZEPHYRBADGE = true, ENGINE_STORMBADGE = true, EVENT_CLEARED_SLOWPOKE_WELL = true }
  local has = Held.compute(world, {
    event = function(n) return flags[n] == true end, engine = function(n) return flags[n] == true end,
    inventory = { HM_FLY = 1, POKE_BALL = 3, S_S_TICKET = 1, POTION = 0 },
    party = { { species = "PIDGEOTTO", moves = { { id = "FLY" }, { id = "TACKLE" } } } },
  })
  check(has.STARTER and has.ZEPHYR and has.STORM and not has.HIVE, "badges from ENGINE_*BADGE, a party is STARTER")
  check(has.BALLS and has.SS_TICKET and not has.POTION, "items by id (0 copies is none), balls, the SS ticket alias")
  check(has.CLEARED_SLOWPOKE_WELL, "story flags in catalog names")
  check(has.HM_USER_FLY and has.FLY, "a party mon that knows FLY + HM + badge derives FLY")
  local noMove = Held.compute(world, { inventory = { HM_FLY = 1 }, engine = function(n) return n == "ENGINE_STORMBADGE" end,
    party = { { species = "PIDGEY", moves = { { id = "TACKLE" } } } } })
  check(not noMove.FLY, "no one knows FLY: no FLY, whatever could be caught")
  check(Held.johtoBadges({ ZEPHYR = true, HIVE = true, BOULDER = true }) == 2, "Johto badges counted")
end

-- ---- dead ends ---------------------------------------------------------------
print("-- dead end")
local function at(map, x, y) return world.nodesAt(map, x, y) end
local VANILLA4 = { "STARTER", "ZEPHYR", "HIVE", "PLAIN", "FOG", "HM_CUT", "HM_USER_CUT", "HM_SURF", "HM_USER_SURF",
  "ROUTE32_OPEN", "GAVE_EGG", "CLEARED_SLOWPOKE_WELL", "SQUIRTBOTTLE" }
local function stateOf(names)
  local has = {}
  for _, n in ipairs(names) do has[n] = true end
  require("logic.req").derive(has, world.derived, order)
  return has
end
do
  local r = DeadEnd.compute(world, adj, at("NEW_BARK_TOWN", 13, 6), stateOf({ "STARTER" }), order)
  check(not r.stuck and r.home, "New Bark: home")
  local r2 = DeadEnd.compute(world, adj, at("ROUTE_30", 7, 30), stateOf({ "STARTER" }), order)
  check(not r2.stuck and r2.home, "Route 30 with a starter: home on foot")
  -- vanilla Cianwood without SURF or FLY: the only way out is the sea
  local cian = at("CIANWOOD_CITY", 17, 41)
  check(#cian > 0, "Cianwood City has a standing region")
  local r3 = DeadEnd.compute(world, adj, cian, stateOf({ "STARTER" }), order)
  check(r3.stuck, "Cianwood with no SURF and no FLY: stuck")
  -- what a vanilla player holds there (the way home crosses Ilex Forest's
  -- tree, Route 32's Cooltrainer and Sudowoodo)
  local surf = stateOf(VANILLA4)
  local r4 = DeadEnd.compute(world, adj, cian, surf, order)
  check(surf.SURF and not r4.stuck and r4.home, "with SURF and a vanilla player's names: home on foot (over water)")
  local fly = stateOf({ "STARTER", "HM_FLY", "STORM", "HM_USER_FLY" })
  local r5 = DeadEnd.compute(world, adj, cian, fly, order)
  check(fly.FLY and not r5.stuck and r5.fly, "with FLY: not stuck (outdoors)")
  check(DeadEnd.compute(world, adj, {}, {}, order).unknown, "no region (a pocket room): unknown, not stuck")
end

-- the takeover warning, on a four-region toy world: start <- a <- gym, where
-- a -> start is a Goldenrod Rocket (open until TAKEOVER)
do
  local toy = { start = { 1 }, wildNodes = {}, outdoorNodes = {}, keyAreas = {},
    derived = { TAKEOVER = { count = { "B1", "B2", "B3" }, n = 3 } }, derivedOrder = { "TAKEOVER" } }
  local toyAdj = {
    [3] = { { to = 2 } },
    [2] = { { to = 1, req = { any = { { none = "TAKEOVER" }, "CLEARED" } } }, { to = 3 } },
    [1] = { { to = 2 } },
  }
  local has = { B1 = true, B2 = true }
  local aw = DeadEnd.afterWin(toy, toyAdj, { 3 }, has, { "B3" }, toy.derivedOrder)
  check(DeadEnd.has(aw.newly, "TAKEOVER") and aw.cutOff and aw.homeBefore and not aw.homeAfter,
    "the 3rd badge here starts TAKEOVER and cuts the way home")
  local cleared = { B1 = true, B2 = true, CLEARED = true }
  local aw2 = DeadEnd.afterWin(toy, toyAdj, { 3 }, cleared, { "B3" }, toy.derivedOrder)
  check(not aw2.cutOff, "with the tower cleared, the win cuts nothing")
  local r = DeadEnd.compute(toy, toyAdj, { 3 }, { B1 = true, B2 = true, B3 = true, TAKEOVER = true }, toy.derivedOrder)
  check(r.stuck, "during the takeover the pocket is a dead end")
end
-- vanilla Mahogany Gym with six badges: the takeover changes nothing on the
-- way home (Route 42 to Ecruteak, never Goldenrod's streets)
do
  local names = { "STORM", "MINERAL", "CLEARED_ROCKET_HIDEOUT" }
  for _, n in ipairs(VANILLA4) do names[#names + 1] = n end
  local six = stateOf(names)
  local aw = DeadEnd.afterWin(world, adj, at("MAHOGANY_GYM", 4, 15), six, { "GLACIER" }, order)
  check(DeadEnd.has(aw.newly, "TAKEOVER") and not aw.cutOff and aw.homeBefore and aw.homeAfter,
    ("vanilla Mahogany Gym: Pryce's win starts TAKEOVER, nothing cut (%d -> %d)"):format(aw.before, aw.after))
end

-- the takeover rule (ADR 0016): any 7 badges, Johto and Kanto together, in
-- both scopes; and never a warning once the takeover has started
do
  local Takeover = dofile(REPO .. "/mod/takeover.lua")
  local function flagsOf(badges, extra)
    local f = { EVENT_RADIO_TOWER_ROCKET_TAKEOVER = true }
    for _, b in ipairs(badges) do f["ENGINE_" .. b .. "BADGE"] = true end
    for k, v in pairs(extra or {}) do f[k] = v end
    return f
  end
  local function heldOf(w, f)
    local function get(n) return f[n] end
    return Held.compute(w, { event = get, engine = get, party = { { species = "CYNDAQUIL", moves = {} } } })
  end
  -- full: Zephyr, Hive, Plain + Boulder, Thunder, Rainbow; Koga's Soul badge
  -- (Fuchsia Gym) is the 7th
  local six = { "ZEPHYR", "HIVE", "PLAIN", "BOULDER", "THUNDER", "RAINBOW" }
  local h6 = heldOf(world, flagsOf(six))
  check(not h6.TAKEOVER, "full, six badges (three Kanto): no takeover yet")
  local janine
  for _, k in ipairs(world.keyAreas) do if k.id == "JANINE" then janine = k end end
  local gymNodes = at(janine.map, janine.x, janine.y)
  local aw = DeadEnd.afterWin(world, adj, gymNodes, h6, janine.grants, order)
  check(DeadEnd.has(aw.newly, "TAKEOVER"), "full: a Kanto leader's badge as the 7th starts TAKEOVER in the hint's model")
  local f7 = flagsOf({ "ZEPHYR", "HIVE", "PLAIN", "BOULDER", "THUNDER", "RAINBOW", "SOUL" })
  check(Takeover.needed(function(n) return f7[n] end), "full: the guard sees 7 badges and no takeover: it must start one")
  check(heldOf(world, f7).TAKEOVER, "and the held state counts TAKEOVER at 7 badges")
  -- started already (the Rockets out): the hint never warns again
  local started = heldOf(world, flagsOf({ "ZEPHYR" }, { EVENT_RADIO_TOWER_ROCKET_TAKEOVER = false }))
  check(started.TAKEOVER, "the live flag cleared (Rockets out): TAKEOVER held, whatever the badges")
  local aw2 = DeadEnd.afterWin(world, adj, gymNodes, started, janine.grants, order)
  check(not DeadEnd.has(aw2.newly, "TAKEOVER"), "so a win cannot start it again (no warning)")
  check(not Takeover.needed(function(n) return flagsOf({ "ZEPHYR", "HIVE", "PLAIN", "FOG", "STORM", "MINERAL", "GLACIER" },
    { EVENT_RADIO_TOWER_ROCKET_TAKEOVER = false })[n] end), "the guard does nothing once the Rockets are out")
  check(not Takeover.needed(function(n) return flagsOf({ "ZEPHYR", "HIVE", "PLAIN", "FOG", "STORM", "MINERAL", "GLACIER" },
    { ENGINE_ROCKETS_IN_RADIO_TOWER = true })[n] end),
    "nor in the middle of the cart's own script (its engine flag is set first)")
  -- johto: the same rule is the 7th Johto badge (Kanto is out of reach)
  local wd = Cache.worldData()
  wd.scope = "johto"
  local wj = Seed.world(maps, tilesets, wd)
  local adjJ = Logic.adjacency(wj, WorldLib.vanillaLayout(wj))
  local orderJ = Held.order(wj)
  local j6 = heldOf(wj, flagsOf({ "ZEPHYR", "HIVE", "PLAIN", "FOG", "STORM", "MINERAL" }))
  local pryce
  for _, k in ipairs(wj.keyAreas) do if k.id == "PRYCE" then pryce = k end end
  local awJ = DeadEnd.afterWin(wj, adjJ, wj.nodesAt(pryce.map, pryce.x, pryce.y), j6, pryce.grants, orderJ)
  check(not j6.TAKEOVER and DeadEnd.has(awJ.newly, "TAKEOVER"), "johto: six Johto badges, Pryce's win starts TAKEOVER")
  local j5 = heldOf(wj, flagsOf({ "ZEPHYR", "HIVE", "PLAIN", "FOG", "STORM" }))
  local awJ5 = DeadEnd.afterWin(wj, adjJ, wj.nodesAt(pryce.map, pryce.x, pryce.y), j5, pryce.grants, orderJ)
  check(not DeadEnd.has(awJ5.newly, "TAKEOVER"), "johto: with five, Pryce's win is the 6th: no TAKEOVER")
end

-- ---- door log ------------------------------------------------------------------
print("-- door log")
do
  local lay = { ["A_TOWN#1"] = "B_CAVE#2", ["B_CAVE#2"] = "A_TOWN#1", ["A_TOWN#3"] = "A_HOUSE#1", ["A_HOUSE#1"] = "A_TOWN#3" }
  local list, idx = {}, {}
  check(DoorLog.add(list, idx, "A_TOWN#1", "B_CAVE#2"), "a new door is logged")
  check(not DoorLog.add(list, idx, "A_TOWN#1", "B_CAVE#2"), "the same door again: nothing new")
  check(not DoorLog.add(list, idx, "B_CAVE#2", "A_TOWN#1"), "back through its partner: the same pair, nothing new")
  DoorLog.add(list, idx, "A_HOUSE#1", "A_TOWN#3")
  check(#list == 2 and list[1] == "A_TOWN#1" and list[2] == "A_HOUSE#1", "one id per pair, the side taken first")
  local idx2 = DoorLog.index(list, lay)
  check(idx2["A_TOWN#1|B_CAVE#2"] and idx2["A_HOUSE#1|A_TOWN#3"], "the index rebuilds from a stored list")
  local areas = { A_TOWN = "ALPHA", A_HOUSE = "ALPHA", B_CAVE = "BETA" }
  local lines, groups = DoorLog.lines(list, lay, function(m) return areas[m] end, 16)
  local texts = {}
  for _, l in ipairs(lines) do texts[#texts + 1] = (l.header and "#" or "") .. l.text end
  print("  " .. table.concat(texts, " | "))
  check(groups == 2 and lines[1].header and lines[1].text == "ALPHA", "grouped by area, sorted")
  local found = table.concat(texts, "|")
  check(found:find("A HOUSE|%s?→A TOWN") and found:find("A TOWN|%s?→B CAVE") and found:find("#BETA|B CAVE|%s?→A TOWN"),
    "each pair is listed from both of its areas")
  local ex = DoorLog.export(list, lay)
  check(ex.found == 2 and ex.total == 2 and ex.doors[1].fromMap == "A_TOWN" and ex.doors[1].toMap == "B_CAVE",
    "exports.doorLog shape")
  check(DoorLog.mapName("VIOLET_POKECENTER_1F") == "VIOLET CENTER", "short names")
  check(#DoorLog.mapName("ROUTE_32_RUINS_OF_ALPH_GATE", 16) <= 16, "names fit the page")
end

-- ---- scene markers ----------------------------------------------------------------
print("-- scene markers")
do
  local names = Interest.names({ items = Cache.load("items"), pokemon = Cache.load("pokemon"),
    gen2Trainers = Cache.load("trainers"), gen2EventTables = Cache.load("events") })
  local constants = Cache.load("constants")
  local flagId = {}
  for i, n in ipairs(constants.eventFlagOrder) do flagId[n] = i - 1 end
  local function checker(set)
    local on = {}
    for _, n in ipairs(set or {}) do on[flagId[n]] = true end
    return { event = function(id) if type(id) == "string" then id = flagId[id] end return on[id] == true end }
  end
  local function entries(mapId) return Scenes.classify(mapId, maps[mapId], scripts, { names = names, memo = {} }) end
  local function find(list, pred) for _, e in ipairs(list) do if pred(e) then return e end end end

  local mr = entries("MR_POKEMONS_HOUSE")
  local egg = find(mr, function(e) return e.kind == "scene" and e.sceneId == 0 end)
  local kind, label
  if egg then kind, label = Scenes.evaluate(egg, checker(), 0) end
  check(egg and egg.object == (maps.MR_POKEMONS_HOUSE.objects[1].index or 1) and kind == "gift" and label == "MYSTERY EGG",
    ("Mr. Pokemon's egg (a deferred scene): gift %s over Mr. Pokemon (%s)"):format(tostring(label), tostring(egg and egg.object)))
  check(egg and Scenes.evaluate(egg, checker(), 1) == nil, "once the scene has moved on: no marker")

  local bt = entries("BURNED_TOWER_1F")
  local rival = find(bt, function(e) return e.kind == "coord" and e.x == 11 and e.y == 9 end)
  local rk = rival and Scenes.evaluate(rival, checker(), rival.sceneId)
  check(rival and rival.object == (maps.BURNED_TOWER_1F.objects[3].index or 3) and rk == "trainer",
    ("the Burned Tower rival (a coord event): trainer over the rival (%s %s)"):format(tostring(rk), tostring(rival and rival.object)))

  local r32 = entries("ROUTE_32")
  local seed = find(r32, function(e) return e.kind == "coord" and e.x == 18 and e.y == 8 end)
  -- he gives it once you have Elm's egg errand done and a badge (the engine
  -- flag reads as unknown here: both ways)
  local sk, sl
  if seed then sk, sl = Scenes.evaluate(seed, checker({ "EVENT_GOT_TOGEPI_EGG_FROM_ELMS_AIDE" }), 0) end
  check(seed and sk == "gift" and sl == "MIRACLE SEED" and seed.object == (maps.ROUTE_32.objects[8].index or 8),
    ("Route 32 'Wait up!': %s %s over the Cooltrainer"):format(tostring(sk), tostring(sl)))
  local sk2 = seed and Scenes.evaluate(seed, checker({ "EVENT_GOT_TOGEPI_EGG_FROM_ELMS_AIDE",
    "EVENT_GOT_MIRACLE_SEED_IN_ROUTE_32" }), 0)
  check(sk2 == nil, "after the Miracle Seed: no marker")

  -- every map classifies
  local n, t0 = 0, os.clock()
  for id, def in pairs(maps) do
    if type(def) == "table" then
      local okC, list = pcall(Scenes.classify, id, def, scripts, { names = names, memo = {} })
      if not okC then check(false, "classify " .. id .. ": " .. tostring(list)) else n = n + #list end
    end
  end
  check(n > 0, ("%d scene entries over every map (%.3f s)"):format(n, os.clock() - t0))
end

print(failures == 0 and "qol_test: all passed" or ("qol_test: %d failure(s)"):format(failures))
os.exit(failures == 0 and 0 or 1)
