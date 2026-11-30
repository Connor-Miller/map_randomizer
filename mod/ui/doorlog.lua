-- The door log (ADR 0015): every shuffled door the player has gone through,
-- kept per save, and the DOORS page built from it. Pure Lua.
--
-- Stored as a list of door ids (logic/doors.lua: "MAP#warpIndex"), the side
-- the player went through first, one per pair: going back through the
-- partner adds nothing, since doors pair two-way. The pairing itself comes
-- from the save's layout, so the log stays small (at most one id per pair).

local DoorLog = {}

local function pairKey(a, b)
  if a < b then return a .. "|" .. b end
  return b .. "|" .. a
end

-- index = { [pairKey] = true } for a stored list
function DoorLog.index(list, layout)
  local idx = {}
  for _, d in ipairs(list or {}) do
    local t = layout and layout[d]
    if t then idx[pairKey(d, t)] = true end
  end
  return idx
end

-- Record that the player went through `door` (paired with `target`).
-- Returns true when the pair is new.
function DoorLog.add(list, idx, door, target)
  if type(door) ~= "string" or type(target) ~= "string" then return false end
  local k = pairKey(door, target)
  if idx[k] then return false end
  idx[k] = true
  list[#list + 1] = door
  return true
end

function DoorLog.mapOf(doorId)
  return (tostring(doorId):match("^(.-)#"))
end

-- A map id as a short readable name: "VIOLET_POKECENTER_1F" -> "VIOLET CENTER".
local SHORT = {
  { "_POKECENTER_1F$", "_CENTER" }, { "_POKECENTER_2F$", "_CENTER 2F" },
  { "POKEMON", "PKMN" }, { "RUINS_OF_ALPH", "RUINS" }, { "_SPEECH_HOUSE", "_HOUSE" },
  { "UNDERGROUND", "UNDERGR" }, { "_ENTRANCE", "_ENTR" }, { "NATIONAL_PARK", "NATL PARK" },
  { "TEAM_ROCKET_BASE", "ROCKET BASE" }, { "OLIVINE_LIGHTHOUSE", "LIGHTHOUSE" },
}
function DoorLog.mapName(mapId, width)
  local s = tostring(mapId or "?")
  for _, r in ipairs(SHORT) do s = s:gsub(r[1], r[2]) end
  s = s:gsub("_", " ")
  width = width or 18
  if #s > width then s = s:sub(1, width - 1):gsub("%s+$", "") .. "." end
  return s
end

-- The DOORS page as lines: area headers and two lines per door,
--   { text, header = true } / { text } ...
-- Each logged pair is listed under both of its maps' areas (once when they
-- share one), so a door is found from either side.
--   area(mapId) -> area name (a landmark: "VIOLET CITY"), or nil
function DoorLog.lines(list, layout, area, width)
  width = width or 18
  local groups, order = {}, {}
  local function put(g, from, to)
    g = g or "ELSEWHERE"
    local grp = groups[g]
    if not grp then grp = {}; groups[g] = grp; order[#order + 1] = g end
    grp[#grp + 1] = { from = from, to = to }
  end
  for _, d in ipairs(list or {}) do
    local t = layout and layout[d]
    if t then
      local a, b = DoorLog.mapOf(d), DoorLog.mapOf(t)
      local ga, gb = area(a), area(b)
      put(ga, a, b)
      if gb ~= ga then put(gb, b, a) end
    end
  end
  table.sort(order)
  local lines = {}
  for _, g in ipairs(order) do
    lines[#lines + 1] = { text = DoorLog.mapName(g, width), header = true }
    local grp = groups[g]
    table.sort(grp, function(x, y)
      if x.from ~= y.from then return x.from < y.from end
      return x.to < y.to
    end)
    for _, e in ipairs(grp) do
      lines[#lines + 1] = { text = DoorLog.mapName(e.from, width) }
      lines[#lines + 1] = { text = " →" .. DoorLog.mapName(e.to, width - 2) }
    end
  end
  return lines, #order
end

-- plain data for exports.doorLog
function DoorLog.export(list, layout)
  local doors, total = {}, 0
  for _, d in ipairs(list or {}) do
    local t = layout and layout[d]
    if t then
      doors[#doors + 1] = { from = d, to = t, fromMap = DoorLog.mapOf(d), toMap = DoorLog.mapOf(t) }
    end
  end
  for a, b in pairs(layout or {}) do if a < b then total = total + 1 end end
  return { found = #doors, total = total, doors = doors }
end

return DoorLog
