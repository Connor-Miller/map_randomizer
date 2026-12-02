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
    -- ADR 0014: a field move needs only the HM and its badge (hmfree.lua);
    -- stored with the save like scope, since the logic depends on it
    { key = "hm_free", label = "FIELD MOVES", type = "choice", default = "on",
      choices = { { "BADGE ONLY", "on" }, { "NEEDS LEARNER", "off" } } },
    -- ADR 0008: wild and trainer levels follow the badges held (read live)
    { key = "scaling", label = "LEVEL SCALING", type = "choice", default = "on",
      choices = { { "ON", "on" }, { "OFF", "off" } } },
    -- ADR 0017: how far enemy levels sit toward the level cap (scaling only, read live)
    { key = "difficulty", label = "DIFFICULTY", type = "choice", default = "easy",
      choices = { { "EASY", "easy" }, { "MEDIUM", "medium" }, { "HARD", "hard" } } },
    -- ADR 0012: no EXP past the next required opponent's ace (scaling only)
    { key = "level_cap", label = "LEVEL CAP", type = "choice", default = "off",
      choices = { { "OFF", "off" }, { "ON", "on" } } },
    -- ADR 0013: NPC markers (markers.lua), read live
    { key = "npc_markers", label = "NPC MARKERS", type = "choice", default = "on",
      choices = { { "ON", "on" }, { "OFF", "off" } } },
  })

  -- Published for the AI bridge (mod.find("map_randomizer").exports). The
  -- table is the one the loader holds, so later fills are visible.
  local exports = {
    status = "pending", seed = nil, inputSeed = nil, scope = nil, layout = {},
    summary = { spheres = 0, keyAreas = 0 },
  }
  mod.exports = exports

  -- ---- NPC markers (ADR 0013): everything lives in markers.lua ----
  modRequire("markers")(mod, exports)
  -- ---- FIELD MOVES: BADGE ONLY (ADR 0014): hmfree.lua, reads exports.hmFree ----
  modRequire("hmfree")(mod, exports)
  -- ---- the Radio Tower takeover at 7 badges, any order (ADR 0016): takeover.lua ----
  modRequire("takeover").install(mod, exports)
  -- ---- the Azalea well Rocket, Kurt or no Kurt (ADR 0020): wellrocket.lua ----
  modRequire("wellrocket").install(mod, exports)
  -- ---- PROF. ELM takes the egg after the ZEPHYRBADGE too (ADR 0022): elmegg.lua ----
  modRequire("elmegg")(mod, exports)
  -- ---- a PACK menu row with no label (another mod's PIN) shows its id: packlabel.lua ----
  modRequire("packlabel")(mod)
  -- ---- a box name asked for without the game's text (another mod's box) reads BOX<n>: boxname.lua ----
  modRequire("boxname")(mod)
  -- ---- PERMAREPEL: a key item that switches a never-ending REPEL (ADR 0018): permarepel.lua ----
  modRequire("permarepel")(mod, exports)
  -- ---- end NPC markers ----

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

  local function liveFlag(name)
    if not mod.world then return false end
    local ok, value = pcall(mod.world.getFlag, mod.world, name)
    return ok and value == true
  end
  -- Completion is sticky (completion.lua): the first time an item's flags
  -- hold, it goes into this save's record, so the league stays beaten after
  -- Indigo Plateau's Center clears its flags for a rematch.
  -- Red is an event item (completion.lua): only the clear-to-set of his
  -- flag in Silver Cave Room 3 records him (flag.changed below), and an
  -- older build's record the flags contradict is dropped here.
  local eventWas = {}
  local function noteEventFlags()
    if not mod.world then return end
    for _, item in ipairs(Completion.items) do
      if item.event then eventWas[item.flag] = liveFlag(item.flag) end
    end
  end
  local function syncCompleted(transition)
    local stored = mod.save:get("completed")
    local base = type(stored) == "table" and stored or {}
    local record, newly = Completion.record(base, liveFlag)
    local dropped = {}
    if mod.world then
      if transition then
        local okHere, here = pcall(mod.world.current, mod.world)
        local more
        record, more = Completion.transition(record, liveFlag, eventWas,
          okHere and type(here) == "table" and here.mapId or nil)
        for _, id in ipairs(more) do newly[#newly + 1] = id end
      end
      record, dropped = Completion.repair(record, liveFlag)
      if #dropped > 0 then
        exports.completionRepaired = dropped
        mod.log:info("completion: dropped %s, recorded by an older build (the flags say not beaten)",
          table.concat(dropped, ", "))
      end
    end
    if #newly > 0 or #dropped > 0 or type(stored) ~= "table" then mod.save:set("completed", record) end
    local list = {}
    for _, item in ipairs(Completion.items) do if record[item.id] then list[#list + 1] = item.id end end
    exports.completed = list
    return record
  end
  exports.completed = {}
  local levelCapRefresh -- set by the level cap block below (ADR 0012)

  local function progressText()
    local getFlag = liveFlag
    local scope = exports.scope or "full"
    local r = Completion.evaluate(getFlag, scope, mod.world and syncCompleted() or mod.save:get("completed"))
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
    -- an older build's layout that today's logic finds can strand (ADR 0007)
    local check = exports.layoutCheck
    if check and (check.strandings > 0 or not check.beatable) then
      text = text .. "\fOLD LAYOUT: IT MAY\nSTRAND YOU. SAVE\fOFTEN, OR START\nA NEW SEED."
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
  local qol = {} -- ui/qol.lua (ADR 0015) fills it at the end of this file
  if mod:supports("hooks", "ui.start_menu.items") then
    mod.hooks:wrap("ui.start_menu.items", function(next, game, items)
      items = next(game, items)
      items[#items + 1] = {
        label = "GOALS",
        onSelect = function(g)
          -- the GOALS / DOORS screen; the message window if it can't open
          if qol.openGoals and qol.openGoals(g or game, progressText) then return end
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
  -- A save from before scopes stored only a seed: it is a "full" save. A
  -- save from before hm_free (ADR 0014) was built needing learners: off.
  local function wantedConfig()
    local saved = tonumber(mod.save:get("inputSeed"))
    if saved then
      local scope = mod.save:get("scope")
      if scope ~= "johto" then scope = "full" end
      return saved, scope, mod.save:get("hmFree") == true
    end
    local opt = math.floor(tonumber(mod.options:get("seed")) or 0)
    local scope = mod.options:get("scope") == "johto" and "johto" or "full"
    local hmFree = mod.options:get("hm_free") ~= "off"
    if opt == 0 then
      opt = math.floor((os.time() * 2654435761 + os.clock() * 1000003) % 4294967296)
      if opt == 0 then opt = 1 end
    end
    mod.save:set("inputSeed", opt)
    mod.save:set("scope", scope)
    mod.save:set("hmFree", hmFree)
    return opt, scope, hmFree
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
    -- The engine's changeblock writes into these same map tables
    -- (World:replaceBlock edits def.blocks in place, and only the World that
    -- made the edit can undo it), so a block changed in one World survives
    -- CONTINUE, a checkpoint load or QUIT in the same session. The logic must
    -- see the cart's own blocks: keep a copy of every map's blocks as they
    -- were when the mod first got them (mods.loaded, before any map loads).
    -- Warp, object and script rows stay shared, so warp identity still works.
    local pristine = {}
    for id, def in pairs(maps) do
      if type(def) == "table" and type(def.blocks) == "table" then
        local copy = {}
        for k, v in pairs(def) do copy[k] = v end
        local blocks = {}
        for i, b in ipairs(def.blocks) do blocks[i] = b end
        copy.blocks = blocks
        pristine[id] = copy
      else
        pristine[id] = def
      end
    end
    state.data = { maps = pristine, tilesets = tilesets, pokemon = data.pokemon, encounters = data.gen2Encounters,
      moves = data.moves, trainers = data.gen2Trainers or data.trainers }
    -- and put the cart's blocks and object cells back before every save
    -- loads (pristine.lua, gen1recomp#3172)
    state.snapshot = modRequire("pristine").capture(maps)
    exports.dataSource = source
    return true
  end

  local function worldKey(scope, hmFree) return scope .. (hmFree and ":hm_free" or "") end
  local function worldFor(scope, hmFree)
    local world = state.worlds[worldKey(scope, hmFree)]
    if world then return world end
    if not state.data or state.failed then return nil end
    local Seed = modRequire("logic.seed")
    local d = state.data
    local ok, built = pcall(Seed.world, d.maps, d.tilesets, { pokemon = d.pokemon, encounters = d.encounters, scope = scope,
      hmFree = hmFree })
    if not ok then
      state.failed = tostring(built)
      exports.status = "error: " .. state.failed
      mod.log:error("world build failed: %s", state.failed)
      return nil
    end
    state.worlds[worldKey(scope, hmFree)] = built
    return built
  end

  -- A save's layout is built once and stored with it (ADR 0007), so a mod
  -- update can never reshuffle an existing playthrough. Stored under
  -- `savedLayout` = { seed, derived, scope, hmFree, logicVersion, layout }, one
  -- direction per pair (A -> B with A < B; at most 375 entries).
  local function storedLayout()
    local saved = mod.save:get("savedLayout")
    if type(saved) == "table" and type(saved.layout) == "table" then return saved end
    return nil
  end
  local function bothWays(oneWay)
    local out = {}
    for a, b in pairs(oneWay) do out[a], out[b] = b, a end
    return out
  end
  local function publish(world, input, scope, derived, layout, source, summary, attempts)
    exports.status = "ready"
    exports.seed = derived
    exports.inputSeed = input
    exports.scope = scope
    exports.hmFree = world.hmFree == true
    exports.layoutSource = source
    local plain = {}
    for a, b in pairs(layout) do plain[a] = b end
    exports.layout = plain
    if summary then exports.summary = summary end
    exports.attempts = attempts
    publishCompletion(scope)
  end

  -- The Pokemon Centers a whiteout may land in (ADR 0009): the ones the
  -- anti-strand proof shows walk home without blacking out
  -- (logic/strand.lua, safeCenters). A stored layout gets them from its own
  -- sweep, so they always match the layout in play.
  -- Returns the stored layout's own sweep and strand check, when it ran one.
  local function publishSafeCenters(world, layout, proof)
    local list = proof and proof.strand and proof.strand.safeCenters
    local checked
    if not list then
      local ok, got = pcall(function()
        local r = modRequire("logic.logic").run(world, layout)
        r.strand = modRequire("logic.strand").check(world, r)
        return r
      end)
      if ok then list, checked = got.strand.safeCenters, got
      else mod.log:warn("safe Centers not computed: %s", tostring(got)) end
    end
    state.safeCenters = {}
    exports.safeCenters = {}
    for i, id in ipairs(list or {}) do
      state.safeCenters[id] = true
      exports.safeCenters[i] = id
    end
    return checked
  end

  local function buildLayout()
    local input, scope, hmFree = wantedConfig()
    local saved = storedLayout()
    if saved then
      input, scope = tonumber(saved.seed) or input, saved.scope == "johto" and "johto" or "full"
      hmFree = saved.hmFree == true
    end
    local key = worldKey(scope, hmFree) .. ":" .. input
    if state.layout and state.key == key then return state.layout, state.worlds[worldKey(scope, hmFree)] end
    local world = worldFor(scope, hmFree)
    if not world then return nil end
    -- a stored layout is used as it is, if every id is still a door here
    if saved then
      local bad = 0
      for a, b in pairs(saved.layout) do
        if not (world.doors.byId[a] and world.doors.byId[b]) then bad = bad + 1 end
      end
      if bad == 0 then
        local layout = bothWays(saved.layout)
        state.layout, state.key = layout, key
        publish(world, input, scope, saved.derived, layout, "save", nil, nil)
        local checked = publishSafeCenters(world, layout, nil)
        exports.logicVersion = saved.logicVersion
        -- a layout another build proved is re-checked under this build's
        -- logic (it is still the one in play); strandings are reported, not
        -- fixed, since reshuffling would move every door of a playthrough
        local Seed = modRequire("logic.seed")
        exports.layoutCheck = nil
        if saved.logicVersion ~= Seed.LOGIC_VERSION and checked then
          local n = #(checked.strand.failures or {})
          exports.layoutCheck = { logicVersion = Seed.LOGIC_VERSION, from = saved.logicVersion,
            beatable = checked.beatable == true, strandings = n }
          if n > 0 or not checked.beatable then
            exports.layoutWarning = ("this layout is from build %s; today's logic finds %s"):format(
              tostring(saved.logicVersion), checked.beatable and (n .. " place(s) it can strand you") or "it unbeatable")
            mod.log:warn("%s (first: %s)", exports.layoutWarning,
              n > 0 and modRequire("logic.strand").describe(world, checked.strand.failures[1]) or tostring(checked.reason))
          end
        end
        mod.log:info("seed %d (%s): stored layout from build %s", input, scope, tostring(saved.logicVersion))
        return layout, world
      end
      mod.log:warn("stored layout has %d unknown doors on this cart; rebuilding from its seed", bad)
      exports.layoutWarning = ("stored layout did not fit this cart (%d unknown doors); rebuilt from seed %d"):format(bad, input)
    end
    local Seed = modRequire("logic.seed")
    local ok, derived, layout, proof = pcall(Seed.beatable, world, input)
    if not ok then
      exports.status = "error: " .. tostring(derived)
      mod.log:error("%s", tostring(derived))
      state.layout, state.key = nil, key
      return nil
    end
    state.layout, state.key = layout, key
    local oneWay = {}
    for a, b in pairs(layout) do if a < b then oneWay[a] = b end end
    mod.save:set("savedLayout", { seed = input, derived = derived, scope = scope, hmFree = hmFree,
      logicVersion = Seed.LOGIC_VERSION, layout = oneWay })
    publish(world, input, scope, derived, layout, "built", Seed.summary(world, proof), proof.attempts)
    publishSafeCenters(world, layout, proof)
    exports.logicVersion = Seed.LOGIC_VERSION
    if exports.layoutWarning then exports.status = "ready (" .. exports.layoutWarning .. ")" end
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

  -- A save was adopted (CONTINUE, a bridge checkpoint, NEW GAME): the
  -- engine has pointed mod.save at that save's modData (Game2:adoptSave), so
  -- the layout cached for the boot (or for the previous save) may not be
  -- this save's. Drop it and read the save's own: its stored layout if it
  -- has one ("save"), else a new one, stored now (ADR 0007).
  local function adoptSave(why)
    state.layout, state.key, state.safeCenters = nil, nil, nil
    exports.layoutWarning = nil
    if state.data and not state.failed then
      local ok, err = pcall(buildLayout)
      if not ok then mod.log:warn("layout after %s failed: %s", why, tostring(err)) end
    end
  end
  local function restoreMaps(why)
    if not state.snapshot then return end
    local b, o = modRequire("pristine").restore(state.snapshot)
    exports.restoredMaps = { blocks = b, objects = o, on = why }
    if b + o > 0 then mod.log:info("%s: put back %d map blocks and %d objects the last session moved", why, b, o) end
  end
  mod.events:on("save.loading", function() restoreMaps("save.loading") end)
  mod.events:on("save.loaded", function() adoptSave("save.loaded"); eventWas = {}; noteEventFlags(); syncCompleted() end)
  mod.events:on("save.created", function()
    restoreMaps("save.created"); adoptSave("save.created"); eventWas = {}; noteEventFlags(); syncCompleted()
  end)
  -- a flag was set: record any completion item that now holds. A script
  -- write (setevent at the end of a league battle) is the only way these
  -- flags change, and every one comes through here (gen2 Events:set).
  mod.events:on("flag.changed", function(payload)
    if not (payload and mod.world) then return end
    if payload.value == true then
      syncCompleted(true)
      if levelCapRefresh then levelCapRefresh() end
    end
    noteEventFlags()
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
  -- league progress (defined with the level cap below)
  local leagueProgress
  -- the difficulty's window (ADR 0017): nil on Easy; k is the badge count
  -- the battle is scaled for
  local function difficulty()
    local d = mod.options:get("difficulty")
    if not Scaling.DIFFICULTIES[d] then d = "easy" end
    exports.scaling.difficulty = d
    return d
  end
  -- exports.scaling.window and .band (the wild band now) are for the
  -- bridge's previews; refreshed with the level cap and at every battle
  local function window(k)
    local d = difficulty()
    local w
    if d ~= "easy" then
      w = Scaling.difficultyWindow(d, k, leagueProgress and leagueProgress() or 0, exports.scope or "full")
    end
    exports.scaling.window = w
    exports.scaling.band = w and Scaling.wildBand(k, w) or nil
    return w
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
    local k = badges()
    local sp, lv = Scaling.wild(enc.species, enc.level, k, randomInt, speciesTable(), window(k))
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
      -- the rival fields the team he would have at these badges (ADR 0008
      -- amendment): the earlier encounter's members, by evolution line
      local earlier, earlierClass = Scaling.rivalTeam(classId, memberId, k)
      local roster = earlier and state.data and state.data.trainers
      roster = roster and roster.classes and roster.classes[earlierClass]
      if roster then
        local team
        for _, t in pairs(roster.trainers or {}) do if t.id == earlier then team = t.party end end
        local picked = team and Scaling.matchTeam(plain, team, speciesTable())
        if picked then
          local subset, subPlain = {}, {}
          for j, p in ipairs(picked) do
            subset[j] = party[p.index]
            subPlain[j] = { species = p.species, level = p.level, moves = plain[p.index].moves }
          end
          party, plain = subset, subPlain
          exports.rivalTeam = { member = tostring(memberId), as = earlier, size = #party }
        end
      end
      local w = window(k)
      local scaled = Scaling.party(classId, plain, k, speciesTable(), w)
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
      -- Hard: a major battle fields 4-6 (Scaling.padTeam); the rival's extra
      -- members come from his final team
      local pool
      if Scaling.RIVALS[classId] and w then
        local starter = tostring(memberId):match("_(%u+)$")
        local final = state.data and state.data.trainers
        final = final and final.classes and final.classes.RIVAL2
        for _, t in pairs(final and final.trainers or {}) do
          if starter and t.id == "RIVAL2_2_" .. starter then
            pool = {}
            for _, m in ipairs(t.party or {}) do pool[#pool + 1] = m.species end
          end
        end
      end
      local extra = Scaling.padTeam(classId, tostring(classId) .. ":" .. tostring(memberId), scaled, k,
        speciesTable(), w, pool)
      for _, e in ipairs(extra) do
        local rows = {}
        for j, name in ipairs(e.moves or {}) do
          local pp = moveData[name] and moveData[name].pp
          rows[j] = pp and { id = name, pp = pp, maxPp = pp } or { id = name }
        end
        party[#party + 1] = { species = e.species, level = e.level, moves = rows, maxHp = 999, hp = 999 }
      end
      if #extra > 0 then exports.lastPadded = { member = tostring(memberId), added = #extra, size = #party } end
      return party
    end, party)
  end)

  -- Level cap and the Super Rare Candy (ADR 0012). The cap is the scaled ace
  -- of the next required opponent (Scaling.levelCap); it applies only with
  -- both `scaling` and `level_cap` on. The candy raises the party to that
  -- level (with the cap off too, while scaling is on).
  local LevelUp = modRequire("logic.levelup")
  local LEAGUE_FLAGS = { "EVENT_BEAT_ELITE_4_WILL", "EVENT_BEAT_ELITE_4_KOGA", "EVENT_BEAT_ELITE_4_BRUNO",
    "EVENT_BEAT_ELITE_4_KAREN" }
  leagueProgress = function()
    local record = syncCompleted()
    if record.RED then return 6 end
    if record.LANCE or liveFlag("EVENT_BEAT_ELITE_FOUR") then return 5 end
    local n = 0
    for _, f in ipairs(LEAGUE_FLAGS) do
      if liveFlag(f) then n = n + 1 else break end
    end
    return n
  end
  -- the next opponent's ace while scaling is on (nil otherwise)
  local function nextAce()
    if not scalingOn() then return nil end
    return Scaling.levelCap(badges(), leagueProgress(), exports.scope or "full")
  end
  local function capOn() return scalingOn() and mod.options:get("level_cap") == "on" end
  local function levelCap()
    if scalingOn() then window(badges()) else exports.scaling.window, exports.scaling.band = nil, nil end
    local cap = capOn() and nextAce() or nil
    exports.levelCapOn = capOn()
    exports.levelCap = cap
    return cap
  end
  levelCapRefresh = levelCap
  exports.levelCapOn, exports.levelCap, exports.levelCapItem = false, nil, "SUPER_RARE_CANDY"

  -- exp.gain: every battle EXP award to one party mon (gen2 Battle
  -- giveExperiencePass); a mon at the cap gets 0, one below it at most what
  -- reaches the cap. A mon above the cap keeps its level.
  mod.hooks:wrap("exp.gain", function(next, ctx)
    local amount = next(ctx)
    if type(amount) ~= "number" or amount <= 0 or not capOn() then return amount end
    return guarded("level cap", function()
      local cap = levelCap()
      local mon = ctx and ctx.mon
      if not (cap and mon and mon.level) then return amount end
      if mon.level >= cap then return 0 end
      local exp = mon.native and mon.native.experience or LevelUp.expAt(speciesTable(), mon.species, mon.level)
      local room = LevelUp.expAt(speciesTable(), mon.species, cap) - exp
      return math.max(0, math.min(amount, room))
    end, amount)
  end)

  -- Day Care withdrawals: Breeding.withdraw has no hook and rebuilds the mon
  -- at whatever level its steps bought. The Day Care screen
  -- (Gen2DayCareMenu) is the one place a mon comes back, so the party is
  -- noted when it opens, and a new party mon above the cap when it closes
  -- is put at the cap (LevelUp.setLevel: experience, stats, full HP; its
  -- moves stay). The fee is the cart's, for the levels it grew.
  local dayCareParty
  mod.events:on("screen.pushed", function(payload)
    local st = payload and payload.state
    if not (type(st) == "table" and st.screenId == "Gen2DayCareMenu") then return end
    dayCareParty = {}
    for _, mon in ipairs((st.save and st.save.party) or {}) do dayCareParty[mon] = true end
  end)
  mod.events:on("screen.popped", function(payload)
    local st = payload and payload.state
    if not (dayCareParty and type(st) == "table" and st.screenId == "Gen2DayCareMenu") then return end
    local before = dayCareParty
    dayCareParty = nil
    guarded("day care cap", function()
      local cap = capOn() and levelCap()
      if not cap then return end
      for _, mon in ipairs((st.save and st.save.party) or {}) do
        if not before[mon] and not mon.isEgg and (mon.level or 0) > cap then
          LevelUp.setLevel(mon, speciesTable(), cap)
          exports.dayCareCapped = { species = mon.species, level = cap }
        end
      end
    end)
  end)

  -- The engine's level-up tail after a candy level (Game2:afterRareCandy:
  -- learn the level's moves with the forget prompt, then the evolution
  -- check), run once the menu that used the item has closed.
  local pendingLevels
  local function runLevels(game)
    local queue = pendingLevels
    pendingLevels = nil
    if not (queue and game and type(game.afterRareCandy) == "function") then return end
    local i = 0
    local function step()
      i = i + 1
      local job = queue[i]
      if not job then return end
      if job.raise then
        -- by party slot: an evolution puts a new record in the slot, and
        -- the next level must go to that one
        local mon = job.party and job.party[job.slot]
        if not (mon and (mon.level or 0) < job.upTo) then return step() end
        local r = LevelUp.raise(mon, speciesTable())
        if not r then return step() end
        game:afterRareCandy(mon, { learned = r.learned }, step)
      else
        game:afterRareCandy(job.mon, { learned = job.learned }, step)
      end
    end
    step()
  end
  local pendingGame, pendingScreen
  mod.events:on("screen.popped", function(payload)
    if not pendingLevels then return end
    local st = payload and payload.state
    if pendingScreen and not (type(st) == "table" and st.screenId == pendingScreen) then return end
    pendingScreen = nil
    runLevels(pendingGame)
  end)
  local function monName(mon)
    local d = speciesTable() and speciesTable()[mon.species]
    return (mon.nickname and mon.nickname ~= "" and mon.nickname) or (d and d.name) or tostring(mon.species)
  end

  -- RARE CANDY, the same effect with the cap in front of it: a mon at or
  -- above the cap refuses (the candy is kept). Otherwise it is the cart's
  -- RareCandyEffect (logic/levelup.lua) and the engine's own tail.
  local itemEffects = mod.content and mod.content.item_effects
  local items = mod.content and mod.content.items
  if itemEffects and type(itemEffects.override) == "function" then
    local ok, err = pcall(itemEffects.override, itemEffects, "RARE_CANDY", { field = true, battle = false,
      needsTarget = true, use = function(ctx)
        local mon = ctx and ctx.target
        if type(mon) ~= "table" or mon.isEgg then return nil end
        if (mon.level or 0) >= LevelUp.MAX_LEVEL then return nil end
        local cap = levelCap()
        if cap and (mon.level or 0) >= cap then
          return nil, { ("%s is held\nback by the cap\fLEVEL CAP: %d"):format(monName(mon):upper(), cap) }
        end
        local r = LevelUp.raise(mon, speciesTable())
        if not r then return nil end
        pendingLevels, pendingGame, pendingScreen = { { mon = mon, learned = r.learned } }, ctx.game, "Gen2PartyMenu"
        return "consumed", { ("%s grew to\nlevel %d!"):format(monName(mon):upper(), r.level) }
      end })
    if not ok then mod.log:warn("RARE CANDY override not available: %s", tostring(err)) end
  end

  -- SUPER CANDY: a reusable key item. Every party mon below the target goes
  -- up one level at a time (the Rare Candy above, so each level learns its
  -- moves and checks evolution) until it reaches the target: the cap, or
  -- with the cap off the next opponent's ace.
  exports.superCandy = "unavailable"
  if items and itemEffects and type(items.register) == "function" then
    local okE, errE = pcall(itemEffects.register, itemEffects, "SUPER_RARE_CANDY", { field = true, battle = false,
      needsTarget = false, use = function(ctx)
        -- only with the cap on (ADR 0012): the target is the cap
        if not scalingOn() then
          return "kept", { "It won't work\nwith LEVEL SCALING\fturned off." }
        end
        if not capOn() then
          return "kept", { "Turn on LEVEL CAP\nto use it." }
        end
        local target = levelCap()
        if not target then
          return "kept", { "There's no one\nleft to train for." }
        end
        local party = ctx and ctx.save and ctx.save.party or {}
        local queue, raised = {}, 0
        for slot, mon in ipairs(party) do
          if type(mon) == "table" and not mon.isEgg and (mon.level or 0) < target then
            raised = raised + 1
            for _ = (mon.level or 1) + 1, math.min(target, LevelUp.MAX_LEVEL) do
              queue[#queue + 1] = { party = party, slot = slot, upTo = target, raise = true }
            end
          end
        end
        if raised == 0 then
          return "kept", { ("Your team is\nalready at Lv %d.\f(LEVEL CAP)"):format(target) }
        end
        pendingLevels, pendingGame, pendingScreen = queue, ctx.game, nil
        return "kept", { ("%d #MON will\ngrow to Lv %d!"):format(raised, target) }
      end })
    local okI, errI = pcall(items.register, items, "SUPER_RARE_CANDY", { id = "SUPER_RARE_CANDY", name = "SUPER CANDY",
      price = 0, tossable = false, pocket = "KEY_ITEM", effect = "SUPER_RARE_CANDY",
      description = "Raises the team<NEXT>to the level cap." })
    if okE and okI then exports.superCandy = "key item" else
      mod.log:warn("SUPER CANDY not registered: %s / %s", tostring(errE), tostring(errI))
    end
  end
  -- delivered into the Key Items pocket of a save with scaling on (new
  -- game, load, or scaling switched on), once: never a second copy
  local function giveCandy(save)
    if exports.superCandy ~= "key item" or not scalingOn() or type(save) ~= "table" then return end
    save.inventory = save.inventory or {}
    if not save.inventory.SUPER_RARE_CANDY then save.inventory.SUPER_RARE_CANDY = 1 end
  end
  mod.events:on("save.created", function(payload) giveCandy(payload and payload.save) end)
  mod.events:on("save.loaded", function(payload) giveCandy(payload and payload.save) end)
  mod.events:on("map.entered", function()
    noteEventFlags()
    syncCompleted()
    levelCap()
  end)
  if mod:supports("events", "mod.options_changed") then
    mod.events:on("mod.options_changed", function() levelCap() end)
  end

  -- Static battles and scene guards (ADR 0010), both on script.command, the
  -- one seam every script command passes through (src/script/gen2/Vm.lua
  -- runList). `cmd` is the decoded row, shared by every run of that script,
  -- so a change goes down as a copy and the cart's row is never written.
  --
  -- loadwildmon: the species is kept and the level becomes
  -- Scaling.staticLevel at the badges held. startScriptedBattle builds the
  -- mon from the pair (Mon.new), so stats and moves follow the new level.
  --
  -- Guards (catalog.sceneGuards): a scene script or coord event that must
  -- wait ends before its first command, so nothing in it runs; the scene
  -- is still armed and fires once the guard's flag allows it.
  local Catalog = modRequire("logic.catalog")
  local Forced = modRequire("logic.forced")
  local guardKeys
  local function guardsByKey()
    if guardKeys then return guardKeys end
    local maps = state.data and state.data.maps
    if not maps then return nil end
    local missing
    guardKeys, missing = Forced.guardKeys(maps, Catalog.sceneGuards)
    for _, id in ipairs(missing) do mod.log:warn("scene guard %s: no script found", id) end
    return guardKeys
  end
  local function getFlag(name)
    return mod.world and mod.world:getFlag(name) == true
  end
  -- a loadwildmon row names its species by index (the view may hand it over
  -- as a number or a numeric string)
  local function speciesId(value)
    local n = tonumber(value)
    if not n then return value end
    for id, def in pairs(speciesTable() or {}) do
      if type(def) == "table" and def.index == n then return id end
    end
  end
  exports.guards, exports.sceneFixes = {}, {}
  mod.hooks:wrap("script.command", function(next, ctx, name, args, cmd)
    if not state.failed then
      local keys = ctx and ctx.scriptKey ~= nil and guardsByKey()
      local g = keys and keys[ctx.scriptKey]
      if g and mod.world and Forced.guardHolds(g, getFlag) then
        exports.guards[g.id] = (exports.guards[g.id] or 0) + 1
        return "end"
      end
    end
    if ctx and ctx.mapId and type(cmd) == "table" and mod.world then
      for _, fix in ipairs(Catalog.sceneFixes or {}) do
        if fix.map == ctx.mapId and fix.command == name and (fix.object == nil or cmd.object == fix.object) then
          local here = mod.world:current()
          if here and (fix.skipAt.x == nil or here.x == fix.skipAt.x) and (fix.skipAt.y == nil or here.y == fix.skipAt.y) then
            exports.sceneFixes[fix.id] = (exports.sceneFixes[fix.id] or 0) + 1
            return nil
          end
        end
      end
    end
    if name == "loadwildmon" and type(cmd) == "table" and cmd.level and scalingOn() then
      local level = guarded("static", function()
        local sp = speciesId(cmd.species)
        local k = badges()
        return sp and Scaling.staticLevel(sp, k, window(k))
      end, nil)
      if level and level ~= cmd.level then
        -- the API 3 boundary writes a changed field back into the native row
        -- when `next` runs, and again when this returns; so the row carries
        -- the scaled level for the command and its own level afterwards
        local vanilla = cmd.level
        cmd.level = level
        local ok, result = pcall(next, ctx, name, args, cmd)
        cmd.level = vanilla
        if not ok then error(result, 0) end
        exports.lastStatic = { species = speciesId(cmd.species), vanilla = vanilla, level = level }
        return result
      end
    end
    return next(ctx, name, args, cmd)
  end)

  -- Whiteouts (ADR 0009). The engine copies the cart: entering a Pokemon
  -- Center from an outdoor map stores that map, and a whiteout lands on its
  -- spawn row (a town) or its first warp tile (a route), else at home. With
  -- shuffled doors that can be a part of a town or route the player never
  -- stood in, which the anti-strand rule cannot rely on. So the mod keeps the
  -- last SAFE Pokemon Center 1F the player entered (per save; safe = proven
  -- to walk home without blacking out, exports.safeCenters) and, as the
  -- whiteout is announced (world.blacked_out, emitted before the warp reads
  -- healPoint), points the engine's blackoutMap at it. A map that is not a
  -- spawn row lands on its own first warp: the Center's exit mat, inside.
  -- No safe Center yet means home (the vanilla start). Healing at a Center
  -- that is not safe (one in an area cut off behind a one-way step) keeps the
  -- previous landing. blackoutmod values (Mr. Pokemon's house, the ports, the
  -- Fast Ship) are replaced the same way.
  local WorldLib = modRequire("logic.world")
  mod.events:on("map.entered", function(payload)
    local id = payload and payload.mapId
    local maps = state.data and state.data.maps
    if not (id and maps and WorldLib.isCenter(maps[id])) then return end
    if state.safeCenters and state.safeCenters[id] then
      mod.save:set("lastCenter", id)
      exports.unsafeCenter = nil
    else
      exports.unsafeCenter = id
    end
  end)
  mod.events:on("world.blacked_out", function(payload)
    if not state.data or state.failed then return end
    local save = (payload and type(payload.save) == "table" and payload.save) or (mod.game and mod.game.save)
    if type(save) ~= "table" then return end
    local last = mod.save:get("lastCenter")
    if last and state.data.maps[last] and state.safeCenters and state.safeCenters[last] then
      save.blackoutMap = last
    else
      save.blackoutMap = nil
    end
    exports.lastWhiteout = save.blackoutMap or "home"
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
      -- route by the layout itself: a stored layout may pair a door this
      -- build would keep fixed, and the save's pairing wins (ADR 0007)
      local targetId = door and layout[door.id]
      local target = targetId and world.doors.byId[targetId]
      if target and ctx.maps[target.map] then
        return next(target.map, target.arrivalX, target.arrivalY, ctx)
      end
    end
    return next(destMapId, x, y, ctx)
  end)

  -- ---- player QoL (ADR 0015): RETURN WING, dead-end hint, door log, cap UI;
  -- everything lives in ui/qol.lua ----
  modRequire("ui.qol")(mod, exports, qol, {
    layout = buildLayout, data = function() return state.data end,
    safeCenters = function() return state.safeCenters end,
    levelCap = levelCap, capOn = capOn, monName = monName,
  })
  -- ---- end player QoL ----
end
