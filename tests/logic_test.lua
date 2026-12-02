-- Seed logic tests against the imported Crystal cache.
--
--   luajit tests/logic_test.lua        (or tests/run.sh)
--
-- 1. calibration: the vanilla layout is beatable, reaches Red and every key area
-- 2. fixed seeds give beatable, fully two-way, connected layouts
-- 3. determinism: same seed, same layout; a derived seed reproduces itself
-- 4. every pairable door is paired exactly once, and nothing else is paired

local REPO = (debug.getinfo(1, "S").source:sub(2):match("^(.*)/tests/[^/]*$")) or "."
local Cache = dofile(REPO .. "/tools/lib/cache.lua")
Cache.setup()

local ok, maps = pcall(Cache.load, "maps")
if not ok then
  print("[skip] logic_test: " .. tostring(maps))
  os.exit(0)
end
local tilesets = Cache.load("tilesets")
local Seed = require("logic.seed")
local World = require("logic.world")
local Logic = require("logic.logic")
local Shuffle = require("logic.shuffle")
local Prng = require("logic.prng")
local Req = require("logic.req")
local Doors = require("logic.doors")
local Strand = require("logic.strand")
local Completion = require("logic.completion")
local Catalog = require("logic.catalog")

local failures, passes = 0, 0
local function check(cond, msg)
  if cond then passes = passes + 1 else failures = failures + 1; print("FAIL " .. msg) end
end
local function section(name) print("-- " .. name) end

-- ------------------------------------------------------------ data facts
section("data")
do
  local nmaps, tiles = 0, 0
  for _, def in pairs(maps) do
    nmaps = nmaps + 1
    tiles = tiles + #(def.warps or {})
  end
  check(nmaps == 388, "388 maps in the cache (got " .. nmaps .. ")")
  check(tiles == 1312, "1312 warp tiles (got " .. tiles .. ")")
end

-- ------------------------------------------------------------ source hygiene
section("source")
do
  -- a module function defined twice (or pasted inside another function body)
  -- shadows silently; each `function M.name` must appear once per file
  local pipe = io.popen('ls "' .. REPO .. '/mod/logic"')
  for file in pipe:lines() do
    if file:match("%.lua$") then
      local seen = {}
      local n = 0
      for line in io.lines(REPO .. "/mod/logic/" .. file) do
        n = n + 1
        local name = line:match("^%s*function%s+([%w_]+%.[%w_.:]+)%s*%(")
        if name then
          check(not seen[name], ("%s: %s defined once (lines %s and %d)"):format(file, name, tostring(seen[name]), n))
          seen[name] = seen[name] or n
        end
      end
    end
  end
  pipe:close()
end

-- ------------------------------------------------------------ req
section("requirements")
do
  local has = { A = true, B = true }
  check(Req.eval(nil, has), "nil is free")
  check(Req.eval("A", has) and not Req.eval("C", has), "a name")
  check(Req.eval({ "A", "B" }, has) and not Req.eval({ "A", "C" }, has), "all of")
  check(Req.eval({ any = { "C", "B" } }, has) and not Req.eval({ any = { "C", "D" } }, has), "any of")
  check(Req.eval({ count = { "A", "B", "C" }, n = 2 }, has) and not Req.eval({ count = { "A", "C", "D" }, n = 2 }, has), "count")
  check(Req.eval({ none = "C" }, has) and not Req.eval({ none = "A" }, has), "none")
end

-- ------------------------------------------------------------ prng
section("prng")
do
  local a, b = Prng.new(42), Prng.new(42)
  local same = true
  for _ = 1, 1000 do if a:next() ~= b:next() then same = false end end
  check(same, "same seed, same stream")
  local c = Prng.new(43)
  check(Prng.new(42):next() ~= c:next(), "nearby seeds diverge")
  check(Prng.derive(7, 0) == 7, "attempt 0 is the input seed")
  local inRange = true
  local r = Prng.new(9)
  for _ = 1, 1000 do
    local v = r:int(5)
    if v < 1 or v > 5 or v % 1 ~= 0 then inRange = false end
  end
  check(inRange, "int(n) stays in [1, n]")
end

-- ------------------------------------------------------------ world
local t0 = os.clock()
local world = Seed.world(maps, tilesets, Cache.worldData())
print(("world: %d regions, %d fixed edges, built in %.2fs"):format(#world.nodes, #world.edges, os.clock() - t0))
check(#world.problems == 0, "catalog resolves (" .. table.concat(world.problems, "; ") .. ")")

section("doors")
local counts = Doors.counts(world.doors)
do
  check(counts.pairable % 2 == 0, "an even number of pairable doors")
  local tiles = 0
  for _, d in ipairs(world.doors.list) do tiles = tiles + #d.tiles end
  check(tiles == 1312, "doors cover every warp tile once")
  for _, d in ipairs(world.doors.list) do
    if d.pairable then
      check(d.partner and d.partner.pairable and d.partner.partner == d, d.id .. " has a reciprocal pairable partner")
      check(#d.arrivalNodes > 0, d.id .. " has an arrival region")
    end
  end
  print(("doors: %d total, %d pairable, %d fixed"):format(counts.total, counts.pairable, counts.fixed))
end

-- ------------------------------------------------------------ calibration
section("calibration (vanilla)")
local vanillaResult
do
  local layout = World.vanillaLayout(world)
  local r = Logic.run(world, layout)
  vanillaResult = r
  check(r.beatable, "the vanilla layout is beatable (" .. tostring(r.reason) .. ")")
  check(r.goalReached, "the vanilla layout reaches " .. world.goal)
  check(#r.missing == 0, "the vanilla layout reaches every key area")
  for _, m in ipairs(r.missing) do print("  missing " .. m.id .. ": " .. m.why) end
  local keys, required = 0, 0
  for _ in pairs(r.firstSphere) do keys = keys + 1 end
  for _, k in ipairs(world.keyAreas) do if not k.optional then required = required + 1 end end
  local strand = Strand.check(world, r)
  check(strand.ok and strand.strandings == 0, "the vanilla layout strands nowhere (" .. strand.strandings .. ")")
  for _, f in ipairs(strand.failures) do print("  strands " .. Strand.describe(world, f)) end
  for _, f in ipairs(strand.forced) do check(f.ok, "vanilla forced move " .. f.id .. " lands somewhere safe") end
  print(("vanilla: %d spheres, %d/%d key areas, goal %s in sphere %s, strandings %d"):format(#r.spheres, keys, required,
    world.goal, tostring(r.firstSphere[world.goal]), strand.strandings))
  -- story order sanity: these must come strictly before those
  local order = {
    { "STARTER", "FALKNER" }, { "FALKNER", "VIOLET_AIDE" }, { "SLOWPOKE_WELL", "ILEX_CUT" },
    { "WHITNEY", "SQUIRTBOTTLE" }, { "SQUIRTBOTTLE", "SUDOWOODO" }, { "BURNED_RIVAL", "BEASTS" },
    { "JASMINE_LIGHTHOUSE", "SECRETPOTION" }, { "SECRETPOTION", "AMPHY" }, { "AMPHY", "JASMINE" },
    { "LAKE_LANCE", "ROCKET_PASSWORDS" }, { "HAIL_GIOVANNI", "HIDEOUT" }, { "FAKE_DIRECTOR", "DIRECTOR" },
    { "DIRECTOR", "RADIO_TOWER" }, { "CLAIR", "RISING" }, { "RISING", "ELITE_FOUR" }, { "ELITE_FOUR", "SS_TICKET" },
    { "SS_TICKET", "POWER_PLANT" }, { "MACHINE_PART", "POWER_RESTORED" }, { "POWER_RESTORED", "EXPN_CARD" },
    { "EXPN_CARD", "SNORLAX" }, { "LOST_ITEM", "PASS" }, { "BLUE", "OAK" }, { "ELITE_FOUR", "RED" },
  }
  for _, o in ipairs(order) do
    local a, b = r.firstSphere[o[1]], r.firstSphere[o[2]]
    check(a and b and a < b, ("vanilla order: %s (%s) before %s (%s)"):format(o[1], tostring(a), o[2], tostring(b)))
  end
end

-- ------------------------------------------------------------ catching / HM users
section("HM users")
do
  for name, fm in pairs(require("logic.catalog").fieldMoves) do
    local d = world.derived[name]
    local hasUser = false
    for _, n in ipairs(Req.names(d)) do if n == "HM_USER_" .. fm.move then hasUser = true end end
    check(hasUser, name .. " needs HM_USER_" .. fm.move)
    check(world.derived["HM_USER_" .. fm.move] ~= nil, "HM_USER_" .. fm.move .. " has a rule")
  end
  check(Req.eval(world.derived.HM_USER_CUT, { STARTER = true }), "every starter's family learns CUT")
  check(not Req.eval(world.derived.HM_USER_SURF, { STARTER = true }), "not every starter learns SURF")
  check(Req.eval(world.derived.HM_USER_SURF, { STARTER = true, BALLS = true, CAN_CATCH = true, ["MON:TENTACOOL"] = true }),
    "a catchable Tentacool is a SURF user")
  check(not Req.eval(world.derived.SURF, { HM_SURF = true, FOG = true }), "SURF needs a user, not just HM + badge")
end

-- ------------------------------------------------------------ completion
section("completion")
do
  -- sticky: the league beaten once stays beaten after Indigo Plateau's
  -- Center clears EVENT_BEAT_ELITE_4_* and EVENT_BEAT_CHAMPION_LANCE
  local flags = { EVENT_BEAT_FALKNER = true, EVENT_BEAT_ELITE_4_WILL = true, EVENT_BEAT_ELITE_4_KOGA = true,
    EVENT_BEAT_ELITE_4_BRUNO = true, EVENT_BEAT_ELITE_4_KAREN = true, EVENT_BEAT_CHAMPION_LANCE = true }
  local function gf(n) return flags[n] == true end
  local rec, newly = Completion.record({}, gf)
  check(#newly == 6 and rec.WILL and rec.LANCE and rec.FALKNER, "record: six items beaten now go into the record")
  for _, f in ipairs({ "EVENT_BEAT_ELITE_4_WILL", "EVENT_BEAT_ELITE_4_KOGA", "EVENT_BEAT_ELITE_4_BRUNO",
      "EVENT_BEAT_ELITE_4_KAREN", "EVENT_BEAT_CHAMPION_LANCE" }) do flags[f] = nil end
  check(Completion.evaluate(gf, "johto").done == 1, "live flags alone: the cleared league counts 0 (1/13)")
  check(Completion.evaluate(gf, "johto", rec).done == 6, "with the record: still 6/13 after the league reset")
  local rec2, newly2 = Completion.record(rec, gf)
  check(#newly2 == 0 and rec2.LANCE, "record keeps what it had; nothing new")
  check(rec ~= rec2, "record returns a copy")
  check(#Completion.items == 22, "22 completion items (16 leaders, 4 Elite Four, Lance, Red)")
  local regions = {}
  for _, item in ipairs(Completion.items) do
    regions[item.region] = (regions[item.region] or 0) + 1
    check(item.flag:match("^EVENT_[A-Z0-9_]+$") ~= nil, item.id .. " names an event flag")
    local found = false
    for _, k in ipairs(world.keyAreas) do if k.id == item.keyArea then found = true end end
    check(found, item.id .. " maps to key area " .. tostring(item.keyArea))
  end
  check(regions.johto == 8 and regions.kanto == 8 and regions.league == 6, "8 Johto, 8 Kanto, 6 league items")
  local none = Completion.evaluate(function() return false end)
  check(none.done == 0 and not none.complete, "nothing set, nothing done")
  local all = Completion.evaluate(function() return true end)
  check(all.done == 21 and not all.complete, "every flag set: 21 (Red counts only from the record)")
  check(Completion.evaluate(function() return true end, "full", { RED = "event" }).complete,
    "with Red recorded, run complete")
  local redOnly = Completion.evaluate(function(f) return f == "EVENT_RED_IN_MT_SILVER" end)
  check(redOnly.done == 0, "Red's flag alone (set at a new game) does not count before the Hall of Fame")

  -- Red is an event item (full 4242): the Hall of Fame sets
  -- EVENT_BEAT_ELITE_FOUR before it clears EVENT_RED_IN_MT_SILVER (set since
  -- the new game), so both read set for a moment with Red never fought
  local f = { EVENT_RED_IN_MT_SILVER = true }
  local function g(n) return f[n] == true end
  local was = { EVENT_RED_IN_MT_SILVER = true }
  local rec = {}
  -- HallOfFame.asm: setevent EVENT_BEAT_ELITE_FOUR ...
  f.EVENT_BEAT_ELITE_FOUR = true
  rec = Completion.record(rec, g)
  local newlyH
  rec, newlyH = Completion.transition(rec, g, was, "HALL_OF_FAME")
  check(not rec.RED and #newlyH == 0, "Hall of Fame, both flags set for a moment: Red is not recorded")
  check(not Completion.evaluate(g, "full", rec).items[22].done, "and does not count")
  -- ... clearevent EVENT_RED_IN_MT_SILVER
  f.EVENT_RED_IN_MT_SILVER = nil
  was.EVENT_RED_IN_MT_SILVER = false
  rec = Completion.record(rec, g)
  check(not rec.RED, "after the Hall of Fame, Red stands in Silver Cave: not beaten")
  -- a set elsewhere (a script, a debug write) is not Red's disappear
  f.EVENT_RED_IN_MT_SILVER = true
  local away = Completion.transition(rec, g, was, "INDIGO_PLATEAU_POKECENTER_1F")
  check(not away.RED, "the flag set while not in Silver Cave Room 3 is not a Red win")
  -- Red's `disappear` in Silver Cave Room 3
  local won, newlyR = Completion.transition(rec, g, was, "SILVER_CAVE_ROOM_3")
  check(won.RED == "event" and newlyR[1] == "RED", "Red's flag going clear -> set in his room: recorded")
  check(Completion.evaluate(g, "full", won).items[22].done, "and counts")
  -- a league rematch's Hall of Fame clears the flag again (Red is back for a
  -- rematch); this build's record stays
  f.EVENT_RED_IN_MT_SILVER = nil
  local kept, droppedK = Completion.repair(won, g)
  check(kept.RED == "event" and #droppedK == 0, "a record this build wrote survives a rematch's Hall of Fame")
  -- repair: an older build's `true` that the flags contradict is dropped
  local fixed, dropped = Completion.repair({ RED = true, LANCE = true }, g)
  check(not fixed.RED and fixed.LANCE and dropped[1] == "RED",
    "repair: an old RED record with EVENT_RED_IN_MT_SILVER clear after the Hall of Fame is dropped")
  local fixed2 = Completion.repair({ RED = true }, function(n) return n == "EVENT_RED_IN_MT_SILVER" end)
  check(not fixed2.RED, "repair: an old RED record without EVENT_BEAT_ELITE_FOUR is dropped")
  local keep2 = Completion.repair({ RED = true }, function() return true end)
  check(keep2.RED == true, "repair: an old RED record the flags agree with is kept")
  -- the bridge passes exports.completed, a list of ids
  check(Completion.evaluate(function() return false end, "johto", { "WILL", "LANCE" }).done == 2,
    "evaluate reads a list of ids as the record (bridge get_progress)")
  for _, c in ipairs(Completion.spheres(vanillaResult)) do
    check(c.sphere ~= nil, "vanilla: " .. c.id .. " is possible in some sphere")
  end
end

-- ------------------------------------------------------------ seeds
local function islandsConnected(layout, w)
  w = w or world
  local I = Shuffle.islands(w)
  local parent = {}
  local function find(x) while parent[x] ~= x do x = parent[x] end return x end
  for _, isl in ipairs(I.list) do parent[isl] = isl end
  for a, b in pairs(layout) do
    local ia, ib = find(I.doorIsland[a]), find(I.doorIsland[b])
    if ia ~= ib then parent[ia] = ib end
  end
  local root = find(I.startIsland)
  for _, isl in ipairs(I.list) do
    if find(isl) ~= root then return false end
  end
  return true
end

local function checkLayout(label, layout, w)
  w = w or world
  local pairable, npairable = {}, 0
  for _, d in ipairs(w.doors.list) do if d.pairable then pairable[d.id] = true; npairable = npairable + 1 end end
  local seenAsTarget, n = {}, 0
  for a, b in pairs(layout) do
    n = n + 1
    check(pairable[a] and pairable[b], label .. ": only pairable doors are paired (" .. a .. " -> " .. b .. ")")
    check(layout[b] == a, label .. ": " .. a .. " -> " .. b .. " is two-way")
    check(a ~= b, label .. ": " .. a .. " is not paired with itself")
    check(not seenAsTarget[b], label .. ": " .. b .. " is the target of one door only")
    seenAsTarget[b] = true
  end
  for id in pairs(pairable) do
    check(layout[id] ~= nil, label .. ": " .. id .. " is paired")
  end
  check(n == npairable, label .. ": every pairable door is paired exactly once (" .. n .. ")")
  check(islandsConnected(layout, w), label .. ": the doors connect every island to the start")
end

section("fixed seeds")
local SEEDS = { 1, 2, 3, 42, 12345, 99999, 4000000000 }
local results = {}
for _, s in ipairs(SEEDS) do
  local t = os.clock()
  local derived, layout, proof = Seed.beatable(world, s)
  results[s] = { derived = derived, layout = layout }
  check(proof.beatable, ("seed %d is beatable"):format(s))
  -- the sweep's own verdict, rerun from scratch
  local again = Logic.run(world, layout)
  check(again.beatable and again.goalReached and #again.missing == 0,
    ("seed %d (derived %d) reaches the goal and every key area on a fresh sweep"):format(s, derived))
  check(proof.strandings == 0 and proof.strand and proof.strand.ok,
    ("seed %d (derived %d) strands nowhere"):format(s, derived))
  checkLayout("seed " .. s, layout)
  print(("seed %-10d -> %-10d attempt %d, %d spheres (%.2fs)"):format(s, derived, proof.attempts, #proof.spheres, os.clock() - t))
end

section("determinism")
for _, s in ipairs({ 1, 12345 }) do
  local derived, layout = Seed.beatable(world, s)
  check(derived == results[s].derived, ("seed %d derives the same seed twice"):format(s))
  local same = true
  for a, b in pairs(layout) do if results[s].layout[a] ~= b then same = false end end
  for a, b in pairs(results[s].layout) do if layout[a] ~= b then same = false end end
  check(same, ("seed %d gives the same layout twice"):format(s))
  local d2, l2 = Seed.beatable(world, derived)
  check(d2 == derived, ("derived seed %d reproduces itself"):format(derived))
  local same2 = true
  for a, b in pairs(l2) do if layout[a] ~= b then same2 = false end end
  check(same2, ("derived seed %d reproduces the layout"):format(derived))
end
do
  -- a fresh world build (new tables, same data) gives the same answer
  local world2 = Seed.world(maps, tilesets, Cache.worldData())
  local d, layout = Seed.beatable(world2, 42)
  check(d == results[42].derived, "a rebuilt world derives the same seed")
  local same = true
  for a, b in pairs(layout) do if results[42].layout[a] ~= b then same = false end end
  check(same, "a rebuilt world gives the same layout")
end

-- ------------------------------------------------------------ level scaling
section("level scaling")
do
  local Scaling = require("logic.scaling")
  local pokemon = Cache.load("pokemon")
  for k = 1, 16 do
    check(Scaling.CURVE[k] >= Scaling.CURVE[k - 1], "curve never falls (" .. k .. ")")
  end
  for n = 2, 16 do check(Scaling.GYM_ACES[n] >= Scaling.GYM_ACES[n - 1], "gym aces never fall (" .. n .. ")") end
  local band = Scaling.levelFor()
  check(band[0].center == 4 and band[0].min == 2 and band[0].max == 6, "0 badges: 4 +/- 2")
  check(band[8].center == 31, "8 badges: Victory Road country (31)")
  -- the league with 8 badges is vanilla's
  check(Scaling.trainerAce("WILL", 8) == 42 and Scaling.trainerAce("KOGA", 8) == 44
    and Scaling.trainerAce("BRUNO", 8) == 46 and Scaling.trainerAce("KAREN", 8) == 48
    and Scaling.trainerAce("CHAMPION", 8) == 50, "8 badges: the league's aces are vanilla's, Karen 48 (42 44 46 48 50)")
  check(Scaling.trainerAce("RED", 16) == 81, "16 badges: Red's ace is vanilla's 81")
  check(Scaling.trainerAce("FALKNER", 0) == 9 and Scaling.trainerAce("CLAIR", 0) == 9,
    "the first gym fought plays like Falkner, whoever it is")
  check(Scaling.trainerAce("FALKNER", 7) == 40, "the eighth gym fought plays like Clair")
  -- moves
  local girafarig = Scaling.party("PSYCHIC_T", { { species = "GIRAFARIG", level = 26, moves = { "GROWL", "CONFUSION", "STOMP", "AGILITY" } } }, 0, pokemon)[1]
  check(girafarig.level == 5 and girafarig.movesChanged, "Nathan's Girafarig drops to 5 and its moves are rebuilt")
  for _, m in ipairs(girafarig.moves) do
    check(m ~= "AGILITY" and m ~= "PSYBEAM", "no move above Lv 5 (" .. m .. ")")
  end
  local kept, changed = Scaling.movesFor("GIRAFARIG", 30, { "TACKLE", "AGILITY" }, pokemon)
  check(not changed and #kept == 2, "a set that is still legal is kept")
  local taught = Scaling.movesFor("GIRAFARIG", 5, { "AGILITY", "THUNDER" }, pokemon)
  local hasTb, hasAgility = false, false
  for _, m in ipairs(taught) do
    if m == "THUNDER" then hasTb = true end
    if m == "AGILITY" then hasAgility = true end
  end
  check(hasTb and not hasAgility, "a taught TM move survives the rebuild, an unlearned level-up move does not")
  -- species
  check(Scaling.fitSpecies("PIDGEOTTO", 7, pokemon) == "PIDGEOTTO", "Pidgeotto at 7 stays a Pidgeotto (no devolving)")
  check(Scaling.fitSpecies("PIDGEY", 40, pokemon) == "PIDGEOT", "Pidgey at 40 is a Pidgeot")
  check(Scaling.fitSpecies("KINGDRA", 9, pokemon) == "KINGDRA", "a trade evolution stays too")
  check(Scaling.fitSpecies("GIRAFARIG", 5, pokemon) == "GIRAFARIG", "a species with no line stays")
  local sp, lv = Scaling.wild("GOLBAT", 30, 0, function() return 0 end, pokemon)
  check(sp == "GOLBAT" and lv == 4, "a wild Lv 30 Golbat at 0 badges is a Lv 4 Golbat")
end

-- ------------------------------------------------------------ manual steps / chamber gates
section("manual steps")
do
  local Manual = require("logic.manual")
  local ids = {}
  for _, st in ipairs(Manual.steps(world)) do ids[st.id] = st end
  for _, n in ipairs({ "KABUTO", "OMANYTE", "AERODACTYL", "HO_OH" }) do
    check(ids["UNOWN_PUZZLE_" .. n] ~= nil, "manual step UNOWN_PUZZLE_" .. n)
  end
  check(ids.UG_SWITCHES ~= nil, "manual step UG_SWITCHES")
  local at = Manual.forCell(world, "RUINS_OF_ALPH_OMANYTE_CHAMBER", 3, 3)
  check(#at == 1 and at[1] == "UNOWN_PUZZLE_OMANYTE", "the Omanyte pit (3,3) needs the Omanyte puzzle")
  check(#Manual.forCell(world, "RUINS_OF_ALPH_OMANYTE_CHAMBER", 3, 8) == 0, "the chamber's entrance needs nothing")
  local route = Manual.forRoute(world, { { map = "RUINS_OF_ALPH_OUTSIDE", x = 10, y = 10 },
    { map = "RUINS_OF_ALPH_OMANYTE_CHAMBER", x = 3, y = 4 }, { map = "RUINS_OF_ALPH_OMANYTE_CHAMBER", x = 3, y = 3 } })
  check(#route == 1 and route[1] == "UNOWN_PUZZLE_OMANYTE", "a route through the pit crosses one manual step")
  -- the pit is gated in the logic too
  local d = world.doors.byTile.RUINS_OF_ALPH_OMANYTE_CHAMBER[3]
  local gated = false
  for _, r in ipairs(d.exitReqs) do
    for _, n in ipairs(Req.names(r)) do if n == "UNOWN_PUZZLE_OMANYTE" then gated = true end end
  end
  check(not d.pairable and gated, "RUINS_OF_ALPH_OMANYTE_CHAMBER#3 is fixed and its exit needs the puzzle")
end

-- ------------------------------------------------------------ scaling previews
section("scaling previews")
do
  local Scaling = require("logic.scaling")
  local pokemon = Cache.load("pokemon")
  local t = Scaling.preview("trainer", "PSYCHIC_T", { { species = "GIRAFARIG", level = 26 } }, 0, pokemon)
  check(t[1].species == "GIRAFARIG" and t[1].level == 5, "preview: Nathan's Girafarig at 0 badges is Lv 5")
  local again = Scaling.preview("trainer", "PSYCHIC_T", { { species = "GIRAFARIG", level = 26 } }, 0, pokemon)
  check(again[1].level == t[1].level, "preview is deterministic")
  local w = Scaling.preview("wild", nil, { { species = "GOLBAT", level = 30 }, { species = "ZUBAT", level = 28 } }, 0, pokemon)
  check(#w == 2 and w[1].species == "GOLBAT" and w[2].species == "ZUBAT" and w[1].min == 2 and w[1].max == 6,
    "preview: a Golbat/Zubat table at 0 badges is Golbat and Zubat 2-6")
  local band = Scaling.wildBand(8)
  check(band.center == 31 and band.min == 29 and band.max == 33, "wildBand(8) is 29-33")
end

-- ------------------------------------------------------------ level cap
section("level cap")
do
  local Scaling = require("logic.scaling")
  local function cap(k, l, sc) return (Scaling.levelCap(k, l, sc)) end
  check(cap(0, 0) == 9 and cap(4, 0) == 30 and cap(7, 0) == 40, "gyms: the nth-gym ace for badges + 1 (9, 30, 40)")
  check(cap(8, 0, "johto") == 42 and cap(8, 1, "johto") == 44 and cap(8, 2, "johto") == 46 and cap(8, 3, "johto") == 48
    and cap(8, 4, "johto") == 50, "league at 8 badges: Will 42, Koga 44, Bruno 46, Karen 48, Lance 50")
  check(cap(8, 5, "johto") == nil, "johto: nothing after Lance")
  check(cap(8, 5, "full") == 50 and cap(12, 5, "full") == 58 and cap(16, 5, "full") == 81 and cap(16, 6, "full") == nil,
    "full: Kanto gyms never below Lance's ace, then Red 81, then nothing")
  check(cap(3, 0, "johto") == cap(3, 0, "full"), "the scope only matters after the eighth badge")
  -- ADR 0019: no two required fights in a row are one level apart (the 6th
  -- gym is 34 after the 5th's 30). The stage between Lance and the 9th gym
  -- keeps Lance's cap, so only rises are measured.
  check(cap(4, 0) == 30 and cap(5, 0) == 34 and cap(6, 0) == 37, "gyms 5-7: 30, 34, 37")
  -- the league entered with 7 badges: the cap follows the members after Will
  check(cap(7, 0, "johto") == 40 and cap(7, 1, "johto") == 41 and cap(7, 4, "johto") == 47,
    ("league at 7 badges: 40 before Will, then Koga 41 .. Lance 47 (%s %s %s)"):format(
      tostring(cap(7, 0, "johto")), tostring(cap(7, 1, "johto")), tostring(cap(7, 4, "johto"))))
  check(Scaling.previousCap(7, 2, "johto") == cap(7, 1, "johto"), "and the previous cap is one member back")
  check(cap(1, 1, "johto") == 16 and cap(1, 4, "johto") == 19,
    "with 1 badge a member lifts the cap only when higher than the next gym (Koga 13 < 16; Lance 19)")
  for _, sc in ipairs({ "full", "johto" }) do
    local steps = {}
    for k = 0, 7 do steps[#steps + 1] = { k, 0 } end
    for l = 0, 4 do steps[#steps + 1] = { 8, l } end
    if sc == "full" then
      for k = 8, 16 do steps[#steps + 1] = { k, 5 } end
    end
    local prev, tight = nil, {}
    for _, st in ipairs(steps) do
      local c = cap(st[1], st[2], sc)
      if prev and c ~= prev and c - prev < 2 then tight[#tight + 1] = st[1] .. "/" .. st[2] end
      prev = c
    end
    check(#tight == 0, sc .. ": each new cap is at least 2 over the last (" .. table.concat(tight, " ") .. ")")
  end
  -- Route 32: the Cooltrainer at (19,8) always stands there, so going south
  -- past him is the coord event at (18,8), which waits for the Togepi egg
  local w = Seed.world(maps, tilesets, Cache.worldData())
  check(w.info.ROUTE_32.classAt(19, 8) == nil, "Route 32 (19,8) is a wall (the Cooltrainer)")
  local adjR = {}
  for _, e in ipairs(w.edges) do adjR[e.from] = adjR[e.from] or {}; table.insert(adjR[e.from], e) end
  local function reaches(fromY, toY, has)
    local seen, q, h = {}, {}, 1
    for _, n in ipairs(w.nodesAt("ROUTE_32", 18, fromY)) do seen[n] = true; q[#q + 1] = n end
    while h <= #q do
      local n = q[h]; h = h + 1
      for _, e in ipairs(adjR[n] or {}) do
        if w.nodes[e.to].map == "ROUTE_32" and not seen[e.to] and Req.eval(e.req, has) then seen[e.to] = true; q[#q + 1] = e.to end
      end
    end
    for _, n in ipairs(w.nodesAt("ROUTE_32", 18, toY)) do if seen[n] then return true end end
    return false
  end
  check(not reaches(5, 10, {}) and reaches(5, 10, { ROUTE32_OPEN = true }), "Route 32 south of Violet needs ROUTE32_OPEN (no way round him)")
  -- the scene pushes you UP, so heading north past him is never stopped
  check(reaches(10, 5, {}), "Route 32 north to Violet is free (the push is one-way)")
end

-- ------------------------------------------------------------ strand pockets
section("strand: one-way drop into a closed pocket")
do
  -- johto 4242 restart: Blackthorn Gym 2F's hole (8,7) drops into a 1F
  -- pocket whose only door leads to the Dance Theater and back. The Dance
  -- Theater was "safe" by the per-edge rule (it walks back into the pocket),
  -- and the pocket was then "safe" because it reached the Dance Theater: a
  -- circle. Per-edge regions are no longer a target for other regions.
  local function mini()
    local nodes = {
      { map = "START", region = 1 }, { map = "GYM_2F", region = 1 },
      { map = "GYM_1F", region = 7 }, { map = "DANCE_THEATER", region = 1 },
    }
    local adj = {
      [1] = { { to = 2 } }, [2] = { { to = 1 }, { to = 3, kind = "warp" } },
      [3] = { { to = 4, kind = "door" } }, [4] = { { to = 3, kind = "door" } },
    }
    local world = { nodes = nodes, start = { 1 }, catalog = { initial = {} }, derived = {}, derivedOrder = {},
      keyAreas = {}, wildNodes = {}, outdoorNodes = {}, centers = {}, forced = {} }
    local result = { adj = adj, reached = { [1] = true, [2] = true, [3] = true, [4] = true }, has = {} }
    return world, result
  end
  local world, result = mini()
  local st = Strand.check(world, result)
  local stuck = {}
  for _, f in ipairs(st.failures) do stuck[world.nodes[f.node].map] = true end
  check(not st.ok and stuck.GYM_1F, "a one-way drop into a pocket whose only other room leads back is a stranding")
  -- the same pocket with a wild cell is fine: a whiteout takes the player home
  local world2, result2 = mini()
  world2.wildNodes[3] = true
  result2.has.STARTER = true
  world2.catalog.initial = { "STARTER" }
  check(Strand.check(world2, result2).ok, "the same pocket with wild encounters is not a stranding (blackout)")
end

-- ------------------------------------------------------------ takeover window
section("strand: the 7th badge closes the way out")
do
  -- johto 4242: Pryce's badge was the 7th, TAKEOVER closed Goldenrod (a
  -- { none = TAKEOVER } edge), the gym's only way home. The proof judges the
  -- gym in "strict" mode (a badge granted there can shut the window) and
  -- needs another way: here a blackout in Slowpoke Well B1F, two hops back.
  local function run(wild)
    local nodes = { { map = "START", region = 1 }, { map = "MAHOGANY_GYM", region = 1 },
      { map = "SLOWPOKE_WELL_B1F", region = 1 } }
    local adj = { [1] = { { to = 2 } }, [2] = { { to = 1, req = { none = "TAKEOVER" } }, { to = 3 } }, [3] = { { to = 2 } } }
    local world = { nodes = nodes, start = { 1 }, catalog = { initial = { "STARTER" } },
      derived = { TAKEOVER = "BADGE7" }, derivedOrder = { "TAKEOVER" },
      keyAreas = { { id = "PRYCE", nodes = { 2 }, grants = { "BADGE7" } } },
      wildNodes = { [3] = wild or nil }, outdoorNodes = {}, centers = {}, forced = {} }
    local result = { adj = adj, reached = { true, true, true }, has = { STARTER = true, BADGE7 = true, TAKEOVER = true } }
    return Strand.check(world, result)
  end
  check(run(true).ok, "the gym is safe when a blackout is reachable after the takeover closes the way")
  check(not run(false).ok, "without the wild cells the same gym is a stranding (the takeover is a state change)")
end

-- ------------------------------------------------------------ door scenes
section("door coord events")
do
  local w = Seed.world(maps, tilesets, Cache.worldData())
  local M = "WISE_TRIOS_ROOM"
  local info = w.info[M]
  local adjW = {}
  for _, e in ipairs(w.edges) do adjW[e.from] = adjW[e.from] or {}; table.insert(adjW[e.from], e) end
  local function canExitEast(fx, fy, has)
    local seen, q, h = {}, {}, 1
    local starts = w.nodesAt(M, fx, fy)
    if fx == 7 and fy == 4 then starts = { w.nodeOf[M][info.regionOf(7, 4)] } end -- standing on the door cell
    for _, n in ipairs(starts) do seen[n] = true; q[#q + 1] = n end
    while h <= #q do
      local n = q[h]; h = h + 1
      for _, e in ipairs(adjW[n] or {}) do
        if w.nodes[e.to].map == M and not seen[e.to] and Req.eval(e.req, has) then seen[e.to] = true; q[#q + 1] = e.to end
      end
    end
    for i = 1, 2 do
      for _, r in ipairs(info.exits[i]) do
        local n = w.nodeOf[M][r]
        -- an exit gated by an obstacle on its warp tile needs that too
        local gate = info.exitGate[i] and w.obstacleReq["obs:" .. info.exitGate[i]]
          or (info.exitGate[i] and w.obstacleReq[info.exitGate[i]])
        if seen[n] and (gate == nil or Req.eval(gate, has)) then return true end
      end
    end
    return false
  end
  -- from inside the room (west) the east door needs the Clear Bell: (7,4)
  -- pushes you back, Sage3 stands on (7,5)
  check(not canExitEast(4, 4, {}) and canExitEast(4, 4, { CLEAR_BELL = true }),
    "Wise Trio's room: walking out east needs the Clear Bell")
  -- arriving on (7,4) through the door, the player can step straight back out
  local arrived = false
  for _, r in ipairs(info.arrivals[1]) do
    for _, r2 in ipairs(info.exits[1]) do if r == r2 then arrived = true end end
  end
  check(arrived and info.exitGate[1] == nil, "arriving on (7,4) the door's own exit is free (coord events fire on a step, not on arrival)")
  check(canExitEast(7, 4, {}) == true, "from the arrival cell (7,4) leaving east needs nothing")
  -- the switch room: the warehouse side reaches the switches only through
  -- the emergency switch (UG_EMERGENCY_SWITCH), which grants UG_SWITCHES
  local found
  for _, k in ipairs(w.keyAreas) do if k.id == "UG_EMERGENCY_SWITCH" then found = k end end
  check(found and found.manual and found.grants[1] == "UG_SWITCHES"
    and w.nodes[found.nodes[1]].region == w.info.GOLDENROD_UNDERGROUND_SWITCH_ROOM_ENTRANCES.regionOf(22, 11),
    "the emergency switch is a manual step on the warehouse side, granting UG_SWITCHES")
end

-- ------------------------------------------------------------ static battles
section("static battles and scene guards")
do
  local Scaling = require("logic.scaling")
  local Forced = require("logic.forced")
  local catalog = require("logic.catalog")
  local pokemon = Cache.load("pokemon")
  local s = Scaling.preview("static", nil, { { species = "SUICUNE", level = 40 } }, 0, pokemon)
  check(s[1].species == "SUICUNE" and s[1].level == 9, "static preview: Suicune at 0 badges is Lv 9 (next gym ace)")
  check(Scaling.staticLevel("SUICUNE", 7) == 40, "static: Suicune with 7 badges is vanilla's 40 (Clair's ace)")
  check(Scaling.staticLevel("SUDOWOODO", 3) == 19, "static: Sudowoodo with 3 badges is curve + 4 (19)")
  check(Scaling.staticLevel("LUGIA", 16) == 58, "static: a legendary at 16 badges stops at the last ace (58)")
  for _, row in ipairs(catalog.staticBattles) do
    check(pokemon[row.species] ~= nil and maps[row.map] ~= nil, "static battle " .. row.id .. " names a real species and map")
  end
  local w = Seed.world(maps, tilesets, Cache.worldData())
  local tin = Forced.forMap(w, "TIN_TOWER_1F")
  check(#tin == 1 and tin[1].species == "SUICUNE" and tin[1].escape == false and tin[1].region ~= nil
    and tin[1].flag == "EVENT_FOUGHT_SUICUNE", "forMap(TIN_TOWER_1F): the forced Suicune, no escape, with a region")
  check(#Forced.forMap(w, "ROUTE_36") == 0, "forMap(ROUTE_36): Sudowoodo is talked to, not forced")
  check(#Forced.forMap(w, "TEAM_ROCKET_BASE_B1F") == 3, "forMap(TEAM_ROCKET_BASE_B1F): the three exploding traps")
  check(#Forced.all(w) == #catalog.staticBattles, "all() lists every static battle")
  -- guards resolve to the scripts the engine runs (scene 0, coord 0,3)
  local keys, missing = Forced.guardKeys(maps, catalog.sceneGuards)
  check(#missing == 0, "every scene guard finds its script (" .. table.concat(missing, ",") .. ")")
  local byId = {}
  for key, g in pairs(keys) do byId[g.id] = key end
  check(byId.tin_tower_suicune == maps.TIN_TOWER_1F.sceneScripts[0].scriptKey, "the Suicune guard holds scene 0's script")
  check(byId.radio_tower_fake_director == maps.RADIO_TOWER_5F.coordEvents[1].scriptKey, "the 5F guard holds coord 0,3's script")
  local flags = {}
  local function getFlag(f) return flags[f] == true end
  local tg, rg
  for _, g in ipairs(catalog.sceneGuards) do
    if g.id == "tin_tower_suicune" then tg = g elseif g.id == "radio_tower_fake_director" then rg = g end
  end
  flags.EVENT_RADIO_TOWER_ROCKET_TAKEOVER = true -- InitializeEventsScript
  check(Forced.guardHolds(tg, getFlag), "no Clear Bell: Tin Tower's scene waits")
  check(Forced.guardHolds(rg, getFlag), "before the takeover: the fake director waits")
  flags.EVENT_RADIO_TOWER_ROCKET_TAKEOVER = nil -- RadioTowerRocketsScript clears it
  check(not Forced.guardHolds(rg, getFlag), "during the takeover: the fake director fires")
  flags.EVENT_GOT_CLEAR_BELL = true
  check(not Forced.guardHolds(tg, getFlag), "with the Clear Bell: Suicune fires (scaled)")
  -- ADR 0023: the Dragon Shrine's quiz waits for Clair
  local dg
  for _, g in ipairs(catalog.sceneGuards) do if g.id == "dragon_shrine_test" then dg = g end end
  check(dg and byId.dragon_shrine_test == maps.DRAGON_SHRINE.sceneScripts[0].scriptKey, "the shrine guard holds scene 0's script")
  check(dg and Forced.guardHolds(dg, getFlag), "Clair not beaten: the Dragon Shrine's quiz waits")
  flags.EVENT_BEAT_CLAIR = true
  check(dg and not Forced.guardHolds(dg, getFlag), "Clair beaten: the quiz runs")
  -- ADR 0023: grants that need their script's precondition
  local ka = {}
  for _, k in ipairs(catalog.keyAreas) do ka[k.id] = k end
  check(not Req.eval(ka.RADIO_CARD.req, { TAKEOVER = true }) and Req.eval(ka.RADIO_CARD.req, {})
    and Req.eval(ka.RADIO_CARD.req, { TAKEOVER = true, CLEARED_RADIO_TOWER = true }),
    "RADIO_CARD: not while the Rockets hold the tower")
  check(ka.COPYCAT_MET.req == "POWER_RESTORED", "COPYCAT_MET: only once the machine part is back")
  check(not Req.eval(ka.RADIO_TOWER.req, { TAKEOVER = true, STARTER = true })
    and Req.eval(ka.RADIO_TOWER.req, { TAKEOVER = true, STARTER = true, BASEMENT_KEY = true }),
    "RADIO_TOWER: the boss's scene needs the fake director first (BASEMENT_KEY)")
  -- nothing in the logic hands out the Rainbow Wing any more
  for _, k in ipairs(w.keyAreas) do
    for _, gr in ipairs(k.grants or {}) do check(gr ~= "RAINBOW_WING", k.id .. " does not grant RAINBOW_WING") end
  end
end

-- ------------------------------------------------------------ solved checks
section("manual solved checks and talk blockers")
do
  local Manual = require("logic.manual")
  local w = Seed.world(maps, tilesets, Cache.worldData())
  local function flags(doors, extra)
    local set = {}
    for _, d in ipairs(doors) do set["EVENT_DOOR_" .. d .. "_OPEN"] = true end
    for k in pairs(extra or {}) do set[k] = true end
    return function(name) return set[name] == true end
  end
  -- switch 3, 2, 1 from all off opens 3,5,6,8,9,11 (positions 3, 5, 6)
  check(Manual.solved(w, "UG_SWITCHES", flags({ 3, 5, 6, 8, 9, 11 })) == true, "switches 3,2,1: the warehouse path is open")
  check(Manual.solved(w, "UG_SWITCHES", flags({})) == false, "all shutters shut: not solved")
  -- switch 1 alone (position 1) opens 1,7,10; switch 3 alone opens 3,7,10
  check(Manual.solved(w, "UG_SWITCHES", flags({ 1, 7, 10 })) == false, "switch 1 alone: not solved")
  check(Manual.solved(w, "UG_SWITCHES", flags({ 3, 7, 10 })) == false, "switch 3 alone: not solved")
  local steps = {}
  for _, s in ipairs(Manual.steps(w)) do steps[s.id] = s end
  local seq = steps.UG_SWITCHES and steps.UG_SWITCHES.sequence
  check(seq and seq[1].flag == "EVENT_SWITCH_3" and seq[2].flag == "EVENT_SWITCH_2" and seq[3].flag == "EVENT_SWITCH_1"
    and seq[1].x == 2 and seq[3].x == 16, "the switch sequence is 3 (2,1), 2 (10,1), 1 (16,1)")
  check(Manual.solved(w, "UNOWN_PUZZLE_KABUTO", flags({}, { EVENT_SOLVED_KABUTO_PUZZLE = true })) == true
    and Manual.solved(w, "UNOWN_PUZZLE_KABUTO", flags({})) == false, "an Unown puzzle is solved by its EVENT_SOLVED flag")
  check(Manual.solved(w, "NOPE", flags({})) == nil, "unknown step: nil")
  -- boulder puzzles
  local puzzles = {}
  for _, p in ipairs(Manual.boulders(w)) do puzzles[p.id] = p end
  local ice = puzzles["ICE_PATH_B1F:holes"]
  check(ice and #ice.boulders == 4 and ice.boulders[1].hole and ice.boulders[1].done:find("^EVENT_BOULDER_IN_ICE_PATH_%d$"),
    "Ice Path B1F: four boulders, each with its hole and done flag")
  check(puzzles["BLACKTHORN_GYM_2F:holes"] and #puzzles["BLACKTHORN_GYM_2F:holes"].boulders == 3, "Blackthorn Gym 2F: three hole boulders")
  check(puzzles["BLACKTHORN_GYM_2F:path"] and #puzzles["BLACKTHORN_GYM_2F:path"].boulders == 3, "and three that only stand in the way")
  check(puzzles["ICE_PATH_B1F:path"] == nil, "a hole boulder is not listed again as a path boulder")
  local cw = puzzles["CIANWOOD_GYM:path"]
  check(cw and #cw.boulders == 4 and cw.boulders[1].req == "STRENGTH" and cw.note, "Cianwood Gym: four Strength boulders, with a note")
  check(puzzles["UNION_CAVE_B1F:path"] and puzzles["UNION_CAVE_B1F:path"].boulders[1].x == 7, "Union Cave B1F (7,10)")
  -- and the logic needs Strength for them: Chuck, and Union Cave B1F's ladders
  local chuck
  for _, k in ipairs(w.keyAreas) do if k.id == "CHUCK" then chuck = k end end
  local adjS = {}
  for _, e in ipairs(w.edges) do adjS[e.from] = adjS[e.from] or {}; table.insert(adjS[e.from], e) end
  local function reaches(map, fx, fy, targets, has)
    local seen, q, h = {}, {}, 1
    for _, n in ipairs(w.nodesAt(map, fx, fy)) do seen[n] = true; q[#q + 1] = n end
    while h <= #q do
      local n = q[h]; h = h + 1
      for _, e in ipairs(adjS[n] or {}) do
        if w.nodes[e.to].map == map and not seen[e.to] and Req.eval(e.req, has) then seen[e.to] = true; q[#q + 1] = e.to end
      end
    end
    for _, n in ipairs(targets) do if seen[n] then return true end end
    return false
  end
  check(not reaches("CIANWOOD_GYM", 4, 16, chuck.nodes, {}) and reaches("CIANWOOD_GYM", 4, 16, chuck.nodes, { STRENGTH = true }),
    "Chuck needs Strength past the boulders")
  local ladder2 = {}
  for _, r in ipairs(w.info.UNION_CAVE_B1F.exits[2]) do ladder2[#ladder2 + 1] = w.nodeOf.UNION_CAVE_B1F[r] end
  check(not reaches("UNION_CAVE_B1F", 3, 4, ladder2, {}) and reaches("UNION_CAVE_B1F", 3, 4, ladder2, { STRENGTH = true }),
    "Union Cave B1F: (3,3) to (3,11) needs Strength")
  local tb = Manual.talkBlockers(w, "BURNED_TOWER_B1F")
  check(#tb == 1 and tb[1].x == 10 and tb[1].y == 12 and tb[1].gone == "EVENT_EUSINE_IN_BURNED_TOWER",
    "Eusine blocks Burned Tower B1F (10,12) until talked to")
  -- the logic counts his cell as open: the ladder side is reached from the beasts' floor
  local same = false
  local a, b = w.nodesAt("BURNED_TOWER_B1F", 10, 11), w.nodesAt("BURNED_TOWER_B1F", 10, 13)
  for _, x in ipairs(a) do for _, y in ipairs(b) do if x == y then same = true end end end
  check(same, "Eusine's passage is one region in the logic (talking clears it)")
end

-- ------------------------------------------------------------ HM learners
section("HM learner sources")
do
  local Catch = require("logic.catch")
  local w = Seed.world(maps, tilesets, Cache.worldData())
  local r = Logic.run(w, World.vanillaLayout(w))
  local x = Catch.learnerSources(w, "WATERFALL", r)
  local poliwhirl
  for _, s2 in ipairs(x.sources) do
    if s2.species == "POLIWHIRL" and s2.map == "ROUTE_30" and s2.method == "water" then poliwhirl = s2 end
  end
  check(poliwhirl and poliwhirl.source == "WATER:ROUTE_30" and poliwhirl.sphere,
    "Waterfall learners: Poliwhirl surfing on Route 30 is listed, with its sphere")
  check(x.starter == false, "no starter family learns Waterfall")
  check(Catch.learnerSources(w, "CUT", r).starter == true, "every starter family learns Cut")
  local sorted = true
  for i = 2, #x.sources do
    if (x.sources[i].sphere or math.huge) < (x.sources[i - 1].sphere or math.huge) then sorted = false end
  end
  check(sorted, "sources come sorted by sphere")
end

-- ------------------------------------------------------------ ice
section("ice")
do
  local Ice = require("logic.ice")
  local w = Seed.world(maps, tilesets, Cache.worldData())
  local iceMaps = table.concat(Ice.maps(w), ",")
  check(iceMaps == "ICE_PATH_1F,ICE_PATH_B1F,ICE_PATH_B2F_BLACKTHORN_SIDE,ICE_PATH_B2F_MAHOGANY_SIDE,MAHOGANY_GYM",
    "the ice maps are Ice Path's four floors and Mahogany Gym (" .. iceMaps .. ")")
  local M = "ICE_PATH_B2F_MAHOGANY_SIDE"
  local all = { ICE_PATH_BOULDER_1 = true, ICE_PATH_BOULDER_2 = true, ICE_PATH_BOULDER_3 = true, ICE_PATH_BOULDER_4 = true }
  -- the segment 4 gap: from the B1F ladder (17,1) the way down (9,11) needs
  -- all four boulders pushed down from B1F
  check(Ice.route(w, M, { x = 17, y = 2 }, { warp = 2 }, {}) == nil, "B2F Mahogany side: no boulders, no slide to (9,11)")
  local path = Ice.route(w, M, { x = 17, y = 2 }, { warp = 2 }, all)
  check(path ~= nil and #path > 0, "B2F Mahogany side: with the four boulders down, (17,2) slides to (9,11) in " ..
    tostring(path and #path) .. " presses (" .. table.concat(path or {}, ",") .. ")")
  -- the stopper cell: with boulder 1 down a slide stops in front of (11,3)
  local stops, passes = false, false
  for _, m in ipairs(Ice.moves(w, M, 11, 1)) do
    if m.dir == "down" then
      if Req.show(m.req or "-") == "ICE_PATH_BOULDER_1" and m.x == 11 and m.y == 2 then stops = true end
      if type(m.req) == "table" and m.req.none == "ICE_PATH_BOULDER_1" then passes = true end
    end
  end
  check(stops and passes, "a slide down onto (11,3) stops at (11,2) with boulder 1 down, slides on without it")
  -- the region graph agrees: from (17,2) the exit to (9,11) needs every boulder
  local adj = {}
  for _, e in ipairs(w.edges) do adj[e.from] = adj[e.from] or {}; table.insert(adj[e.from], e) end
  local function exitReached(has)
    local seen, q, h = {}, {}, 1
    for _, n in ipairs(w.nodesAt(M, 17, 2)) do seen[n] = true; q[#q + 1] = n end
    while h <= #q do
      local n = q[h]; h = h + 1
      for _, e in ipairs(adj[n] or {}) do
        if w.nodes[e.to].map == M and not seen[e.to] and Req.eval(e.req, has) then seen[e.to] = true; q[#q + 1] = e.to end
      end
    end
    for _, r in ipairs(w.info[M].exits[2]) do if seen[w.nodeOf[M][r]] then return true end end
    return false
  end
  check(not exitReached({}) and exitReached(all), "the logic's B2F edges need the boulders too")
  -- the boulders on B2F are not Strength boulders any more
  for _, g in ipairs(w.cellGates[M] or {}) do
    check(not g.id:find("^boulder:"), "B2F's fallen boulders are not pushable obstacles (" .. g.id .. ")")
  end
  -- script hops carry the cell they start from (the Indigo Teleport Guy)
  local hop
  for _, e in ipairs(w.edges) do if e.kind == "script" and e.note == "INDIGO_TELEPORT" then hop = e end end
  check(hop and hop.at and hop.at.x == 1 and hop.at.y == 9 and hop.land.x == 13 and hop.land.y == 6,
    "the Indigo teleport hop starts at the Teleport Guy (1,9) and lands at New Bark (13,6)")
  -- Blackthorn Gym's bridges wait for their own 2F boulder
  for _, p in ipairs(w.catalog.patches) do
    if p.id:find("^blackthorn_boulder_") then
      check(p.req == "BLACKTHORN_BOULDER_" .. p.id:match("(%d)$"), p.id .. " needs its 2F boulder pushed")
    end
  end
end

-- ------------------------------------------------------------ safe Centers
section("safe respawns")
do
  -- vanilla: every Center walks home
  local wv = Seed.world(maps, tilesets, Cache.worldData())
  local rv = Logic.run(wv, World.vanillaLayout(wv))
  local sv = Strand.check(wv, rv)
  check(#sv.safeCenters == #wv.centers and #wv.centers == 22, ("vanilla: all %d Centers are safe respawns (%d)")
    :format(#wv.centers, #sv.safeCenters))
  for _, c in ipairs(wv.centers) do check(c.map ~= "POKECENTER_2F", "the shared 2F is not a Center") end
  -- a johto layout with a Center that is not a safe respawn (johto 12345,
  -- segment 3, was the first: the Ruins drop before Kurt, a heal at
  -- Olivine's Center in the cut-off area, a whiteout). The layouts change
  -- with LOGIC_VERSION, so take the first input from 12345 on that has one.
  local wd = Cache.worldData()
  wd.scope = "johto"
  local wj = Seed.world(maps, tilesets, wd)
  local input, derived, layout, proof, set, unsafe
  for i = 12345, 12345 + 40 do
    derived, layout, proof = Seed.beatable(wj, i)
    set = {}
    for _, id in ipairs(proof.strand.safeCenters) do set[id] = true end
    unsafe = nil
    for _, c in ipairs(wj.centers) do if not set[c.map] then unsafe = c.map; break end end
    if unsafe then input = i; break end
  end
  check(unsafe ~= nil, ("a johto layout with an unsafe Center (input %s, %s)"):format(tostring(input), tostring(unsafe)))
  local r = Logic.run(wj, layout)
  local miss = Strand.necessary(wj, r)
  -- independent check: every safe Center walks home (collecting key areas)
  -- under the names anyone standing there holds, and Olivine's does not
  local function walksHome(map)
    for _, c in ipairs(wj.centers) do
      if c.map == map then
        local has = {}
        for _, g in ipairs(wj.catalog.initial or {}) do has[g] = true end
        for _, g in ipairs(miss[c.nodes[1]] or {}) do has[g] = true end
        Req.derive(has, wj.derived, wj.derivedOrder)
        -- a { none = X } gate counts as shut ("strict") unless the proof
        -- shows the Center outside every window where X can flip
        local mode = proof.strand.modes and proof.strand.modes[c.nodes[1]] or "strict"
        local seen, q, h = { [c.nodes[1]] = true }, { c.nodes[1] }, 1
        local grew = true
        while grew do
          while h <= #q do
            local x = q[h]; h = h + 1
            for _, e in ipairs(r.adj[x] or {}) do
              if not seen[e.to] and Req.eval(e.req, has, mode) then seen[e.to] = true; q[#q + 1] = e.to end
            end
          end
          grew = false
          for _, k in ipairs(wj.keyAreas) do
            if Req.eval(k.req, has, mode) then
              for _, n in ipairs(k.nodes) do
                if seen[n] then
                  for _, g in ipairs(k.grants) do if not has[g] then has[g] = true; grew = true end end
                  break
                end
              end
            end
          end
          if grew then Req.derive(has, wj.derived, wj.derivedOrder); h = 1 end
        end
        for _, s in ipairs(wj.start) do if seen[s] then return true end end
        -- or flies home: outdoors with FLY (New Bark's fly point)
        if has.FLY then for x in pairs(seen) do if wj.outdoorNodes[x] then return true end end end
        return false
      end
    end
  end
  for id in pairs(set) do check(walksHome(id), "johto " .. input .. ": safe Center " .. id .. " walks home") end
  check(unsafe and not walksHome(unsafe), "johto " .. tostring(input) .. ": from " .. tostring(unsafe)
    .. " the start is out of reach on foot")
  check(proof.strandings == 0, "johto " .. tostring(input) .. " still strands nowhere: the cut-off area escapes by a whiteout home")
end

-- ------------------------------------------------------------ johto scope
section("scope johto")
do
  local wd = Cache.worldData()
  wd.scope = "johto"
  local wj = Seed.world(maps, tilesets, wd)
  check(#wj.problems == 0, "johto: catalog resolves (" .. table.concat(wj.problems, "; ") .. ")")
  check(wj.goal == "ELITE_FOUR", "johto: the goal is the league (Champion Lance)")
  local outN = 0
  for id in pairs(wj.outOfScope) do outN = outN + 1 end
  check(wj.outOfScope.PALLET_TOWN and wj.outOfScope.ROUTE_28 and wj.outOfScope.SILVER_CAVE_ROOM_3
    and wj.outOfScope.ROUTE_22 and wj.outOfScope.SAFFRON_CITY, "johto: Kanto, Route 28 and Mt. Silver are out")
  for _, id in ipairs({ "VICTORY_ROAD", "VICTORY_ROAD_GATE", "ROUTE_23", "INDIGO_PLATEAU_POKECENTER_1F", "WILLS_ROOM",
      "ROUTE_26", "ROUTE_27", "TOHJO_FALLS", "NEW_BARK_TOWN", "BLACKTHORN_CITY" }) do
    check(not wj.outOfScope[id], "johto: " .. id .. " is in scope")
  end
  for _, k in ipairs(wj.keyAreas) do
    check(not wj.outOfScope[k.map], "johto: key area " .. k.id .. " is on an in-scope map")
    check(k.id ~= "SS_TICKET" and k.id ~= "RED" and k.id ~= "OAK", "johto: " .. k.id .. " is not a post-league key area")
  end
  for _, d in ipairs(wj.doors.list) do
    if wj.outOfScope[d.map] or wj.outOfScope[d.destMap] then
      check(not d.pairable, "johto: " .. d.id .. " (out of scope) is not in the pool")
    end
  end
  -- calibration
  local r = Logic.run(wj, World.vanillaLayout(wj))
  local strand = Strand.check(wj, r)
  check(r.beatable and r.goalReached and #r.missing == 0, "johto vanilla reaches Lance and every in-scope key area (" ..
    tostring(r.reason) .. ")")
  check(strand.ok and strand.strandings == 0, "johto vanilla strands nowhere (" .. strand.strandings .. ")")
  local required = 0
  for _, k in ipairs(wj.keyAreas) do if not k.optional then required = required + 1 end end
  print(("johto vanilla: %d spheres, %d key areas, Lance in sphere %s, strandings %d, %d out-of-scope maps")
    :format(#r.spheres, required, tostring(r.firstSphere[wj.goal]), strand.strandings, outN))
  for _, c in ipairs(Completion.spheres(r, "johto")) do
    check(c.sphere ~= nil, "johto vanilla: " .. c.id .. " is possible")
  end
  check(#Completion.list("johto") == 13, "johto completion: 13 battles")
  check(Completion.evaluate(function() return true end, "johto").total == 13, "johto evaluate counts 13")
  check(Completion.evaluate(function() return true end).total == 22, "evaluate defaults to full (22)")
  -- seeds
  for _, sd in ipairs({ 1, 2, 3, 42, 12345 }) do
    local derived, layout, proof = Seed.beatable(wj, sd)
    check(proof.beatable and proof.strandings == 0, ("johto seed %d is beatable and strands nowhere"):format(sd))
    checkLayout("johto seed " .. sd, layout, wj)
    for a, b in pairs(layout) do
      local da, db = wj.doors.byId[a], wj.doors.byId[b]
      check(not wj.outOfScope[da.map] and not wj.outOfScope[db.map] and not wj.outOfScope[da.destMap]
        and not wj.outOfScope[db.destMap], ("johto seed %d: %s <-> %s stays in scope"):format(sd, a, b))
    end
    print(("johto seed %-6d -> %-10d attempt %d, %d spheres"):format(sd, derived, proof.attempts, #proof.spheres))
  end
end

-- ------------------------------------------------------------ hm_free
section("hm_free")
do
  -- ADR 0014: with the option on, a field move is the HM and the badge; the
  -- learner requirement stays derived (drivers read it) and Rock Smash, a
  -- TM, still needs one
  local wd = Cache.worldData()
  wd.hmFree = true
  local wf = Seed.world(maps, tilesets, wd)
  local function needs(w, name, what)
    for _, r in ipairs(w.derived[name] or {}) do if r == what then return true end end
    return false
  end
  check(wf.hmFree == true and not world.hmFree, "the world records hmFree")
  for _, name in ipairs({ "CUT", "FLY", "SURF", "STRENGTH", "WHIRLPOOL", "WATERFALL" }) do
    check(not needs(wf, name, "HM_USER_" .. name) and needs(wf, name, "HM_" .. name),
      "hm_free: " .. name .. " needs the HM and no learner")
    check(needs(world, name, "HM_USER_" .. name), "learner logic: " .. name .. " needs HM_USER_" .. name)
    check(wf.derived["HM_USER_" .. name] ~= nil, "hm_free: HM_USER_" .. name .. " is still derived")
  end
  check(needs(wf, "SURF", "FOG") and needs(wf, "WATERFALL", "RISING"), "hm_free keeps the badges")
  check(needs(wf, "ROCK_SMASH", "HM_USER_ROCK_SMASH"), "hm_free: ROCK SMASH (a TM) still needs a learner")
  local d1, _, p1 = Seed.beatable(wf, 4242)
  check(p1.beatable and p1.strandings == 0, ("hm_free: full 4242 -> %d is beatable and strands nowhere"):format(d1))
end

-- ------------------------------------------------------------ the well Rocket
-- ADR 0020: Kurt sends the Azalea Rocket off only before the well is
-- cleared; the mod's guard does it after, so either opens (31,9)
section("Azalea well Rocket")
do
  local found
  for _, o in ipairs(require("logic.catalog").obstacles) do
    if o.id == "azalea_well_rocket" then found = o end
  end
  local function opens(names)
    local has = {}
    for _, n in ipairs(names) do has[n] = true end
    Req.derive(has, world.derived, world.derivedOrder)
    return Req.eval(found.req, has)
  end
  check(found and opens({ "KURT_TALKED" }) and opens({ "CLEARED_SLOWPOKE_WELL" }) and not opens({ "STARTER" }),
    "the Azalea Rocket gives way to KURT_TALKED or CLEARED_SLOWPOKE_WELL, not to nothing")
end

-- ------------------------------------------------------------ boulders that jam
-- a Strength boulder pushed from a side where it jams is no way across
-- (johto 101 AI run: Whirl Island B1F's boulder clears only from the south)
section("boulders that jam")
do
  local info = world.info.WHIRL_ISLAND_B1F
  local k = 26 * info.width + 23 + 1
  local b = info.boulderBlocks and info.boulderBlocks[k]
  check(b and b.down and not b.up, "Whirl Island B1F (23,26): no crossing from the north, a push from the south works")
  check(next(world.info.BLACKTHORN_GYM_2F.boulderBlocks or {}) == nil and next(world.info.ICE_PATH_B1F.boulderBlocks or {}) == nil,
    "pit puzzles (Blackthorn 2F, Ice Path B1F) are left to the puzzle machinery")
  local n = 0
  for _, i in pairs(world.info) do for _ in pairs(i.boulderBlocks or {}) do n = n + 1 end end
  check(n <= 8, "only a handful of boulder sides jam across the game (" .. n .. ")")
end

-- ------------------------------------------------------------ HM badges
-- Every gated field move needs its badge (the engine's FieldMoves.BADGE;
-- engine_hook_test checks the two tables agree), with or without hm_free,
-- and no water is reachable without SURF on any seed's layout: holding the
-- HM without the badge never opens the water.
section("HM badges")
do
  local Logic = require("logic.logic")
  local BADGE = { CUT = "HIVE", FLY = "STORM", SURF = "FOG", STRENGTH = "PLAIN", WHIRLPOOL = "GLACIER",
    WATERFALL = "RISING" }
  local wd = Cache.worldData(); wd.hmFree = true
  local wf = Seed.world(maps, tilesets, wd)
  for _, w in ipairs({ world, wf }) do
    local mode = w.hmFree and "hm_free" or "learner"
    for move, badge in pairs(BADGE) do
      local names = {}
      for _, n in ipairs(Req.names(w.derived[move])) do names[n] = true end
      check(names[badge] and names["HM_" .. move], ("%s: %s needs HM_%s and the %s badge"):format(mode, move, move, badge))
      local without = {}
      for _, n in ipairs(Req.names(w.derived[move])) do without[n] = n ~= badge end
      check(not Req.eval(w.derived[move], without), ("%s: %s with everything but %s is refused"):format(mode, move, badge))
    end
  end
  -- everything held but SURF (so FOG missing), every { none } gate open
  local noSurf = setmetatable({}, { __index = function(_, k) return k ~= "SURF" end })
  for _, w in ipairs({ world, wf }) do
    for _, input in ipairs({ 1, 2, 3, 12345, 4242 }) do
      local _, layout = Seed.beatable(w, input, { noStrandCheck = true })
      local adj = Logic.adjacency(w, layout)
      local seen, queue, head = {}, {}, 1
      for _, n in ipairs(w.start) do seen[n] = true; queue[#queue + 1] = n end
      while head <= #queue do
        local n = queue[head]; head = head + 1
        for _, e in ipairs(adj[n] or {}) do
          if not seen[e.to] and Req.eval(e.req, noSurf, "relax") then seen[e.to] = true; queue[#queue + 1] = e.to end
        end
      end
      local wet, total = {}, 0
      for n in pairs(seen) do
        total = total + 1
        local node = w.nodes[n]
        if node.kind == "water" then wet[#wet + 1] = node.map .. "#" .. tostring(node.region) end
      end
      check(#wet == 0 and total > 50, ("%s seed %d: no water without SURF (%d regions walked; %s)"):format(
        w.hmFree and "hm_free" or "learner", input, total, table.concat(wet, " ", 1, math.min(#wet, 5))))
    end
  end
end

-- ------------------------------------------------------------ trap doors
section("trap doors and pass rate")
do
  local byId = world.doors.byId
  for _, id in ipairs({ "OLIVINE_LIGHTHOUSE_2F#1", "OLIVINE_LIGHTHOUSE_5F#3", "TEAM_ROCKET_BASE_B2F#1", "TIN_TOWER_3F#1",
      "TIN_TOWER_9F#4" }) do
    check(byId[id] and byId[id].fixed == "group", id .. " stays vanilla (a fixed group's own stairs)")
  end
  for _, id in ipairs({ "OLIVINE_LIGHTHOUSE_1F#1", "TIN_TOWER_1F#1", "ECRUTEAK_TIN_TOWER_ENTRANCE#5" }) do
    check(byId[id] and byId[id].pairable, id .. " (a group's entrance) is still shuffled")
  end
  for _, id in ipairs({ "ROUTE_27#2", "GOLDENROD_CITY#6", "GOLDENROD_UNDERGROUND#6", "RUINS_OF_ALPH_OUTSIDE#4" }) do
    check(byId[id] and not byId[id].pairable, id .. " (a one-way pocket's door) stays vanilla")
  end
  -- the frontier lookahead (logic/shuffle.lua): most attempts used to run
  -- out of usable doors; measured 38.7% johto and 49.3% full over 300
  local wd = Cache.worldData()
  wd.scope = "johto"
  local wj = Seed.world(maps, tilesets, wd)
  local pass, n, t1 = 0, 40, os.clock()
  for i = 0, n - 1 do
    local layout, r = Seed.try(wj, Prng.derive(777, i))
    if layout and r.beatable then pass = pass + 1 end
  end
  check(pass >= 10, ("johto: %d of %d attempts pass the sweep and the strand proof (>= 10), %.0f ms each")
    :format(pass, n, 1000 * (os.clock() - t1) / n))
end

-- ------------------------------------------------------------ rival teams
section("rival teams and big objects")
do
  -- ADR 0008 amendment: below an encounter's vanilla badges the rival fields
  -- the earlier team. Whatever he fields, a Ghost (immune to Normal) only
  -- shows up where the cap lets every starter have a non-Normal attack.
  local Scaling = require("logic.scaling")
  local pokemon = Cache.load("pokemon")
  local trainers = Cache.load("trainers")
  local function teamOf(class, id)
    for _, t in pairs(trainers.classes[class].trainers) do if t.id == id then return t.party end end
  end
  -- the first level each starter's line learns a damaging non-Normal move
  local moves = Cache.load("moves")
  local function firstAttack(sp)
    local best = 101
    for _, s in ipairs({ sp, pokemon[sp].evolutions and pokemon[sp].evolutions[1] and pokemon[sp].evolutions[1].into }) do
      for _, e in ipairs(pokemon[s] and pokemon[s].levelMoves or {}) do
        local m = moves[e.move]
        if m and m.type ~= "NORMAL" and (m.power or 0) > 0 and e.level < best then best = e.level end
      end
    end
    return best
  end
  local need = 0
  for _, sp in ipairs(Catalog.starters) do need = math.max(need, firstAttack(sp)) end
  check(need == 13, "every starter has a non-Normal attack by Lv " .. need .. " (Totodile's Water Gun)")
  local function isGhost(sp)
    local d = pokemon[sp]
    for _, t in ipairs(d and d.types or {}) do if t == "GHOST" then return true end end
    return false
  end
  local bad = {}
  for _, e in ipairs(Scaling.RIVAL_CHAIN) do
    for _, starter in ipairs(Catalog.starters) do
      local id = ("%s_%d_%s"):format(e.class, e.n, starter)
      local vanilla = teamOf(e.class, id)
      check(vanilla ~= nil, "rival member " .. id .. " exists")
      for k = 0, 16 do
        local plain = {}
        for i, m in ipairs(vanilla or {}) do plain[i] = { species = m.species, level = m.level, moves = {} } end
        local earlier, eClass = Scaling.rivalTeam(e.class, id, k)
        if earlier then
          local picked = Scaling.matchTeam(plain, teamOf(eClass, earlier), pokemon)
          if not picked then bad[#bad + 1] = id .. " has no " .. earlier .. " subset" else
            local sub = {}
            for j, p in ipairs(picked) do sub[j] = { species = p.species, level = p.level, moves = {} } end
            plain = sub
          end
        end
        local scaled = Scaling.party(e.class, plain, k, pokemon)
        local cap = Scaling.levelCap(k, 0, "full")
        for _, m in ipairs(scaled) do
          if isGhost(m.species) and (cap or 100) < need then
            bad[#bad + 1] = ("%s at %d badges: %s Lv %d under cap %s"):format(id, k, m.species, m.level, tostring(cap))
          end
        end
        if k == 0 then
          check(#scaled == 1 and scaled[1].species == starter, id .. " at 0 badges is the counter-starter alone")
        end
        -- Medium and Hard (ADR 0017): the same rule, Hard's extra members
        -- (from his final team) included
        local pool = {}
        for _, m in ipairs(teamOf("RIVAL2", "RIVAL2_2_" .. starter) or {}) do pool[#pool + 1] = m.species end
        for _, d in ipairs({ "medium", "hard" }) do
          local w = Scaling.difficultyWindow(d, k, 0, "full")
          local team = Scaling.party(e.class, plain, k, pokemon, w)
          local extra = Scaling.padTeam(e.class, id, team, k, pokemon, w, pool)
          for _, x in ipairs(extra) do team[#team + 1] = x end
          for _, m in ipairs(team) do
            if isGhost(m.species) and w and w.cap < need then
              bad[#bad + 1] = ("%s %s at %d badges: %s Lv %d under cap %d"):format(d, id, k, m.species, m.level, w.cap)
            end
          end
          if d == "hard" and #team < Scaling.teamSize(k) then
            bad[#bad + 1] = ("hard %s at %d badges fields %d"):format(id, k, #team)
          end
        end
      end
    end
  end
  check(#bad == 0, "no rival Ghost below the cap where every starter attacks (" .. table.concat(bad, "; ") .. ")")
  check(Scaling.rivalTeam("RIVAL2", "RIVAL2_1_TOTODILE", 8) == nil, "at the vanilla badges the team is unchanged")
  check(Scaling.rivalTeam("RIVAL2", "RIVAL2_1_TOTODILE", 3) == "RIVAL1_3_TOTODILE", "at 3 badges Mt. Moon is Burned Tower's team")

  -- big objects block 2x2 (WillObjectIntersectBigObject): Vermilion's
  -- Snorlax at (34,8) covers (35,9), so Route 11's edge at (39,8) cannot
  -- walk to Diglett's Cave or the rest of Vermilion before the flute
  local wv = world
  local function regionAt(x, y)
    local list = wv.nodesAt("VERMILION_CITY", x, y)
    return list and list[1]
  end
  local gates = {}
  for _, c in ipairs(wv.cellGates.VERMILION_CITY or {}) do gates[c.x .. "," .. c.y] = c.id end
  for _, c in ipairs({ { 34, 8 }, { 35, 8 }, { 34, 9 }, { 35, 9 } }) do
    check(gates[c[1] .. "," .. c[2]] == "snorlax", ("Snorlax gates (%d,%d)"):format(c[1], c[2]))
  end
  local east, west = regionAt(39, 8), regionAt(30, 9)
  -- walking inside Vermilion only
  local adj = {}
  for a, list in pairs(Logic.adjacency(wv, World.vanillaLayout(wv))) do
    if wv.nodes[a].map == "VERMILION_CITY" then
      for _, e in ipairs(list) do
        if wv.nodes[e.to].map == "VERMILION_CITY" then adj[a] = adj[a] or {}; table.insert(adj[a], e) end
      end
    end
  end
  local seen = Logic.sweep(wv, adj, {}, { east })
  check(east and west and not seen[west], "without the flute, Route 11's edge of Vermilion does not walk to the west")
  local seen2 = Logic.sweep(wv, adj, { POKE_FLUTE = true, SNORLAX_AWAKE = true }, { east })
  check(seen2[west], "with the flute it does")
end

section("difficulty (ADR 0017)")
do
  local Scaling = require("logic.scaling")
  local pokemon = Cache.load("pokemon")
  local trainers = Cache.load("trainers")
  -- the windows: easy has none; medium starts at the previous cap + 1;
  -- hard is cap-2..cap
  check(Scaling.difficultyWindow("easy", 3, 0, "full") == nil, "easy has no window")
  check(Scaling.difficultyWindow("medium", 0, 0, "full") == nil, "medium at 0 badges is easy (no previous cap)")
  local m2 = Scaling.difficultyWindow("medium", 2, 0, "full")
  check(m2.cap == 20 and m2.floor == 17, "medium at 2 badges: Whitney's cap 20, floor Bugsy's 16 + 1")
  local h0 = Scaling.difficultyWindow("hard", 0, 0, "full")
  check(h0.cap == 9 and h0.floor == 7, "hard at 0 badges: 7..9")
  local m8 = Scaling.difficultyWindow("medium", 8, 2, "full")
  check(m8.cap == 46 and m8.floor == 45, "medium in the league after Koga: Bruno's 46, floor Koga's 44 + 1")
  local done = Scaling.difficultyWindow("hard", 8, 5, "johto")
  check(done and done.cap == 50, "johto after Lance: the last cap (Lance's 50) stands")
  local red = Scaling.difficultyWindow("medium", 16, 6, "full")
  check(red and red.cap == 81 and red.floor == 65, "full after Red: Red's 81, floor 65")
  -- every window: floor <= cap, and medium never under easy
  local badWin = {}
  for _, scope in ipairs({ "full", "johto" }) do
    for k = 0, 16 do
      for league = 0, 6 do
        for _, d in ipairs({ "medium", "hard" }) do
          local w = Scaling.difficultyWindow(d, k, league, scope)
          if w and not (w.floor <= w.cap and w.floor >= Scaling.MIN_LEVEL) then
            badWin[#badWin + 1] = ("%s %s k%d l%d"):format(d, scope, k, league)
          end
        end
      end
    end
  end
  check(#badWin == 0, "every window has floor <= cap (" .. table.concat(badWin, ", ") .. ")")
  -- wild rolls
  local function rolls(k, w)
    local lo, hi = 100, 0
    for a = -2, 2 do
      for b = 0, 2 do
        local calls = 0
        local rng = function(x, y) calls = calls + 1; return calls == 1 and math.max(x, math.min(y, a)) or math.max(x, math.min(y, b)) end
        local _, lv = Scaling.wild("RATTATA", 30, k, rng, pokemon, w)
        lo, hi = math.min(lo, lv), math.max(hi, lv)
      end
    end
    return lo, hi
  end
  local lo, hi = rolls(2, m2)
  check(lo >= 17 and hi <= 20, ("medium wild at 2 badges: %d..%d within 17..20"):format(lo, hi))
  lo, hi = rolls(0, h0)
  check(lo == 7 and hi == 9, ("hard wild at 0 badges: %d..%d is 7..9"):format(lo, hi))
  local b = Scaling.wildBand(2, m2)
  check(b.min == 17 and b.max == 19, ("medium wild band at 2 badges: %d..%d"):format(b.min, b.max))
  -- static battles
  check(Scaling.staticLevel("SUDOWOODO", 2, m2) == 17, "medium: Sudowoodo at 2 badges lifted to the floor (17)")
  check(Scaling.staticLevel("SUICUNE", 2, Scaling.difficultyWindow("hard", 2, 0, "full")) == 20, "hard: a legendary at the cap")
  -- trainers
  local nathan = { { species = "GIRAFARIG", level = 26, moves = {} } }
  local t = Scaling.party("PSYCHIC_T", nathan, 2, pokemon, m2)
  check(t[1].level == 17, "medium: Nathan at 2 badges is lifted to 17 (easy 12)")
  local h2 = Scaling.difficultyWindow("hard", 2, 0, "full")
  t = Scaling.party("PSYCHIC_T", nathan, 2, pokemon, h2)
  check(t[1].level == 19, "hard: an ordinary trainer's ace is one under the cap (19)")
  local function teamOf(class, id)
    for _, tr in pairs(trainers.classes[class].trainers) do if tr.id == id then return tr.party end end
  end
  local function plainOf(class, id)
    local out = {}
    for i, m in ipairs(teamOf(class, id)) do out[i] = { species = m.species, level = m.level, moves = m.moves or {} } end
    return out
  end
  local falk = Scaling.party("FALKNER", plainOf("FALKNER", "FALKNER1"), 0, pokemon, h0)
  check(falk[#falk].level == 9 and falk[1].level >= 7, "hard: Falkner's ace at the cap (9), the rest within 2")
  local extra = Scaling.padTeam("FALKNER", "FALKNER:FALKNER1", falk, 0, pokemon, h0)
  check(#falk + #extra == 4, "hard: Falkner fields 4 at 0 badges (" .. (#falk + #extra) .. ")")
  local flying, names = true, {}
  for _, x in ipairs(extra) do
    local d = pokemon[x.species]
    local has = false
    for _, ty in ipairs(d.types) do if ty == "FLYING" then has = true end end
    flying = flying and has and x.level == 8 and #x.moves > 0
    names[#names + 1] = x.species .. " " .. x.level
  end
  check(flying, "his extra members are Flying, Lv 8, with moves (" .. table.concat(names, ", ") .. ")")
  local again = Scaling.padTeam("FALKNER", "FALKNER:FALKNER1", falk, 0, pokemon, h0)
  check(again[1].species == extra[1].species and again[2].species == extra[2].species, "and the same every time")
  check(#Scaling.padTeam("FALKNER", "FALKNER:FALKNER1", falk, 0, pokemon, nil) == 0, "easy pads nothing")
  check(#Scaling.padTeam("YOUNGSTER", "YOUNGSTER:1", falk, 0, pokemon, h0) == 0, "an ordinary trainer is not padded")
  -- every gym leader and league member on Hard, every badge count
  local badPad = {}
  local classes = {}
  for c in pairs(Scaling.GYM_LEADERS) do classes[#classes + 1] = c end
  for c in pairs(Scaling.LEAGUE) do classes[#classes + 1] = c end
  table.sort(classes)
  for _, c in ipairs(classes) do
    local cls = trainers.classes[c]
    local tr = cls and cls.trainers and cls.trainers[1]
    if tr then
      for k = 0, 16 do
        local w = Scaling.difficultyWindow("hard", k, 0, "full")
        local team = Scaling.party(c, plainOf(c, tr.id), k, pokemon, w)
        local ex = Scaling.padTeam(c, c .. ":" .. tr.id, team, k, pokemon, w)
        local size = #team + #ex
        if size < math.min(6, math.max(#team, Scaling.teamSize(k))) then
          badPad[#badPad + 1] = ("%s k%d: %d"):format(c, k, size)
        end
        for _, x in ipairs(ex) do
          if Scaling.LEGENDARY[x.species] or Scaling.NO_PAD[x.species] then badPad[#badPad + 1] = c .. " got " .. x.species end
          if x.level ~= w.cap - 1 then badPad[#badPad + 1] = ("%s k%d: %s Lv %d"):format(c, k, x.species, x.level) end
        end
      end
    end
  end
  check(#badPad == 0, "hard: every gym and league fight fields its size, no legendaries (" .. table.concat(badPad, "; ") .. ")")
end

print(("%d passed, %d failed"):format(passes, failures))
os.exit(failures == 0 and 0 or 1)
