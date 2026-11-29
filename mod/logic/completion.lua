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
-- HallOfFame.asm clears it, so "Red beaten" is EVENT_RED_IN_MT_SILVER set
-- after the Hall of Fame: `flag` plus `after`.
--
-- Pure data plus one function; no engine access. The mod and the AI bridge
-- read flags their own way and pass a getFlag(name) -> boolean.

local Completion = {}

Completion.items = {
  { id = "FALKNER", label = "Falkner", region = "johto", flag = "EVENT_BEAT_FALKNER", script = "VioletGym.asm", keyArea = "FALKNER" },
  { id = "BUGSY", label = "Bugsy", region = "johto", flag = "EVENT_BEAT_BUGSY", script = "AzaleaGym.asm", keyArea = "BUGSY" },
  { id = "WHITNEY", label = "Whitney", region = "johto", flag = "EVENT_BEAT_WHITNEY", script = "GoldenrodGym.asm", keyArea = "WHITNEY" },
  { id = "MORTY", label = "Morty", region = "johto", flag = "EVENT_BEAT_MORTY", script = "EcruteakGym.asm", keyArea = "MORTY" },
  { id = "CHUCK", label = "Chuck", region = "johto", flag = "EVENT_BEAT_CHUCK", script = "CianwoodGym.asm", keyArea = "CHUCK" },
  { id = "JASMINE", label = "Jasmine", region = "johto", flag = "EVENT_BEAT_JASMINE", script = "OlivineGym.asm", keyArea = "JASMINE" },
  { id = "PRYCE", label = "Pryce", region = "johto", flag = "EVENT_BEAT_PRYCE", script = "MahoganyGym.asm", keyArea = "PRYCE" },
  { id = "CLAIR", label = "Clair", region = "johto", flag = "EVENT_BEAT_CLAIR", script = "BlackthornGym1F.asm", keyArea = "CLAIR" },
  { id = "BROCK", label = "Brock", region = "kanto", flag = "EVENT_BEAT_BROCK", script = "PewterGym.asm", keyArea = "BROCK" },
  { id = "MISTY", label = "Misty", region = "kanto", flag = "EVENT_BEAT_MISTY", script = "CeruleanGym.asm", keyArea = "MISTY" },
  { id = "LT_SURGE", label = "Lt. Surge", region = "kanto", flag = "EVENT_BEAT_LTSURGE", script = "VermilionGym.asm", keyArea = "SURGE" },
  { id = "ERIKA", label = "Erika", region = "kanto", flag = "EVENT_BEAT_ERIKA", script = "CeladonGym.asm", keyArea = "ERIKA" },
  { id = "JANINE", label = "Janine", region = "kanto", flag = "EVENT_BEAT_JANINE", script = "FuchsiaGym.asm", keyArea = "JANINE" },
  { id = "SABRINA", label = "Sabrina", region = "kanto", flag = "EVENT_BEAT_SABRINA", script = "SaffronGym.asm", keyArea = "SABRINA" },
  { id = "BLAINE", label = "Blaine", region = "kanto", flag = "EVENT_BEAT_BLAINE", script = "SeafoamGym.asm", keyArea = "BLAINE" },
  { id = "BLUE", label = "Blue", region = "kanto", flag = "EVENT_BEAT_BLUE", script = "ViridianGym.asm", keyArea = "BLUE" },
  { id = "WILL", label = "Will", region = "league", flag = "EVENT_BEAT_ELITE_4_WILL", script = "WillsRoom.asm", keyArea = "ELITE_FOUR" },
  { id = "KOGA", label = "Koga", region = "league", flag = "EVENT_BEAT_ELITE_4_KOGA", script = "KogasRoom.asm", keyArea = "ELITE_FOUR" },
  { id = "BRUNO", label = "Bruno", region = "league", flag = "EVENT_BEAT_ELITE_4_BRUNO", script = "BrunosRoom.asm", keyArea = "ELITE_FOUR" },
  { id = "KAREN", label = "Karen", region = "league", flag = "EVENT_BEAT_ELITE_4_KAREN", script = "KarensRoom.asm", keyArea = "ELITE_FOUR" },
  { id = "LANCE", label = "Champion Lance", region = "league", flag = "EVENT_BEAT_CHAMPION_LANCE", script = "LancesRoom.asm", keyArea = "ELITE_FOUR" },
  { id = "RED", label = "Red", region = "league", flag = "EVENT_RED_IN_MT_SILVER", after = "EVENT_BEAT_ELITE_FOUR",
    script = "SilverCaveRoom3.asm (disappear SILVERCAVEROOM3_RED)", keyArea = "RED" },
}

-- Every flag name the list reads (for a bridge or a test).
function Completion.flags()
  local out, seen = {}, {}
  for _, item in ipairs(Completion.items) do
    for _, f in ipairs({ item.flag, item.after }) do
      if f and not seen[f] then seen[f] = true; out[#out + 1] = f end
    end
  end
  return out
end

-- getFlag(name) -> boolean. Returns { done, total, complete, items = { { id, label, region, done } } }.
function Completion.evaluate(getFlag)
  local out, done = {}, 0
  for _, item in ipairs(Completion.items) do
    local ok = getFlag(item.flag) == true
    if ok and item.after then ok = getFlag(item.after) == true end
    if ok then done = done + 1 end
    out[#out + 1] = { id = item.id, label = item.label, region = item.region, done = ok }
  end
  return { done = done, total = #Completion.items, complete = done == #Completion.items, items = out }
end

-- First sphere at which each item is possible, from a sweep result
-- (logic/logic.lua): the sphere its key area is first collected in.
function Completion.spheres(result)
  local out = {}
  for _, item in ipairs(Completion.items) do
    out[#out + 1] = { id = item.id, label = item.label, sphere = result.firstSphere[item.keyArea] }
  end
  return out
end

return Completion
