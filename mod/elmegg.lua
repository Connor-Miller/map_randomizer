-- PROF. ELM takes the MYSTERY EGG after the ZEPHYRBADGE too (ADR 0022).
--
-- ElmsLab.asm ProfElmScript, ElmCheckGotEggAgain:
--   checkevent EVENT_GOT_TOGEPI_EGG_FROM_ELMS_AIDE / iftrue ...
--   checkflag ENGINE_ZEPHYRBADGE  / iftrue ElmAideHasEggScript
--   checkevent EVENT_GAVE_MYSTERY_EGG_TO_ELM / iftrue ElmStudyingEggScript
--   checkevent EVENT_GOT_MYSTERY_EGG_FROM_MR_POKEMON / iftrue ElmAfterTheftScript
-- In vanilla the egg always reaches Elm before Falkner. With shuffled doors
-- Falkner can come first, and then Elm only talks about his aide: the egg is
-- never handed in, so Route 30's battle demo never clears and the aide's
-- Poke Balls never come (johto seed 202 AI run, j202-17-stuck-no-gave-egg).
--
-- Fix: in ELMS_LAB, while the egg from Mr. Pokemon is in the bag and not yet
-- given, the ZEPHYRBADGE check is skipped (the script.command seam, like
-- catalog.sceneFixes). wScriptVar still holds the check before it (the
-- Togepi egg, false on this path), so the iftrue falls through and the cart's
-- own ElmAfterTheftScript takes the egg, sets the events and scenes, and
-- talks. Nothing else in the lab checks that badge.

local MAP = "ELMS_LAB"
local BADGE = "ENGINE_ZEPHYRBADGE"

return function(mod, exports)
  exports.elmEggFix = { skipped = 0 }
  if not mod:supports("hooks", "script.command") then return end
  local function flag(name)
    return mod.world and mod.world:getFlag(name) == true
  end
  local function holdsEgg()
    local g = mod.game
    local inv = g and g.save and g.save.inventory
    return type(inv) == "table" and (tonumber(inv.MYSTERY_EGG) or 0) > 0
  end
  -- the badge's engine flag id, and whether it is held
  local function badge()
    local ok, w = pcall(mod.world.overworld, mod.world)
    if not (ok and w and w.engineFlagId and w.engineFlag) then return nil end
    local okId, id = pcall(w.engineFlagId, w, BADGE)
    if not okId then return nil end
    local okH, held = pcall(w.engineFlag, w, id)
    return id, okH and held == true
  end
  mod.hooks:wrap("script.command", function(next, ctx, name, args, cmd)
    if name == "checkflag" and ctx and ctx.mapId == MAP and type(cmd) == "table" and mod.world then
      local id, held = badge()
      if id ~= nil and held and cmd.flag == id and flag("EVENT_GOT_MYSTERY_EGG_FROM_MR_POKEMON")
          and not flag("EVENT_GAVE_MYSTERY_EGG_TO_ELM") and holdsEgg() then
        exports.elmEggFix.skipped = exports.elmEggFix.skipped + 1
        return nil
      end
    end
    return next(ctx, name, args, cmd)
  end)
end
