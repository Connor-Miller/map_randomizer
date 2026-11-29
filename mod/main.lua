-- map_randomizer: shuffles Gen 2 doors two-way, only ever on a seed the logic
-- proves beatable through Red (api 3, games gen2). docs/logic.md has the model.
--
-- Data: the logic runs on the player's own imported data, at runtime. API 3
-- serves `maps` through mod.content but refuses `tilesets` ("no canonical
-- record adapter"), and the collision quads live in the tilesets, so the
-- native tables are read where the engine hands them over: the mods.loaded
-- payload's `data` (gen2Maps / gen2Tilesets), else the warp hook's ctx.maps
-- and ctx.data. Nothing ROM-derived ships in this folder.

return function(mod)
  -- the sandbox's require resolves engine modules only; our own files load
  -- through mod:read + load (the pattern mods/example_lttp_overhaul uses)
  local loaded = {}
  local function modRequire(name)
    local hit = loaded[name]
    if hit ~= nil then return hit end
    local path = name:gsub("%.", "/") .. ".lua"
    local source = assert(mod:read(path), "map_randomizer: missing " .. path)
    local chunk = assert(load(source, "@map_randomizer/" .. path))
    local value = chunk(modRequire)
    loaded[name] = value
    return value
  end

  mod.options:define({
    { key = "seed", label = "SEED (0 = RANDOM)", type = "number", default = 0, min = 0, max = 4294967295, step = 1 },
  })

  -- Published for the AI bridge (mod.find("map_randomizer").exports). The
  -- table is the one the loader holds, so later fills are visible.
  local exports = {
    status = "pending", seed = nil, inputSeed = nil, layout = {},
    summary = { spheres = 0, keyAreas = 0 },
  }
  mod.exports = exports

  -- Completion (logic/completion.lua): the static list for the bridge, and a
  -- GOALS row on the start menu that shows what is beaten so far.
  local Completion = modRequire("logic.completion")
  local list = {}
  for i, item in ipairs(Completion.items) do
    list[i] = { id = item.id, label = item.label, region = item.region, flag = item.flag, after = item.after }
  end
  exports.completion = list

  local function progressText()
    local function getFlag(name)
      local value = mod.world and mod.world:getFlag(name)
      return value == true
    end
    local r = Completion.evaluate(getFlag)
    local by = { johto = { 0, 0 }, kanto = { 0, 0 }, league = { 0, 0 } }
    local next1
    for _, item in ipairs(r.items) do
      local b = by[item.region]
      b[2] = b[2] + 1
      if item.done then b[1] = b[1] + 1 elseif not next1 then next1 = item.label end
    end
    -- the message window holds two 18-character lines per page
    local text = ("GOALS %d/%d\nJOHTO %d/%d\fKANTO %d/%d\nLEAGUE %d/%d"):format(r.done, r.total,
      by.johto[1], by.johto[2], by.kanto[1], by.kanto[2], by.league[1], by.league[2])
    if r.complete then return text .. "\fRUN COMPLETE!" end
    return text .. "\fNEXT: " .. next1:upper()
  end

  -- The start menu keeps the world busy, so the message window opens once
  -- the menu closes (screen.popped); choosing GOALS arms it.
  local pendingProgress = false
  local function showProgress()
    local ok, err = mod.world:queueScript({ { "text", progressText() } })
    if ok then pendingProgress = false end
    return ok, err
  end
  if mod:supports("hooks", "ui.start_menu.items") then
    mod.hooks:wrap("ui.start_menu.items", function(next, game, items)
      items = next(game, items)
      items[#items + 1] = {
        label = "GOALS",
        onSelect = function()
          pendingProgress = true
          showProgress()
        end,
      }
      return items
    end)
    mod.events:on("screen.popped", function()
      if pendingProgress then showProgress() end
    end)
  end

  local state = { world = nil, layout = nil, input = nil, owners = nil, failed = nil }

  local function wantedInput()
    local opt = math.floor(tonumber(mod.options:get("seed")) or 0)
    if opt ~= 0 then return opt end
    local saved = tonumber(mod.save:get("inputSeed"))
    if saved then return saved end
    local fresh = math.floor((os.time() * 2654435761 + os.clock() * 1000003) % 4294967296)
    if fresh == 0 then fresh = 1 end
    mod.save:set("inputSeed", fresh)
    return fresh
  end

  local function buildWorld(maps, tilesets, data, source)
    if state.world or state.failed then return state.world end
    if not (type(maps) == "table" and type(tilesets) == "table") then return nil end
    -- the requirements catalog is Crystal's; Gold and Silver have no Battle
    -- Tower (and different story scripts), so refuse rather than guess
    if not maps.BATTLE_TOWER_OUTSIDE then
      state.failed = "unsupported game: the requirements catalog is Crystal-only"
      exports.status = state.failed
      mod.log:warn("%s; warps stay vanilla", state.failed)
      return nil
    end
    local Seed = modRequire("logic.seed")
    data = type(data) == "table" and data or {}
    local ok, world = pcall(Seed.world, maps, tilesets, { pokemon = data.pokemon, encounters = data.gen2Encounters })
    if not ok then
      state.failed = tostring(world)
      exports.status = "error: " .. state.failed
      mod.log:error("world build failed: %s", state.failed)
      return nil
    end
    state.world = world
    exports.dataSource = source
    return world
  end

  local function buildLayout()
    local world = state.world
    if not world then return nil end
    local input = wantedInput()
    if state.layout and state.input == input then return state.layout end
    local Seed = modRequire("logic.seed")
    local ok, derived, layout, proof = pcall(Seed.beatable, world, input)
    if not ok then
      exports.status = "error: " .. tostring(derived)
      mod.log:error("%s", tostring(derived))
      state.layout, state.input = nil, input
      return nil
    end
    state.layout, state.input = layout, input
    exports.status = "ready"
    exports.seed = derived
    exports.inputSeed = input
    local plain = {}
    for a, b in pairs(layout) do plain[a] = b end
    exports.layout = plain
    exports.summary = Seed.summary(world, proof)
    exports.attempts = proof.attempts
    mod.log:info("seed %d -> %d (%d attempts, %d spheres)", input, derived, proof.attempts, exports.summary.spheres)
    return layout
  end

  -- boot: build the world from the native tables; with a fixed seed the
  -- layout is built now too, so the exports are ready before the first warp
  mod.events:on("mods.loaded", function(payload)
    local data = payload and payload.data
    if type(data) == "table" and buildWorld(data.gen2Maps, data.gen2Tilesets, data, "mods.loaded") then
      if math.floor(tonumber(mod.options:get("seed")) or 0) ~= 0 then buildLayout() end
    end
  end)

  -- which (map, warp index) a warp row belongs to: warp rows are shared
  -- tables, so identity finds them (World:warpIndexOf does the same)
  local function ownerOf(maps, warpDef)
    local owners = state.owners
    if not owners then
      owners = setmetatable({}, { __mode = "k" })
      for mapId, def in pairs(maps) do
        if type(def) == "table" and type(def.warps) == "table" then
          for i, w in ipairs(def.warps) do owners[w] = { map = mapId, index = i } end
        end
      end
      state.owners = owners
    end
    return owners[warpDef]
  end

  -- The seam: every walked, carpet, elevator-exit and warpcheck warp passes
  -- through here (gen1recomp World:takeWarp). Fly, Dig, Escape Rope, the
  -- Magnet Train, script warps and connections never do; the logic keeps
  -- them as fixed edges.
  mod.hooks:wrap("warp.destination", function(next, destMapId, x, y, ctx)
    ctx = ctx or {}
    if not state.world then
      buildWorld(ctx.maps, ctx.data and ctx.data.gen2Tilesets, ctx.data, "warp.destination")
    end
    local layout = state.world and buildLayout()
    local owner = layout and ctx.warp and ctx.maps and ownerOf(ctx.maps, ctx.warp)
    if owner then
      local door = state.world.doors.byTile[owner.map] and state.world.doors.byTile[owner.map][owner.index]
      local targetId = door and door.pairable and layout[door.id]
      local target = targetId and state.world.doors.byId[targetId]
      if target and ctx.maps[target.map] then
        return next(target.map, target.arrivalX, target.arrivalY, ctx)
      end
    end
    return next(destMapId, x, y, ctx)
  end)
end
