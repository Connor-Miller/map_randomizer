-- Player conveniences (ADR 0015), the runtime half:
--
--   RETURN WING     a key item that Teleports to the next whiteout's Center
--   dead-end hint   a HUD line where no way leads back on foot; a warning
--                   in a gym whose win starts the Rocket takeover and cuts
--                   the player off
--   door log        every shuffled door taken, per save, on the GOALS
--                   screen's DOORS page
--   level cap UI    "CAP" on the party screen; "<MON> is at the level cap"
--                   in place of "gained 0 EXP"
--
-- main.lua hands over what it owns (`host`): the layout and logic world
-- (buildLayout), the safe Centers, the level cap and the GOALS text. The pure
-- parts are ui/held.lua, ui/deadend.lua and ui/doorlog.lua; ui/goals.lua is
-- the screen. Every engine read is guarded: an engine change costs the
-- feature, never the game.

local modRequire = ...

return function(mod, exports, qol, host)
  local Held = modRequire("ui.held")
  local DeadEnd = modRequire("ui.deadend")
  local DoorLog = modRequire("ui.doorlog")
  local Goals = modRequire("ui.goals")
  local Logic = modRequire("logic.logic")

  local ITEM = "RETURN_WING"
  exports.returnItem = ITEM
  exports.deadEnd = { stuck = false, respawn = nil, reason = nil }
  exports.doorLog = { found = 0, total = 0, doors = {} }

  local S = { data = nil, landmarks = nil, adj = nil, adjFor = nil }

  local function warnOnce(key, fmt, ...)
    S.warned = S.warned or {}
    if S.warned[key] then return end
    S.warned[key] = true
    mod.log:warn(fmt, ...)
  end

  local function overworld()
    local ok, w = pcall(function() return mod.world:overworld() end)
    if ok and type(w) == "table" and w.map then return w end
    return nil
  end
  local function game() return mod.game end
  local function save()
    local g = game()
    return g and g.save
  end

  mod.events:on("mods.loaded", function(payload)
    local data = payload and payload.data
    if type(data) == "table" then S.data = data end
  end)

  -- ---- areas (landmark names) --------------------------------------------

  local function landmarkNames()
    if S.landmarks then return S.landmarks end
    local names = {}
    local lm = S.data and S.data.gen2Landmarks
    local w = overworld()
    lm = lm or (w and w.landmarks)
    for _, rec in pairs(type(lm) == "table" and lm.landmarks or {}) do
      if type(rec) == "table" and rec.index and rec.name then
        names[rec.index] = tostring(rec.name):gsub("\n", " ")
      end
    end
    S.landmarks = names
    return names
  end
  local function mapDefs()
    local d = host.data()
    return (d and d.maps) or (S.data and S.data.gen2Maps)
  end
  local function area(mapId)
    local maps = mapDefs()
    local def = maps and maps[mapId]
    local name = def and def.landmark and landmarkNames()[def.landmark]
    return name
  end

  -- ---- the next whiteout's landing (ADR 0009) ----------------------------

  -- { map = Center id or nil (home), label }
  local function respawn()
    local last = mod.save:get("lastCenter")
    local safe = host.safeCenters()
    if last and safe and safe[last] then
      return { map = last, label = area(last) or DoorLog.mapName(last) }
    end
    return { map = nil, label = "HOME" }
  end

  -- ---- the logic world and the player's state ----------------------------

  local function logic()
    local ok, layout, world = pcall(host.layout)
    if not (ok and layout and world) then return nil end
    if S.adjFor ~= layout then
      S.adj, S.adjFor = Logic.adjacency(world, layout), layout
    end
    return world, layout, S.adj
  end

  local function heldNow(world)
    local w = overworld()
    local sv = save() or {}
    return Held.compute(world, {
      event = function(name) return mod.world:getFlag(name) == true end,
      engine = function(name)
        if not (w and w.engineFlag and w.engineFlagId) then return nil end
        return w:engineFlag(w:engineFlagId(name)) == true
      end,
      inventory = sv.inventory, party = sv.party,
    })
  end

  -- ======================================================================
  -- RETURN WING
  -- ======================================================================

  -- where Teleport-like travel is unsafe: the league's locked rooms, the
  -- Battle Tower's rooms, the Fast Ship mid-voyage
  local UNSAFE = {
    WILLS_ROOM = "in the LEAGUE.", KOGAS_ROOM = "in the LEAGUE.", BRUNOS_ROOM = "in the LEAGUE.",
    KARENS_ROOM = "in the LEAGUE.", LANCES_ROOM = "in the LEAGUE.", HALL_OF_FAME = "in the LEAGUE.",
    BATTLE_TOWER_BATTLE_ROOM = "in BATTLE TOWER.", BATTLE_TOWER_ELEVATOR = "in BATTLE TOWER.",
    BATTLE_TOWER_HALLWAY = "in BATTLE TOWER.",
    FAST_SHIP_1F = "on the FAST SHIP.", FAST_SHIP_B1F = "on the FAST SHIP.",
    FAST_SHIP_CABINS_NNW_NNE_NE = "on the FAST SHIP.", FAST_SHIP_CABINS_SW_SSW_NW = "on the FAST SHIP.",
    FAST_SHIP_CABINS_SE_SSE_CAPTAINS_CABIN = "on the FAST SHIP.",
  }

  local function engineFlag(w, name)
    if not (w and w.engineFlag and w.engineFlagId) then return false end
    local ok, v = pcall(function() return w:engineFlag(w:engineFlagId(name)) end)
    return ok and v == true
  end

  -- the refusal text, or nil and the landing (text box lines hold 18
  -- characters; "#" prints as POKé)
  local function refusal(w)
    if not w or exports.status == nil or not tostring(exports.status):find("^ready") then
      return "It doesn't seem\nto work here."
    end
    if w.battleActive then return "Now isn't the\ntime to use that." end
    local scripted = (w.vm and w.vm.running and w.vm:running()) or w.mapSetup or w.pendingWarp or w.fade
      or w.textbox or w.choicebox or w.moveState
    if scripted then return "You can't use it\nduring a scene." end
    local mapId = w.map and w.map.id
    if UNSAFE[mapId] then return "You can't use it\n" .. UNSAFE[mapId] end
    if engineFlag(w, "ENGINE_BUG_CONTEST_TIMER") then
      return "Not during the\nBug-Catching\fContest!"
    end
    local r = respawn()
    if not r.map then
      return "There's no safe\nCENTER to go to.\fHeal at a #MON\nCENTER first."
    end
    if r.map == mapId then return "You're already\nat that CENTER." end
    return nil, r
  end

  local pendingRestore -- { value } of save.blackoutMap before a return

  -- The return itself: the engine's Teleport (World:runTeleport: the return
  -- line, the warp sound, MAPSETUP_TELEPORT, WarpToSpawnPoint). Its landing
  -- is World:healPoint over save.blackoutMap, so the mod's landing (the last
  -- safe Center, ADR 0009) is put there first and the engine's own value is
  -- restored once the player has arrived. A Center is not a spawn row, so
  -- healPoint lands on its first warp: inside, on the exit mat, exactly where
  -- a whiteout lands.
  local function startReturn(w, r)
    local sv = save()
    if not sv then return false end
    pendingRestore = { value = sv.blackoutMap }
    sv.blackoutMap = r.map
    w.queuedFieldMove = { ok = true, action = "teleport", text = "_TeleportReturnText" }
    exports.lastReturn = { from = w.map and w.map.id, to = r.map }
    return true
  end
  mod.events:on("map.entered", function()
    if pendingRestore and not (overworld() and overworld().queuedFieldMove) then
      local sv = save()
      if sv then sv.blackoutMap = pendingRestore.value end
      pendingRestore = nil
    end
  end)
  for _, name in ipairs({ "save.loaded", "save.created" }) do
    mod.events:on(name, function() pendingRestore = nil end)
  end

  local function packOnTop(g)
    local top = g and g.stack and g.stack.top and g.stack:top()
    if type(top) == "table" and top.showMessage and top.exitToField then return top end
    return nil
  end

  local function useReturn(g)
    local w = overworld()
    local text, r = refusal(w)
    local pack = packOnTop(g)
    if text then
      exports.lastReturn = { refused = text:gsub("[\n\f]", " ") }
      if pack then pack:showMessage(text) elseif g and g.say then g:say(text) end
      return
    end
    if not startReturn(w, r) then return end
    if pack then
      pack:exitToField()
    elseif g and g.stack and g.stack.clear then
      g.stack:clear()
    end
  end

  local items = mod.content and mod.content.items
  local itemEffects = mod.content and mod.content.item_effects
  exports.returnItemState = "unavailable"
  if items and itemEffects and type(items.register) == "function" and mod:supports("hooks", "item.use") then
    -- the item.use claim below takes every PACK use; the record serves the
    -- other way in (Game2:usePartyItem straight, as the bridge's use_item
    -- does) with the same refusals
    local okE, errE = pcall(itemEffects.register, itemEffects, ITEM, { field = true, battle = false,
      needsTarget = false, use = function(ctx)
        local g = (ctx and ctx.game) or game()
        local w = overworld()
        local text, r = refusal(w)
        if text then return "kept", { text } end
        if not startReturn(w, r) then return "kept", { "It doesn't seem\nto work here." } end
        local pack = packOnTop(g)
        if pack then pack:exitToField() elseif g and g.stack and g.stack.clear then g.stack:clear() end
        return "kept"
      end })
    local okI, errI = pcall(items.register, items, ITEM, { id = ITEM, name = "RETURN WING",
      price = 0, tossable = false, pocket = "KEY_ITEM", effect = ITEM,
      description = "Takes you to the<NEXT>last safe CENTER." })
    if okE and okI then exports.returnItemState = "key item" else
      mod.log:warn("RETURN WING not registered: %s / %s", tostring(errE), tostring(errI))
    end
    mod.hooks:wrap("item.use", function(nextFn, g, battle, id, ...)
      if id ~= ITEM or battle ~= nil then return nextFn(g, battle, id, ...) end
      local ok, err = pcall(useReturn, g or game())
      if not ok then mod.log:warn("RETURN WING failed: %s", tostring(err)) end
      return true
    end)
  end
  -- one per save, in Key Items, never a second
  local function giveWing(payload)
    local sv = payload and payload.save
    if exports.returnItemState ~= "key item" or type(sv) ~= "table" then return end
    sv.inventory = sv.inventory or {}
    if not sv.inventory[ITEM] then sv.inventory[ITEM] = 1 end
  end
  mod.events:on("save.created", giveWing)
  mod.events:on("save.loaded", giveWing)

  -- ======================================================================
  -- dead-end hint
  -- ======================================================================

  local D = { dirty = true, cellKey = nil, result = nil, has = nil, hasKey = nil, cache = {} }
  local function markDirty() D.dirty = true end
  for _, name in ipairs({ "map.entered", "flag.changed", "save.loaded", "save.created", "mod.options_changed" }) do
    mod.events:on(name, markDirty)
  end

  local function wrapText(text, width)
    local lines, line = {}, nil
    for word in tostring(text):gmatch("%S+") do
      local cand = line and (line .. " " .. word) or word
      if line and #cand > width then lines[#lines + 1] = line; line = word else line = cand end
    end
    if line then lines[#lines + 1] = line end
    return lines
  end

  local function gymWarning(world, adj, nodes, has, mapId)
    if has.TAKEOVER or has.CLEARED_RADIO_TOWER then return nil end
    for _, k in ipairs(world.keyAreas) do
      if k.map == mapId and not k.optional and k.grants then
        local badge = false
        for _, g in ipairs(k.grants) do
          for _, b in ipairs(Held.BADGES) do if g == b and not has[g] then badge = true end end
        end
        if badge then
          local aw = DeadEnd.afterWin(world, adj, nodes, has, k.grants, Held.order(world))
          if DeadEnd.has(aw.newly, "TAKEOVER") and aw.cutOff then
            return k.id, aw
          end
        end
      end
    end
    return nil
  end

  -- once per map entry (and when the player's region changes), cached per
  -- region and state
  local function evaluateDeadEnd(w)
    local world, layout, adj = logic()
    if not world then return nil end
    local mapId = w.map.id
    local p = w.player
    if not (p and p.cellX) then return nil end
    local nodes = world.nodesAt(mapId, p.cellX, p.cellY)
    local nodeKey = mapId .. ":" .. table.concat(nodes, ",")
    if D.dirty or not D.has then
      D.has = heldNow(world)
      local hk = Held.key(D.has)
      if hk ~= D.hasKey then D.hasKey, D.cache = hk, {} end
      D.result = nil -- the state or the respawn may have changed
    end
    D.dirty = false
    if D.cellKey == nodeKey and D.result then return D.result end
    D.cellKey = nodeKey
    local hit = D.cache[nodeKey]
    if not hit then
      local res = DeadEnd.compute(world, adj, nodes, D.has, Held.order(world))
      local gym, aw = gymWarning(world, adj, nodes, D.has, mapId)
      hit = { res = res, gym = gym, aw = aw }
      D.cache[nodeKey] = hit
    end
    local r = respawn()
    local out = { stuck = hit.res.stuck and not hit.res.unknown, respawn = r.map or "home", respawnLabel = r.label,
      map = mapId, blackout = hit.res.blackout, reason = nil, lines = nil }
    if out.stuck then
      out.reason = "no way back on foot"
      local sv = save()
      local wing = r.map and sv and sv.inventory and sv.inventory[ITEM] and "RETURN WING or " or ""
      out.lines = { "NO WAY BACK FROM HERE ON FOOT." }
      for _, l in ipairs(wrapText(("%slose a battle → %s"):format(wing, r.label), 38)) do
        out.lines[#out.lines + 1] = l
      end
    elseif hit.gym then
      out.reason = "winning here starts the Rocket takeover; Goldenrod closes"
      out.warning = hit.gym
      out.lines = { "WINNING HERE STARTS THE ROCKET", "TAKEOVER: GOLDENROD CLOSES AND",
        "THIS AREA IS CUT OFF." }
    end
    D.result = out
    exports.deadEnd = { stuck = out.stuck, respawn = out.respawn, respawnLabel = out.respawnLabel,
      reason = out.reason, warning = out.warning, map = mapId, blackout = out.blackout }
    return out
  end
  qol.deadEnd = function()
    local w = overworld()
    if not w then return nil end
    D.dirty = true
    return evaluateDeadEnd(w)
  end

  -- ======================================================================
  -- door log
  -- ======================================================================

  local L = { list = nil, idx = nil, owners = nil }
  local function logList()
    if L.list then return L.list end
    local stored = mod.save:get("doorLog")
    L.list = {}
    if type(stored) == "table" then for i, d in ipairs(stored) do L.list[i] = d end end
    local _, layout = logic()
    L.idx = DoorLog.index(L.list, layout)
    return L.list
  end
  local function publishLog()
    exports.doorLog = DoorLog.export(logList(), exports.layout)
  end
  for _, name in ipairs({ "save.loaded", "save.created" }) do
    mod.events:on(name, function() L.list, L.idx = nil, nil; pcall(publishLog) end)
  end

  local function ownerOf(maps, warpDef)
    if L.ownersFor ~= maps then
      local owners = setmetatable({}, { __mode = "k" })
      for mapId, def in pairs(maps) do
        if type(def) == "table" and type(def.warps) == "table" then
          for i, wd in ipairs(def.warps) do owners[wd] = { map = mapId, index = i } end
        end
      end
      L.owners, L.ownersFor = owners, maps
    end
    return L.owners[warpDef]
  end

  local function recordDoor(ctx)
    local world, layout = logic()
    if not (world and ctx and ctx.warp and ctx.maps) then return end
    local owner = ownerOf(ctx.maps, ctx.warp)
    local door = owner and world.doors.byTile[owner.map] and world.doors.byTile[owner.map][owner.index]
    local target = door and layout[door.id]
    if not target then return end
    local list = logList()
    if not L.idx then L.idx = DoorLog.index(list, layout) end
    if DoorLog.add(list, L.idx, door.id, target) then
      mod.save:set("doorLog", list)
      publishLog()
    end
  end
  mod.hooks:wrap("warp.destination", function(nextFn, destMapId, x, y, ctx, ...)
    local m, nx, ny = nextFn(destMapId, x, y, ctx, ...)
    if m then
      local ok, err = pcall(recordDoor, ctx)
      if not ok then warnOnce("doorlog", "door log: %s", tostring(err)) end
    end
    return m, nx, ny
  end)

  local function doorLines()
    return (DoorLog.lines(logList(), exports.layout, area, 16))
  end

  -- ---- the GOALS screen ---------------------------------------------------

  local SCREEN = "MapRandomizerGoals"
  local screens = mod.content and mod.content.screens
  local screenOk = false
  if screens and type(screens.register) == "function" and mod.ui and mod.ui.push then
    local ok, err = pcall(screens.register, screens, SCREEN, {
      new = function(g, opts) return Goals.new(g, mod.ui, opts) end,
    })
    screenOk = ok
    if not ok then mod.log:warn("GOALS screen not registered: %s", tostring(err)) end
  end
  -- true when the screen opened (main.lua falls back to the message window)
  qol.openGoals = function(g, progressText)
    if not screenOk then return false end
    g = g or game()
    if not (g and g.stack) then return false end
    pcall(publishLog)
    local d = exports.doorLog
    local ok, err = pcall(mod.ui.push, g, SCREEN, { goals = progressText, doors = doorLines,
      found = d.found, total = d.total })
    if not ok then mod.log:warn("GOALS screen: %s", tostring(err)) end
    return ok
  end

  -- ======================================================================
  -- level cap where players look (ADR 0012 + 0014)
  -- ======================================================================

  local function monName(battle, mon)
    if battle and battle.monName then
      local ok, n = pcall(battle.monName, battle, mon)
      if ok and n then return tostring(n) end
    end
    return tostring(host.monName(mon))
  end

  -- battle.exp_award: with the cap on and someone at it, pay each recipient
  -- the way the cart does (participants, then the EXP.SHARE holders), but a
  -- mon at the cap is paid silently (exp.gain gives it 0) and gets one line
  -- instead of "gained 0 EXP. Points!".
  if mod:supports("hooks", "battle.exp_award") then
    mod.hooks:wrap("battle.exp_award", function(nextFn, ctx, ...)
      local ok, cap = pcall(function() return host.capOn() and host.levelCap() end)
      local battle = ctx and ctx.battle
      local party = battle and battle.party
      if not (ok and cap and party and ctx.applyShare and type(ctx.recipients) == "table") then
        return nextFn(ctx, ...)
      end
      local function live(m) return type(m) == "table" and (m.hp or 0) > 0 and not m.isEgg end
      local any = false
      for _, list in ipairs({ ctx.recipients, ctx.halved and ctx.holders or {} }) do
        for _, i in ipairs(list) do if live(party[i]) and (party[i].level or 0) >= cap then any = true end end
      end
      if not any then return nextFn(ctx, ...) end
      local told = {}
      local function pay(list, split)
        for _, i in ipairs(list) do
          local m = party[i]
          if live(m) then
            if (m.level or 0) >= cap then
              ctx.applyShare(m, split, false)
              if not told[i] then
                told[i] = true
                battle:emit({ kind = "message", text = ("%s is at\nthe level cap (%d)"):format(monName(battle, m), cap) })
              end
            else
              ctx.applyShare(m, split, true)
            end
          end
        end
      end
      pay(ctx.recipients, #ctx.recipients)
      if ctx.halved and type(ctx.holders) == "table" then pay(ctx.holders, #ctx.holders) end
      exports.lastCapMessage = cap
    end)
  end

  -- ======================================================================
  -- drawing (render.hud): the dead-end line and the party screen's CAP
  -- ======================================================================

  local function hiddenWorld(g, w)
    if not w or w.battleActive or w.fade or w.pendingWarp or w.mapSetup then return true end
    local stack = g and g.stack
    if stack and stack.top and stack:top() ~= nil then return true end
    if w.busy then
      local ok, busy = pcall(w.busy, w)
      if not ok or busy then return true end
    end
    return false
  end

  local function frame(G, viewport, unit)
    G.translate(viewport.gameX or 0, viewport.gameY or 0)
    G.scale(unit, unit)
  end

  -- a box along the bottom of the GB frame, where text boxes go (the hint is
  -- hidden whenever one is up, and while the map-name sign shows there)
  local function drawHint(G, Font, viewport, lines)
    local scale = viewport.scale or 1
    -- half-size GB text: 40 columns across the frame
    local unit = scale >= 2 and math.floor(scale / 2) or scale
    local cols = math.floor(160 * scale / (8 * unit))
    local rows = math.floor(144 * scale / (8 * unit))
    local top = rows - (#lines + 2)
    G.push()
    frame(G, viewport, unit)
    G.setColor(1, 1, 1, 1)
    Font.drawBox(0, top, cols, #lines + 2)
    G.setColor(0, 0, 0, 1)
    for i, line in ipairs(lines) do Font.draw(line, 8, 8 * (top + i)) end
    G.pop()
  end

  local function partyMenu(g)
    local top = g and g.stack and g.stack.top and g.stack:top()
    if type(top) == "table" and (top.screenId == "Gen2PartyMenu" or (top.drawPanel and top.party and top.iconX)) then
      return top
    end
    return nil
  end

  local function drawCap(G, Font, viewport, menu)
    local cap = exports.levelCapOn and exports.levelCap
    if not cap then return end
    local party = menu.party or {}
    if #party == 0 then return end
    G.push()
    frame(G, viewport, viewport.scale or 1)
    -- covered rows: the item-result box (rows 12-17) and the submenu
    local lastRow = (menu.itemResult and 11) or 17
    for i, mon in ipairs(party) do
      local dataY = 2 + (i - 1) * 2
      if type(mon) == "table" and not mon.isEgg and (mon.level or 0) >= cap and dataY <= lastRow
          and (mon.hp or 0) > 0 and not mon.status and not menu.tmhm then
        G.setColor(1, 1, 1, 1)
        G.rectangle("fill", 4 * 8, dataY * 8, 24, 8)
        G.setColor(0.75, 0.1, 0.1, 1)
        Font.draw("CAP", 4 * 8, dataY * 8)
      end
    end
    -- the prompt box's free first line (Chrome.box(0, 14, 20, 4), prompt at row 16)
    if not menu.itemResult and not menu.submenu then
      G.setColor(0, 0, 0, 1)
      Font.draw(("LEVEL CAP %d"):format(cap), 8, 15 * 8)
    end
    G.pop()
  end

  local function draw(g, viewport)
    local G = love and love.graphics
    local Font = mod.ui and mod.ui.Font
    if not (G and Font and viewport) then return end
    local menu = partyMenu(g)
    if menu then return drawCap(G, Font, viewport, menu) end
    local w = overworld()
    if hiddenWorld(g, w) then return end
    local out = evaluateDeadEnd(w)
    if out and out.lines and not w.mapSign then
      drawHint(G, Font, viewport, out.lines)
    end
  end

  if mod:supports("hooks", "render.hud") then
    mod.hooks:wrap("render.hud", function(nextHud, g, viewport)
      nextHud(g, viewport)
      local ok, err = pcall(draw, g, viewport)
      if not ok then warnOnce("draw", "QoL draw failed: %s", tostring(err)) end
    end)
  end
end
