-- The Radio Tower takeover at 7 badges, whatever order they came in (ADR
-- 0016).
--
-- The cart starts the takeover from seven gym leaders' scripts (Falkner,
-- Bugsy, Whitney, Morty, Chuck, Jasmine, Pryce): after the badge,
-- `readvar VAR_BADGES` counts BOTH badge bytes (Johto and Kanto) and
-- `ifequal 7` runs RadioTowerRocketsScript (engine/events/std_scripts.asm).
-- In vanilla order the 7th badge is always Pryce's. With shuffled doors it
-- can be a Kanto leader's or Clair's, whose scripts never check, and then
-- the takeover never starts: the Radio Tower cannot be cleared, Blackthorn's
-- super nerd never leaves the gym door, and Clair is out of reach.
--
-- Guard: whenever 7 or more badges are held and the takeover is not set up,
-- make the script's changes ourselves. Checked on every flag.changed, map
-- entry and save load (so a save already stuck repairs itself). The script
-- sets ENGINE_ROCKETS_IN_RADIO_TOWER first, so when the cart runs it itself
-- (a takeover gym as the 7th badge) every check in the middle of it finds
-- it set up, and the guard does nothing.
--
-- RadioTowerRocketsScript, transcribed (pokecrystal; no ROM bytes):
--   setflag    ENGINE_ROCKETS_IN_RADIO_TOWER
--   setevent   EVENT_GOLDENROD_CITY_CIVILIANS
--   setevent   EVENT_RADIO_TOWER_BLACKBELT_BLOCKS_STAIRS
--   clearevent EVENT_RADIO_TOWER_ROCKET_TAKEOVER
--   clearevent EVENT_USED_THE_CARD_KEY_IN_THE_RADIO_TOWER
--   setevent   EVENT_MAHOGANY_TOWN_POKEFAN_M_BLOCKS_EAST
--   specialphonecall SPECIALCALL_WEIRDBROADCAST
--   setmapscene MAHOGANY_TOWN, SCENE_MAHOGANYTOWN_NOOP
--
-- The exactly-6 GoldenrodRocketsScript (two Rockets on Goldenrod's streets)
-- is left alone: the logic does not model them, and as walls they split no
-- region of the city.

local Takeover = {}

Takeover.MIN_BADGES = 7
Takeover.ENGINE_FLAG = "ENGINE_ROCKETS_IN_RADIO_TOWER"
Takeover.EVENTS = {
  { "EVENT_GOLDENROD_CITY_CIVILIANS", true },
  { "EVENT_RADIO_TOWER_BLACKBELT_BLOCKS_STAIRS", true },
  { "EVENT_RADIO_TOWER_ROCKET_TAKEOVER", false },
  { "EVENT_USED_THE_CARD_KEY_IN_THE_RADIO_TOWER", false },
  { "EVENT_MAHOGANY_TOWN_POKEFAN_M_BLOCKS_EAST", true },
}
-- constants/phone_constants.asm SPECIALCALL_WEIRDBROADCAST
Takeover.SPECIAL_CALL = 4
-- constants/scene_constants.asm SCENE_MAHOGANYTOWN_NOOP
Takeover.MAP_SCENE = { "MAHOGANY_TOWN", 1 }
Takeover.BADGE_FLAGS = {}
for _, b in ipairs({ "ZEPHYR", "HIVE", "PLAIN", "FOG", "STORM", "MINERAL", "GLACIER", "RISING",
    "BOULDER", "CASCADE", "THUNDER", "RAINBOW", "SOUL", "MARSH", "VOLCANO", "EARTH" }) do
  Takeover.BADGE_FLAGS[#Takeover.BADGE_FLAGS + 1] = "ENGINE_" .. b .. "BADGE"
end

-- getFlag(name) -> bool. Set up: the script's first write, the Rockets out
-- (the flag InitializeEventsScript sets and the takeover clears), or the
-- tower already cleared.
function Takeover.setUp(getFlag)
  return getFlag(Takeover.ENGINE_FLAG) == true or getFlag("EVENT_RADIO_TOWER_ROCKET_TAKEOVER") ~= true
    or getFlag("EVENT_CLEARED_RADIO_TOWER") == true
end

function Takeover.badges(getFlag)
  local n = 0
  for _, f in ipairs(Takeover.BADGE_FLAGS) do if getFlag(f) == true then n = n + 1 end end
  return n
end

function Takeover.needed(getFlag)
  return Takeover.badges(getFlag) >= Takeover.MIN_BADGES and not Takeover.setUp(getFlag)
end

function Takeover.install(mod, exports)
  exports.takeoverGuard = { fired = 0 }
  local busy = false
  local w
  -- EVENT_* through mod.world; ENGINE_* (the badges are wJohtoBadges /
  -- wKantoBadges, what VAR_BADGES counts) through the overworld's own reader
  local function getFlag(name)
    if name:find("^ENGINE_") then
      if not (w and w.engineFlag and w.engineFlagId) then return nil end
      local ok, v = pcall(function() return w:engineFlag(w:engineFlagId(name)) end)
      return ok and v or nil
    end
    if not mod.world then return nil end
    local ok, v = pcall(mod.world.getFlag, mod.world, name)
    return ok and v or nil
  end
  local function check(why)
    if busy or not mod.world then return end
    local okW, ow = pcall(mod.world.overworld, mod.world)
    if not (okW and ow and ow.events) then return end
    w = ow
    if not Takeover.needed(getFlag) then return end
    busy = true
    local ok, err = pcall(function()
      -- the script's order: the engine flag first
      if w.setEngineFlag and w.engineFlagId then w:setEngineFlag(w:engineFlagId(Takeover.ENGINE_FLAG), true) end
      for _, e in ipairs(Takeover.EVENTS) do mod.world:setFlag(e[1], e[2]) end
      -- the call goes in the one pending slot only when it is free: the
      -- cart's script overwrites it, but here the 7th badge can come before
      -- Elm's aide call (Falkner's) has rung (ADR 0023)
      local pending = w.specialCall and w:specialCall()
      if w.setSpecialCall and (pending == nil or pending == 0) then w:setSpecialCall(Takeover.SPECIAL_CALL) end
      if type(w.mapScenes) == "table" then w.mapScenes[Takeover.MAP_SCENE[1]] = Takeover.MAP_SCENE[2] end
      -- standing in Goldenrod or Mahogany: show or hide their people now
      if w.rebuildPeople then w:rebuildPeople({ seamless = true }) end
    end)
    busy = false
    local g = exports.takeoverGuard
    g.fired, g.on, g.badges = g.fired + 1, why, Takeover.badges(getFlag)
    if ok then
      mod.log:info("takeover guard (%s): %d badges and no takeover yet; started it", why, g.badges)
    else
      g.error = tostring(err)
      mod.log:warn("takeover guard failed: %s", tostring(err))
    end
  end
  mod.events:on("flag.changed", function() check("flag.changed") end)
  mod.events:on("map.entered", function() check("map.entered") end)
  mod.events:on("save.loaded", function() check("save.loaded") end)
end

return Takeover
