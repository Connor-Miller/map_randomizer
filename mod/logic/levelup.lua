-- One level up, the way the cart's Rare Candy does it (ADR 0012), plus the
-- experience curve. Pure table math over a native party record and the
-- player's own `pokemon` table; nothing ROM-derived lives here.
--
--   LevelUp.expAt(pokemon, species, level)  -> experience at the start of
--     `level` (CalcExpAtLevel over the species' growth rate)
--   LevelUp.stats(baseStats, dvs, level, statExp) -> the six stats
--     (CalcMonStats, engine/pokemon/move_mon.asm)
--   LevelUp.raise(mon, pokemon) -> { level, learned = { move ids } } or nil
--     at Lv 100. RareCandyEffect (engine/items/item_effects.asm): level + 1,
--     experience set to the new level's threshold, stats recomputed, the
--     current HP raised by the max-HP gain, happiness +GAINLEVEL. `learned`
--     is the level-up moves at exactly the new level, for the caller to
--     offer (the engine's own learn-move and evolution flow).
--   LevelUp.setLevel(mon, pokemon, level) -> true when it changed the mon.
--     Puts a mon at `level` the way RetrieveBreedmon builds one: experience
--     at the level's threshold, stats from CalcMonStats over the mon's own
--     DVs and stat experience, full HP. Moves, item, happiness are kept.

local LevelUp = {}

LevelUp.MAX_LEVEL = 100
-- data/events/happiness_changes.asm, row 01 "Gained a level": by tier
-- (happiness < 100, < 200, else)
LevelUp.HAPPINESS_GAINLEVEL = { 5, 3, 2 }

local ALIAS = { FARFETCHD = "FARFETCH_D", MR_MIME = "MR__MIME" }
local function def(pokemon, sp) return pokemon and (pokemon[sp] or pokemon[ALIAS[sp] or ""]) end

function LevelUp.expAt(pokemon, species, level)
  local d = def(pokemon, species)
  local rows = pokemon and pokemon.growthRates
  local g = d and rows and rows[d.growthRate]
  local n = level
  if not g then return n * n * n end
  local v = math.floor((g.numerator or 1) * n * n * n / (g.denominator or 1))
    + (g.squared or 0) * n * n + (g.linear or 0) * n - (g.constant or 0)
  return math.max(0, v)
end

local function bonus(statExp)
  return math.floor(math.min(255, math.ceil(math.sqrt(math.max(0, statExp or 0)))) / 4)
end
local function stat(base, dv, level, se)
  return math.floor((((base or 1) * 2 + (dv or 0) * 2 + bonus(se)) * level) / 100) + 5
end

function LevelUp.stats(baseStats, dvs, level, statExp)
  baseStats, dvs, statExp = baseStats or {}, dvs or {}, statExp or {}
  local spc = dvs.special or dvs.specialAttack or dvs.specialDefense
  local function low(v) return (v or 0) % 2 end
  local hpDv = low(dvs.attack) * 8 + low(dvs.defense) * 4 + low(dvs.speed) * 2 + low(spc)
  return {
    hp = math.floor((((baseStats.hp or 1) * 2 + hpDv * 2 + bonus(statExp.hp)) * level) / 100) + level + 10,
    attack = stat(baseStats.attack, dvs.attack, level, statExp.attack),
    defense = stat(baseStats.defense, dvs.defense, level, statExp.defense),
    speed = stat(baseStats.speed, dvs.speed, level, statExp.speed),
    specialAttack = stat(baseStats.specialAttack, spc, level, statExp.special or statExp.specialAttack),
    specialDefense = stat(baseStats.specialDefense, spc, level, statExp.special or statExp.specialDefense),
  }
end

function LevelUp.raise(mon, pokemon)
  if type(mon) ~= "table" or mon.isEgg then return nil end
  local level = mon.level or 1
  if level >= LevelUp.MAX_LEVEL then return nil end
  local d = def(pokemon, mon.species)
  local newLevel = level + 1
  mon.level = newLevel
  mon.experience = LevelUp.expAt(pokemon, mon.species, newLevel)
  if d and d.baseStats then
    local previousMax = mon.maxHp or (mon.stats and mon.stats.hp) or 1
    local s = LevelUp.stats(d.baseStats, mon.dvs, newLevel, mon.statExp)
    mon.stats = s
    mon.maxHp = s.hp
    mon.hp = (mon.hp or previousMax) + (s.hp - previousMax)
  end
  local h = mon.happiness or 0
  local tier = h < 100 and 1 or (h < 200 and 2 or 3)
  mon.happiness = math.min(255, h + LevelUp.HAPPINESS_GAINLEVEL[tier])
  local learned = {}
  for _, e in ipairs(d and d.levelMoves or {}) do
    if e.level == newLevel then learned[#learned + 1] = e.move end
  end
  return { level = newLevel, learned = learned }
end

function LevelUp.setLevel(mon, pokemon, level)
  if type(mon) ~= "table" or mon.isEgg or not level or mon.level == level then return false end
  local d = def(pokemon, mon.species)
  if not (d and d.baseStats) then return false end
  mon.level = level
  mon.experience = LevelUp.expAt(pokemon, mon.species, level)
  local s = LevelUp.stats(d.baseStats, mon.dvs, level, mon.statExp)
  mon.stats = s
  mon.maxHp = s.hp
  mon.hp = s.hp
  return true
end

return LevelUp
