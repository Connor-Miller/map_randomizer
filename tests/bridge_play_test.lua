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
  wait = function() end, tap = function() end, MAX_STEP_FRAMES = 1e6,
  int = function(v, d) if v == nil then return d end return tonumber(v) end,
  game = function() return G end,
}
local clock = 0
P.frame = function() clock = clock + 1 return clock end
P.timeUp = function() return false end
P.settle = function() return true end
local C = {}
assert(loadfile(REPO .. "/tools/bridge/play.lua"))(P, C)

local function rejects(f, code, pattern)
  local ok, e = pcall(f)
  return not ok and type(e) == "table" and e.code == code and (not pattern or tostring(e.message):find(pattern, 1, true) ~= nil)
end

G.data = { moves = {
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

print(failures == 0 and "bridge_play_test: all passed" or ("bridge_play_test: " .. failures .. " failed"))
os.exit(failures == 0 and 0 or 1)
