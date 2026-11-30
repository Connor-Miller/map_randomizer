-- What the player holds now, in the requirements catalog's vocabulary (ADR
-- 0014). The dead-end hint asks the logic world "can you walk home from
-- here?", and the logic speaks in catalog names (HM_SURF, FOG, TAKEOVER,
-- CLEARED_RADIO_TOWER, ...), so the save is read back into those names.
--
-- The same reading as the bridge's liveHas (tools/bridge/route.lua) in its
-- strict form: no pending puzzle counts as solved. Pure: the caller passes
-- readers for the game state, so it runs headless.
--
--   read = { event = fn(name) -> bool|nil, engine = fn(name) -> bool|nil,
--            inventory = { [itemId] = count }, party = { mon... } }

local req = ...
if type(req) ~= "function" then req = require end
local Req = req("logic.req")

local Held = {}

-- catalog grant -> the flag(s) that mean the player has it (pret
-- constants/event_flags.asm, engine_flags.asm)
Held.STORY = {
  POKEGEAR = "ENGINE_POKEGEAR", POKEDEX = "ENGINE_POKEDEX",
  RADIO_CARD = "ENGINE_RADIO_CARD", EXPN_CARD = "ENGINE_EXPN_CARD",
  GAVE_EGG = "EVENT_GAVE_MYSTERY_EGG_TO_ELM",
  ROUTE32_OPEN = "EVENT_GOT_TOGEPI_EGG_FROM_ELMS_AIDE",
  KURT_TALKED = "EVENT_AZALEA_TOWN_SLOWPOKETAIL_ROCKET",
  CLEARED_SLOWPOKE_WELL = "EVENT_CLEARED_SLOWPOKE_WELL",
  BURNED_RIVAL = "EVENT_HOLE_IN_BURNED_TOWER",
  RELEASED_BEASTS = "EVENT_RELEASED_THE_BEASTS",
  MET_FLORIA = "EVENT_MET_FLORIA",
  JASMINE_EXPLAINED = "EVENT_JASMINE_EXPLAINED_AMPHYS_SICKNESS",
  JASMINE_RETURNED = "EVENT_JASMINE_RETURNED_TO_GYM",
  HELP_LANCE = "EVENT_DECIDED_TO_HELP_LANCE",
  ROCKET_PASSWORDS = { "EVENT_LEARNED_SLOWPOKETAIL", "EVENT_LEARNED_RATICATE_TAIL" },
  HAIL_GIOVANNI = "EVENT_LEARNED_HAIL_GIOVANNI",
  CLEARED_ROCKET_HIDEOUT = "EVENT_CLEARED_ROCKET_HIDEOUT",
  CLEARED_RADIO_TOWER = "EVENT_CLEARED_RADIO_TOWER",
  BEAT_CLAIR = "EVENT_BEAT_CLAIR",
  BEAT_ELITE_FOUR = "EVENT_BEAT_ELITE_FOUR",
  MET_MANAGER = "EVENT_MET_MANAGER_AT_POWER_PLANT",
  GRUNT_RAN = "EVENT_MET_ROCKET_GRUNT_AT_CERULEAN_GYM",
  POWER_RESTORED = "EVENT_RESTORED_POWER_TO_KANTO",
  ROCKS_CLEARED = "EVENT_CINNABAR_ROCKS_CLEARED",
  MT_SILVER_OPEN = "EVENT_OPENED_MT_SILVER",
  SNORLAX_AWAKE = "EVENT_FOUGHT_SNORLAX",
  UNOWN_PUZZLE_OMANYTE = "EVENT_SOLVED_OMANYTE_PUZZLE",
  UNOWN_PUZZLE_KABUTO = "EVENT_SOLVED_KABUTO_PUZZLE",
  UNOWN_PUZZLE_AERODACTYL = "EVENT_SOLVED_AERODACTYL_PUZZLE",
  UNOWN_PUZZLE_HO_OH = "EVENT_SOLVED_HO_OH_PUZZLE",
  UG_SWITCHES = { "EVENT_DOOR_3_OPEN", "EVENT_DOOR_5_OPEN", "EVENT_DOOR_8_OPEN",
    "EVENT_DOOR_9_OPEN", "EVENT_DOOR_11_OPEN" },
  BLACKTHORN_BOULDER_1 = "EVENT_BOULDER_IN_BLACKTHORN_GYM_1",
  BLACKTHORN_BOULDER_2 = "EVENT_BOULDER_IN_BLACKTHORN_GYM_2",
  BLACKTHORN_BOULDER_3 = "EVENT_BOULDER_IN_BLACKTHORN_GYM_3",
  ICE_PATH_BOULDER_1 = "EVENT_BOULDER_IN_ICE_PATH_1",
  ICE_PATH_BOULDER_2 = "EVENT_BOULDER_IN_ICE_PATH_2",
  ICE_PATH_BOULDER_3 = "EVENT_BOULDER_IN_ICE_PATH_3",
  ICE_PATH_BOULDER_4 = "EVENT_BOULDER_IN_ICE_PATH_4",
}
-- catalog name -> item id where they differ
Held.ITEM_ALIAS = { SS_TICKET = "S_S_TICKET" }
Held.BADGES = { "ZEPHYR", "HIVE", "PLAIN", "FOG", "STORM", "MINERAL", "GLACIER", "RISING",
  "BOULDER", "CASCADE", "THUNDER", "RAINBOW", "SOUL", "MARSH", "VOLCANO", "EARTH" }
Held.JOHTO_BADGES = 8

-- has (catalog name -> true), the derived capabilities folded in
function Held.compute(world, read)
  read = read or {}
  local has = {}
  local function flag(name)
    local fn = name:find("^ENGINE_") and read.engine or read.event
    if not fn then return false end
    local ok, v = pcall(fn, name)
    return ok and v == true
  end
  local party = read.party or {}
  if #party > 0 then has.STARTER = true end
  for id, n in pairs(read.inventory or {}) do
    if (tonumber(n) or 0) > 0 then
      has[id] = true
      if tostring(id):match("_BALL$") then has.BALLS = true end
    end
  end
  for name, id in pairs(Held.ITEM_ALIAS) do if has[id] then has[name] = true end end
  for _, b in ipairs(Held.BADGES) do
    if flag("ENGINE_" .. b .. "BADGE") then has[b] = true end
  end
  -- the takeover as it stands (ADR 0016): the script's engine flag, or the
  -- Rockets out (InitializeEventsScript sets EVENT_RADIO_TOWER_ROCKET_TAKEOVER,
  -- the takeover clears it). Read live, so a takeover the guard or the cart
  -- already started counts whatever the badges say.
  if read.event then
    local okT, rt = pcall(read.event, "EVENT_RADIO_TOWER_ROCKET_TAKEOVER")
    if flag("ENGINE_ROCKETS_IN_RADIO_TOWER") or (okT and rt == false) then has.TAKEOVER = true end
  end
  for name, flags in pairs(Held.STORY) do
    local all = true
    for _, f in ipairs(type(flags) == "table" and flags or { flags }) do
      if not flag(f) then all = false; break end
    end
    if all then has[name] = true end
  end
  -- a field move needs a party Pokemon that knows it now (the logic's own
  -- HM_USER rule is "could catch one", which is not what a player can do here)
  local known = {}
  for _, mon in ipairs(party) do
    if type(mon) == "table" and not mon.isEgg then
      for _, mv in ipairs(mon.moves or {}) do known[type(mv) == "table" and mv.id or mv] = true end
    end
  end
  for _, fm in pairs(world.catalog.fieldMoves or {}) do
    if known[fm.move] then has["HM_USER_" .. fm.move] = true end
  end
  Req.derive(has, world.derived, Held.order(world))
  return has
end

-- the derived names, without the HM_USER rules (known moves stand for those)
local orders = setmetatable({}, { __mode = "k" })
function Held.order(world)
  local cached = orders[world]
  if cached then return cached end
  local order = {}
  for _, name in ipairs(world.derivedOrder) do
    if not name:match("^HM_USER_") then order[#order + 1] = name end
  end
  orders[world] = order
  return order
end

-- Johto badges held
function Held.johtoBadges(has)
  local n = 0
  for i = 1, Held.JOHTO_BADGES do if has[Held.BADGES[i]] then n = n + 1 end end
  return n
end

-- a stable key for caching results under one state
function Held.key(has)
  local names = {}
  for k, v in pairs(has) do if v then names[#names + 1] = k end end
  table.sort(names)
  return table.concat(names, ",")
end

return Held
