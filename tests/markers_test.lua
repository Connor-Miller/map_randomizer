-- NPC marker classifier (mod/logic/interest.lua, ADR 0013) over the imported
-- Crystal cache. Flag states are built by hand per case; names resolve
-- through the cache's own eventFlagOrder. pret (~/re/pokecrystal) is used
-- only for a structural cross-check when it is there.

local here = debug.getinfo(1, "S").source:sub(2):match("^(.*)/") or "."
local Cache = dofile(here .. "/../tools/lib/cache.lua")
Cache.setup()

local I = require("logic.interest")
local catalog = require("logic.catalog")
local maps = Cache.load("maps")
local scripts = Cache.load("scripts")
local constants = Cache.load("constants")
local init = Cache.load("initial_events")
local names = I.names({ items = Cache.load("items"), pokemon = Cache.load("pokemon"),
  gen2Trainers = Cache.load("trainers"), gen2EventTables = Cache.load("events") })

local failures = 0
local function ok(cond, msg)
  if cond then print("ok   " .. msg) else failures = failures + 1; print("FAIL " .. msg) end
end

local flagId = {}
for i, n in ipairs(constants.eventFlagOrder) do flagId[n] = i - 1 end
local function F(name) return assert(flagId[name], "no flag " .. name) end

local itemIndex = {}
for id, def in pairs(Cache.load("items")) do if type(def) == "table" and def.index then itemIndex[id] = def.index end end

-- a flag state: the new-game setevents plus `set`, minus `clear`
local function state(set, clear, opts)
  local on = {}
  for _, f in ipairs(init.flags) do on[f] = true end
  for _, n in ipairs(set or {}) do on[F(n)] = true end
  for _, n in ipairs(clear or {}) do on[F(n)] = nil end
  opts = opts or {}
  return {
    -- the mod's checker takes a number or a name (mod.world:getFlag)
    event = function(id)
      if type(id) == "string" then id = flagId[id] end
      return on[id] == true
    end,
    trade = function(id) return (opts.trades or {})[id] == true end,
    item = function(idx)
      for _, it in ipairs(opts.items or {}) do if itemIndex[it] == idx then return true end end
      return false
    end,
  }
end

local memo = {}
local byMap = {}
local function classify(mapId)
  local c = byMap[mapId]
  if not c then
    c = I.classifyMap(mapId, maps[mapId], scripts, { names = names, memo = memo, keyAreas = catalog.keyAreas })
    byMap[mapId] = c
  end
  return c
end
local function entryAt(mapId, x, y)
  for _, e in ipairs(classify(mapId).entries) do if e.x == x and e.y == y then return e end end
end
local function kindAt(mapId, x, y, check)
  local e = entryAt(mapId, x, y)
  if not e then return nil end
  return I.evaluate(e, check)
end

-- ---- every map ------------------------------------------------------------
print("-- every map")
local ids = {}
for id, def in pairs(maps) do if type(def) == "table" and def.objects then ids[#ids + 1] = id end end
table.sort(ids)
local t0 = os.clock()
local trainerObjs, itemObjs, truncated = 0, 0, 0
-- every type-2 object, for the pret count (the Burned Tower rival is one
-- with no trainer record: his battle is a coord-event scene)
local typeTwo = 0
for _, id in ipairs(ids) do
  for _, o in ipairs(maps[id].objects) do if o.type == 2 then typeTwo = typeTwo + 1 end end
end
local fresh = state()
local counts = {}
for _, id in ipairs(ids) do
  local c = classify(id)
  truncated = truncated + #c.truncated
  for _, e in ipairs(c.entries) do
    if e.trainerFlag then trainerObjs = trainerObjs + 1 end
    if e.item then itemObjs = itemObjs + 1 end
    local k = I.evaluate(e, fresh)
    if k then counts[k] = (counts[k] or 0) + 1 end
  end
end
local elapsed = os.clock() - t0
print(("classified %d maps in %.3fs; new game: trainer %d, battle %d, story %d, trade %d, gift %d, item %d")
  :format(#ids, elapsed, counts.trainer or 0, counts.battle or 0, counts.story or 0, counts.trade or 0,
    counts.gift or 0, counts.item or 0))
ok(truncated == 0, "no script walk hits the step cap")
ok(elapsed < 2, "the whole cart classifies in under 2 s")
ok((counts.trade or 0) == 7, "the 7 in-game trades are found (" .. tostring(counts.trade) .. ")")

-- per-map counts for a few maps
for _, id in ipairs({ "ROUTE_32", "VIOLET_GYM", "GOLDENROD_DEPT_STORE_5F", "ELMS_LAB", "TEAM_ROCKET_BASE_B2F" }) do
  local per = I.count(classify(id), fresh)
  local parts = {}
  for k, v in pairs(per) do parts[#parts + 1] = k .. " " .. v end
  table.sort(parts)
  print(("  %-24s %s"):format(id, table.concat(parts, ", ")))
end

-- pret: every OBJECTTYPE_TRAINER / OBJECTTYPE_ITEMBALL row has an entry
local pret = (os.getenv("HOME") or "") .. "/re/pokecrystal/maps"
local p = io.popen('cat "' .. pret .. '"/*.asm 2>/dev/null')
local src = p and p:read("*a") or ""
if p then p:close() end
if #src > 0 then
  local _, pt = src:gsub("OBJECTTYPE_TRAINER", "")
  local _, pi = src:gsub("OBJECTTYPE_ITEMBALL", "")
  ok(pt == typeTwo, ("trainer objects match pret (%d / %d)"):format(typeTwo, pt))
  ok(trainerObjs == typeTwo - 1, ("all but the Burned Tower rival carry a beaten flag (%d)"):format(trainerObjs))
  ok(pi == itemObjs, ("item balls match pret (%d / %d)"):format(itemObjs, pi))
else
  print("[skip] no pret checkout at " .. pret)
end

-- ---- trainers -------------------------------------------------------------
print("-- trainers")
ok(kindAt("ROUTE_30", 5, 23, fresh) == "trainer", "Route 30 Youngster Mikey, unbeaten: trainer")
ok(kindAt("ROUTE_30", 5, 23, state({ "EVENT_BEAT_YOUNGSTER_MIKEY" })) == nil, "Mikey beaten: nothing")
ok(kindAt("ROUTE_30", 2, 28, fresh) == nil, "Youngster Joey, hidden at a new game (his object flag): nothing")
ok(kindAt("ROUTE_32", 11, 82, fresh) == "trainer", "Route 32 Bird Keeper Peter: trainer")
-- Falkner (script trainer): loadtrainer + startbattle, then TM31 (VioletGym.asm)
ok(kindAt("VIOLET_GYM", 5, 1, fresh) == "trainer", "Falkner unbeaten: trainer")
-- he is the FALKNER key area's NPC, so a pending grant there reads as story
local k, label = kindAt("VIOLET_GYM", 5, 1, state({ "EVENT_BEAT_FALKNER" }))
ok(k == "story" and label == "FALKNER", "Falkner beaten, TM31 not given: story (" .. tostring(k) .. ")")
ok(kindAt("VIOLET_GYM", 5, 1, state({ "EVENT_BEAT_FALKNER", "EVENT_GOT_TM31_MUD_SLAP" })) == nil,
  "Falkner beaten and TM31 given: nothing")
-- Elm's lab: the starter balls are gifts; Elm's own story marker (the
-- ELM_EGG key area) belongs to Elm at (5,2), never to a ball
do
  local ball = entryAt("ELMS_LAB", 6, 3)
  local elm = entryAt("ELMS_LAB", 5, 2)
  -- the game's checker answers engine flags too (no badges at a new game);
  -- an unknown engine flag would leave Elm's Master Ball branch live
  local function withEngine(st) st.engine = function() return false end; return st end
  local kb, lb = I.evaluate(ball, withEngine(state()))
  local ke = I.evaluate(elm, withEngine(state()))
  local kb2 = I.evaluate(ball, withEngine(state({ "EVENT_GOT_A_POKEMON_FROM_ELM", "EVENT_GOT_CHIKORITA_FROM_ELM" })))
  ok(kb == "gift" and lb == "CYNDAQUIL" and ke == nil and ball.story == nil and elm.story == "ELM_EGG" and kb2 == nil,
    ("Elm's lab: Cyndaquil's ball is a gift (%s %s) until a starter is taken; ELM_EGG is Elm's"):format(
      tostring(kb), tostring(lb)))
end
-- ... and while Elm's intro has walked him to (3,4) (moveobject ELMSLAB_ELM,
-- 3, 4 writes into the map's object rows), the ball beside his desk must not
-- inherit his key area: story NPCs are matched by their home cells
do
  local def = maps.ELMS_LAB
  local home = {}
  for i, o in ipairs(def.objects) do home[o.index or i] = { o.x, o.y } end
  local elmRow = def.objects[1]
  local ox, oy = elmRow.x, elmRow.y
  elmRow.x, elmRow.y = 3, 4
  local moved = I.classifyMap("ELMS_LAB", def, scripts, { names = names, keyAreas = catalog.keyAreas, home = home })
  local naive = I.classifyMap("ELMS_LAB", def, scripts, { names = names, keyAreas = catalog.keyAreas })
  elmRow.x, elmRow.y = ox, oy
  local function storyAt(c, x, y) for _, e in ipairs(c.entries) do if e.x == x and e.y == y then return e.story end end end
  ok(storyAt(moved, 6, 3) == nil and storyAt(moved, 3, 4) == "ELM_EGG",
    "Elm mid-intro at (3,4): ELM_EGG stays Elm's, the Cyndaquil ball stays a gift")
  ok(storyAt(naive, 6, 3) == "ELM_EGG", "(without home cells the ball took Elm's key area: the in-game bug)")
end
-- Whitney cries after the battle; her badge and TM45 come later, and the
-- marker stays until the TM is given
do
  local wh = entryAt("GOLDENROD_GYM", 8, 3)
  local k0 = I.evaluate(wh, state())
  local k1, l1 = I.evaluate(wh, state({ "EVENT_BEAT_WHITNEY", "EVENT_MADE_WHITNEY_CRY" }))
  local k2 = I.evaluate(wh, state({ "EVENT_BEAT_WHITNEY", "EVENT_GOT_TM45_ATTRACT" }))
  ok(k0 == "trainer" and k1 == "story" and l1 == "WHITNEY" and k2 == nil,
    ("Whitney: trainer, then story while she cries (%s %s), nothing once TM45 is given (%s)"):format(
      tostring(k1), tostring(l1), tostring(k2)))
end

-- ---- gifts ----------------------------------------------------------------
print("-- gifts")
-- Route32.asm: checkevent EVENT_GOT_TM05_ROAR / verbosegiveitem TM_ROAR
k, label = kindAt("ROUTE_32", 15, 13, fresh)
ok(k == "gift" and label == "TM ROAR", "Route 32 Roar guy: gift TM ROAR")
ok(kindAt("ROUTE_32", 15, 13, state({ "EVENT_GOT_TM05_ROAR" })) == nil, "TM05 taken: nothing")
-- ElmsLab.asm: the three starter balls, until EVENT_GOT_A_POKEMON_FROM_ELM
ok(kindAt("ELMS_LAB", 8, 3, fresh) == "gift", "Elm's Chikorita ball: gift")
ok(kindAt("ELMS_LAB", 8, 3, state({ "EVENT_GOT_A_POKEMON_FROM_ELM" })) == nil, "starter chosen: the balls show nothing")
-- the Game Corner prize vendors sell for coins: not gifts
ok(kindAt("GOLDENROD_GAME_CORNER", 16, 2, fresh) == nil, "Game Corner TM vendor: not a gift (a purchase)")

-- ---- trades ---------------------------------------------------------------
print("-- trades")
k, label = kindAt("VIOLET_KYLES_HOUSE", 6, 5, fresh)
ok(k == "trade" and label == "TRADE BELLSPROUT FOR ONIX", "Kyle: trade (" .. tostring(label) .. ")")
ok(kindAt("VIOLET_KYLES_HOUSE", 6, 5, state(nil, nil, { trades = { [1] = true } })) == nil,
  "Kyle's trade done (wTradeFlags 1): nothing")

-- ---- story ----------------------------------------------------------------
print("-- story")
ok(kindAt("OLIVINE_LIGHTHOUSE_6F", 8, 8, fresh) == "story", "Jasmine at the lighthouse: story")
ok(kindAt("OLIVINE_LIGHTHOUSE_6F", 8, 8, state({ "EVENT_JASMINE_EXPLAINED_AMPHYS_SICKNESS" })) == nil,
  "Jasmine has explained, no SecretPotion: nothing")
ok(kindAt("OLIVINE_LIGHTHOUSE_6F", 8, 8, state({ "EVENT_JASMINE_EXPLAINED_AMPHYS_SICKNESS" }, nil,
  { items = { "SECRETPOTION" } })) == "story", "Jasmine has explained, SecretPotion in the bag: story")
ok(kindAt("KURTS_HOUSE", 3, 2, fresh) == "story", "Kurt before the well: story")
ok(kindAt("ELMS_LAB", 6, 3, fresh) == "gift", "only Elm is the ELM_EGG story NPC; the ball next to him stays a gift")

-- ---- static battles and item balls ------------------------------------------
print("-- battles and items")
ok(kindAt("ROUTE_36", 35, 9, fresh) == nil, "Sudowoodo without the SquirtBottle: nothing (checkitem)")
ok(kindAt("ROUTE_36", 35, 9, state(nil, nil, { items = { "SQUIRTBOTTLE" } })) == "battle",
  "Sudowoodo with the SquirtBottle: battle")
k, label = kindAt("ROUTE_30", 8, 35, fresh)
ok(k == "item" and label == "ANTIDOTE", "Route 30 item ball: item ANTIDOTE")
ok(kindAt("ROUTE_30", 8, 35, state({ "EVENT_ROUTE_30_ANTIDOTE" })) == nil, "Antidote taken (its flag set): nothing")

if failures > 0 then
  print(("markers_test: %d failed"):format(failures))
  os.exit(1)
end
print("markers_test: all passed")
