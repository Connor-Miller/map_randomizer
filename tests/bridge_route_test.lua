-- Headless checks of tools/bridge/route.lua helpers that need no game:
-- loaded with a stub P (adapter functions faked per case).
--
--   luajit tests/bridge_route_test.lua

local REPO = ((debug.getinfo(1, "S").source:sub(2):match("^(.*)/tests/[^/]*$")) or ".")
local failures = 0
local function check(cond, msg)
  if cond then print("ok   " .. msg) else failures = failures + 1; print("FAIL " .. msg) end
end

local A = {}
local P = { A = A, json = { null = {} }, reject = function(code, msg) error(code .. ": " .. msg, 0) end }
local R = assert(loadfile(REPO .. "/tools/bridge/route.lua"))(P)

-- solve_puzzle's target (full 4242, Union Cave B1F): the ladder at (3,11)
-- is a warp tile; it stays the target. A person's cell moves next door.
local people = { ["4,1"] = { sprite = "SPRITE_CHUCK" } }
function A.npcAt(_, x, y) return people[x .. "," .. y] end
function A.standableNear(_, x, y) return x, y + 1 end
local ladder = R.puzzleGoal({}, { x = 3, y = 11 })
check(ladder.x == 3 and ladder.y == 11, ("a warp tile stays the puzzle target (%d,%d)"):format(ladder.x, ladder.y))
local chuck = R.puzzleGoal({}, { x = 4, y = 1 })
check(chuck.x == 4 and chuck.y == 2, ("a person's cell moves to a free cell next to it (%d,%d)"):format(chuck.x, chuck.y))
check(R.puzzleGoal({}, nil) == nil, "no goal, no target")

-- trainersOnWalk: the trainers whose sight the walk cannot steer round.
-- A corridor W wide and H tall, all land; a trainer at (3,0) with sight 3.
local Npc = { STANDING_DOWN = 6, STANDING_LEFT = 8, SPINRANDOM_FAST = 10 }
function A.moveFacing(m)
  if m == Npc.STANDING_DOWN then return "down" elseif m == Npc.STANDING_LEFT then return "left" end
  return "any"
end
function A.eventById() return false end
function A.trainerInfo() return { name = "SAILOR KENT", levels = { 28 } } end
P.game = function() return {} end
P.logic = { trainerPreview = function(info) return { levels = info.levels, vanilla_levels = info.levels } end,
  require = function(name) return assert(loadfile(REPO .. "/mod/" .. name:gsub("%.", "/") .. ".lua"))() end }
local function corridor(h, movement)
  return {
    info = { M = { width = 7, classAt = function(x, y) return (x >= 0 and x < 7 and y >= 0 and y < h) and "land" or nil end } },
    maps = { M = { objects = { { x = 3, y = 0, sight = 3, movement = movement, trainer = { event = 1, class = 1, member = 1 } } } } },
  }
end
local seen = R.trainersOnWalk(corridor(5, Npc.SPINRANDOM_FAST), "M", 0, 2, 6, 2)
check(#seen == 0, "a spinner's lines can be walked round (row 4 is clear): not listed (" .. #seen .. ")")
seen = R.trainersOnWalk(corridor(4, Npc.SPINRANDOM_FAST), "M", 0, 2, 6, 2)
check(#seen == 1 and seen[1].name == "SAILOR KENT" and seen[1].facing == "any",
  "a spinner whose column fills the corridor is listed")
seen = R.trainersOnWalk(corridor(4, Npc.STANDING_LEFT), "M", 0, 2, 6, 2)
check(#seen == 0, "a trainer standing facing left never sees the column below it")
seen = R.trainersOnWalk(corridor(4, Npc.STANDING_DOWN), "M", 0, 2, 6, 2)
check(#seen == 1, "one standing facing down does (Sailor Kent, Lighthouse 4F, over the only way to the stairs)")

-- keyAreaMissing: what a key area's own requirement lacks
local TAKEOVER_ONLY = { any = { { none = "TAKEOVER" }, "CLEARED_RADIO_TOWER" } }
local miss = R.keyAreaMissing({ req = TAKEOVER_ONLY }, { TAKEOVER = true })
check(#miss == 1 and miss[1] == "CLEARED_RADIO_TOWER", "RADIO_CARD during the takeover misses CLEARED_RADIO_TOWER")
miss = R.keyAreaMissing({ req = { none = "HELP_LANCE" } }, { HELP_LANCE = true })
check(#miss == 1 and miss[1] == "not HELP_LANCE", "a gate that only closes is named as it reads (" .. tostring(miss[1]) .. ")")

print(failures == 0 and "bridge_route_test: all passed" or ("bridge_route_test: " .. failures .. " failed"))
os.exit(failures == 0 and 0 or 1)
