-- NPC interaction markers (ADR 0013): a small bubble over every object on
-- the current map that still has something for the player. The kinds come
-- from logic/interest.lua; this file is the runtime half.
--
-- When it runs:
--   map.entered        classify the map's objects (one script walk per object,
--                      memoised by script key for the session)
--   flag.changed, save.loaded/created, world.object_toggled, map.reloaded,
--   world.tod_changed  re-evaluate (cheap: a few flag reads per object)
--   render.hud         draw; also re-evaluates once when the world comes back
--                      from a text box, menu, battle or warp, which catches
--                      what fires no flag.changed (trades, engine flags)
--
-- Drawing: render.hud runs in window space after the frame is composited.
-- mod.world:overworld() is the live gen2 World; its camera and zoomScale()
-- give each NPC's screen position the same way World:drawPeople does
-- ((px - camera.x) * scale). Nothing is drawn while the world is busy (a
-- script, text box or choice box), under any stack state (menus, battles),
-- during a fade or pending warp, or off screen.
--
-- Exports: exports.markers = { { x, y, kind, label, object } } for the current
-- map (exports.markersMap names it), plain data, refreshed at every
-- evaluation; empty while the option is off.

local modRequire = ...

return function(mod, exports)
  local Interest = modRequire("logic.interest")
  local Catalog = modRequire("logic.catalog")
  local Scenes = modRequire("ui.scenes")
  local Tilt = modRequire("ui.tilt")
  local Forced = modRequire("logic.forced")

  local state = {
    data = nil, names = nil, memo = {}, byMap = {},
    mapId = nil, classified = nil, marks = {}, dirty = true, wasHidden = true,
  }
  exports.markers, exports.markersMap = {}, nil

  local function enabled()
    return mod.options:get("npc_markers") ~= "off"
  end

  mod.events:on("mods.loaded", function(payload)
    local data = payload and payload.data
    if type(data) == "table" then
      state.data = data
      -- every object's cell before any script moves it (moveobject writes
      -- into these rows); story NPCs are matched to key areas by it
      state.home = {}
      for id, def in pairs(data.gen2Maps or {}) do
        if type(def) == "table" and type(def.objects) == "table" then
          local h = {}
          for i, obj in ipairs(def.objects) do h[obj.index or i] = { obj.x, obj.y } end
          state.home[id] = h
        end
      end
    end
  end)

  local function overworld()
    local ok, w = pcall(function() return mod.world:overworld() end)
    if ok and type(w) == "table" and w.map then return w end
    return nil
  end

  local function sources(world)
    local d = state.data or {}
    local maps = d.gen2Maps or (world and world.maps)
    local scripts = d.gen2Scripts or (world and world.scripts)
    if not state.names then state.names = Interest.names(d) end
    return maps, scripts
  end

  local function classify(world, mapId)
    local maps, scripts = sources(world)
    local def = maps and maps[mapId]
    if not (def and scripts) then return nil end
    local hit = state.byMap[mapId]
    local n = #(def.objects or {})
    if hit and hit.count == n then return hit.classified end
    local ok, classified = pcall(Interest.classifyMap, mapId, def, scripts,
      { names = state.names, memo = state.memo, keyAreas = Catalog.keyAreas,
        home = state.home and state.home[mapId] })
    if not ok then
      mod.log:warn("markers: %s not classified: %s", tostring(mapId), tostring(classified))
      return nil
    end
    -- scene scripts and coord events that start a gift or a battle
    local okS, scenes = pcall(Scenes.classify, mapId, def, scripts, { names = state.names, memo = state.memo })
    classified.scenes = okS and scenes or {}
    if not okS then mod.log:warn("markers: %s scenes not classified: %s", tostring(mapId), tostring(scenes)) end
    state.byMap[mapId] = { count = n, classified = classified }
    return classified
  end

  local function checker(world)
    local save = world.game and world.game.save
    return {
      event = function(id)
        local v = mod.world:getFlag(id)
        return v == true
      end,
      engine = function(id)
        if not world.engineFlag then return nil end
        local ok, v = pcall(world.engineFlag, world, id)
        if not ok then return nil end
        return v == true
      end,
      item = function(index)
        if not world.hasItem then return nil end
        local ok, v = pcall(world.hasItem, world, index)
        if not ok then return nil end
        return v == true
      end,
      trade = function(id)
        local flags = save and save.tradeFlags
        if type(flags) ~= "table" then return nil end
        return flags[tonumber(id) or -1] == true
      end,
    }
  end

  local guardCache
  local function guardKeys()
    if guardCache ~= nil then return guardCache or nil end
    local maps = state.data and state.data.gen2Maps
    if not maps then return nil end
    local ok, keys = pcall(Forced.guardKeys, maps, Catalog.sceneGuards or {})
    guardCache = ok and keys or false
    return guardCache or nil
  end

  local function evaluate(world)
    state.dirty = false
    local mapId = world.map and world.map.id
    if state.mapId ~= mapId then
      state.mapId = mapId
      state.classified = mapId and classify(world, mapId) or nil
    end
    local marks = {}
    local list = {}
    local classified = state.classified
    if classified and enabled() then
      local check = checker(world)
      local byIndex = {}
      for _, e in ipairs(classified.entries) do
        local ok, kind, label = pcall(Interest.evaluate, e, check)
        if ok and kind then byIndex[e.index] = { kind = kind, label = label } end
      end
      -- only who is standing here now (masks, time of day, disappear)
      for _, npc in ipairs(world.npcs or {}) do
        local idx = npc.def and npc.def.index
        local m = idx and (npc.mapId == nil or npc.mapId == mapId) and byIndex[idx]
        if m then
          marks[idx] = m
          list[#list + 1] = { x = npc.cellX or npc.def.x, y = npc.cellY or npc.def.y,
            kind = m.kind, label = m.label, object = idx }
        end
      end
    end
    -- scene gifts and battles: over the object the scene acts on, else on
    -- the coord event's cell (ADR 0013 amendment)
    local cells = {}
    if classified and classified.scenes and enabled() then
      local check = checker(world)
      local scene = (type(world.mapScenes) == "table" and world.mapScenes[mapId]) or 0
      local guards = guardKeys()
      local present = {}
      for _, npc in ipairs(world.npcs or {}) do
        local idx = npc.def and npc.def.index
        if idx and (npc.mapId == nil or npc.mapId == mapId) and not npc.hiddenByMovement then present[idx] = npc end
      end
      for _, e in ipairs(classified.scenes) do
        local g = guards and guards[e.key]
        local held = g and Forced.guardHolds(g, function(name) return mod.world:getFlag(name) == true end)
        local ok, kind, label = pcall(Scenes.evaluate, e, check, scene)
        if ok and kind and not held then
          local npc = e.object and present[e.object]
          if npc then
            local old = marks[e.object]
            if not old or Interest.PRIORITY[kind] < Interest.PRIORITY[old.kind] then
              marks[e.object] = { kind = kind, label = label, scene = true }
              if not old then
                list[#list + 1] = { x = npc.cellX or npc.def.x, y = npc.cellY or npc.def.y,
                  kind = kind, label = label, object = e.object, scene = true }
              else
                for _, m in ipairs(list) do
                  if m.object == e.object then m.kind, m.label, m.scene = kind, label, true end
                end
              end
            end
          elseif e.x and e.y then
            cells[#cells + 1] = { x = e.x, y = e.y, kind = kind, label = label }
            list[#list + 1] = { x = e.x, y = e.y, kind = kind, label = label, scene = true, cell = true }
          end
        end
      end
    end
    state.marks, state.cells = marks, cells
    exports.markers, exports.markersMap = list, mapId
  end

  local function dirty() state.dirty = true end
  mod.events:on("map.entered", function(payload)
    -- classify on entry, so the walk never lands on a draw frame
    local world = overworld()
    local id = payload and payload.mapId
    if world and id and enabled() then classify(world, id) end
    state.dirty = true
  end)
  for _, name in ipairs({ "flag.changed", "save.loaded", "save.created", "world.object_toggled",
      "map.reloaded", "world.tod_changed", "mod.options_changed" }) do
    mod.events:on(name, dirty)
  end

  -- ---- drawing -------------------------------------------------------------

  -- 5x5 glyphs inside a 7x7 bubble with a one-pixel tail (GB pixels)
  local GLYPHS = {
    excl = { "..#..", "..#..", "..#..", ".....", "..#.." },
    plus = { "..#..", "..#..", "#####", "..#..", "..#.." },
    swap = { ".#...", "#####", ".....", "#####", "...#." },
  }
  local STYLE = {
    trainer = { glyph = "excl", color = { 0.86, 0.12, 0.12 } },
    battle  = { glyph = "excl", color = { 0.86, 0.12, 0.12 } },
    story   = { glyph = "excl", color = { 0.80, 0.48, 0.00 } },
    gift    = { glyph = "plus", color = { 0.10, 0.58, 0.20 } },
    trade   = { glyph = "swap", color = { 0.15, 0.35, 0.85 } },
  }
  local INK = { 0.08, 0.08, 0.10 }
  local ITEM = { "..#..", ".#o#.", "#ooo#", ".#o#.", "..#.." }

  local function rect(G, x, y, u, c, r)
    G.rectangle("fill", math.floor(x + c * u), math.floor(y + r * u),
      math.floor(x + (c + 1) * u) - math.floor(x + c * u),
      math.floor(y + (r + 1) * u) - math.floor(y + r * u))
  end

  -- (cx, bottom) = window point of the tail tip
  local function drawBubble(G, kind, cx, bottom, u)
    local left, top = cx - 3.5 * u, bottom - 8 * u
    if kind == "item" then
      left, top = cx - 2.5 * u, bottom - 5 * u
      for r = 1, 5 do
        local row = ITEM[r]
        for c = 1, 5 do
          local ch = row:sub(c, c)
          if ch == "#" then G.setColor(INK[1], INK[2], INK[3], 1); rect(G, left, top, u, c - 1, r - 1)
          elseif ch == "o" then G.setColor(1, 0.84, 0.12, 1); rect(G, left, top, u, c - 1, r - 1) end
        end
      end
      return
    end
    local style = STYLE[kind] or STYLE.trainer
    G.setColor(INK[1], INK[2], INK[3], 1)
    for c = 1, 5 do rect(G, left, top, u, c, 0); rect(G, left, top, u, c, 6) end
    for r = 1, 5 do rect(G, left, top, u, 0, r); rect(G, left, top, u, 6, r) end
    rect(G, left, top, u, 3, 7)
    G.setColor(1, 1, 1, 1)
    for r = 1, 5 do for c = 1, 5 do rect(G, left, top, u, c, r) end end
    local col = style.color
    G.setColor(col[1], col[2], col[3], 1)
    local glyph = GLYPHS[style.glyph]
    for r = 1, 5 do
      local row = glyph[r]
      for c = 1, 5 do
        if row:sub(c, c) == "#" then rect(G, left, top, u, c, r) end
      end
    end
  end

  local function hidden(game, world)
    if not world or world.battleActive or world.fade or world.pendingWarp then return true end
    local stack = game and game.stack
    if stack and stack.top and stack:top() ~= nil then return true end
    if world.busy then
      local ok, busy = pcall(world.busy, world)
      if not ok or busy then return true end
    end
    return false
  end

  -- TILT: the bubble rides with its sprite onto the foot's projection
  -- (ui/tilt.lua mirrors the engine's Tilt; the live level is game.options)
  local function tiltAngle(game, world)
    local o = game and game.options
    local a = Tilt.angle(o and o.tilt)
    if a > 0 and world.tiltMesh then
      local ok, mesh = pcall(world.tiltMesh, world)
      if not (ok and mesh) then return 0 end
    end
    return a
  end

  -- one bubble whose tail points at (cx, bottom), the sprite's head; a sprite
  -- whose head is at the top edge gets it beside its head instead of off
  -- screen. A sprite wholly above the window gets none.
  local function place(G, kind, cx, bottom, s, w, h)
    if bottom + 16 * s <= 0 then return end
    if bottom - 8 * s < 0 then
      bottom = bottom + 9 * s
      cx = (cx + 13 * s > w) and cx - 12 * s or cx + 12 * s
      if bottom - 8 * s < 0 then bottom = 8 * s end
    end
    if cx > -8 * s and cx < w + 8 * s and bottom > 0 and bottom - 8 * s < h then
      drawBubble(G, kind, cx, bottom, s)
    end
  end

  local function draw(game, viewport)
    if not enabled() then
      if exports.markers[1] then exports.markers = {} end
      state.wasHidden = true
      return
    end
    local world = overworld()
    if hidden(game, world) then
      state.wasHidden = true
      return
    end
    if state.dirty or state.wasHidden or state.mapId ~= world.map.id then evaluate(world) end
    state.wasHidden = false
    local cells = state.cells or {}
    if not next(state.marks) and not cells[1] then return end
    local cam = world.camera
    local okScale, s = pcall(world.zoomScale, world)
    if not (cam and okScale and type(s) == "number" and s > 0) then return end
    local G = love and love.graphics
    if not G then return end
    local w = viewport and viewport.width or G.getWidth()
    local h = viewport and viewport.height or G.getHeight()
    local d = (G.getDPIScale and tonumber(G.getDPIScale())) or 1
    local a = tiltAngle(game, world)
    local bob = (math.floor(((love.timer and love.timer.getTime()) or 0) * 2) % 2 == 0) and 0 or s
    -- (px, py): the thing's top-left in map pixels, a 16x16 cell
    local function mark(kind, px, py)
      local cx = (px + 8 - cam.x) * s
      -- overworld sprites draw 4px above their cell (SpriteRenderer's lift)
      local bottom = (py - 4 - cam.y) * s - bob
      if a > 0 then
        local dx, dy, onGround = Tilt.shift(a, cx, (py + 16 - cam.y) * s, w, h, d, 32 * s * d)
        if not onGround then return end
        cx, bottom = cx + dx, bottom + dy
      end
      place(G, kind, cx, bottom, s, w, h)
    end
    for _, npc in ipairs(world.npcs or {}) do
      local idx = npc.def and npc.def.index
      local m = idx and state.marks[idx]
      if m and not npc.hiddenByMovement and npc.px and npc.py then mark(m.kind, npc.px, npc.py) end
    end
    for _, c in ipairs(cells) do mark(c.kind, c.x * 16, c.y * 16 + 4) end
    G.setColor(1, 1, 1, 1)
  end

  if mod:supports("hooks", "render.hud") then
    mod.hooks:wrap("render.hud", function(nextHud, game, viewport)
      nextHud(game, viewport)
      local ok, err = pcall(draw, game, viewport)
      if not ok and not state.warned then
        state.warned = true
        mod.log:warn("markers: draw failed: %s", tostring(err))
      end
    end)
  end
end
