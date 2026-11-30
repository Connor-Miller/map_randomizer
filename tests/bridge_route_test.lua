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

print(failures == 0 and "bridge_route_test: all passed" or ("bridge_route_test: " .. failures .. " failed"))
os.exit(failures == 0 and 0 or 1)
