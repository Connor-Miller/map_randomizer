-- Order guards: one-time story steps that shuffled doors let the player do
-- in an order vanilla never allows, after which the cart's own script can
-- never grant what the seed logic counts on. Each guard does what the
-- skipped script would have done, once its state is reached, so a save
-- already stuck repairs itself on load. Checked on map entry and save load
-- (and, where noted, on every flag change). Exported as
-- exports.orderGuards[id] = { fired, on }.
--
--   well_rocket (ADR 0020) AzaleaTown.asm's Slowpoke Tail Rocket at (31,9)
--       leaves only when Kurt is talked to BEFORE the well is cleared
--       (KurtsHouse.asm Kurt1). Well cleared, Rocket standing: send him off.
--   card_key (ADR 0023) the warehouse director (GoldenrodUndergroundWarehouse
--       .asm) only exists during the takeover; beat the Radio Tower boss
--       first and he is gone with the CARD KEY. Tower cleared, no card key:
--       give it and make the director's and the card slot's changes (Dept
--       Store B1F layout 1, the 3F shutter open).
--   floria (ADR 0023) Floria stands at Sudowoodo only once Goldenrod City's
--       map callback has run (GoldenrodCity.asm); Route 36 can come first.
--       Not met yet: put her there.
--   elms_aide (ADR 0023) the aide reaches the Violet Pokemon Center only
--       through Elm's SPECIALCALL_ASSISTANT, queued by Falkner's win, and any
--       later specialphonecall overwrites the one pending slot (Route 31,
--       Mr. Pokemon, the takeover). Falkner beaten, no Togepi egg, the aide
--       still away and that call no longer pending: make the call's changes
--       (engine/phone/scripts/elm.asm .assistant).

local ASSISTANT = 3 -- constants/phone_constants.asm SPECIALCALL_ASSISTANT

local OrderGuards = {}

-- get(name) -> bool for EVENT_* flags; ctx.call() the pending special call
OrderGuards.RULES = {
  { id = "well_rocket", onFlag = true,
    needed = function(get) return get("EVENT_CLEARED_SLOWPOKE_WELL") and not get("EVENT_AZALEA_TOWN_SLOWPOKETAIL_ROCKET") end,
    sets = { { "EVENT_AZALEA_TOWN_SLOWPOKETAIL_ROCKET", true } } },
  { id = "card_key",
    needed = function(get) return get("EVENT_CLEARED_RADIO_TOWER") and not get("EVENT_RECEIVED_CARD_KEY") end,
    sets = { { "EVENT_RECEIVED_CARD_KEY", true }, { "EVENT_GOLDENROD_DEPT_STORE_B1F_LAYOUT_1", true },
      { "EVENT_GOLDENROD_DEPT_STORE_B1F_LAYOUT_2", false }, { "EVENT_GOLDENROD_DEPT_STORE_B1F_LAYOUT_3", false },
      { "EVENT_USED_THE_CARD_KEY_IN_THE_RADIO_TOWER", true } },
    item = "CARD_KEY" },
  { id = "floria",
    needed = function(get) return not get("EVENT_MET_FLORIA") and get("EVENT_FLORIA_AT_SUDOWOODO") end,
    sets = { { "EVENT_FLORIA_AT_SUDOWOODO", false } } },
  { id = "elms_aide",
    needed = function(get, call)
      return get("EVENT_BEAT_FALKNER") and not get("EVENT_GOT_TOGEPI_EGG_FROM_ELMS_AIDE")
        and get("EVENT_ELMS_AIDE_IN_VIOLET_POKEMON_CENTER") and call() ~= ASSISTANT
    end,
    sets = { { "EVENT_ELMS_AIDE_IN_VIOLET_POKEMON_CENTER", false }, { "EVENT_ELMS_AIDE_IN_LAB", true } } },
}

function OrderGuards.install(mod, exports)
  local state = {}
  for _, r in ipairs(OrderGuards.RULES) do state[r.id] = { fired = 0 } end
  exports.orderGuards = state
  local busy = false
  local function get(name)
    if not mod.world then return false end
    local ok, v = pcall(mod.world.getFlag, mod.world, name)
    return ok and v == true
  end
  local function check(why, flagOnly)
    if busy or not mod.world then return end
    local okW, ow = pcall(mod.world.overworld, mod.world)
    if not (okW and ow and ow.events) then return end
    local function call()
      if not ow.specialCall then return nil end
      local ok, id = pcall(ow.specialCall, ow)
      return ok and tonumber(id) or nil
    end
    for _, r in ipairs(OrderGuards.RULES) do
      if (not flagOnly or r.onFlag) and r.needed(get, call) then
        busy = true
        local ok, err = pcall(function()
          for _, s in ipairs(r.sets) do mod.world:setFlag(s[1], s[2]) end
          if r.item then
            local sv = mod.game and mod.game.save
            if type(sv) == "table" then
              sv.inventory = sv.inventory or {}
              if not sv.inventory[r.item] then sv.inventory[r.item] = 1 end
            end
          end
          if ow.rebuildPeople then ow:rebuildPeople({ seamless = true }) end
        end)
        busy = false
        local st = state[r.id]
        st.fired, st.on = st.fired + 1, why
        if ok then
          mod.log:info("order guard %s (%s): made the skipped script's changes", r.id, why)
        else
          st.error = tostring(err)
          mod.log:warn("order guard %s failed: %s", r.id, tostring(err))
        end
      end
    end
  end
  mod.events:on("flag.changed", function() check("flag.changed", true) end)
  mod.events:on("map.entered", function() check("map.entered") end)
  mod.events:on("save.loaded", function() check("save.loaded") end)
end

return OrderGuards
