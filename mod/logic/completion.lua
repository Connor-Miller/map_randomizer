-- Completion: what a finished run has beaten, in any order. Separate from
-- the logic gates (the logic never requires badges before the league or Red;
-- the cart does not either, past the Victory Road Gate).
--
-- A run is complete when all 16 gym leaders, the four Elite Four members,
-- Champion Lance and Red are beaten. Each item names the pret event flag the
-- winning script sets (verified against pokecrystal constants/event_flags.asm
-- and the `setevent` in the map named in `script`).
--
-- Red has no EVENT_BEAT_RED: SilverCaveRoom3.asm's Red script ends with
-- `disappear SILVERCAVEROOM3_RED`, which sets that object's flag,
-- EVENT_RED_IN_MT_SILVER. InitializeEventsScript sets it at the start and
-- HallOfFame.asm clears it, but only AFTER it sets EVENT_BEAT_ELITE_FOUR, so
-- "both set" also holds inside the Hall of Fame, before Red was ever there
-- (full 4242: the sticky record took RED there, the cap went away and the
-- Super Candy refused). So RED is an `event` item: it is never read off the
-- flags as they stand (evaluate, record), only recorded on the transition
-- itself, the `flag` going from clear to set while `after` is set and the
-- player stands on `map` (Completion.transition). Of the 22 flags it is the
-- only one InitializeEventsScript sets (checked against initial_events).
--
-- Completion.repair drops a RED record an older build wrote (stored as
-- `true`) when the flags contradict it: Red beaten means EVENT_BEAT_ELITE_FOUR
-- (never cleared) and EVENT_RED_IN_MT_SILVER (set by his `disappear`) both
-- set; after the Hall of Fame, EVENT_RED_IN_MT_SILVER clear means Red is
-- standing in Silver Cave. Records this build writes are "event" and are
-- never dropped: a league rematch's Hall of Fame clears the flag again and
-- brings Red back for a rematch, and Red stays beaten once.
--
-- Scopes (ADR 0007): "full" (default) is all 22. "johto" is the 13 battles of
-- a run that ends at the league: the 8 Johto leaders, the Elite Four and
-- Lance (items with `johto = true`).
--
-- Pure data plus functions; no engine access. The mod and the AI bridge read
-- flags their own way and pass a getFlag(name) -> boolean. API:
--   Completion.items                    the full list (unchanged)
--   Completion.list(scope)              the items in a scope
--   Completion.flags(scope)             every flag name the scope reads
--   Completion.evaluate(getFlag, scope, stored?)
--                                       { done, total, complete, scope, items }
--     stored: the sticky record { [id] = true } (exports.completed); an item
--     is done when its flags hold now OR it is in the record. Without it the
--     result is the live flags alone, as before.
--   Completion.record(stored, getFlag)  -> stored', newly: adds every item
--     whose flags hold now (any scope, event items excepted) to a copy of
--     `stored`; `newly` lists the ids added
--   Completion.transition(stored, getFlag, was, mapId) -> stored', newly:
--     `was` maps flag names to their value before the change; an event item
--     whose flag went from clear to set, with `after` set and the player on
--     its `map`, is added as "event"
--   Completion.repair(stored, getFlag) -> stored', dropped: drops an older
--     build's event-item record (`true`) the flags contradict
--   `stored` may be a set { [id] = true|"event" } or a list of ids
--   (exports.completed).
--
-- Sticky because the league's flags do not stay set: entering Indigo
-- Plateau's Pokemon Center 1F (IndigoPlateauPokecenter1FPrepareElite4Callback,
-- MAPCALLBACK_NEWMAP, every entry, a whiteout landing there included) clears
-- EVENT_BEAT_ELITE_4_WILL/KOGA/BRUNO/KAREN and EVENT_BEAT_CHAMPION_LANCE so
-- the league can be fought again. EVENT_BEAT_ELITE_FOUR (HallOfFame.asm) and
-- the gym leaders' flags are never cleared. So "beaten" means beaten at least
-- once, and the mod keeps the record per save.
--   Completion.spheres(result, scope)   first sphere each item is possible
-- `scope` defaults to "full" everywhere, so the old two-argument-free calls
-- keep working.

local Completion = {}

Completion.items = {
  { id = "FALKNER", johto = true, label = "Falkner", region = "johto", flag = "EVENT_BEAT_FALKNER", script = "VioletGym.asm", keyArea = "FALKNER" },
  { id = "BUGSY", johto = true, label = "Bugsy", region = "johto", flag = "EVENT_BEAT_BUGSY", script = "AzaleaGym.asm", keyArea = "BUGSY" },
  { id = "WHITNEY", johto = true, label = "Whitney", region = "johto", flag = "EVENT_BEAT_WHITNEY", script = "GoldenrodGym.asm", keyArea = "WHITNEY" },
  { id = "MORTY", johto = true, label = "Morty", region = "johto", flag = "EVENT_BEAT_MORTY", script = "EcruteakGym.asm", keyArea = "MORTY" },
  { id = "CHUCK", johto = true, label = "Chuck", region = "johto", flag = "EVENT_BEAT_CHUCK", script = "CianwoodGym.asm", keyArea = "CHUCK" },
  { id = "JASMINE", johto = true, label = "Jasmine", region = "johto", flag = "EVENT_BEAT_JASMINE", script = "OlivineGym.asm", keyArea = "JASMINE" },
  { id = "PRYCE", johto = true, label = "Pryce", region = "johto", flag = "EVENT_BEAT_PRYCE", script = "MahoganyGym.asm", keyArea = "PRYCE" },
  { id = "CLAIR", johto = true, label = "Clair", region = "johto", flag = "EVENT_BEAT_CLAIR", script = "BlackthornGym1F.asm", keyArea = "CLAIR" },
  { id = "BROCK", label = "Brock", region = "kanto", flag = "EVENT_BEAT_BROCK", script = "PewterGym.asm", keyArea = "BROCK" },
  { id = "MISTY", label = "Misty", region = "kanto", flag = "EVENT_BEAT_MISTY", script = "CeruleanGym.asm", keyArea = "MISTY" },
  { id = "LT_SURGE", label = "Lt. Surge", region = "kanto", flag = "EVENT_BEAT_LTSURGE", script = "VermilionGym.asm", keyArea = "SURGE" },
  { id = "ERIKA", label = "Erika", region = "kanto", flag = "EVENT_BEAT_ERIKA", script = "CeladonGym.asm", keyArea = "ERIKA" },
  { id = "JANINE", label = "Janine", region = "kanto", flag = "EVENT_BEAT_JANINE", script = "FuchsiaGym.asm", keyArea = "JANINE" },
  { id = "SABRINA", label = "Sabrina", region = "kanto", flag = "EVENT_BEAT_SABRINA", script = "SaffronGym.asm", keyArea = "SABRINA" },
  { id = "BLAINE", label = "Blaine", region = "kanto", flag = "EVENT_BEAT_BLAINE", script = "SeafoamGym.asm", keyArea = "BLAINE" },
  { id = "BLUE", label = "Blue", region = "kanto", flag = "EVENT_BEAT_BLUE", script = "ViridianGym.asm", keyArea = "BLUE" },
  { id = "WILL", johto = true, label = "Will", region = "league", flag = "EVENT_BEAT_ELITE_4_WILL", script = "WillsRoom.asm", keyArea = "ELITE_FOUR" },
  { id = "KOGA", johto = true, label = "Koga", region = "league", flag = "EVENT_BEAT_ELITE_4_KOGA", script = "KogasRoom.asm", keyArea = "ELITE_FOUR" },
  { id = "BRUNO", johto = true, label = "Bruno", region = "league", flag = "EVENT_BEAT_ELITE_4_BRUNO", script = "BrunosRoom.asm", keyArea = "ELITE_FOUR" },
  { id = "KAREN", johto = true, label = "Karen", region = "league", flag = "EVENT_BEAT_ELITE_4_KAREN", script = "KarensRoom.asm", keyArea = "ELITE_FOUR" },
  { id = "LANCE", johto = true, label = "Champion Lance", region = "league", flag = "EVENT_BEAT_CHAMPION_LANCE", script = "LancesRoom.asm", keyArea = "ELITE_FOUR" },
  { id = "RED", label = "Red", region = "league", flag = "EVENT_RED_IN_MT_SILVER", after = "EVENT_BEAT_ELITE_FOUR",
    event = true, map = "SILVER_CAVE_ROOM_3",
    script = "SilverCaveRoom3.asm (disappear SILVERCAVEROOM3_RED)", keyArea = "RED" },
}

Completion.SCOPES = { "full", "johto" }

function Completion.list(scope)
  scope = scope or "full"
  if scope == "full" then return Completion.items end
  assert(scope == "johto", "unknown scope " .. tostring(scope))
  local out = {}
  for _, item in ipairs(Completion.items) do
    if item.johto then out[#out + 1] = item end
  end
  return out
end

-- Every flag name the scope's list reads (for a bridge or a test).
function Completion.flags(scope)
  local out, seen = {}, {}
  for _, item in ipairs(Completion.list(scope)) do
    for _, f in ipairs({ item.flag, item.after }) do
      if f and not seen[f] then seen[f] = true; out[#out + 1] = f end
    end
  end
  return out
end

-- getFlag(name) -> boolean. Returns { done, total, complete, scope,
-- items = { { id, label, region, done } } }.
local function live(getFlag, item)
  if item.event then return false end
  local ok = getFlag(item.flag) == true
  if ok and item.after then ok = getFlag(item.after) == true end
  return ok
end

-- a set { id = value } from a set or a list of ids
local function asSet(stored)
  local out = {}
  if type(stored) ~= "table" then return out end
  for k, v in pairs(stored) do
    if type(k) == "number" and type(v) == "string" then out[v] = true
    elseif type(k) == "string" and v then out[k] = v end
  end
  return out
end
Completion.asSet = asSet

function Completion.transition(stored, getFlag, was, mapId)
  local out, newly = asSet(stored), {}
  for _, item in ipairs(Completion.items) do
    if item.event and not out[item.id] and was and was[item.flag] == false
        and getFlag(item.flag) == true and (not item.after or getFlag(item.after) == true)
        and (not item.map or mapId == item.map) then
      out[item.id] = "event"
      newly[#newly + 1] = item.id
    end
  end
  return out, newly
end

function Completion.repair(stored, getFlag)
  local out, dropped = asSet(stored), {}
  for _, item in ipairs(Completion.items) do
    if item.event and out[item.id] == true then
      local holds = getFlag(item.flag) == true and (not item.after or getFlag(item.after) == true)
      if not holds then
        out[item.id] = nil
        dropped[#dropped + 1] = item.id
      end
    end
  end
  return out, dropped
end

function Completion.record(stored, getFlag)
  local out, newly = asSet(stored), {}
  for _, item in ipairs(Completion.items) do
    if not out[item.id] and live(getFlag, item) then
      out[item.id] = true
      newly[#newly + 1] = item.id
    end
  end
  return out, newly
end

function Completion.evaluate(getFlag, scope, stored)
  scope = scope or "full"
  local out, done = {}, 0
  local list = Completion.list(scope)
  local set = asSet(stored)
  for _, item in ipairs(list) do
    local ok = live(getFlag, item) or (set[item.id] and true or false)
    if ok then done = done + 1 end
    out[#out + 1] = { id = item.id, label = item.label, region = item.region, done = ok }
  end
  return { done = done, total = #list, complete = done == #list, scope = scope, items = out }
end

-- First sphere at which each item is possible, from a sweep result
-- (logic/logic.lua): the sphere its key area is first collected in.
function Completion.spheres(result, scope)
  local out = {}
  for _, item in ipairs(Completion.list(scope)) do
    out[#out + 1] = { id = item.id, label = item.label, sphere = result.firstSphere[item.keyArea] }
  end
  return out
end

return Completion
