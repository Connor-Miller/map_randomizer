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
    -- ADR 0007: "full" ends at Red; "johto" ends at Champion Lance and keeps
    -- Kanto and everything after the Elite Four vanilla and out of the pool
    { key = "scope", label = "SCOPE", type = "choice", default = "full",
      choices = { { "FULL GAME", "full" }, { "JOHTO", "johto" } } },
    -- ADR 0008: wild and trainer levels follow the badges held (read live)
    { key = "scaling", label = "LEVEL SCALING", type = "choice", default = "on",
      choices = { { "ON", "on" }, { "OFF", "off" } } },
  })

  -- Published for the AI bridge (mod.find("map_randomizer").exports). The
  -- table is the one the loader holds, so later fills are visible.
  local exports = {
    status = "pending", seed = nil, inputSeed = nil, scope = nil, layout = {},
    summary = { spheres = 0, keyAreas = 0 },
  }
  mod.exports = exports

  -- Completion (logic/completion.lua): the scope's list for the bridge, and a
  -- GOALS row on the start menu that shows what is beaten so far.
  local Completion = modRequire("logic.completion")
  local function publishCompletion(scope)
    local list = {}
    for i, item in ipairs(Completion.list(scope)) do
      list[i] = { id = item.id, label = item.label, region = item.region, flag = item.flag, after = item.after }
    end
    exports.completion = list
  end
  publishCompletion("full")

  local function progressText()
    local function getFlag(name)
      local value = mod.world and mod.world:getFlag(name)
      return value == true
    end
    local scope = exports.scope or "full"
    local r = Completion.evaluate(getFlag, scope)
    local by = { johto = { 0, 0 }, kanto = { 0, 0 }, league = { 0, 0 } }
    local next1
    for _, item in ipairs(r.items) do
      local b = by[item.region]
      b[2] = b[2] + 1
      if item.done then b[1] = b[1] + 1 elseif not next1 then next1 = item.label end
    end
    -- the message window holds two 18-character lines per page
    local text
    if scope == "johto" then
      text = ("GOALS %d/%d\nJOHTO %d/%d\fLEAGUE %d/%d"):format(r.done, r.total,
        by.johto[1], by.johto[2], by.league[1], by.league[2])
    else
      text = ("GOALS %d/%d\nJOHTO %d/%d\fKANTO %d/%d\nLEAGUE %d/%d"):format(r.done, r.total,
        by.johto[1], by.johto[2], by.kanto[1], by.kanto[2], by.league[1], by.league[2])
    end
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

  local state = { worlds = {}, data = nil, layout = nil, key = nil, owners = nil, failed = nil }

  -- The seed and scope a save plays with. The first time a save needs a
  -- layout they are taken from the options (seed 0 = a fresh random seed) and
  -- stored in the save together; from then on the stored pair wins, so
  -- changing either option mid-playthrough never reshuffles an existing save.
  -- A save from before scopes stored only a seed: it is a "full" save.
  local function wantedConfig()
    local saved = tonumber(mod.save:get("inputSeed"))
    if saved then
      local scope = mod.save:get("scope")
      if scope ~= "johto" then scope = "full" end
      return saved, scope
    end
    local opt = math.floor(tonumber(mod.options:get("seed")) or 0)
    local scope = mod.options:get("scope") == "johto" and "johto" or "full"
    if opt == 0 then
      opt = math.floor((os.time() * 2654435761 + os.clock() * 1000003) % 4294967296)
      if opt == 0 then opt = 1 end
    end
    mod.save:set("inputSeed", opt)
    mod.save:set("scope", scope)
    return opt, scope
  end

  -- remember the native tables; the world for a scope is built on demand
  local function useData(maps, tilesets, data, source)
    if state.data or state.failed then return state.data ~= nil end
    if not (type(maps) == "table" and type(tilesets) == "table") then return false end
    -- the requirements catalog is Crystal's; Gold and Silver have no Battle
    -- Tower (and different story scripts), so refuse rather than guess
    if not maps.BATTLE_TOWER_OUTSIDE then
      state.failed = "unsupported game: the requirements catalog is Crystal-only"
      exports.status = state.failed
      mod.log:warn("%s; warps stay vanilla", state.failed)
      return false
    end
    data = type(data) == "table" and data or {}
    state.data = { maps = maps, tilesets = tilesets, pokemon = data.pokemon, encounters = data.gen2Encounters,
      moves = data.moves }
    exports.dataSource = source
    return true
  end

  local function worldFor(scope)
    local world = state.worlds[scope]
    if world then return world end
    if not state.data or state.failed then return nil end
    local Seed = modRequire("logic.seed")
    local d = state.data
    local ok, built = pcall(Seed.world, d.maps, d.tilesets, { pokemon = d.pokemon, encounters = d.encounters, scope = scope })
    if not ok then
      state.failed = tostring(built)
      exports.status = "error: " .. state.failed
      mod.log:error("world build failed: %s", state.failed)
      return nil
    end
    state.worlds[scope] = built
    return built
  end

  local function buildLayout()
    local input, scope = wantedConfig()
    local key = scope .. ":" .. input
    if state.layout and state.key == key then return state.layout, state.worlds[scope] end
    local world = worldFor(scope)
    if not world then return nil end
    local Seed = modRequire("logic.seed")
    local ok, derived, layout, proof = pcall(Seed.beatable, world, input)
    if not ok then
      exports.status = "error: " .. tostring(derived)
      mod.log:error("%s", tostring(derived))
      state.layout, state.key = nil, key
      return nil
    end
    state.layout, state.key = layout, key
    exports.status = "ready"
    exports.seed = derived
    exports.inputSeed = input
    exports.scope = scope
    local plain = {}
    for a, b in pairs(layout) do plain[a] = b end
    exports.layout = plain
    exports.summary = Seed.summary(world, proof)
    exports.attempts = proof.attempts
    publishCompletion(scope)
    mod.log:info("seed %d (%s) -> %d (%d attempts, %d spheres)", input, scope, derived, proof.attempts,
      exports.summary.spheres)
    return layout, world
  end

  -- boot: keep the native tables; with a fixed seed the layout is built now
  -- too, so the exports are ready before the first warp
  mod.events:on("mods.loaded", function(payload)
    local data = payload and payload.data
    if type(data) == "table" and useData(data.gen2Maps, data.gen2Tilesets, data, "mods.loaded") then
      if math.floor(tonumber(mod.options:get("seed")) or 0) ~= 0 then buildLayout() end
    end
  end)

  -- Level scaling (logic/scaling.lua, ADR 0008). The option is read at every
  -- battle, so switching it only affects battles still to come.
  local Scaling = modRequire("logic.scaling")
  exports.levelFor = Scaling.levelFor()
  exports.scaling = { on = true, curve = {}, gymAces = {}, league = {} }
  for k = 0, 16 do exports.scaling.curve[k] = Scaling.CURVE[k] end
  for i, v in ipairs(Scaling.GYM_ACES) do exports.scaling.gymAces[i] = v end
  for k, v in pairs(Scaling.LEAGUE) do exports.scaling.league[k] = v end

  local function scalingOn()
    local on = mod.options:get("scaling") ~= "off"
    exports.scaling.on = on
    return on
  end
  local function badges()
    local n = 0
    for _, flag in ipairs(Scaling.BADGE_FLAGS) do
      if mod.world and mod.world:getFlag(flag) == true then n = n + 1 end
    end
    return n
  end
  local function speciesTable()
    return state.data and state.data.pokemon
  end
  local function randomInt(lo, hi)
    return lo + math.floor(math.random() * (hi - lo + 1))
  end
  local function scaleRoll(enc)
    if not (enc and enc.species and enc.level) then return enc end
    local sp, lv = Scaling.wild(enc.species, enc.level, badges(), randomInt, speciesTable())
    enc.species, enc.level = sp, lv
    return enc
  end
  local function guarded(what, fn, fallback)
    local ok, result = pcall(fn)
    if ok then return result end
    mod.log:warn("level scaling (%s) skipped: %s", what, tostring(result))
    return fallback
  end

  mod.hooks:wrap("encounter.roll", function(next, tables, ctx)
    local enc = next(tables, ctx)
    if not (enc and scalingOn()) then return enc end
    return guarded("wild", function() return scaleRoll(enc) end, enc)
  end)
  mod.hooks:wrap("encounter.fishing", function(next, rod, mapId, candidates, ctx)
    local roll = next(rod, mapId, candidates, ctx)
    if not (roll and scalingOn()) then return roll end
    return guarded("fishing", function() return scaleRoll(roll) end, roll)
  end)
  mod.hooks:wrap("trainer.party", function(next, classId, memberId, party)
    party = next(classId, memberId, party)
    if not (type(party) == "table" and scalingOn()) then return party end
    return guarded("trainer " .. tostring(classId), function()
      local k = badges()
      -- a gym leader's own badge does not count against him (a rematch)
      local own = Scaling.GYM_LEADERS[classId]
      if own and mod.world and mod.world:getFlag(own) == true then k = math.max(0, k - 1) end
      local plain = {}
      for i, mon in ipairs(party) do
        local names = {}
        for _, mv in ipairs(mon.moves or {}) do names[#names + 1] = type(mv) == "table" and mv.id or mv end
        plain[i] = { species = mon.species, level = mon.level, moves = names }
      end
      local scaled = Scaling.party(classId, plain, k, speciesTable())
      local moveData = state.data and state.data.moves or {}
      for i, mon in ipairs(party) do
        local s = scaled[i]
        mon.level = s.level
        if s.species ~= mon.species then mon.species = s.species end
        if s.movesChanged then
          local rows = {}
          for j, name in ipairs(s.moves) do
            local pp = moveData[name] and moveData[name].pp
            rows[j] = pp and { id = name, pp = pp, maxPp = pp } or { id = name }
          end
          mon.moves = rows
        end
        -- full HP at the new level: the battle's Mon.refreshStats recomputes
        -- the stats for the new level and caps HP to the real maximum
        mon.maxHp, mon.hp = 999, 999
      end
      return party
    end, party)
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
    if not state.data then
      useData(ctx.maps, ctx.data and ctx.data.gen2Tilesets, ctx.data, "warp.destination")
    end
    local layout, world
    if state.data then layout, world = buildLayout() end
    local owner = layout and ctx.warp and ctx.maps and ownerOf(ctx.maps, ctx.warp)
    if owner then
      local door = world.doors.byTile[owner.map] and world.doors.byTile[owner.map][owner.index]
      local targetId = door and door.pairable and layout[door.id]
      local target = targetId and world.doors.byId[targetId]
      if target and ctx.maps[target.map] then
        return next(target.map, target.arrivalX, target.arrivalY, ctx)
      end
    end
    return next(destMapId, x, y, ctx)
  end)
end
