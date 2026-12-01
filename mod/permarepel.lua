-- PERMAREPEL: a key item that switches a REPEL on or off for good.
--
-- While it is on, the save's REPEL counter (save.repelSteps, the cart's
-- wRepelEffect) is topped up on every step, so it never runs out and never
-- says it wore off. Everything else is the engine's own REPEL
-- (World:repelSuppresses, CheckRepelEffect): a wild Pokemon below the level
-- of the first party member that is not fainted stays away, roaming Raikou
-- and Entei included; one at or above that level still appears. Fishing,
-- Headbutt, Rock Smash, the Bug Contest and scripted battles are not wild
-- rolls a REPEL touches, so they still happen.
--
-- Switching it off zeroes the counter. While it is on, a bought REPEL says
-- the one in effect is still working and is not used up (the engine's
-- "repel_active").
--
-- The switch is kept per save (mod.save "permarepel"). Every save gets one
-- PERMAREPEL in Key Items, switched off; it works from the PACK and from
-- SELECT once registered (both reach the item.use claim).

local ITEM = "PERMAREPEL"
-- the most a REPEL ever holds (MAX REPEL, engine/items/item_effects.asm),
-- so a converted .sav keeps a value the cart's byte can carry
local STEPS = 250

return function(mod, exports)
  exports.permarepelItem = ITEM
  exports.permarepel = false
  exports.permarepelState = "unavailable"

  local function save()
    local g = mod.game
    return g and g.save
  end
  local function isOn() return mod.save and mod.save:get("permarepel") == true end
  local function apply(sv)
    exports.permarepel = isOn()
    if type(sv) ~= "table" then return end
    if exports.permarepel then
      if (sv.repelSteps or 0) < STEPS then sv.repelSteps = STEPS end
    end
  end

  local function toggle(sv)
    local on = not isOn()
    mod.save:set("permarepel", on)
    exports.permarepel = on
    if type(sv) == "table" then sv.repelSteps = on and STEPS or 0 end
    if on then return "PERMAREPEL is ON.\fWeaker wild #MON\nwill stay away." end
    return "PERMAREPEL is OFF.\fWild #MON can\nappear again."
  end

  local function packOnTop(g)
    local top = g and g.stack and g.stack.top and g.stack:top()
    if type(top) == "table" and top.showMessage then return top end
    return nil
  end

  local items = mod.content and mod.content.items
  local itemEffects = mod.content and mod.content.item_effects
  if items and itemEffects and type(items.register) == "function" then
    -- the record serves Game2:usePartyItem (the bridge's use_item); the
    -- item.use claim below takes the PACK and SELECT
    local okE, errE = pcall(itemEffects.register, itemEffects, ITEM, { field = true, battle = false,
      needsTarget = false, use = function(ctx)
        local sv = (ctx and ctx.save) or save()
        return "kept", { toggle(sv) }
      end })
    local okI, errI = pcall(items.register, items, ITEM, { id = ITEM, name = "PERMAREPEL",
      price = 0, tossable = false, pocket = "KEY_ITEM", effect = ITEM,
      description = "Turns a REPEL<NEXT>on or off." })
    if okE and okI then exports.permarepelState = "key item" else
      mod.log:warn("PERMAREPEL not registered: %s / %s", tostring(errE), tostring(errI))
    end
    if mod:supports("hooks", "item.use") then
      mod.hooks:wrap("item.use", function(nextFn, g, battle, id, ...)
        if id ~= ITEM or battle ~= nil then return nextFn(g, battle, id, ...) end
        g = g or mod.game
        local ok, text = pcall(toggle, g and g.save)
        if not ok then
          mod.log:warn("PERMAREPEL failed: %s", tostring(text))
          return true
        end
        local pack = packOnTop(g)
        if pack then pack:showMessage(text) elseif g and g.say then g:say(text) end
        return true
      end)
    end
  end

  -- one per save, in Key Items, never a second
  local function give(payload)
    local sv = payload and payload.save
    if exports.permarepelState ~= "key item" or type(sv) ~= "table" then return end
    sv.inventory = sv.inventory or {}
    if not sv.inventory[ITEM] then sv.inventory[ITEM] = 1 end
    apply(sv)
  end
  mod.events:on("save.created", give)
  mod.events:on("save.loaded", give)
  -- world.stepped fires before the step is counted (World: the coord events,
  -- then CountStep), so the counter never reaches the step that ends it
  mod.events:on("world.stepped", function()
    if isOn() then apply(save()) end
  end)
end
