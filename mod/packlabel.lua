-- A PACK item menu row the game has no label for is printed under its own id
-- instead of crashing the game.
--
-- The engine's PackMenu:submenuLabel looks a row id (use, give, toss, sel,
-- quit) up in the cart's packSubmenu table and raises an error for anything
-- else. Another mod that appends its own row (Gen1WildUI's Modern Bag adds
-- PIN / UNPIN) then crashes every item's menu, the Super Candy's included.
-- Here the cart's label still wins; only a lookup that fails falls back to
-- the id itself, once logged.

local MARK = "__mapRandomizerPackLabel"

return function(mod)
  local ok, PackMenu = pcall(require, "src.ui.gen2.PackMenu")
  if not (ok and type(PackMenu) == "table" and type(PackMenu.submenuLabel) == "function") then
    return false
  end
  if rawget(PackMenu, MARK) then return true end
  local base = PackMenu.submenuLabel
  local warned = {}
  PackMenu.submenuLabel = function(screen, id, ...)
    local okLabel, label = pcall(base, screen, id, ...)
    if okLabel and label ~= nil then return label end
    local key = tostring(id)
    if not warned[key] and mod and mod.log then
      warned[key] = true
      mod.log:warn("PACK menu row %s has no label in the game's table (another mod's row?); showing it as %s",
        key, key)
    end
    return key
  end
  rawset(PackMenu, MARK, true)
  return true
end
