-- Catching and HM users, from the player's own species and encounter data.
--
-- A field move needs the HM (or TM), the badge, and a party Pokemon that can
-- learn it. Who can learn it (HM_USER_<MOVE>):
--   * the starter: when every starter's family learns it (the player may pick
--     any of the three, so the intersection), or
--   * CAN_CATCH plus a reachable encounter of a species whose family learns it.
-- A family is the species and what it reaches by level, stat or happiness
-- evolution (no items, no trades). Time of day is ignored: every slot of every
-- time counts.
--
-- Encounter sources are optional key areas (they never gate beatability by
-- themselves). One per map and method:
--   grass  land regions with an encounter tile; in CAVE/DUNGEON maps every
--          land region (CanEncounterWildMon skips the grass check there)
--   water  the map's water regions (being on water already took SURF)
--   fish   water regions and the land regions beside them, per rod
--          (OLD_ROD / GOOD_ROD / SUPER_ROD), from the map's fish group
-- Each grants MON:<species> for every species in its table.
--
-- opts.hmFree (the hm_free option, ADR 0014): the seven HM field moves need
-- only the HM and the badge (the mod lets any party mon use them), so
-- <NAME> drops HM_USER_<MOVE>. HM_USER_<MOVE> is still derived (drivers and
-- learnerSources read it), and ROCK_SMASH, a TM, still needs a learner.

local req = ...
if type(req) ~= "function" then req = require end

local Catch = {}

-- CheckGrassCollision's land rows (the water row is handled by `water`)
local GRASS = { [0x08] = true, [0x14] = true, [0x18] = true, [0x28] = true,
  [0x48] = true, [0x49] = true, [0x4a] = true, [0x4b] = true, [0x4c] = true }
local function isIce(c) return c == 0x23 or c == 0x2b end
local FAMILY_METHODS = { EVOLVE_LEVEL = true, EVOLVE_STAT = true, EVOLVE_HAPPINESS = true }

local function sortedKeys(t)
  local out = {}
  for k in pairs(t) do out[#out + 1] = k end
  table.sort(out)
  return out
end

-- species -> set of species in its family (itself and its evolutions)
local function families(pokemon)
  local memo = {}
  local function family(sp, seen)
    if memo[sp] then return memo[sp] end
    seen = seen or {}
    local out = { [sp] = true }
    seen[sp] = true
    local def = pokemon[sp]
    for _, ev in ipairs(def and def.evolutions or {}) do
      if FAMILY_METHODS[ev.method] and ev.into and not seen[ev.into] then
        for s in pairs(family(ev.into, seen)) do out[s] = true end
      end
    end
    memo[sp] = out
    return out
  end
  return family
end

-- Builds the optional sources and the HM_USER rules.
--   maps, info, nodeOf : as in logic/world.lua
--   data               : { pokemon = ..., encounters = ... } (cache shapes)
--   catalog            : needs catalog.starters and catalog.fieldMoves
-- Returns { sources = { key-area records }, derived = { name -> req },
--           learners = { MOVE -> sorted species list } }
-- skipMaps: maps out of scope (no source there)
-- the field moves hm_free frees (FLASH is not modelled in the logic)
Catch.HM_FREE = { CUT = true, FLY = true, SURF = true, STRENGTH = true, FLASH = true, WHIRLPOOL = true,
  WATERFALL = true }

function Catch.build(maps, info, nodeOf, data, catalog, skipMaps, opts)
  skipMaps = skipMaps or {}
  local hmFree = opts and opts.hmFree == true
  local pokemon = assert(data and data.pokemon, "catch: species data (pokemon) is missing")
  local encounters = assert(data and data.encounters, "catch: encounter data is missing")
  local family = families(pokemon)

  local function learns(sp, move)
    for s in pairs(family(sp)) do
      local def = pokemon[s]
      for _, m in ipairs(def and def.tmhm or {}) do
        if m == move then return true end
      end
    end
    return false
  end

  local sources, seenSpecies = {}, {}
  local function speciesOf(slotsByTime)
    local set = {}
    if slotsByTime[1] then
      for _, s in ipairs(slotsByTime) do if s.species then set[s.species] = true end end
    else
      for _, time in ipairs(sortedKeys(slotsByTime)) do
        for _, s in ipairs(slotsByTime[time]) do if s.species then set[s.species] = true end end
      end
    end
    local list = sortedKeys(set)
    for _, sp in ipairs(list) do seenSpecies[sp] = true end
    return list
  end
  local function grantsFor(list)
    local g = {}
    for i, sp in ipairs(list) do g[i] = "MON:" .. sp end
    return g
  end
  local function add(id, map, nodes, r, list)
    if #nodes == 0 or #list == 0 then return end
    table.sort(nodes)
    sources[#sources + 1] = { id = id, map = map, nodes = nodes, req = r, grants = grantsFor(list),
      optional = true, species = list }
  end

  for _, mapId in ipairs(sortedKeys(maps)) do
    local def, mi = maps[mapId], info[mapId]
    if mi and nodeOf[mapId] and not skipMaps[mapId] then
      local cave = def.environment == "CAVE" or def.environment == "DUNGEON"
      -- which land regions roll grass encounters, which are water, which border water
      local grassRegion, waterRegion, shoreRegion = {}, {}, {}
      for y = 0, mi.height - 1 do
        for x = 0, mi.width - 1 do
          local cl = mi.classAt(x, y)
          local r = mi.regionOf(x, y)
          if r and cl == "land" then
            local c = mi.collAt(x, y)
            if (cave and not isIce(c)) or GRASS[c % 256] then grassRegion[r] = true end
          elseif r and (cl == "water" or cl == "current") then
            waterRegion[r] = true
          end
        end
      end
      for _, e in ipairs(mi.edges) do
        if e.tag == "SURF" and mi.regions[e.from].kind == "land" then shoreRegion[e.from] = true end
      end
      local function nodesOf(set)
        local out = {}
        for r in pairs(set) do out[#out + 1] = nodeOf[mapId][r] end
        return out
      end
      local grass = encounters.grass and encounters.grass[mapId]
      if grass and grass.slots then
        add("GRASS:" .. mapId, mapId, nodesOf(grassRegion), "CAN_CATCH", speciesOf(grass.slots))
      end
      local water = encounters.water and encounters.water[mapId]
      if water and water.slots then
        add("WATER:" .. mapId, mapId, nodesOf(waterRegion), "CAN_CATCH", speciesOf(water.slots))
      end
      local group = def.fishGroup and encounters.fishGroups and encounters.fishGroups[def.fishGroup]
      if group and next(waterRegion) then
        local fishNodes = nodesOf(waterRegion)
        for r in pairs(shoreRegion) do fishNodes[#fishNodes + 1] = nodeOf[mapId][r] end
        for _, rod in ipairs({ { "old", "OLD_ROD" }, { "good", "GOOD_ROD" }, { "super", "SUPER_ROD" } }) do
          local list = group[rod[1]]
          if type(list) == "table" then
            local copy = {}
            for i, n in ipairs(fishNodes) do copy[i] = n end
            add("FISH_" .. rod[2] .. ":" .. mapId, mapId, copy, { "CAN_CATCH", rod[2] }, speciesOf(list))
          end
        end
      end
    end
  end

  -- HM_USER rules
  local derived, learnersOut = {}, {}
  local catchable = sortedKeys(seenSpecies)
  for _, name in ipairs(sortedKeys(catalog.fieldMoves or {})) do
    local fm = catalog.fieldMoves[name]
    local starterOk = #(catalog.starters or {}) > 0
    for _, sp in ipairs(catalog.starters or {}) do
      if not learns(sp, fm.move) then starterOk = false end
    end
    local options, learners = {}, {}
    for _, sp in ipairs(catchable) do
      if learns(sp, fm.move) then
        learners[#learners + 1] = sp
        options[#options + 1] = "MON:" .. sp
      end
    end
    learnersOut[fm.move] = learners
    local any = {}
    if starterOk then any[#any + 1] = "STARTER" end
    if #options > 0 then any[#any + 1] = { "CAN_CATCH", { any = options } } end
    derived["HM_USER_" .. fm.move] = #any > 0 and { any = any } or "NEVER"
    local need = { fm.item }
    if not (hmFree and Catch.HM_FREE[fm.move]) then need[#need + 1] = "HM_USER_" .. fm.move end
    if fm.badge then need[#need + 1] = fm.badge end
    derived[name] = need
  end
  return { sources = sources, derived = derived, learners = learnersOut }
end

-- For drivers: where the logic expects a field-move user to come from.
--   Catch.learnerSources(world, move, result?) ->
--     { starter = true|false, sources = { { species, map, method, source,
--       sphere? } } }
--   move: "WATERFALL", "SURF", ... (catalog.fieldMoves[*].move). `starter` is
--   true when every starter's family learns it. Each source is an encounter
--   table the logic counts (method "grass", "water", "fish OLD_ROD",
--   "fish GOOD_ROD", "fish SUPER_ROD") holding a species whose family learns
--   the move; `source` is its key area id (GRASS:<map>, ...). With a sweep
--   result (logic/logic.lua), `sphere` is the first sphere it is reached in,
--   and the list is sorted by it.
function Catch.learnerSources(world, move, result)
  local learners = world.learners and world.learners[move] or {}
  local want = {}
  for _, sp in ipairs(learners) do want[sp] = true end
  local out = {}
  for _, k in ipairs(world.keyAreas or {}) do
    if k.species and k.id:find(":") then
      local kind, map = k.id:match("^([%w_]+):(.+)$")
      local method = kind == "GRASS" and "grass" or kind == "WATER" and "water"
        or (kind and kind:find("^FISH_") and ("fish " .. kind:sub(6))) or kind
      for _, sp in ipairs(k.species) do
        if want[sp] then
          out[#out + 1] = { species = sp, map = map, method = method, source = k.id,
            sphere = result and ((result.sourceSphere and result.sourceSphere[k.id]) or (result.firstSphere and result.firstSphere[k.id])) or nil }
        end
      end
    end
  end
  table.sort(out, function(a, b)
    local sa, sb = a.sphere or math.huge, b.sphere or math.huge
    if sa ~= sb then return sa < sb end
    if a.map ~= b.map then return a.map < b.map end
    if a.method ~= b.method then return a.method < b.method end
    return a.species < b.species
  end)
  local starterOk = false
  local hm = world.derived and world.derived["HM_USER_" .. move]
  if type(hm) == "table" and hm.any then
    for _, alt in ipairs(hm.any) do if alt == "STARTER" then starterOk = true end end
  end
  return { starter = starterOk, sources = out }
end

return Catch
