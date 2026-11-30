-- Level scaling (ADR 0008). The logic stays access-only; this only changes
-- what a battle puts in front of the player, from the badges they hold at
-- the moment of the battle, so any order of play stays fair.
--
-- Everything here is numbers we author, with the pret source each one was
-- read from, plus pure functions. Species, learnsets and evolutions come from
-- the player's own `pokemon` table at runtime.
--
-- Previews for drivers (no RNG, nothing changes):
--   Scaling.preview("trainer", classId, party, badges, pokemon)
--     party:   { { species = "GIRAFARIG", level = 26 }, ... } (moves optional)
--     returns: { { species, level, moves? }, ... } in party order, exactly
--              what trainer.party will field at that badge count
--   Scaling.preview("wild", nil, rows, badges, pokemon)
--     rows:    an encounter table's slots { { species, level }, ... } (or nil)
--     returns: { { species, min, max }, ... } one per distinct species, fitted
--              at the band's centre (a species may evolve or devolve inside
--              the band; min/max are the levels a roll can take)
--   Scaling.preview("static", nil, rows, badges, pokemon)
--     rows:    { { species = "SUICUNE", level = 40 } } (a script's loadwildmon)
--     returns: { { species, level } }, what that battle fields (ADR 0010)
--   Scaling.staticLevel(species, badges) -> the same level
--   Scaling.wildBand(badges) -> { center, min, max } for any wild roll
--   Scaling.levelFor()       -> { [0..16] = { center, min, max, gymAce } }
-- `badges` is the count of the 16 gym-leader EVENT_BEAT_* flags set
-- (Scaling.BADGE_FLAGS); for a gym leader's own preview do not count his.

local Scaling = {}

-- Badge count -> typical wild / trainer level. Johto rows are the mean wild
-- level of the routes a vanilla player crosses holding that many badges
-- (pokecrystal data/wild/johto_grass.asm):
--   0  Routes 29-31, Sprout Tower, Dark Cave (Violet)        2.6-4.6  -> 4
--   1  Routes 32-33, Union Cave, Ilex Forest, Slowpoke Well   5.7-6.9  -> 6
--   2  Routes 34-35, National Park                          10.8-11.9  -> 11
--   3  Routes 37-39, Burned Tower                           14.4-16.0  -> 15
--   4  Route 42, Mt. Mortar                                 14.3-15.0  -> 16
--   5  Route 43, Lake of Rage                                    16.2  -> 18
--   6  Route 44, Ice Path                                   22.3-23.9  -> 22
--   7  Route 45, Dark Cave (Blackthorn), Whirl Islands      23.4-25.0  -> 25
--   8  Routes 26-27, Victory Road                           29.7-34.8  -> 31
-- Kanto's routes in Crystal are no guide (Route 1 is Lv 2-6, Route 17 is
-- 29-33, all after the League), so 9-16 ramp from Route 26/27 toward Route 28
-- and Mt. Silver (data/wild/kanto_grass.asm: Route 28 39-43, Silver Cave
-- 38.9-41.4 mean), staying under the Kanto gym aces below.
Scaling.CURVE = { [0] = 4, 6, 11, 15, 16, 18, 22, 25, 31, 33, 35, 36, 38, 39, 41, 42, 44 }
-- wild levels land in CURVE[k] +/- WILD_SPREAD
Scaling.WILD_SPREAD = 2

-- The ace (highest level) of the nth gym fought, n = 1..16. Johto: vanilla
-- leaders' aces sorted into the order a vanilla run meets them
-- (data/trainers/parties.asm: Falkner 9, Bugsy 16, Whitney 20, Morty 25,
-- Chuck 30, Pryce 31, Jasmine 35, Clair 40). Kanto (sorted, then kept above
-- Clair so the curve never falls): Janine 39 -> 41, Brock 44, Surge 46,
-- Erika 46 -> 47, Misty 47 -> 48, Sabrina 48 -> 49, Blaine 50, Blue 58.
Scaling.GYM_ACES = { 9, 16, 20, 25, 30, 31, 35, 40, 41, 44, 46, 47, 48, 49, 50, 58 }

-- trainer class id -> the badge it gives (its EVENT_BEAT_* flag counts as held)
Scaling.GYM_LEADERS = {
  FALKNER = "EVENT_BEAT_FALKNER", BUGSY = "EVENT_BEAT_BUGSY", WHITNEY = "EVENT_BEAT_WHITNEY",
  MORTY = "EVENT_BEAT_MORTY", CHUCK = "EVENT_BEAT_CHUCK", JASMINE = "EVENT_BEAT_JASMINE",
  PRYCE = "EVENT_BEAT_PRYCE", CLAIR = "EVENT_BEAT_CLAIR", BROCK = "EVENT_BEAT_BROCK",
  MISTY = "EVENT_BEAT_MISTY", LT_SURGE = "EVENT_BEAT_LTSURGE", ERIKA = "EVENT_BEAT_ERIKA",
  JANINE = "EVENT_BEAT_JANINE", SABRINA = "EVENT_BEAT_SABRINA", BLAINE = "EVENT_BEAT_BLAINE",
  BLUE = "EVENT_BEAT_BLUE",
}
-- the 16 flags that count as badges (constants/event_flags.asm)
Scaling.BADGE_FLAGS = {}
for _, f in pairs(Scaling.GYM_LEADERS) do Scaling.BADGE_FLAGS[#Scaling.BADGE_FLAGS + 1] = f end
table.sort(Scaling.BADGE_FLAGS)

-- League: ace = the last gym's ace (GYM_ACES[max(k, 1)]) + offset. With 8
-- badges that is Clair's 40, and the offsets give vanilla's league exactly:
-- Will 42, Koga 44, Bruno 46, Karen 47, Lance 50 (data/trainers/parties.asm).
-- Red's +23 gives 81 with 16 badges, his vanilla ace. Below 8 badges the
-- league stays a few levels above the gyms you could have beaten.
Scaling.LEAGUE = { WILL = 2, KOGA = 4, BRUNO = 6, KAREN = 7, CHAMPION = 10, RED = 23 }
-- Rivals: one level over the curve's trainer ace, like vanilla's rival
-- (Cherrygrove 5 at 0 badges, Azalea 16, Burned Tower 22, Goldenrod
-- Underground 32: a level or two above the routes around them).
Scaling.RIVAL_BONUS = 2
Scaling.RIVALS = { RIVAL1 = true, RIVAL2 = true }
-- The rival's encounters in vanilla order, with the badges a vanilla player
-- holds there: Cherrygrove 0, Azalea 1, Burned Tower 3, Goldenrod
-- Underground 7, Victory Road 8, Mt. Moon 8 (after the league), the Indigo
-- rematch 16. Member ids are <CLASS>_<n>_<RIVAL'S STARTER>
-- (RIVAL2_1_CHIKORITA). Below an encounter's badges the rival fields the
-- team of the latest encounter a player with those badges would have met
-- (ADR 0008 amendment): each team is the one before it plus new members, so
-- this drops members, it never adds any. At 0 badges that is the
-- counter-starter alone, so a shuffled Mt. Moon right after New Bark is a
-- Cherrygrove fight and no Normal-only starter meets a Gastly.
Scaling.RIVAL_CHAIN = {
  { class = "RIVAL1", n = 1, badges = 0 }, { class = "RIVAL1", n = 2, badges = 1 },
  { class = "RIVAL1", n = 3, badges = 3 }, { class = "RIVAL1", n = 4, badges = 7 },
  { class = "RIVAL1", n = 5, badges = 8 }, { class = "RIVAL2", n = 1, badges = 8 },
  { class = "RIVAL2", n = 2, badges = 16 },
}
-- ordinary trainers: ace one level over the routes around them
Scaling.TRAINER_BONUS = 1

Scaling.MIN_LEVEL, Scaling.MAX_LEVEL = 2, 100

local function clamp(v, lo, hi) if v < lo then return lo elseif v > hi then return hi end return v end
local function badgeIndex(k) return clamp(math.floor(k or 0), 0, 16) end

-- The band the bridge and the AI can show: k -> { min, max, center }.
function Scaling.levelFor()
  local out = {}
  for k = 0, 16 do
    local c = Scaling.CURVE[k]
    out[k] = { center = c, min = math.max(Scaling.MIN_LEVEL, c - Scaling.WILD_SPREAD), max = c + Scaling.WILD_SPREAD,
      gymAce = Scaling.GYM_ACES[math.min(k + 1, 16)] }
  end
  return out
end

-- species ids: the API 3 hooks use Gen 1 spellings for two species
local ALIAS = { FARFETCHD = "FARFETCH_D", MR_MIME = "MR__MIME" }
local INVERSE = { FARFETCH_D = "FARFETCHD", MR__MIME = "MR_MIME" }
local function def(pokemon, sp) return pokemon[sp] or pokemon[ALIAS[sp] or ""] end
local function native(sp) return ALIAS[sp] or sp end
local function public(sp, like) if like and INVERSE[sp] and like == INVERSE[sp] then return like end return INVERSE[sp] and INVERSE[sp] or sp end

-- pre-evolution index from the player's own evolution rows. A level or stat
-- evolution keeps its level; an item, trade or happiness evolution has none,
-- so it devolves below OTHER_EVOLUTION_LEVEL (authored: about where vanilla
-- trainers start fielding those forms, e.g. the first Kingdra is Clair's 40,
-- the first Crobat Koga's 44, but Whitney's Clefairy line is earlier).
Scaling.OTHER_EVOLUTION_LEVEL = 25
local preCache = setmetatable({}, { __mode = "k" })
local LEVEL_METHODS = { EVOLVE_LEVEL = true, EVOLVE_STAT = true }
local function preEvolutions(pokemon)
  local pre = preCache[pokemon]
  if pre then return pre end
  pre = {}
  local ids = {}
  for id in pairs(pokemon) do ids[#ids + 1] = id end
  table.sort(ids)
  for _, id in ipairs(ids) do
    local d = pokemon[id]
    for _, ev in ipairs(type(d) == "table" and d.evolutions or {}) do
      if ev.into and not pre[ev.into] then
        local lv = LEVEL_METHODS[ev.method] and ev.level or Scaling.OTHER_EVOLUTION_LEVEL
        pre[ev.into] = { species = id, level = lv }
      end
    end
  end
  preCache[pokemon] = pre
  return pre
end

-- Fit a species to a level: devolve while the level is under the evolution's
-- level (see above), evolve while a single level-up evolution is due. Only
-- level evolutions ever evolve upward.
function Scaling.fitSpecies(sp, level, pokemon)
  if not pokemon then return sp end
  local id = native(sp)
  local pre = preEvolutions(pokemon)
  for _ = 1, 3 do
    local p = pre[id]
    if p and level < p.level then id = p.species else break end
  end
  for _ = 1, 3 do
    local d = pokemon[id]
    local nextId
    local count = 0
    for _, ev in ipairs(d and d.evolutions or {}) do
      count = count + 1
      if ev.method == "EVOLVE_LEVEL" and ev.level and level >= ev.level then nextId = ev.into end
    end
    if nextId and count == 1 then id = nextId else break end
  end
  return public(id, sp)
end

-- Is `move` learnable by level-up at or below `level`? Is it a TM/HM move?
local function levelUpAt(d, move)
  local lowest
  for _, e in ipairs(d and d.levelMoves or {}) do
    if e.move == move and (not lowest or e.level < lowest) then lowest = e.level end
  end
  return lowest
end
local function tmhm(d, move)
  for _, m in ipairs(d and d.tmhm or {}) do if m == move then return true end end
  return false
end

-- Moves for `sp` at `level`. If every old move is still legal (a level-up
-- move learned at or below `level`, or one of the species' TM/HM moves) and
-- `force` is not set, the old set is kept. Otherwise the set is rebuilt: the
-- last four level-up moves at `level` (the cart's own default set,
-- Mon.movesAtLevel), with every old move that is still legal folded back in
-- over the oldest defaults. So a trainer's taught TM move survives, and a
-- level-up move it could not know yet does not.
-- Returns the list and whether it changed.
function Scaling.movesFor(sp, level, oldMoves, pokemon, force)
  local d = def(pokemon, sp)
  if not d then return oldMoves, false end
  local function legal(m)
    local at = levelUpAt(d, m)
    return (at and at <= level) or tmhm(d, m)
  end
  local allLegal = true
  for _, m in ipairs(oldMoves or {}) do if not legal(m) then allLegal = false end end
  if allLegal and not force and oldMoves and #oldMoves > 0 then return oldMoves, false end
  local known = {}
  local function has(m) for _, k in ipairs(known) do if k == m then return true end end return false end
  for _, e in ipairs(d.levelMoves or {}) do
    if e.level <= level and not has(e.move) then
      known[#known + 1] = e.move
      if #known > 4 then table.remove(known, 1) end
    end
  end
  for _, m in ipairs(oldMoves or {}) do
    if legal(m) and not has(m) then
      if #known >= 4 then table.remove(known, 1) end
      known[#known + 1] = m
    end
  end
  if #known == 0 then return oldMoves, false end
  return known, true
end

-- A wild roll: { species, level } at k badges. rng(lo, hi) -> integer.
function Scaling.wild(species, level, k, rng, pokemon)
  local c = Scaling.CURVE[badgeIndex(k)]
  local s = Scaling.WILD_SPREAD
  local lv = c + (rng and rng(-s, s) or 0)
  lv = clamp(lv, Scaling.MIN_LEVEL, Scaling.MAX_LEVEL)
  return Scaling.fitSpecies(species, lv, pokemon), lv
end

-- The ace level a trainer class should field at k badges (k counts the
-- badges held when the battle starts; a gym leader's own badge is never
-- counted against him).
function Scaling.trainerAce(classId, k)
  k = badgeIndex(k)
  if Scaling.GYM_LEADERS[classId] then return Scaling.GYM_ACES[math.min(k + 1, 16)], "gym" end
  if Scaling.LEAGUE[classId] then return Scaling.GYM_ACES[math.max(k, 1)] + Scaling.LEAGUE[classId], "league" end
  if Scaling.RIVALS[classId] then return Scaling.CURVE[k] + Scaling.RIVAL_BONUS, "rival" end
  return Scaling.CURVE[k] + Scaling.TRAINER_BONUS, "trainer"
end

-- A trainer party (list of { species, level, moves = { names } }) at k
-- badges: every member shifts by the same amount, so the team's internal
-- spread is kept and its ace lands on trainerAce. Returns a new list of
-- { species, level, moves, movesChanged } (same order).
function Scaling.party(classId, party, k, pokemon)
  local ace = 0
  for _, m in ipairs(party) do if (m.level or 0) > ace then ace = m.level end end
  local target = Scaling.trainerAce(classId, k)
  local shift = target - ace
  local out = {}
  for i, m in ipairs(party) do
    local lv = clamp((m.level or 1) + shift, Scaling.MIN_LEVEL, Scaling.MAX_LEVEL)
    local sp = Scaling.fitSpecies(m.species, lv, pokemon)
    -- a new species always gets its own default set, plus the old moves it
    -- can also know
    local moves, changed = Scaling.movesFor(sp, lv, m.moves, pokemon, sp ~= m.species)
    out[i] = { species = sp, level = lv, moves = moves, movesChanged = changed }
  end
  return out, shift
end

-- The rival team to field at k badges: nil to keep this one, or the member
-- id of the earlier encounter's team (same rival starter).
function Scaling.rivalTeam(classId, memberId, k)
  local n, starter = tostring(memberId):match("^" .. tostring(classId) .. "_(%d+)_(%u+)$")
  n = tonumber(n)
  if not (Scaling.RIVALS[classId] and n) then return nil end
  local at
  for i, e in ipairs(Scaling.RIVAL_CHAIN) do if e.class == classId and e.n == n then at = i end end
  if not at or badgeIndex(k) >= Scaling.RIVAL_CHAIN[at].badges then return nil end
  local pick = 1
  for i = 1, at do if Scaling.RIVAL_CHAIN[i].badges <= badgeIndex(k) then pick = i end end
  local e = Scaling.RIVAL_CHAIN[pick]
  return ("%s_%d_%s"):format(e.class, e.n, starter), e.class
end

-- base form of a species (the start of its evolution line)
function Scaling.baseForm(sp, pokemon)
  local pre = preEvolutions(pokemon)
  local s = native(sp)
  local guard = 0
  while pre[s] and guard < 5 do s = pre[s].species; guard = guard + 1 end
  return s
end

-- Pick the members of `party` (list of { species, level, moves }) that make
-- up the earlier `team` (list of { species, level }): one per team member,
-- matched by evolution line, in the team's order. Returns a list of
-- { index = party index, species, level } (the team's own species and level,
-- for Scaling.party to fit), or nil when a member has no match.
function Scaling.matchTeam(party, team, pokemon)
  local used, out = {}, {}
  for _, t in ipairs(team) do
    local want, found = Scaling.baseForm(t.species, pokemon), nil
    for i, m in ipairs(party) do
      if not used[i] and Scaling.baseForm(m.species, pokemon) == want then found = i; break end
    end
    if not found then return nil end
    used[found] = true
    out[#out + 1] = { index = found, species = t.species, level = t.level }
  end
  return out
end

-- The band any wild roll lands in at k badges.
function Scaling.wildBand(k)
  local c = Scaling.CURVE[badgeIndex(k)]
  return { center = c, min = math.max(Scaling.MIN_LEVEL, c - Scaling.WILD_SPREAD),
    max = clamp(c + Scaling.WILD_SPREAD, Scaling.MIN_LEVEL, Scaling.MAX_LEVEL) }
end

-- Static battles (ADR 0010): a script's `loadwildmon` pair (Tin Tower's
-- Suicune, Sudowoodo, the Red Gyarados, the Rocket base Electrodes and traps,
-- Snorlax, Lapras, Lugia, Ho-Oh). The species is kept, because the script and
-- its text are about that species, and the level follows the badges:
--   legendary: the ace of the next gym, GYM_ACES[k + 1]. That is a gym
--              leader's fight, curve + 5..16. With 7 badges it is Clair's 40,
--              vanilla's Tin Tower Suicune exactly, which is where a vanilla
--              player meets it.
--   other:     CURVE[k] + STATIC_BONUS. Vanilla statics sit about 4 over the
--              routes around them when a vanilla player meets them
--              (data/wild/johto_grass.asm): Sudowoodo 20 at 3 badges (+5),
--              the Lapras 20 at 4 (+4), the Electrodes 23 at 5 (+5), the
--              exploding traps 21-23 at 5 (+3..+5).
-- Raikou and Entei roam (no `loadwildmon`); they are listed so a preview of
-- them reads as a legendary.
Scaling.LEGENDARY = { SUICUNE = true, RAIKOU = true, ENTEI = true, LUGIA = true, HO_OH = true, CELEBI = true }
Scaling.STATIC_BONUS = 4

function Scaling.staticLevel(species, k)
  k = badgeIndex(k)
  local lv
  if Scaling.LEGENDARY[species] then lv = Scaling.GYM_ACES[math.min(k + 1, 16)]
  else lv = Scaling.CURVE[k] + Scaling.STATIC_BONUS end
  return clamp(lv, Scaling.MIN_LEVEL, Scaling.MAX_LEVEL)
end

-- The level cap (ADR 0012): the scaled ace of the next required opponent.
-- `badges` is the badge count k; `league` is how far the league stands:
--   0..4  Elite Four members beaten in the current run (their
--         EVENT_BEAT_ELITE_4_* flags, which Indigo Plateau's Center clears)
--   5     the league is done (Champion Lance beaten at least once)
--   6     Red is beaten (full scope)
-- `scope` is "full" (default) or "johto". The next required opponent, in
-- this order:
--   1. a gym, while k < 8: the nth-gym ace for k + 1 (GYM_ACES[k + 1]);
--   2. the league, until it is done: the next member (Will, Koga, Bruno,
--      Karen, then Lance), at trainerAce(member, k);
--   3. full scope only: a gym, while k < 16 (GYM_ACES[k + 1]);
--   4. full scope only: Red, until beaten (trainerAce("RED", k)).
-- Once the league is done the cap never drops below Lance's ace at k, so
-- beating him never lowers it. Returns cap, label; nil when nothing is next
-- (johto after Lance, full after Red).
Scaling.LEAGUE_ORDER = { "WILL", "KOGA", "BRUNO", "KAREN", "CHAMPION" }
local LEAGUE_LABEL = { WILL = "Will", KOGA = "Koga", BRUNO = "Bruno", KAREN = "Karen", CHAMPION = "Lance" }

function Scaling.levelCap(k, league, scope)
  k = badgeIndex(k)
  league = math.max(0, math.min(6, math.floor(tonumber(league) or 0)))
  scope = scope or "full"
  local floor = league >= 5 and Scaling.trainerAce("CHAMPION", k) or 0
  local function capped(level, label) return math.max(level, floor), label end
  if k < 8 then return capped(Scaling.GYM_ACES[k + 1], "gym " .. (k + 1)) end
  if league < 5 then
    local member = Scaling.LEAGUE_ORDER[league + 1]
    return capped((Scaling.trainerAce(member, k)), LEAGUE_LABEL[member])
  end
  if scope ~= "johto" then
    if k < 16 then return capped(Scaling.GYM_ACES[k + 1], "gym " .. (k + 1)) end
    if league < 6 then return capped((Scaling.trainerAce("RED", k)), "Red") end
  end
  return nil
end

-- Deterministic previews (see the header):
--   Scaling.preview("trainer", classId, party, badges, pokemon)
--   Scaling.preview("wild", nil, rows, badges, pokemon)
--   Scaling.preview("static", nil, { { species, level } }, badges, pokemon)
--     -> { { species, level } }: the species kept, the level staticLevel's
function Scaling.preview(kind, classId, party, k, pokemon)
  if kind == "static" then
    local out = {}
    for i, row in ipairs(party or {}) do
      out[i] = { species = row.species, level = Scaling.staticLevel(row.species, k) }
    end
    return out
  end
  if kind == "wild" then
    local band = Scaling.wildBand(k)
    local out, seen = {}, {}
    for _, row in ipairs(party or {}) do
      local sp = row.species and Scaling.fitSpecies(row.species, band.center, pokemon)
      if sp and not seen[sp] then
        seen[sp] = true
        out[#out + 1] = { species = sp, min = band.min, max = band.max }
      end
    end
    return out
  end
  local rows = {}
  for i, m in ipairs(party or {}) do rows[i] = { species = m.species, level = m.level, moves = m.moves or {} } end
  local scaled = Scaling.party(classId, rows, k, pokemon)
  local out = {}
  for i, m in ipairs(scaled) do
    out[i] = { species = m.species, level = m.level, moves = (party[i].moves or m.movesChanged) and m.moves or nil }
  end
  return out
end

return Scaling
