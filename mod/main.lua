-- map_randomizer: reroutes Gen 2 warps (api 3, games gen2).
return function(mod)
  -- The seam: every Gen 2 warp's resolved destination passes through
  -- warp.destination (gen1recomp src/world/gen2/World.lua, World:takeWarp).
  -- Return (mapId, x, y). The engine refuses a map that isn't loaded and the
  -- warp is not taken. ctx = { warp, lastMap, destWarp, data, maps }.
  mod.hooks:wrap("warp.destination", function(next, destMapId, x, y, ctx)
    return next(destMapId, x, y, ctx)
  end)
end
