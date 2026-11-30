-- The cart's own map blocks and object cells, put back before a save loads.
--
-- The engine's changeblock (World:replaceBlock) and moveobject
-- (World:moveObject) write into the map tables the whole session shares,
-- and only the World that made an edit can undo it (World:restoreBlocks /
-- restoreObjectSpawns, on its next map load). CONTINUE, QUIT and a soft
-- reset build a new World, so the old one's edits stay: the Goldenrod
-- shutters stay open, a Ruins pit stays open, Elm stays at (3,4), while
-- the loaded save's flags say otherwise (gen1recomp#3172).
--
-- capture(maps) runs at mods.loaded, before any map loads, and copies every
-- map's blocks and every object's cell. restore(snapshot) writes them back
-- into the live tables wherever they differ. The mod calls it on
-- save.loading (CONTINUE and a checkpoint load, before the World starts and
-- reads the map) and on save.created (NEW GAME, before the world starts);
-- each map's callbacks then reapply what the save's flags say when it loads.
--
--   Pristine.capture(maps) -> snapshot
--   Pristine.restore(snapshot) -> blocks restored, objects moved back

local Pristine = {}

function Pristine.capture(maps)
  local snap = { maps = maps, blocks = {}, objects = {} }
  for id, def in pairs(maps or {}) do
    if type(def) == "table" then
      if type(def.blocks) == "table" then
        local copy = {}
        for i, b in ipairs(def.blocks) do copy[i] = b end
        snap.blocks[id] = copy
      end
      if type(def.objects) == "table" then
        local list = {}
        for i, obj in pairs(def.objects) do
          if type(obj) == "table" then list[#list + 1] = { obj = obj, x = obj.x, y = obj.y } end
        end
        snap.objects[id] = list
      end
    end
  end
  return snap
end

function Pristine.restore(snap)
  if not snap then return 0, 0 end
  local blocks, objects = 0, 0
  for id, copy in pairs(snap.blocks) do
    local def = snap.maps[id]
    local live = type(def) == "table" and def.blocks
    if type(live) == "table" and live ~= copy then
      for i, b in ipairs(copy) do
        if live[i] ~= b then live[i] = b; blocks = blocks + 1 end
      end
    end
  end
  for _, list in pairs(snap.objects) do
    for _, o in ipairs(list) do
      if o.obj.x ~= o.x or o.obj.y ~= o.y then
        o.obj.x, o.obj.y = o.x, o.y
        objects = objects + 1
      end
    end
  end
  return blocks, objects
end

return Pristine
