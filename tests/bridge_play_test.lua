-- Headless checks of tools/bridge/play.lua policy (learn answers, the
-- lethal-risk estimate, pace's encounter kinds): play.lua is loaded with a
-- stub P whose game() and adapter (A) are faked per case. No engine.
--
--   luajit tests/bridge_play_test.lua

local REPO = ((debug.getinfo(1, "S").source:sub(2):match("^(.*)/tests/[^/]*$")) or ".")
local failures = 0
local function check(cond, msg)
  if cond then print("ok   " .. msg) else failures = failures + 1; print("FAIL " .. msg) end
end

local null = setmetatable({}, { __tostring = function() return "null" end })
-- adapter: every function nil-returning unless a case sets it
local A = setmetatable({}, { __index = function() return function() return nil end end })
local G = {}
local P = {
  A = A, json = { null = null }, here = REPO .. "/tools/bridge",
  reject = function(code, msg) error({ bridge = true, code = code, message = msg }, 0) end,
  wait = function() end, MAX_STEP_FRAMES = 1e6,
  int = function(v, d) if v == nil then return d end return tonumber(v) end,
  game = function() return G end,
}
-- play.lua keeps its own copy of P.tap: a case hooks presses through tapHook
local tapHook
P.tap = function(...) if tapHook then return tapHook(...) end end
local clock = 0
P.frame = function() clock = clock + 1 return clock end
P.timeUp = function() return false end
P.settle = function() return true end
-- the driver's own state (driver.lua), which play.lua wraps
local C = { state = function() return { dead_end = { stuck = true, map = "LANCES_ROOM", reason = "no way back on foot" } } end }
assert(loadfile(REPO .. "/tools/bridge/play.lua"))(P, C)

local function rejects(f, code, pattern)
  local ok, e = pcall(f)
  return not ok and type(e) == "table" and e.code == code and (not pattern or tostring(e.message):find(pattern, 1, true) ~= nil)
end

G.data = { moves = { count = 251, [1] = 7,  -- the real table has non-move entries too
  PSYCHIC_M = { name = "PSYCHIC", power = 90, type = "PSYCHIC_TYPE" },
  EARTHQUAKE = { name = "EARTHQUAKE", power = 100, type = "GROUND" },
  ACID_ARMOR = { name = "ACID ARMOR", power = 0, type = "POISON" },
  TACKLE = { name = "TACKLE", power = 35, type = "NORMAL" },
} }
G.save = { party = { { species = "GRAVELER", nickname = "GRAVELER", level = 41, hp = 90, maxHp = 100,
  moves = { { id = "TACKLE" }, { id = "DEFENSE_CURL" }, { id = "ROCK_THROW" }, { id = "MAGNITUDE" } } } } }

-- ------------------------------------------------------------ move names
check(P.moveIdOf("PSYCHIC") == "PSYCHIC_M", "the printed name PSYCHIC is the move PSYCHIC_M")
check(P.moveIdOf("psychic_m") == "PSYCHIC_M", "a move id matches in any case")
check(P.moveIdOf("Acid Armor") == "ACID_ARMOR", "a two-word name matches its id")
check(P.moveIdOf("PSYCHC") == nil, "a typo is no move")

-- ------------------------------------------------------------ learn specs
check(P.learnSpec(nil) == nil, "no learn: stop at the question (nil spec)")
check(P.learnSpec(null) == nil, "learn null is no learn")
check(P.learnSpec("no") == "no" and P.learnSpec("NO") == "no" and P.learnSpec(false) == "no", "\"no\", \"NO\" and false decline")
local one = P.learnSpec(2)
check(type(one) == "table" and one[1] == 2 and one[2] == nil, "a slot answers the first prompt only")
local lst = P.learnSpec({ 2, "No" })
check(lst[1] == 2 and lst[2] == "no", "a list answers in order")
local byName = P.learnSpec({ PSYCHIC = 2, earthquake = "no" })
check(byName.byId and byName.byId.PSYCHIC_M == 2 and byName.byId.EARTHQUAKE == "no", "a table is keyed by move id, from ids or names")
check(rejects(function() P.learnSpec({ PSYCHC = 2, EARTHQUAKE = 1 }) end, "bad_request", "PSYCHC"),
  "a table key that is no move rejects the call, naming it")
check(rejects(function() P.learnSpec({ EARTHQUAKE = "yes" }) end, "bad_request"), "a table value must be a slot or \"no\"")
check(rejects(function() P.learnSpec(7) end, "bad_request"), "a slot outside 1-4 rejects")

-- ------------------------------------------------------------ learn prompts
-- A fake field learn flow: "X is trying to learn Y." -> "make room?" ->
-- yes: the forget list; no: "stop learning?" -> done.
local state, chosen
local PAGES = {
  learn = "GRAVELER is trying to\nlearn EARTHQUAKE.",
  question = "Delete an older move to\nmake room for EARTHQUAKE?",
  stop = "Stop learning\nEARTHQUAKE?",
}
function A.busy() return state ~= "done" end
function A.dialogue()
  if state == "learn" then return { page = PAGES.learn, choice = null } end
  if state == "question" then return { page = PAGES.question, choice = {} } end
  if state == "stop" then return { page = PAGES.stop, choice = {} } end
  return nil
end
function A.forgetList()
  if state ~= "forget" then return nil end
  return { list = { 1, 2, 3, 4 }, finish = function(_, slot) chosen = slot; state = "done" end }
end
function P.advanceDialogue(o)
  local yes = o and o.answers and o.answers[1] == "yes"
  if state == "learn" then
    state = "question"
    return { reason = "choice", pages = { PAGES.learn, "But GRAVELER can't learn more than four moves." } }
  elseif state == "question" then
    state = yes and "forget" or "stop"
    return { reason = "done", pages = {} }
  elseif state == "stop" then
    state = yes and "done" or "question"
    return { reason = "done", pages = { yes and "GRAVELER did not learn EARTHQUAKE." or "" } }
  end
  return { reason = "done", pages = {} }
end

state, chosen = "learn", nil
local why, pages, info = P.playThroughLevelUps(P.learnSpec(nil))
check(why == "choice" and state == "question", "default: stops at the full-moveset question and leaves it open")
check(info and info.learning == "EARTHQUAKE" and info.mon ~= null and info.mon.slot == 1
  and info.mon.moves[1] == "TACKLE", "the stop names the move and the Pokemon with its four moves")
check(info and tostring(info.note):find("EARTHQUAKE", 1, true) ~= nil, "the note says how to answer it")

-- the follow-up call: the question is already open, no "trying to learn" page
chosen = nil
why = P.playThroughLevelUps(P.learnSpec({ EARTHQUAKE = 1 }))
check(why == "done" and chosen == 1, "a follow-up with {EARTHQUAKE: 1} answers the open question (slot 1 dropped)")

state, chosen = "learn", nil
why = P.playThroughLevelUps(P.learnSpec("no"))
check(why == "done" and chosen == nil and state == "done", "learn \"no\" declines on purpose")

state, chosen = "learn", nil
why, pages, info = P.playThroughLevelUps(P.learnSpec({ PSYCHIC = 2 }))
check(why == "choice" and state == "question" and tostring(info.note):find("not in the learn table", 1, true),
  "a move the table doesn't name stops (not declined)")

state, chosen = "learn", nil
why = P.playThroughLevelUps(P.learnSpec({ 3 }))
check(why == "done" and chosen == 3, "a list slot answers the first prompt")

-- ------------------------------------------------------------ battle learn prompts
-- A fake BattleState learn flow (BattleState:askForget): ask-forget ->
-- yes: choose-forget -> the slot; no: stop-learning -> yes: declined
do
  local bstate, said, forgot
  -- (the engine's pendingLearn carries the move record, not its id)
  local st = { pendingLearn = { index = 1, move = { id = "EARTHQUAKE", pp = 10, maxPp = 10 }, moveName = "EARTHQUAKE" },
    battle = { party = G.save.party } }
  local saved = {}
  for _, k in ipairs({ "battleState", "battleWaiting", "battleSetYesNo", "battleSetForget", "dialogue", "top", "forgetList" }) do saved[k] = rawget(A, k) end
  A.battleState = function() return st end
  A.battleWaiting = function()
    if bstate == "ask" then return "yes_no", "forget_a_move" end
    if bstate == "stop" then return "yes_no", "stop_learning" end
    if bstate == "choose" then return "forget_slot" end
    return "action"
  end
  A.battleSetYesNo = function(_, yes) said = yes end
  A.battleSetForget = function(_, slot) forgot = slot end
  A.dialogue = function() return nil end
  tapHook = function(btn)
    if bstate == "ask" then bstate = said and "choose" or "stop"
    elseif bstate == "stop" then bstate = said and "menu" or "ask"
    elseif bstate == "choose" then bstate = "menu" end
  end
  local function run(learn)
    bstate, said, forgot = "ask", nil, nil
    return P.battleLoop({ learn = P.learnSpec(learn), cmd = "fight" })
  end
  local stop, _, _, _, info = run(nil)
  check(stop == "choice" and bstate == "ask", "fight's default: stops at the full-moveset question, left open")
  check(info and info.learning == "EARTHQUAKE" and info.mon.slot == 1 and info.mon.moves[1] == "TACKLE"
    and tostring(info.note):find("fight again", 1, true), "the stop names the move, the Pokemon's four moves and how to answer")
  stop = run({ EARTHQUAKE = 1 })
  check(stop == "action" and forgot == 1, "learn {EARTHQUAKE: 1} drops slot 1 for it")
  stop = run("no")
  check(stop == "action" and forgot == nil and bstate == "menu", "learn \"no\" declines on purpose")
  stop, _, _, _, info = run({ PSYCHIC = 2 })
  check(stop == "choice" and tostring(info.note):find("not in the learn table", 1, true), "a move the table doesn't name stops")
  stop = run(3)
  check(stop == "action" and forgot == 3, "a slot answers the first prompt")
  check(rejects(function() P.learnSpec({ EARTHQUAK = 1 }) end, "bad_request"), "an unknown table key is refused")

  -- the field learn flow after the battle (an evolution's new move): a text
  -- box with a choice, then the forget list
  G.data.moves.SLASH = { name = "SLASH", power = 70, type = "NORMAL" }
  local box = { index = 0 }
  local fl
  A.top = function() return box end
  A.forgetList = function() return fl end
  A.battleWaiting = function()
    if bstate == "ask" then return "dialogue" end
    if bstate == "list" then return "screen", "src.ui.gen2.MoveForget" end
    return "action"
  end
  A.dialogue = function()
    if bstate == "ask" then return { page = "GRAVELER is trying to learn SLASH. Delete an older move to make room for SLASH?", choice = {} } end
    return nil
  end
  tapHook = function()
    if bstate == "ask" then
      bstate = box.index == 1 and "list" or "menu"
      if bstate == "list" then fl = { list = { 1, 2, 3, 4 }, finish = function(_, slot) forgot = slot; fl = nil; bstate = "menu" end } end
    end
  end
  bstate, forgot = "ask", nil
  stop, _, _, _, info = P.battleLoop({ learn = P.learnSpec(nil), cmd = "battle_continue" })
  check(stop == "choice" and info.learning == "SLASH" and info.mon.slot == 1, "an evolution's new move stops at its question too")
  bstate, forgot = "ask", nil
  stop = P.battleLoop({ learn = P.learnSpec({ SLASH = 2 }) })
  check(stop == "action" and forgot == 2, "and learn {SLASH: 2} answers it through the forget list")
  A.top, A.forgetList = nil, nil
  for k in pairs(saved) do A[k] = saved[k] end
  for _, k in ipairs({ "battleState", "battleWaiting", "battleSetYesNo", "battleSetForget", "dialogue" }) do
    if saved[k] == nil then A[k] = nil end
  end
  tapHook = nil
end

-- ------------------------------------------------------------ lethal risk
-- Damage.calc stubbed: a move does its base power (no crit, top roll)
package.loaded["src.battle.gen2.Damage"] = {
  calc = function(ctx) return ctx.power end,
  typeMultiplier = function(t, types) return (t == "NORMAL" and types[1] == "GHOST") and 0 or 10 end,
}
G.data.moves.BLIZZARD = { name = "BLIZZARD", power = 120, type = "ICE" }
G.data.moves.DREAM_EATER = { name = "DREAM EATER", power = 100, type = "PSYCHIC_TYPE", effect = "EFFECT_DREAM_EATER" }
local vols = {}
local function battle(me, enemy)
  vols[me] = vols[me] or {}
  vols[enemy] = vols[enemy] or {}
  return { battle = { player = me, enemy = enemy, volatile = function(_, m) return vols[m] end } }
end
local machoke = { species = "MACHOKE", hp = 100, maxHp = 120, stats = {} }
local graveler = { species = "GRAVELER", hp = 100, maxHp = 100, stats = {} }
local pryce = { species = "PILOSWINE", level = 9, stats = {},
  moves = { { id = "BLIZZARD", pp = 0 }, { id = "TACKLE", pp = 10 } } }
local t, why = P.threat(battle(machoke, pryce))
check(t == 35 and why.move == "TACKLE", ("a move with 0 PP is not the threat (%s, %s)"):format(tostring(t), tostring(why.move)))

local gengar = { species = "GENGAR", level = 40, stats = { }, moves = { { id = "DREAM_EATER", pp = 15 }, { id = "TACKLE", pp = 10 } } }
t, why = P.threat(battle(graveler, gengar))
check(t == 35 and why.move == "TACKLE", "Dream Eater is no threat to an awake Pokemon")
graveler.status = "sleep"
t, why = P.threat(battle(graveler, gengar))
check(t == 100 and why.move == "DREAM_EATER", "Dream Eater counts against a sleeping one")
graveler.status = nil

local xatu = { species = "XATU", level = 42, stats = {}, moves = { { id = "TACKLE", pp = 10 } } }
local st = battle(machoke, xatu)
vols[xatu].lastMove = "TACKLE"
P.noteHit(st, 110, { crit = true })
t = P.threat(st)
check(t == 35, "a critical hit seen is not remembered (" .. t .. ")")
P.noteHit(st, 48, {})
t, why = P.threat(st)
check(t == 48 and why.move == "TACKLE (seen)", "a normal hit seen above the estimate raises it (" .. t .. ")")
t = P.threat(battle(graveler, xatu))
check(t == 35, "a hit seen on another Pokemon does not count for this one (" .. t .. ")")
xatu.moves[1].pp = 0
t = P.threat(battle(machoke, xatu))
check(t == 0, "a hit seen from a move now at 0 PP does not count (" .. t .. ")")
machoke.status = "poison"
P.noteHit(battle(machoke, gengar), 50, { move = "TACKLE" })
t, why = P.threat(battle(machoke, gengar))
check(why.hit == 35 and why.dot == 15, "poison's tick is taken off a seen hit and counted once (" .. why.hit .. "+" .. why.dot .. ")")
machoke.status = nil

check(P.enemyCrit({ "Enemy XATU used PSYCHIC!", "A critical hit!", "It's super-effective!" }), "an enemy crit is read from the turn's text")
check(P.enemyCrit({ "Wild DODRIO used TRI ATTACK!", "A critical hit!" }), "a wild Pokemon's crit counts too")
check(not P.enemyCrit({ "Enemy XATU used PSYCHIC!", "FERALIGATR used SURF!", "A critical hit!" }), "your own crit is not the enemy's")

-- ------------------------------------------------------------ default move
-- Damage.calc stubbed as a tiny formula: power x matchup x STAB, halved
-- (stats ignored); Fighting into Poison/Flying is resisted
package.loaded["src.battle.gen2.Damage"] = {
  calc = function(ctx)
    local m = ctx.moveType == "FIGHTING" and 5 or 10
    local stab = 1
    for _, t in ipairs(ctx.attacker.types or {}) do if t == ctx.moveType then stab = 1.5 end end
    return math.floor(ctx.power * m / 10 * stab / 2)
  end,
  typeMultiplier = function(t, types)
    if t == "FIGHTING" and types[1] == "GHOST" then return 0 end
    if t == "GHOST" and types[1] == "NORMAL" then return 0 end
    return t == "FIGHTING" and 5 or 10
  end,
}
G.data.moves.KARATE_CHOP = { name = "KARATE CHOP", power = 50, type = "FIGHTING", accuracy = 100 }
G.data.moves.SEISMIC_TOSS = { name = "SEISMIC TOSS", power = 1, type = "FIGHTING", accuracy = 100, effect = "EFFECT_LEVEL_DAMAGE" }
G.data.moves.NIGHT_SHADE = { name = "NIGHT SHADE", power = 1, type = "GHOST", accuracy = 100, effect = "EFFECT_LEVEL_DAMAGE" }
G.data.moves.DRAGON_RAGE = { name = "DRAGON RAGE", power = 40, type = "DRAGON", accuracy = 100, effect = "EFFECT_STATIC_DAMAGE" }
G.data.moves.BITE = { name = "BITE", power = 60, type = "DARK", accuracy = 100 }
G.data.moves.HYDRO_PUMP = { name = "HYDRO PUMP", power = 120, type = "WATER", accuracy = 80 }
local function pick(me, enemy, ids)
  local moves = {}
  for _, id in ipairs(ids) do moves[#moves + 1] = { id = id, pp = 10 } end
  A.battleMoves = function() return moves end
  local b = { player = me, enemy = enemy,
    battlerTypes = function(_, m) return m.types end, matchupsAgainst = function() return {} end,
    volatile = function() return {} end }
  local i = P.moveIndex({ battle = b }, nil)
  return moves[i].id
end
local machoke37 = { species = "MACHOKE", level = 37, hp = 100, types = { "FIGHTING" }, stats = { attack = 90 } }
local golbat = { species = "GOLBAT", level = 35, hp = 100, types = { "POISON", "FLYING" }, stats = { defense = 70 } }
check(pick(machoke37, golbat, { "KARATE_CHOP", "SEISMIC_TOSS" }) == "SEISMIC_TOSS",
  "Seismic Toss (37) beats a resisted Karate Chop (18) against Golbat (johto 505)")
local lowToss = pick({ level = 10, hp = 30, types = { "NORMAL" }, stats = {} },
  { level = 10, hp = 100, types = { "WATER" }, stats = {} }, { "SEISMIC_TOSS", "BITE" })
check(lowToss == "BITE", "Bite (30) beats a level-10 Seismic Toss (10): " .. lowToss)
check(pick({ level = 40, hp = 100, types = { "WATER" }, stats = {} }, { level = 40, hp = 30, types = { "NORMAL" }, stats = {} },
  { "HYDRO_PUMP", "DRAGON_RAGE" }) == "DRAGON_RAGE",
  "Dragon Rage (40, sure) beats Hydro Pump (90 at 80%) when 30 HP are left: both knock it out")
check(pick({ level = 40, hp = 100, types = { "WATER" }, stats = {} }, { level = 40, hp = 200, types = { "NORMAL" }, stats = {} },
  { "DRAGON_RAGE", "HYDRO_PUMP" }) == "HYDRO_PUMP", "Hydro Pump beats Dragon Rage on a full 200 HP target")
check(pick({ level = 40, hp = 100, types = { "GHOST" }, stats = {} }, { level = 40, hp = 200, types = { "NORMAL" }, stats = {} },
  { "NIGHT_SHADE", "TACKLE" }) == "TACKLE", "Night Shade is never picked against a Normal type (immune)")

-- ------------------------------------------------------------ talk_to a walker
-- The Rocket Hideout grunt listed at (5,14) stands at (7,14) now, and takes
-- one more step right while you walk up to him
do
  local grunt = { cellX = 7, cellY = 14, homeX = 5, homeY = 14 }
  local me = { x = 7, y = 18 }
  local facing, walks, pressedAt = nil, 0, nil
  local saved = {}
  for _, k in ipairs({ "map", "pos", "npcAt", "npcByHome", "standable", "planPath", "fieldMoveOpts", "busy", "dialogue" }) do saved[k] = rawget(A, k) end
  A.map = function() return { inBounds = function() return true end } end
  A.pos = function() return me.x, me.y end
  A.npcAt = function(_, x, y) return (grunt.cellX == x and grunt.cellY == y) and grunt or nil end
  A.npcByHome = function(_, x, y) return (grunt.homeX == x and grunt.homeY == y) and grunt or nil end
  A.standable = function(_, x, y) return not (grunt.cellX == x and grunt.cellY == y) end
  A.planPath = function(_, x, y) local p = {} for _ = 1, math.abs(x - me.x) + math.abs(y - me.y) do p[#p + 1] = "up" end return p end
  A.fieldMoveOpts = function() return {} end
  A.busy = function() return pressedAt ~= nil end
  A.dialogue = function() return nil end
  local oldWalk, oldFace, oldAdv = P.walkTo, P.face, P.advanceDialogue
  P.needReady = function() end
  P.brief = function() return {} end
  P.walkTo = function(x, y)
    walks = walks + 1
    me.x, me.y = x, y
    if walks == 1 then grunt.cellX = 8 end   -- he steps off as you arrive
    return { ok = true, reason = "arrived" }
  end
  P.face = function(dir) facing = dir end
  P.advanceDialogue = function() return { reason = "done", pages = { "...The password is SLOWPOKETAIL." } } end
  -- the A press: whoever is in front of you
  local DXY = { up = { 0, -1 }, down = { 0, 1 }, left = { -1, 0 }, right = { 1, 0 } }
  A.DIRS, A.DELTA = { "up", "down", "left", "right" }, DXY
  tapHook = function()
    local d = DXY[facing]
    if d and A.npcAt(nil, me.x + d[1], me.y + d[2]) then pressedAt = { me.x + d[1], me.y + d[2] } end
  end
  local ok, r = pcall(P.talkTo, 5, 14, {})
  check(ok and r.ok and pressedAt and pressedAt[1] == 8 and pressedAt[2] == 14,
    "talk_to on a wanderer's listed cell talks to him where he stands, after his step away (" .. (ok and tostring(r.reason) or tostring(r)) .. ")")
  check(ok and r.talked_to and r.talked_to.x == 8 and r.talked_to.listed and r.talked_to.listed.x == 5,
    "talked_to has the live cell and the listed one")
  for k, v in pairs(saved) do A[k] = v end
  for k in pairs({ map = 1, pos = 1, npcAt = 1, npcByHome = 1, standable = 1, planPath = 1, fieldMoveOpts = 1, busy = 1, dialogue = 1 }) do
    if saved[k] == nil then A[k] = nil end
  end
  P.walkTo, P.face, P.advanceDialogue = oldWalk, oldFace, oldAdv
  tapHook, A.DIRS, A.DELTA = nil, nil, nil
end

-- ------------------------------------------------------------ pace cells
-- Route 27's tables (data.gen2Encounters, trimmed): Dodrio in the grass,
-- Tentacruel on the water
local enc = {
  grass = { ROUTE_27 = { slots = { DAY = { { species = "DODUO" }, { species = "DODRIO" } }, NITE = { { species = "QUAGSIRE" } } } } },
  water = { ROUTE_27 = { slots = { { species = "TENTACOOL" }, { species = "TENTACRUEL" } } } },
}
local k = P.encounterKinds(enc, "ROUTE_27", { DODRIO = true, DODUO = true })
check(k and k.land and not k.water, "a grass species paces the grass only")
k = P.encounterKinds(enc, "ROUTE_27", { TENTACRUEL = true })
check(k and k.water and not k.land, "a surfing species paces the water only")
k = P.encounterKinds(enc, "ROUTE_27", { QUAGSIRE = true, TENTACOOL = true })
check(k and k.water and k.land, "species in both tables pace both")
check(P.encounterKinds(enc, "ROUTE_27", nil) == nil, "no species named: any encounter cell")
check(P.encounterKinds(enc, "ROUTE_27", { MEW = true }) == nil, "a species the tables don't list here: any cell")

-- ------------------------------------------------------------ dead_end after the Hall of Fame
do
  local saved = { trainers = rawget(A, "trainers"), screenName = rawget(A, "screenName"), mapId = rawget(A, "mapId") }
  A.trainers = function() return {}, {} end
  A.mapId = function() return "LANCES_ROOM" end
  A.screenName = function(st) return st.name end
  G.stack = { states = {} }
  local s = C.state({})
  check(s.dead_end.stuck == true, "before the Hall of Fame the mod's dead_end stands (Lance's room: stuck)")
  G.stack = { states = { { name = "src.ui.gen2.Credits" } } }
  s = C.state({})
  check(s.dead_end.stuck == false and s.dead_end.hall_of_fame == true, "during the credits dead_end is quiet (johto 505)")
  G.stack = nil
  for k, v in pairs(saved) do A[k] = v end
  for k in pairs({ trainers = 1, screenName = 1, mapId = 1 }) do if saved[k] == nil then A[k] = nil end end
end

-- ------------------------------------------------------------ pace: scaled forms
-- the mod's real Scaling.fitSpecies, on a two-row pokemon table
local Scaling = assert(loadfile(REPO .. "/mod/logic/scaling.lua"))()
local mons = {
  MAGNEMITE = { evolutions = { { method = "EVOLVE_LEVEL", level = 30, into = "MAGNETON" } } },
  MAGNETON = { evolutions = {} },
  GEODUDE = { evolutions = { { method = "EVOLVE_LEVEL", level = 25, into = "GRAVELER" } } },
  GRAVELER = { evolutions = { { method = "EVOLVE_TRADE", into = "GOLEM" } } },
}
local match, cells, scaled = P.paceMatch({ MAGNEMITE = true }, { min = 35, max = 37 }, mons, Scaling, { "MAGNEMITE", "GEODUDE" })
check(match.MAGNETON and match.MAGNEMITE, "MAGNEMITE asked at L35-37: a MAGNETON is a match (Route 38, johto 606)")
check(scaled.MAGNEMITE and scaled.MAGNEMITE[1] == "MAGNETON" and #scaled.MAGNEMITE == 1, "and it says MAGNEMITE shows up as MAGNETON")
check(not match.GRAVELER, "a species not asked for is still run from")
match, cells, scaled = P.paceMatch({ MAGNETON = true }, { min = 35, max = 37 }, mons, Scaling, { "MAGNEMITE", "GEODUDE" })
check(cells.MAGNEMITE and not cells.GEODUDE and next(scaled) == nil, "MAGNETON asked: MAGNEMITE's cells are paced, nothing renamed")
match, cells, scaled = P.paceMatch({ GEODUDE = true }, { min = 23, max = 26 }, mons, Scaling, {})
check(match.GEODUDE and match.GRAVELER and #scaled.GEODUDE == 2, "a band across the evolution level matches both forms")
match, cells, scaled = P.paceMatch({ MAGNEMITE = true }, nil, mons, Scaling, {})
check(match.MAGNEMITE and not match.MAGNETON and next(scaled) == nil, "scaling off (no band): only the species asked")

-- ------------------------------------------------------------ pace: run or knock out
do
  local savedBM = rawget(A, "battleMoves")
  G.data.moves.QUICK_ATTACK = { name = "QUICK ATTACK", power = 40, type = "NORMAL", accuracy = 100, effect = "EFFECT_PRIORITY_HIT" }
  local function kst(pSpd, eSpd, enemyHp, ids)
    local moves = {}
    for _, id in ipairs(ids) do moves[#moves + 1] = { id = id, pp = 10 } end
    A.battleMoves = function() return moves end
    local me = { level = 20, hp = 50, types = { "NORMAL" }, stats = { speed = pSpd } }
    local en = { level = 20, hp = enemyHp, types = { "WATER" }, stats = { speed = eSpd } }
    return { battle = { wild = true, player = me, enemy = en,
      effectiveSpeed = function(_, m) return m.stats.speed end,
      movePriority = function(_, id) return id == "QUICK_ATTACK" and 1 or 0 end,
      battlerTypes = function(_, m) return m.types end, matchupsAgainst = function() return {} end,
      volatile = function() return {} end } }
  end
  check(P.koInsteadOfRun(kst(60, 50, 10, { "QUICK_ATTACK" })) == nil, "faster: the run is sure, never fight")
  local ko = P.koInsteadOfRun(kst(40, 50, 10, { "QUICK_ATTACK", "TACKLE" }))
  check(ko and ko.move == "QUICK_ATTACK" and ko.hits == 0, "slower, Quick Attack knocks it out first: fight (0 hits)")
  ko = P.koInsteadOfRun(kst(40, 50, 10, { "TACKLE" }))
  check(ko == nil, "slower, Tackle knocks it out second (1 hit) against a 52% run: run")
  ko = P.koInsteadOfRun(kst(10, 100, 10, { "TACKLE" }))
  check(ko and ko.move == "TACKLE" and ko.run_hits > 1, "much slower (12% runs): a sure knock-out beats ~2 failed runs")
  check(P.koInsteadOfRun(kst(10, 100, 100, { "TACKLE" })) == nil, "no knock-out in one hit: run")
  A.battleMoves = savedBM
end

print(failures == 0 and "bridge_play_test: all passed" or ("bridge_play_test: " .. failures .. " failed"))
os.exit(failures == 0 and 0 or 1)
