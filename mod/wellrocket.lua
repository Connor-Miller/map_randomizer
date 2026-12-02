-- The Azalea Rocket at the Burned Tower door, whatever order the player
-- meets Kurt and the well in (ADR 0020).
--
-- AzaleaTown.asm: the Slowpoke Tail Rocket at (31,9) stands in front of the
-- door to Route 33's side of town (with shuffled doors: whatever that door
-- leads to) until EVENT_AZALEA_TOWN_SLOWPOKETAIL_ROCKET is set. Only Kurt1
-- (KurtsHouse.asm) sets it, and only when the player talks to him BEFORE the
-- well is cleared: once EVENT_CLEARED_SLOWPOKE_WELL holds, Kurt goes straight
-- to the Lure Ball. In vanilla the well cannot be reached before Kurt; with
-- shuffled doors it can (seed 303 reached it from Ice Path), and the Rocket
-- then stands there for good.
--
-- Guard: whenever the well is cleared and the Rocket still stands, set the
-- flag ourselves, as Kurt would have. Checked on every flag.changed, map
-- entry and save load (a save already stuck repairs itself). The logic's
-- obstacle opens on KURT_TALKED or CLEARED_SLOWPOKE_WELL to match.

local WellRocket = {}

WellRocket.WELL = "EVENT_CLEARED_SLOWPOKE_WELL"
WellRocket.ROCKET = "EVENT_AZALEA_TOWN_SLOWPOKETAIL_ROCKET"

-- getFlag(name) -> bool
function WellRocket.needed(getFlag)
  return getFlag(WellRocket.WELL) == true and getFlag(WellRocket.ROCKET) ~= true
end

function WellRocket.install(mod, exports)
  exports.wellRocketGuard = { fired = 0 }
  local busy = false
  local function getFlag(name)
    if not mod.world then return nil end
    local ok, v = pcall(mod.world.getFlag, mod.world, name)
    return ok and v or nil
  end
  local function check(why)
    if busy or not mod.world then return end
    local okW, ow = pcall(mod.world.overworld, mod.world)
    if not (okW and ow and ow.events) then return end
    if not WellRocket.needed(getFlag) then return end
    busy = true
    local ok, err = pcall(function()
      mod.world:setFlag(WellRocket.ROCKET, true)
      -- standing in Azalea: the Rocket goes now, not at the next map load
      if ow.rebuildPeople then ow:rebuildPeople({ seamless = true }) end
    end)
    busy = false
    local g = exports.wellRocketGuard
    g.fired, g.on = g.fired + 1, why
    if ok then
      mod.log:info("well Rocket guard (%s): the well is cleared, Kurt never sent the Rocket off; sent it", why)
    else
      g.error = tostring(err)
      mod.log:warn("well Rocket guard failed: %s", tostring(err))
    end
  end
  mod.events:on("flag.changed", function() check("flag.changed") end)
  mod.events:on("map.entered", function() check("map.entered") end)
  mod.events:on("save.loaded", function() check("save.loaded") end)
end

return WellRocket
