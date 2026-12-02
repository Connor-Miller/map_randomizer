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
-- leaders' aces in the order a vanilla run meets them
-- (data/trainers/parties.asm: Falkner 9, Bugsy 16, Whitney 20, Morty 25,
-- Chuck 30, Pryce 31, Jasmine 35, Clair 40), stretched so no two required
-- fights in a row are one level apart (user decision 2026-12-01, ADR 0019):
-- the 6th gym 31 -> 34, the 7th 35 -> 37. Kanto (sorted, kept above Clair,
-- then two apart): Janine 39 -> 42, Brock 44, Surge 46, Erika 46 -> 48,
-- Misty 47 -> 50, Sabrina 48 -> 52, Blaine 50 -> 54, Blue 58. After the
-- league the cap follows Lance (+10 on these), so Kanto's caps run
-- 52, 54 ... 64, then Red.
Scaling.GYM_ACES = { 9, 16, 20, 25, 30, 34, 37, 40, 42, 44, 46, 48, 50, 52, 54, 58 }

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
-- badges that is Clair's 40, and the offsets give vanilla's league:
-- Will 42, Koga 44, Bruno 46, Lance 50 (data/trainers/parties.asm), and
-- Karen 48 (vanilla 47, one over Bruno; ADR 0019).
-- Red's +23 gives 81 with 16 badges, his vanilla ace. Below 8 badges the
-- league stays a few levels above the gyms you could have beaten.
Scaling.LEAGUE = { WILL = 2, KOGA = 4, BRUNO = 6, KAREN = 8, CHAMPION = 10, RED = 23 }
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

-- pre-evolution index from the player's own evolution rows: species ->
-- { species = its pre-evolution, level = the level it is first natural at }.
-- A level or stat evolution keeps its level; an item, trade or happiness
-- evolution has none, so it counts from OTHER_EVOLUTION_LEVEL (authored:
-- about where vanilla trainers start fielding those forms, e.g. the first
-- Kingdra is Clair's 40, the first Crobat Koga's 44, but Whitney's Clefairy
-- line is earlier). Only Hard's extra team members (Scaling.padTeam) read
-- the level; nothing devolves any more (2026-12-01).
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

-- Fit a species to a level: it evolves while a single level-up evolution is
-- due, and never devolves (user decision, 2026-12-01: a Lv 8 Feraligatr
-- stays a Feraligatr). Only level evolutions ever evolve upward.
function Scaling.fitSpecies(sp, level, pokemon)
  if not pokemon then return sp end
  local id = native(sp)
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
-- `window` (Scaling.difficultyWindow, nil on Easy) moves the level:
--   medium: a roll under the floor lands in floor .. floor + WILD_SPREAD
--           (never over the cap);
--   hard:   cap - HARD_SPREAD .. cap.
function Scaling.wild(species, level, k, rng, pokemon, window)
  local c = Scaling.CURVE[badgeIndex(k)]
  local s = Scaling.WILD_SPREAD
  local lv = c + (rng and rng(-s, s) or 0)
  if window and window.mode == "hard" then
    lv = window.cap - (rng and rng(0, Scaling.HARD_SPREAD) or 0)
  elseif window and lv < window.floor then
    lv = math.min(window.cap, window.floor + (rng and rng(0, s) or 0))
  end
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
-- `window` (Scaling.difficultyWindow, nil on Easy) then moves the levels:
--   medium: if the lowest member is under the floor, the whole team goes up
--           by the difference, each member stopping at the cap (and never
--           going below its Easy level);
--   hard:   the team's ace lands on the cap (a major battle,
--           Scaling.isMajor) or one under it (anyone else), and every member
--           stays within HARD_SPREAD of the cap.
function Scaling.party(classId, party, k, pokemon, window)
  local ace = 0
  for _, m in ipairs(party) do if (m.level or 0) > ace then ace = m.level end end
  local target = Scaling.trainerAce(classId, k)
  local shift = target - ace
  local levels, low = {}, nil
  for i, m in ipairs(party) do
    levels[i] = clamp((m.level or 1) + shift, Scaling.MIN_LEVEL, Scaling.MAX_LEVEL)
    if not low or levels[i] < low then low = levels[i] end
  end
  if window and window.mode == "hard" then
    local top = Scaling.isMajor(classId) and window.cap or window.cap - 1
    local bottom = window.cap - Scaling.HARD_SPREAD
    for i, m in ipairs(party) do levels[i] = clamp((m.level or 1) + top - ace, bottom, top) end
  elseif window and low and low < window.floor then
    local up = window.floor - low
    for i, lv in ipairs(levels) do levels[i] = math.max(lv, math.min(lv + up, window.cap)) end
  end
  local out = {}
  for i, m in ipairs(party) do
    local lv = clamp(levels[i], Scaling.MIN_LEVEL, Scaling.MAX_LEVEL)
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

-- The band any wild roll lands in at k badges (and `window`, see
-- Scaling.wild).
function Scaling.wildBand(k, window)
  local c = Scaling.CURVE[badgeIndex(k)]
  local lo, hi = c - Scaling.WILD_SPREAD, c + Scaling.WILD_SPREAD
  if window and window.mode == "hard" then
    lo, hi = window.cap - Scaling.HARD_SPREAD, window.cap
  elseif window and lo < window.floor then
    -- rolls under the floor land in floor .. floor + spread (capped)
    lo = window.floor
    hi = math.max(math.min(hi, window.cap), math.min(window.cap, window.floor + Scaling.WILD_SPREAD))
  end
  lo = clamp(lo, Scaling.MIN_LEVEL, Scaling.MAX_LEVEL)
  hi = clamp(hi, lo, Scaling.MAX_LEVEL)
  return { center = math.floor((lo + hi) / 2), min = lo, max = hi }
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

-- `window` (Scaling.difficultyWindow, nil on Easy): medium lifts the level
-- to the floor; hard puts a legendary at the cap and anything else one under.
function Scaling.staticLevel(species, k, window)
  k = badgeIndex(k)
  local lv
  if Scaling.LEGENDARY[species] then lv = Scaling.GYM_ACES[math.min(k + 1, 16)]
  else lv = Scaling.CURVE[k] + Scaling.STATIC_BONUS end
  if window and window.mode == "hard" then
    lv = Scaling.LEGENDARY[species] and window.cap or window.cap - 1
  elseif window then
    lv = math.max(lv, window.floor)
  end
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
--   1. a gym, while k < 8: the nth-gym ace for k + 1 (GYM_ACES[k + 1]); once
--      Will is beaten with fewer than 8 badges, the next league member's ace
--      when it is higher;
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
  if k < 8 then
    -- the league entered early (shuffled doors reach it before the 8th
    -- badge): once Will is beaten the next member is the next opponent too,
    -- and the cap follows whichever is higher (johto 101 AI run: Lance at
    -- 47 against a cap held at the 8th gym's 40)
    local gym = Scaling.GYM_ACES[k + 1]
    if league >= 1 and league < 5 then
      local member = Scaling.LEAGUE_ORDER[league + 1]
      local ace = Scaling.trainerAce(member, k)
      if ace > gym then return capped(ace, LEAGUE_LABEL[member]) end
    end
    return capped(gym, "gym " .. (k + 1))
  end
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

-- ---- Difficulty (option `difficulty`, ADR 0017) ---------------------------
-- Easy is the curve above. Medium and Hard are tuned for a player who keeps
-- the team near the level cap (the SUPER CANDY), and they measure every
-- enemy Pokemon -- wild, fishing, static and trainer -- against the cap:
--   medium: at or above the previous cap + 1 (the cap one step of progress
--           back), so nothing is weaker than what the last required fight
--           allowed; never over the cap unless Easy already was;
--   hard:   within HARD_SPREAD of the cap, and major battles (gym leaders,
--           the Elite Four, Lance, Red, the rival) field 4-6 Pokemon
--           (Scaling.teamSize, Scaling.padTeam).
-- They need LEVEL SCALING on; the LEVEL CAP option only decides whether the
-- player's EXP stops there.
Scaling.DIFFICULTIES = { easy = true, medium = true, hard = true }
Scaling.HARD_SPREAD = 2

-- the cap one step of progress back from (k, league): one gym fewer in a gym
-- stage, one Elite Four member fewer in the league. nil before the first.
function Scaling.previousCap(k, league, scope)
  k = badgeIndex(k)
  league = math.max(0, math.min(6, math.floor(tonumber(league) or 0)))
  if k < 8 then
    -- inside an early league, one member back
    if league >= 1 and league < 5 then return (Scaling.levelCap(k, league - 1, scope)) end
    if k == 0 then return nil end
    return (Scaling.levelCap(k - 1, league, scope))
  end
  if league < 5 then
    if league > 0 then return (Scaling.levelCap(k, league - 1, scope)) end
    return (Scaling.levelCap(k - 1, 0, scope))
  end
  if league == 6 then return (Scaling.levelCap(k, 5, scope)) end
  if k > 8 then return (Scaling.levelCap(k - 1, 5, scope)) end
  return (Scaling.levelCap(k, 4, scope))
end

-- cap, previous cap. Once nothing is next (johto after Lance, full after
-- Red) the last required fight's pair stands.
function Scaling.capWindow(k, league, scope)
  k = badgeIndex(k)
  league = math.max(0, math.min(6, math.floor(tonumber(league) or 0)))
  scope = scope or "full"
  local cap = Scaling.levelCap(k, league, scope)
  if not cap then
    if scope == "johto" then league = 4 else k, league = 16, 5 end
    cap = Scaling.levelCap(k, league, scope)
  end
  return cap, Scaling.previousCap(k, league, scope)
end

-- { mode, cap, floor } for medium and hard; nil for easy (and for medium
-- before the first required fight, where there is no previous cap).
function Scaling.difficultyWindow(difficulty, k, league, scope)
  if difficulty ~= "medium" and difficulty ~= "hard" then return nil end
  local cap, prev = Scaling.capWindow(k, league, scope)
  if not cap then return nil end
  if difficulty == "hard" then
    return { mode = "hard", cap = cap, floor = math.max(Scaling.MIN_LEVEL, cap - Scaling.HARD_SPREAD) }
  end
  if not prev then return nil end
  return { mode = "medium", cap = cap, floor = math.min(prev + 1, cap) }
end

-- Major battles: the fights the level cap is measured against, and the rival.
function Scaling.isMajor(classId)
  return (Scaling.GYM_LEADERS[classId] or Scaling.LEAGUE[classId] or Scaling.RIVALS[classId]) and true or false
end

-- Hard's team size for a major battle at k badges: 4 at 0-3, 5 at 4-7, 6
-- from 8. A bigger team keeps its size.
function Scaling.teamSize(k)
  k = badgeIndex(k)
  if k < 4 then return 4 elseif k < 8 then return 5 end
  return 6
end

-- No extra Ghost while the cap is under this: by Lv 13 every starter's line
-- has a non-Normal attack (ADR 0008 amendment), and a Ghost is immune to
-- Normal.
Scaling.GHOST_SAFE_CAP = 13
-- never picked as an extra member
Scaling.NO_PAD = { MEWTWO = true, MEW = true, ARTICUNO = true, ZAPDOS = true, MOLTRES = true, UNOWN = true }

local function hasType(d, t)
  for _, x in ipairs(d and d.types or {}) do if x == t then return true end end
  return false
end
local function hash(str)
  local h = 0
  for i = 1, #str do h = (h * 31 + str:byte(i)) % 2147483647 end
  return h
end

-- Hard's extra members for a major battle (Scaling.isMajor) whose team is
-- smaller than Scaling.teamSize(k). `team` is the scaled party
-- ({ species, level }), `window` Hard's (cap, floor). Each extra member is
-- one Pokemon line the team does not have yet, at the cap - 1, fitted
-- upward from its first form (Scaling.fitSpecies):
--   the rival:  the lines of `pool` (his final team), in its order;
--   any other:  a line of the team's main type (the type most of its members
--               share; see below for ties), then of its next types when the
--               main one runs out (Clair's Dragons do at once), picked by a
--               hash of `key` and the slot, so the same fight always fields
--               the same team. A line is a candidate once a form of that
--               type is natural at that level (Scaling.firstLevel).
-- No legendary, no Unown, and no Ghost while the cap is under
-- GHOST_SAFE_CAP. Returns a list of { species, level, moves }.
function Scaling.padTeam(classId, key, team, k, pokemon, window, pool)
  if not (window and window.mode == "hard" and pokemon and Scaling.isMajor(classId)) then return {} end
  local want = Scaling.teamSize(k) - #team
  if want <= 0 then return {} end
  local level = clamp(window.cap - 1, Scaling.MIN_LEVEL, Scaling.MAX_LEVEL)
  local have = {}
  for _, m in ipairs(team) do have[Scaling.baseForm(m.species, pokemon)] = true end
  local function allowed(base)
    if have[base] or Scaling.NO_PAD[base] or Scaling.LEGENDARY[base] then return false end
    local d = pokemon[base]
    if not (type(d) == "table" and d.types and d.levelMoves and #d.levelMoves > 0) then return false end
    local sp = native(Scaling.grownForm(base, level, pokemon, ""))
    if window.cap < Scaling.GHOST_SAFE_CAP and (hasType(pokemon[sp], "GHOST") or hasType(d, "GHOST")) then
      return false
    end
    return true
  end
  local picks = {}
  local function add(base)
    have[base] = true
    local sp = Scaling.grownForm(base, level, pokemon, tostring(key) .. "#" .. (#picks + 1))
    local moves = Scaling.movesFor(sp, level, nil, pokemon, true)
    picks[#picks + 1] = { species = sp, level = level, moves = moves }
  end
  if Scaling.RIVALS[classId] then
    for _, sp in ipairs(pool or {}) do
      if #picks >= want then break end
      local base = Scaling.baseForm(sp, pokemon)
      if allowed(base) then add(base) end
    end
    return picks
  end
  -- the team's types, most shared first (a tie goes to a type other than
  -- Normal, then to the first member's): Falkner's Normal/Flying birds are
  -- Flying, Clair's Dragon/Water team is Dragon
  local count, order = {}, {}
  for _, m in ipairs(team) do
    local d = def(pokemon, m.species)
    for _, t in ipairs(d and d.types or {}) do
      if not count[t] then count[t] = 0; order[#order + 1] = t end
      count[t] = count[t] + 1
    end
  end
  local rank = {}
  for i, t in ipairs(order) do rank[t] = i end
  table.sort(order, function(a, b)
    if count[a] ~= count[b] then return count[a] > count[b] end
    if (a == "NORMAL") ~= (b == "NORMAL") then return b == "NORMAL" end
    return rank[a] < rank[b]
  end)
  local ids = {}
  for id in pairs(pokemon) do ids[#ids + 1] = id end
  table.sort(ids)
  local slot = 0
  for _, typ in ipairs(order) do
    if #picks >= want then break end
    local candidates = {}
    for _, id in ipairs(ids) do
      local d = pokemon[id]
      if type(d) == "table" and hasType(d, typ) then
        local base = Scaling.baseForm(id, pokemon)
        if Scaling.firstLevel(id, pokemon) <= level then candidates[base] = true end
      end
    end
    local list = {}
    for _, id in ipairs(ids) do if candidates[id] then list[#list + 1] = id end end
    while #picks < want do
      local open = {}
      for _, base in ipairs(list) do if allowed(base) then open[#open + 1] = base end end
      if #open == 0 then break end
      slot = slot + 1
      add(open[hash(tostring(key) .. "#" .. slot) % #open + 1])
    end
  end
  return picks
end

-- An extra member's form: from the first form, every evolution natural by
-- `level` is taken -- a level or stat evolution at its level, an item,
-- trade or happiness one from OTHER_EVOLUTION_LEVEL -- and a branch (Tyrogue,
-- Gloom, Poliwhirl) is picked by a hash of `key`. So a Lv 30 Tyrogue is a
-- Hitmon and a Lv 40 Gloom a Vileplume or Bellossom.
function Scaling.grownForm(base, level, pokemon, key)
  local id = native(base)
  for step = 1, 3 do
    local due = {}
    local d = pokemon[id]
    for _, ev in ipairs(d and d.evolutions or {}) do
      local at = LEVEL_METHODS[ev.method] and ev.level or Scaling.OTHER_EVOLUTION_LEVEL
      if ev.into and pokemon[ev.into] and level >= (at or Scaling.OTHER_EVOLUTION_LEVEL) then due[#due + 1] = ev.into end
    end
    if #due == 0 then break end
    id = due[hash(tostring(key) .. "/" .. step) % #due + 1]
  end
  return public(id, base)
end

-- The level a species is first natural at: 2 for a first form, else the
-- level its pre-evolution evolves (OTHER_EVOLUTION_LEVEL for an item,
-- trade or happiness evolution).
function Scaling.firstLevel(sp, pokemon)
  local p = preEvolutions(pokemon)[native(sp)]
  return p and p.level or Scaling.MIN_LEVEL
end

-- Deterministic previews (see the header):
--   Scaling.preview("trainer", classId, party, badges, pokemon)
--   Scaling.preview("wild", nil, rows, badges, pokemon)
--   Scaling.preview("static", nil, { { species, level } }, badges, pokemon)
--     -> { { species, level } }: the species kept, the level staticLevel's
-- `window` (optional, Scaling.difficultyWindow) previews Medium or Hard; a
-- trainer preview does not include Hard's extra members (Scaling.padTeam).
function Scaling.preview(kind, classId, party, k, pokemon, window)
  if kind == "static" then
    local out = {}
    for i, row in ipairs(party or {}) do
      out[i] = { species = row.species, level = Scaling.staticLevel(row.species, k, window) }
    end
    return out
  end
  if kind == "wild" then
    local band = Scaling.wildBand(k, window)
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
  local scaled = Scaling.party(classId, rows, k, pokemon, window)
  local out = {}
  for i, m in ipairs(scaled) do
    out[i] = { species = m.species, level = m.level, moves = (party[i].moves or m.movesChanged) and m.moves or nil }
  end
  return out
end

return Scaling
