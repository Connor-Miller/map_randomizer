-- A box with no name of its own reads as BOX<n> even when the caller does not
-- hand over the game's data, instead of crashing the game.
--
-- Since gen1recomp 0.4.6 the engine's Boxes.defaultName looks the word "BOX"
-- up in the cart's text (SetDefaultBoxNames.Box) through the data argument,
-- and raises when it is missing. Another mod written before that change
-- (Gen1WildUI's POKEMON BOX calls Boxes.name(save, index)) then crashes on
-- every box still carrying its default name. Here the cart's text still wins;
-- only a lookup that fails falls back to the engine's old "BOX" .. index,
-- once logged.

local MARK = "__mapRandomizerBoxName"

return function(mod)
  local ok, Boxes = pcall(require, "src.core.gen2.Boxes")
  if not (ok and type(Boxes) == "table" and type(Boxes.defaultName) == "function") then
    return false
  end
  if rawget(Boxes, MARK) then return true end
  local base = Boxes.defaultName
  local warned = false
  Boxes.defaultName = function(index, data, ...)
    local okName, name = pcall(base, index, data, ...)
    if okName and name ~= nil then return name end
    if not warned and mod and mod.log then
      warned = true
      mod.log:warn("box %s has no name and the caller gave no game text (another mod's box screen?); showing BOX%s",
        tostring(index), tostring(index))
    end
    return "BOX" .. tostring(index)
  end
  rawset(Boxes, MARK, true)
  return true
end
