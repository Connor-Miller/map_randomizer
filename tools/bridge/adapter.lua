-- Every read and write the bridge makes into gen1recomp internals.
--
-- ADR 0003: the engine has no Gen 2 console or remote control, so the bridge
-- leans on the same internals the engine's own drivers use. Those can change
-- when the engine updates, so they all live in this one file. driver.lua only
-- talks to this table. docs/bridge.md lists each dependency as an upgrade risk.
--
-- Most of this is lifted from the engine's Gen 2 route bot
-- (gen1recomp tests/drivers/gold/adapter.lua and bot.lua); the comments name
-- the source where the behaviour is non-obvious.

local json = ...  -- driver.lua passes its codec in
assert(type(json) == "table", "adapter.lua expects the json module as its chunk argument")

local A = {}

local MOD_ID = "map_randomizer"

-- Lazy requires: a missing or renamed engine module costs only the fields
-- that need it, never the whole bridge.
local function try(name)
  local ok, mod = pcall(require, name)
  return ok and mod or nil
end

local function call(fn, ...)
  local ok, a, b = pcall(fn, ...)
  if ok then return a, b end
  return nil
end

-- luasocket. A plain require("socket") from this file is refused: the mod
-- loader's require guard (src/mods/Loader.lua callerIsMod) treats any chunk
-- whose source path is outside the engine's src/ as a mod, and mods need the
-- "network" manifest permission for socket. The engine's own
-- src/link/Net.lua requires luasocket when it loads, so take it from the
-- module cache after that.
function A.socket()
  local s = package.loaded.socket
  if type(s) == "table" and s.bind then return s end
  pcall(require, "src.link.Net")
  s = package.loaded.socket
  if type(s) == "table" and s.bind then return s end
  local ok, direct = pcall(require, "socket")
  if ok and type(direct) == "table" then return direct end
  error("bridge: luasocket is unavailable (src.link.Net did not load it)")
end

A.BUTTONS = { a = true, b = true, start = true, select = true,
              up = true, down = true, left = true, right = true }
A.DIRS = { "up", "down", "left", "right" }
local DELTA = {
  up = { 0, -1 }, down = { 0, 1 }, left = { -1, 0 }, right = { 1, 0 },
}
A.DELTA = DELTA
-- src/world/gen2/Player.lua TURN_FRAMES (the bot's copy is the same 4).
local TURN_FRAMES = 4
A.TURN_FRAMES = TURN_FRAMES

-- ---------------------------------------------------------------- basics

function A.version()
  local GameVersion = try("src.core.GameVersion")
  return GameVersion and call(GameVersion.get) or nil
end

function A.ready(g)
  return g ~= nil and g.world ~= nil and g.world.map ~= nil and g.phase == "play"
end

function A.mapId(g)
  local w = g and g.world
  return w and w.map and w.map.id or nil
end

function A.map(g)
  local w = g and g.world
  return w and w.map or nil
end

-- A hidden item (bg_event BGEVENT_ITEM, 7) at (x, y) on this map: found by
-- facing its cell and pressing A, never by standing on it.
function A.hiddenItemAt(g, x, y)
  local map = A.map(g)
  local def = map and map.def
  for _, ev in ipairs((def and def.bgEvents) or {}) do
    if ev.kind == 7 and ev.x == x and ev.y == y then return ev end
  end
  return nil
end

function A.pos(g)
  local p = g and g.world and g.world.player
  if not p then return nil, nil end
  return p.cellX, p.cellY
end

function A.facing(g)
  local p = g and g.world and g.world.player
  return p and p.facing or nil
end

function A.moving(g)
  local p = g and g.world and g.world.player
  return p and p.moving or false
end

-- World.mapSetup is the warp / connection load chain (fade, load, fade in).
function A.mapLoading(g)
  local w = g and g.world
  return w ~= nil and w.mapSetup ~= nil
end

function A.top(g)
  return g and g.stack and g.stack:top() or nil
end

-- tests/drivers/gold/adapter.lua A.busy: a stack top (text box, menu,
-- battle) OR World:busy() (scripts, cutscene movement, map setup). Game2's
-- fixed step returns before world:step while anything is on the stack.
function A.busy(g)
  if A.top(g) ~= nil then return true end
  local w = g and g.world
  if not (w and w.busy) then return false end
  return call(w.busy, w) and true or false
end

-- Module path of a state's class ("src.ui.gen2.StartMenu"), found by
-- matching its metatable against package.loaded. Generic, so a new menu
-- needs no adapter change to be named.
local nameCache = setmetatable({}, { __mode = "k" })
function A.screenName(state)
  if state == nil then return nil end
  local mt = getmetatable(state)
  if mt == nil then return "unknown" end
  if nameCache[mt] then return nameCache[mt] end
  for name, mod in pairs(package.loaded) do
    if mod == mt then
      nameCache[mt] = name
      return name
    end
  end
  if mt.isTextBox then return "src.render.TextBox" end
  return "unknown"
end

function A.busyReason(g)
  local parts = {}
  local top = A.top(g)
  if top then
    parts[#parts + 1] = "screen=" .. tostring(A.screenName(top))
    if top.phase then parts[#parts + 1] = "phase=" .. tostring(top.phase) end
  end
  local w = g and g.world
  if w then
    if w.vm and w.vm.running and call(w.vm.running, w.vm) then
      parts[#parts + 1] = "script"
    end
    for _, field in ipairs({ "mapSetup", "textbox", "moveState", "choicebox",
                             "fishing", "headbutt", "fieldMove" }) do
      if w[field] ~= nil then parts[#parts + 1] = field end
    end
  end
  return #parts > 0 and table.concat(parts, " ") or nil
end

-- ---------------------------------------------------------------- screens

local function isTextBox(st)
  local mt = st and getmetatable(st)
  return mt ~= nil and mt.isTextBox == true
end

local function stringList(t)
  if type(t) ~= "table" then return nil end
  local out = {}
  for i, v in ipairs(t) do
    if type(v) ~= "string" then return nil end
    out[i] = v
  end
  return #out > 0 and out or nil
end

-- The topmost dialogue box on the stack (src/render/TextBox.lua), plus a
-- YES/NO box (src/ui/ChoiceBox.lua) if one sits over it. visibleText() is
-- the two lines on screen now; `page` is the whole current page.
function A.dialogue(g)
  local stack = g and g.stack
  local states = stack and stack.states
  if type(states) ~= "table" then return nil end
  local box, boxIndex
  for i = #states, 1, -1 do
    if isTextBox(states[i]) then box, boxIndex = states[i], i break end
  end
  if not box then return nil end
  local lines = (box.visibleText and call(box.visibleText, box)) or {}
  local page = box.pages and box.pages[box.pageIndex]
  local out = {
    lines = stringList(lines) or {},
    page = type(page) == "table" and table.concat(stringList(page) or {}, " ") or nil,
    page_index = box.pageIndex,
    page_count = type(box.pages) == "table" and #box.pages or nil,
    typing = not box.done,
    -- src/render/TextBox.lua step(): `waiting` is the page-end arrow (it
    -- swallows presses for preWait / holdFrames frames), `done` on the last
    -- page closes on A/B unless the box is a choice, stay or auto box.
    waiting_for_button = ((box.waiting == true and (box.preWait or 0) <= 0)
      or (box.done == true and box.choice == nil and box.stay == nil and box.auto == nil))
      and (box.holdFrames or 0) <= 0,
    on_top = boxIndex == #states,
    -- TextBox:sfxHeld: a jingle ("received POKEGEAR.") plays in REAL time
    -- (audio is not on the logic clock), and the box reads no input until it
    -- ends, so at a high POKEPORT_SPEED it holds for thousands of frames
    jingle = (box.sfxWait and box.sfxHeld and call(box.sfxHeld, box)) and true or false,
    choice = json.null,
  }
  local top = states[#states]
  if top ~= box and top and type(top.labels) == "table" then
    out.choice = { labels = stringList(top.labels) or {}, index = top.index }
  elseif box.choice ~= nil then
    out.choice = { labels = stringList(box.choiceLabels) or { "YES", "NO" },
                   index = json.null, pending = true }
  end
  return out
end

-- World:waitForButton: the `waitbutton` under a `pokepic` window (the
-- starter's picture in Elm's lab) waits for A/B with no text box and nothing
-- on the stack. Returns { species } while it waits, else nil.
function A.pictureWait(g)
  local w = g and g.world
  if not (w and w.waitButton) then return nil end
  return { species = w.pokePicName or json.null }
end

-- A short description of whatever screen is on top, for screens the bridge
-- has no special reader for (start menu, pack, party list, mart...).
function A.screen(g)
  local top = A.top(g)
  if not top then return json.null end
  local out = { name = A.screenName(top), depth = #(g.stack.states or {}) }
  if type(top.phase) == "string" then out.phase = top.phase end
  if type(top.index) == "number" then out.index = top.index end
  if type(top.cursor) == "number" then out.cursor = top.cursor end
  out.labels = stringList(top.labels)
  out.items = stringList(top.items)
  -- the party list's per-mon submenu (field moves, STATS, SWITCH, ...):
  -- its rows by id, and the cursor; hm_free adds rows for HMs no party
  -- Pokemon knows (mod/hmfree.lua, ui.party.submenu)
  if type(top.submenu) == "table" and type(top.submenu.items) == "table" then
    local rows, labels = {}, {}
    for i, row in ipairs(top.submenu.items) do
      rows[i] = type(row) == "table" and tostring(row.id or row.move or row.label or "?") or tostring(row)
      -- what the row shows ("FIELD MOVE" for hm_free's MAP_RANDOMIZER_FIELD_MOVE)
      labels[i] = type(row) == "table" and type(row.label) == "string" and row.label or rows[i]
    end
    out.submenu = { rows = rows, labels = labels, index = top.submenu.index, slot = top.submenu.slot }
  end
  A.describeScreen(g, top, out)
  return out
end

-- ---------------------------------------------------------------- party/bag

local function moveList(moves)
  local out = {}
  for i, mv in ipairs(type(moves) == "table" and moves or {}) do
    out[i] = { id = mv.id, pp = mv.pp, max_pp = mv.maxPp }
  end
  return out
end

local function monSummary(mon)
  if type(mon) ~= "table" then return json.null end
  return {
    species = mon.species,
    name = mon.nickname or mon.name,
    level = mon.level,
    hp = mon.hp,
    max_hp = mon.maxHp or (mon.stats and mon.stats.hp),
    status = mon.status or json.null,
    types = stringList(mon.types),
    item = mon.item or json.null,
    egg = mon.isEgg == true,
    moves = moveList(mon.moves),
  }
end

function A.party(g)
  local out = {}
  for i, mon in ipairs((g and g.save and g.save.party) or {}) do
    out[i] = monSummary(mon)
  end
  return out
end

-- save.inventory is the flat id -> count map; the four pockets are a
-- PackMenu view of it (src/core/gen2/Save.lua newGame).
function A.bag(g)
  local inv = g and g.save and g.save.inventory
  local out = {}
  for id, count in pairs(type(inv) == "table" and inv or {}) do
    if type(count) == "number" and count > 0 then
      out[#out + 1] = { id = tostring(id), count = count }
    end
  end
  table.sort(out, function(a, b) return a.id < b.id end)
  return out
end

function A.money(g)
  local p = g and g.save and g.save.player
  return p and p.money or nil
end

-- Badges live in save.player.badges / kantoBadges as name -> true
-- (World:engineFlag's BADGE_FLAG branch).
function A.badges(g)
  local p = g and g.save and g.save.player
  local function names(t)
    local out = {}
    for k, v in pairs(type(t) == "table" and t or {}) do
      if v == true then out[#out + 1] = tostring(k) end
    end
    table.sort(out)
    return out
  end
  local johto, kanto = names(p and p.badges), names(p and p.kantoBadges)
  return { johto = johto, kanto = kanto, count = #johto + #kanto }
end

-- ---------------------------------------------------------------- flags

local function flagTables(g)
  local FlagIds = try("src.core.gen2.FlagIds")
  local constants = g and g.data and g.data.gen2Constants
  if not (FlagIds and constants) then return nil, nil end
  return call(FlagIds.events, constants), call(FlagIds.engine, constants)
end

local function flagValue(g, events, engine, name)
  local w = g and g.world
  if events and events[name] then
    if not (w and w.events) then return json.null end
    local v = call(w.events.get, w.events, events[name])
    return v and true or false
  end
  if engine and engine[name] then
    if not (w and w.engineFlag) then return json.null end
    return call(w.engineFlag, w, engine[name]) and true or false
  end
  return nil  -- unknown name
end

-- names: a string or a list of strings. A name ending in `*` is a prefix
-- match ("EVENT_GOT_*"). Returns { values = {name = bool|null}, unknown = {...} }.
function A.flags(g, names)
  if type(names) == "string" then names = { names } end
  local values, unknown = json.object({}), {}
  local events, engine = flagTables(g)
  if not (events or engine) then
    return { values = values, unknown = {}, error = "flag tables unavailable" }
  end
  for _, name in ipairs(type(names) == "table" and names or {}) do
    name = tostring(name)
    local prefix = name:match("^(.-)%*$")
    if prefix then
      local hits = {}
      for _, tbl in ipairs({ events or {}, engine or {} }) do
        for flag in pairs(tbl) do
          if flag:sub(1, #prefix) == prefix then hits[#hits + 1] = flag end
        end
      end
      table.sort(hits)
      if #hits == 0 then unknown[#unknown + 1] = name end
      for _, flag in ipairs(hits) do
        values[flag] = flagValue(g, events, engine, flag)
      end
    else
      local v = flagValue(g, events, engine, name)
      if v == nil then unknown[#unknown + 1] = name else values[name] = v end
    end
  end
  return { values = values, unknown = unknown }
end

-- Completion tracker (bridge `progress`). The definition lives in the mod,
-- mod/logic/completion.lua, so the mod and the bridge can never disagree about
-- what "complete" means; this only supplies the flag reader.
function A.progress(g, Completion)
  local events, engine = flagTables(g)
  if not (events or engine) then return { error = "flag tables unavailable" } end
  -- The save's scope as the mod resolved it (exports.scope), not the option:
  -- a save keeps the scope it started with (ADR 0007). No mod = full.
  local loader = g and g.mods
  local exports = loader and type(loader.exports) == "table" and loader.exports[MOD_ID] or nil
  local scope = type(exports) == "table" and exports.scope or nil
  local unknown = {}
  -- the sticky record (exports.completed): Indigo Plateau clears the Elite
  -- Four flags on entry, so a league loss must not drop them from progress
  local stored = type(exports) == "table" and exports.completed or nil
  local result = Completion.evaluate(function(name)
    local v = flagValue(g, events, engine, name)
    if v == nil then unknown[#unknown + 1] = name end
    return v == true
  end, scope, stored)
  result.unknown_flags = unknown
  result.scope_source = scope and "mod" or "default"
  return result
end

-- ---------------------------------------------------------------- battle

-- src/ui/gen2/BattleState.lua is the battle screen; `.battle` is
-- src/battle/gen2/Battle.lua (player/enemy are the active mons, the player
-- one aliasing its party slot).
function A.battle(g)
  local top = A.top(g)
  local BattleState = try("src.ui.gen2.BattleState")
  local st
  if BattleState and top and getmetatable(top) == BattleState then
    st = top
  else
    -- a box or party list pushed over the battle
    for i = #((g and g.stack and g.stack.states) or {}), 1, -1 do
      local s = g.stack.states[i]
      if BattleState and getmetatable(s) == BattleState then st = s break end
    end
  end
  if not st then return json.null end
  local b = st.battle or {}
  local trainer = json.null
  if type(b.trainer) == "table" then
    trainer = {
      class = b.trainer.class or b.trainer.classId,
      name = type(b.trainer.name) == "string" and b.trainer.name or json.null,
      party_size = type(b.enemyParty) == "table" and #b.enemyParty or json.null,
    }
  end
  local waiting, detail = A.battleWaiting(g, st)
  return {
    phase = st.phase,
    waiting_for = waiting,
    prompt = detail or json.null,
    message = type(st.message) == "string" and st.message or json.null,
    on_top = st == top,
    wild = b.wild == true,
    tutorial = st.tutorial and true or false,
    trainer = trainer,
    menu_index = st.menuIndex,
    move_index = st.moveIndex,
    player = monSummary(b.player),
    enemy = monSummary(b.enemy),
    -- which party member is out on each side (1-based): two of the same
    -- species are told apart by this, not by name
    enemy_slot = type(b.enemyIndex) == "number" and b.enemyIndex or json.null,
    player_slot = type(b.playerIndex) == "number" and b.playerIndex or json.null,
  }
end

-- ---------------------------------------------------------------- map

function A.warps(g)
  local map = A.map(g)
  local out = {}
  for i, w in ipairs((map and map.warps) or {}) do
    out[i] = { index = i, x = w.x, y = w.y, dest_map = w.destMap,
               dest_warp = w.destWarp }
  end
  return out
end

function A.mapInfo(g)
  local map = A.map(g)
  if not map then return json.null end
  return { id = map.id, width = map.widthCells, height = map.heightCells }
end

-- ---------------------------------------------------------------- seed

-- The mod contract (see the brief in docs/bridge.md): once loaded the mod
-- sets mod.exports = { seed, inputSeed, layout, summary }. The loader keeps
-- each mod's exports table in loader.exports[id], refreshed when the entry
-- chunk returns (src/mods/Loader.lua Loader:_loadMod). Never errors.
function A.seedInfo(g, detail)
  local loader = g and g.mods
  local mod = loader and type(loader.mods) == "table" and loader.mods[MOD_ID] or nil
  local exports = loader and type(loader.exports) == "table" and loader.exports[MOD_ID] or nil
  if type(exports) ~= "table" then exports = nil end
  local stored = loader and type(loader.modOptions) == "table" and loader.modOptions[MOD_ID]
  local out = {
    mod_present = mod ~= nil,
    mod_state = mod and mod.state or json.null,
    mod_enabled = mod and mod.enabled ~= false or false,
    seed = exports and exports.seed or json.null,
    input_seed = exports and exports.inputSeed or json.null,
    option_seed = type(stored) == "table" and stored.seed or json.null,
    has_layout = exports ~= nil and exports.layout ~= nil,
    layout_source = exports and exports.layoutSource or json.null,
    logic_version = exports and exports.logicVersion or json.null,
    layout_warning = exports and exports.layoutWarning or json.null,
    -- a stored layout re-checked under today's logic (beatable, strandings)
    layout_check = exports and exports.layoutCheck or json.null,
    -- the save's FIELD MOVES option (hm_free, ADR 0014): HM + badge only
    hm_free = exports and exports.hmFree == true or false,
    has_summary = exports ~= nil and exports.summary ~= nil,
  }
  if detail and exports then
    out.summary = exports.summary or json.null
    out.layout = exports.layout or json.null
  end
  return out
end

-- ---------------------------------------------------------------- state

function A.brief(g)
  local x, y = A.pos(g)
  local d = A.dialogue(g)
  local b = A.battle(g)
  return {
    map = A.mapId(g) or json.null,
    x = x or json.null,
    y = y or json.null,
    facing = A.facing(g) or json.null,
    moving = A.moving(g),
    busy = A.busy(g),
    screen = A.screenName(A.top(g)) or json.null,
    dialogue = d and d.lines or json.null,
    picture = A.pictureWait(g) or json.null,
    choice = d and d.choice or json.null,
    in_battle = b ~= json.null,
    -- a script's own menu (a vending machine, the Dragon Shrine quiz):
    -- answer it with advance_dialogue answers (row number or label)
    menu = A.scriptMenu(g) and A.menuLabels(A.scriptMenu(g)) or nil,
  }
end

function A.state(g, opts)
  opts = opts or {}
  local x, y = A.pos(g)
  local w = g and g.world
  local s = {
    version = A.version() or json.null,
    phase = g and g.phase or json.null,
    ready = A.ready(g),
    map = A.mapInfo(g),
    map_id = A.mapId(g) or json.null,
    x = x or json.null,
    y = y or json.null,
    facing = A.facing(g) or json.null,
    moving = A.moving(g),
    player_state = w and w.playerState or json.null,
    busy = A.busy(g),
    busy_reason = A.busyReason(g) or json.null,
    screen = A.screen(g),
    dialogue = A.dialogue(g) or json.null,
    menu = A.scriptMenu(g) and A.menuLabels(A.scriptMenu(g)) or nil,
    battle = A.battle(g),
    party = A.party(g),
    bag = A.bag(g),
    badges = A.badges(g),
    money = A.money(g) or json.null,
    warps = A.warps(g),
    game_frame = w and w.updateFrame or json.null,
    speed = A.speed(g),
    seed = A.seedInfo(g, opts.seed_detail),
  }
  if opts.flags ~= nil then s.flags = A.flags(g, opts.flags) end
  return s
end

-- ---------------------------------------------------------------- input
-- tests/drivers/gold/adapter.lua: a press is an EDGE (pressQueue, promoted
-- by Input:step into wasPressed, which menus and text boxes read); a held
-- direction is STATE (World:pollInput asks input:isDown).

-- Dev-only teleport (bridge `debug_teleport`). Goes through World:warpToMapId,
-- the same body script `warp` uses, so it bypasses warp.destination: it never
-- tests the shuffle, it only gets a test to a door quickly.
function A.teleport(g, mapId, x, y, facing)
  local w = g and g.world
  if not (w and w.warpToMapId) then return false, "no_world" end
  if not (w.maps and w.maps[mapId]) then return false, "unknown_map" end
  return w:warpToMapId(mapId, x, y, facing) and true or false, nil
end

function A.press(g, button)
  local input = g.input
  input.pressQueue[#input.pressQueue + 1] = button
  input.state[button] = true
end

function A.setHeld(g, button, on)
  g.input.state[button] = on and true or false
end

function A.releaseDirs(g)
  for _, d in ipairs(A.DIRS) do g.input.state[d] = false end
end

function A.releaseAll(g)
  for b in pairs(A.BUTTONS) do g.input.state[b] = false end
end

-- ---------------------------------------------------------------- speed
-- main.lua scriptedIterations() reads Game.driverSpeed each frame and clamps
-- it to src/core/GameSpeed.LEVELS.

function A.speed(g)
  local GameSpeed = try("src.core.GameSpeed")
  local raw = (g and g.driverSpeed) or tonumber(os.getenv("POKEPORT_SPEED")) or 1
  return GameSpeed and call(GameSpeed.clamp, raw) or raw
end

function A.setSpeed(g, n)
  g.driverSpeed = n
  return A.speed(g)
end

-- ---------------------------------------------------------------- screenshot
-- main.lua love.draw writes Game.capturePath with captureScreenshot and
-- clears the field; it silently writes nothing if the directory is missing.

-- Wall-clock seconds (LOVE's timer), for waits that run on real time.
function A.now()
  return (love and love.timer and love.timer.getTime()) or os.clock()
end

function A.saveDir()
  return love.filesystem.getSaveDirectory()
end

function A.ensureDir(rel)
  love.filesystem.createDirectory(rel)
  return A.saveDir() .. "/" .. rel
end

function A.requestCapture(g, path)
  os.remove(path)
  g.capturePath = path
end

function A.capturePending(g)
  return g.capturePath ~= nil
end

-- ---------------------------------------------------------------- checkpoints
-- tests/drivers/gold/adapter.lua writeCheckpoint/loadCheckpoint: a checkpoint
-- is the ordinary save under another name. Game2:snapshotSave folds the live
-- world into the save table; Game2:continueGame is the CONTINUE path. The
-- engine's mod.checkpoints is Gen 1 only.

local CKPT_DIR = "map_randomizer_bridge/checkpoints"

function A.checkpointFile(name)
  return CKPT_DIR .. "/" .. name .. ".lua"
end

function A.checkpointSave(g, name)
  if not g.snapshotSave then return false, "this game has no snapshotSave" end
  local Serializer = try("src.core.SaveSerializer")
  if not Serializer then return false, "src.core.SaveSerializer missing" end
  local ok, snap = pcall(g.snapshotSave, g)
  if not (ok and type(snap) == "table") then return false, tostring(snap) end
  -- The save format holds object visibility, not positions: a pushed STRENGTH
  -- boulder reloads at its map position (the cart keeps wMapObjects in the
  -- save, this port does not). The bridge records moved boulders beside the
  -- save in its own copy (the live save table is not touched).
  local moved = {}
  for _, npc in ipairs((g.world and g.world.npcs) or {}) do
    local def = npc.def
    if def and def.sprite == "SPRITE_BOULDER" and (npc.cellX ~= def.x or npc.cellY ~= def.y) then
      moved[#moved + 1] = { from = { def.x, def.y }, to = { npc.cellX, npc.cellY } }
    end
  end
  if #moved > 0 then
    local copy = {}
    for k, v in pairs(snap) do copy[k] = v end
    copy.bridgeBoulders = { map = g.world.map and g.world.map.id, moved = moved }
    snap = copy
  end
  local encoded
  ok, encoded = pcall(Serializer.encode, snap)
  if not ok then return false, tostring(encoded) end
  love.filesystem.createDirectory(CKPT_DIR)
  local wrote, err = love.filesystem.write(A.checkpointFile(name), encoded)
  if not wrote then return false, tostring(err) end
  return true, A.saveDir() .. "/" .. A.checkpointFile(name)
end

function A.checkpointLoad(g, name)
  local raw = love.filesystem.read(A.checkpointFile(name))
  if not raw then return false, "no checkpoint named " .. name end
  local Serializer = try("src.core.SaveSerializer")
  local Save = try("src.core.gen2.Save")
  if not (Serializer and Save) then return false, "save modules missing" end
  local ok, save = pcall(Serializer.decode, raw)
  if not (ok and type(save) == "table") then return false, tostring(save) end
  local boulders = save.bridgeBoulders
  save.bridgeBoulders = nil
  if Save.migrate then Save.migrate(save) end
  if Save.normalize then Save.normalize(save) end
  -- Engine leak stopgap: changeblocks (the switch room's shutters, opened
  -- boulders' bridges) and object spawns made in this session survive
  -- CONTINUE into a different save. Put the map data back first.
  if g.world then
    if g.world.restoreBlocks then pcall(g.world.restoreBlocks, g.world) end
    if g.world.restoreObjectSpawns then pcall(g.world.restoreObjectSpawns, g.world) end
  end
  local started, err = pcall(g.continueGame, g, save)
  if not started then return false, tostring(err) end
  A.pendingBoulders = boulders
  return true, A.saveDir() .. "/" .. A.checkpointFile(name)
end

-- Put pushed boulders back (NPC:placeAt) once the loaded map is up.
function A.restoreBoulders(g)
  local b = A.pendingBoulders
  A.pendingBoulders = nil
  if not (b and g.world and g.world.map and g.world.map.id == b.map) then return 0 end
  local n = 0
  for _, m in ipairs(b.moved or {}) do
    for _, npc in ipairs(g.world.npcs or {}) do
      local def = npc.def
      if def and def.sprite == "SPRITE_BOULDER" and def.x == m.from[1] and def.y == m.from[2] and npc.placeAt then
        npc:placeAt(m.to[1], m.to[2])
        n = n + 1
      end
    end
  end
  return n
end

function A.checkpointList()
  local out = {}
  for _, f in ipairs(love.filesystem.getDirectoryItems(CKPT_DIR) or {}) do
    local n = f:match("^(.+)%.lua$")
    if n then out[#out + 1] = n end
  end
  table.sort(out)
  return out
end

-- ---------------------------------------------------------------- pathing
-- In-map planning, ported from the route bot's Bot:passable / slideRest /
-- planPathFrom (tests/drivers/gold/bot.lua). On foot only: no auto-SURF,
-- no wall memory. The goal cell is exempt from the walkability test so a
-- door, an NPC or an item ball can be the target.

local function permissions()
  return try("src.world.gen2.Permissions")
end

function A.surfing(g)
  local FieldMoves = try("src.world.gen2.FieldMoves")
  local w = g.world
  return (FieldMoves and w and call(FieldMoves.isSurfing, w.playerState)) and true or false
end

function A.npcAt(g, x, y)
  local w = g.world
  if not (w and w.npcAt) then return nil end
  return call(w.npcAt, w, x, y)
end

-- A warp TILE (not just a warp_event coordinate) leaves the map when stepped
-- on: CheckWarpTile reads the collision. Carpets count too.
function A.isWarpTile(map, x, y)
  local P = permissions()
  if not (map.warpAt and map:warpAt(x, y)) then return false end
  local coll = map:cellCollision(x, y)
  return P.isWarpCollision(coll) or P.carpetDirection(coll) ~= nil
end

local function walkable(g, map, x, y)
  local P = permissions()
  if not map:inBounds(x, y) then return false end
  local coll = map:cellCollision(x, y)
  if A.surfing(g) then return P.surfable(coll) ~= nil end
  return P.isWalkable(coll)
end

local ignoreNpcs = false
local surfOk = false
local waterfallOk = false
local cutOk, whirlOk = false, false
local function passable(g, map, x, y, gx, gy)
  if x == gx and y == gy then return map:inBounds(x, y) end
  if not walkable(g, map, x, y) then
    -- water is passable to a party that can SURF while still on foot: the
    -- step onto it is where the surf starts (bot.lua Bot:passable); a CUT
    -- tree or a WHIRLPOOL is passable to a party that can clear it (the
    -- step clears it first: play.lua's stepDir)
    local coll = map:inBounds(x, y) and map:cellCollision(x, y)
    local P0 = permissions()
    local clearable = coll and ((cutOk and P0.isCutTree and P0.isCutTree(coll))
      or (whirlOk and P0.isWhirlpool and P0.isWhirlpool(coll)))
    if not (surfOk and A.isWater(map, x, y)) and not clearable then return false end
  end
  if not ignoreNpcs and A.npcAt(g, x, y) then return false end
  if A.isWarpTile(map, x, y) then return false end
  return true
end

-- Where one press of dir from (x, y) comes to rest: one cell, a two-cell
-- ledge hop, or the end of an ice slide.
local function slideRest(g, map, x, y, dir, gx, gy, noHop)
  local P = permissions()
  local d = DELTA[dir]
  local collOf = function(cx, cy) return map:cellCollision(cx, cy) end
  -- WATERFALL (HM07, RISINGBADGE): from the water at a waterfall's foot,
  -- facing up, the climb (World:runWaterfall) carries the player up the
  -- whole column to the first cell above it that is not a waterfall
  if waterfallOk and dir == "up" and map:inBounds(x, y - 1) and P.isWaterfall
      and P.isWaterfall(map:cellCollision(x, y - 1)) and (A.isWater(map, x, y) or A.surfing(g)) then
    local ty = y - 1
    while map:inBounds(x, ty) and P.isWaterfall(map:cellCollision(x, ty)) do ty = ty - 1 end
    if map:inBounds(x, ty) and (A.isWater(map, x, ty) or passable(g, map, x, ty, gx, gy)) then
      return x, ty, (y - ty) + 2
    end
  end
  local cx, cy = x + d[1], y + d[2]
  if not P.stepPermitted(collOf, x, y, dir) or not passable(g, map, cx, cy, gx, gy) then
    local hop = not noHop and map:inBounds(x, y) and P.ledgeFacings(map:cellCollision(x, y))
    if hop and hop[dir] then
      local hx, hy = x + d[1] * 2, y + d[2] * 2
      if passable(g, map, hx, hy, gx, gy) then return hx, hy, 2 end
    end
    return nil
  end
  local steps = 1
  while map:inBounds(cx, cy) and P.isIce(map:cellCollision(cx, cy)) do
    if not P.stepPermitted(collOf, cx, cy, dir) then break end
    local nx, ny = cx + d[1], cy + d[2]
    if not passable(g, map, nx, ny, gx, gy) then break end
    cx, cy, steps = nx, ny, steps + 1
  end
  return cx, cy, steps
end

-- Where one press of dir from (x, y) takes the player, by the planner's own
-- rules (step permissions, ledge hops, ice), people ignored: for the boulder
-- solver, which tracks boulders itself. (gx, gy) may be a warp tile.
function A.moveFrom(g, x, y, dir, opts)
  local map = A.map(g)
  if not map then return nil end
  ignoreNpcs, surfOk, waterfallOk = true, opts and opts.surf or false, opts and opts.waterfall or false
  local nx, ny = slideRest(g, map, x, y, dir, opts and opts.gx or -1, opts and opts.gy or -1)
  ignoreNpcs, surfOk, waterfallOk = false, false, false
  return nx, ny
end

-- Cheapest list of press directions from the player to (gx, gy), or nil.
-- opts.avoid: set of cells (y*4096+x) that cost opts.avoidCost (default 40)
-- extra to land on: trainer sight lines, so a path around them wins when one
-- exists and the direct one is still taken when it does not.
function A.planPath(g, gx, gy, opts)
  local avoid = opts and opts.avoid
  local avoidCost = opts and opts.avoidCost or 40
  -- opts.noHop: no ledge hops (one-way drops), for callers that must be able
  -- to walk back
  local noHop = opts and opts.noHop
  -- opts.ignoreNpcs: plan as if nobody stood anywhere (to name a blocker)
  ignoreNpcs = opts and opts.ignoreNpcs or false
  surfOk = opts and opts.surf or false
  waterfallOk = opts and opts.waterfall or false
  cutOk, whirlOk = opts and opts.cut or false, opts and opts.whirlpool or false
  local surfing = A.surfing(g)
  local map = A.map(g)
  local sx, sy = A.pos(g)
  if not (map and sx) then return nil end
  if sx == gx and sy == gy then return {} end
  local function key(x, y) return y * 4096 + x end
  local dist, prev, seen = { [key(sx, sy)] = 0 }, {}, {}
  local open = { { x = sx, y = sy, d = 0 } }
  while #open > 0 do
    local bi, best = 1, open[1]
    for i = 2, #open do
      if open[i].d < best.d then bi, best = i, open[i] end
    end
    table.remove(open, bi)
    local bk = key(best.x, best.y)
    if not seen[bk] then
      seen[bk] = true
      if best.x == gx and best.y == gy then
        local path, cx, cy = {}, gx, gy
        while not (cx == sx and cy == sy) do
          local step = prev[key(cx, cy)]
          if not step then return nil end
          table.insert(path, 1, step.dir)
          cx, cy = step.x, step.y
        end
        return path
      end
      for _, dir in ipairs(A.DIRS) do
        local nx, ny, steps = slideRest(g, map, best.x, best.y, dir, gx, gy, noHop)
        if nx then
          local nk = key(nx, ny)
          local nd = best.d + steps + ((avoid and avoid[ny * 4096 + nx]) and avoidCost or 0)
            + ((surfOk and not surfing and A.isWater(map, nx, ny)) and 3 or 0)
            + (((cutOk and A.isCutTree(map, nx, ny)) or (whirlOk and A.isWhirlpool(map, nx, ny))) and 6 or 0)
          if nd < (dist[nk] or math.huge) then
            dist[nk] = nd
            prev[nk] = { x = best.x, y = best.y, dir = dir }
            open[#open + 1] = { x = nx, y = ny, d = nd }
          end
        end
      end
    end
  end
  return nil
end

-- The NPC standing on a cell: { name, x, y, sprite } or nil.
function A.npcInfo(g, x, y)
  local npc = A.npcAt(g, x, y)
  if not npc then return nil end
  local sprite = npc.def and npc.def.sprite or "?"
  return { name = tostring(sprite):gsub("^SPRITE_", ""), sprite = sprite, x = npc.cellX, y = npc.cellY,
    trainer = npc.def and npc.def.trainer ~= nil or false }
end

function A.isCutTree(map, x, y)
  local P2 = permissions()
  return map:inBounds(x, y) and P2.isCutTree and P2.isCutTree(map:cellCollision(x, y)) or false
end

function A.isWhirlpool(map, x, y)
  local P2 = permissions()
  return map:inBounds(x, y) and P2.isWhirlpool and P2.isWhirlpool(map:cellCollision(x, y)) or false
end

-- The field moves a walk may use now (a party user, or hm_free's HM +
-- badge through the fieldmove.eligibility hook): planPath / reachable opts.
function A.fieldMoveOpts(g)
  return {
    surf = A.fieldMoveUser(g, "SURF") ~= nil,
    waterfall = A.fieldMoveUser(g, "WATERFALL") ~= nil,
    cut = A.fieldMoveUser(g, "CUT") ~= nil,
    whirlpool = A.fieldMoveUser(g, "WHIRLPOOL") ~= nil,
  }
end

function A.isWaterfall(map, x, y)
  local P2 = permissions()
  return map:inBounds(x, y) and P2.isWaterfall and P2.isWaterfall(map:cellCollision(x, y)) or false
end

function A.isWater(map, x, y)
  local P2 = permissions()
  return map:inBounds(x, y) and P2.isWater(map:cellCollision(x, y)) or false
end

-- Every cell the player can get to on this map from where they stand
-- (planPath's moves, with the same options), as a set keyed y*4096+x.
function A.reachable(g, opts)
  local map = A.map(g)
  local sx, sy = A.pos(g)
  local out = {}
  if not (map and sx) then return out end
  ignoreNpcs = opts and opts.ignoreNpcs or false
  surfOk = opts and opts.surf or false
  waterfallOk = opts and opts.waterfall or false
  cutOk, whirlOk = opts and opts.cut or false, opts and opts.whirlpool or false
  local q, head = { { sx, sy } }, 1
  out[sy * 4096 + sx] = true
  while head <= #q do
    local c = q[head]
    head = head + 1
    for _, dir in ipairs(A.DIRS) do
      local nx, ny = slideRest(g, map, c[1], c[2], dir, -1, -1)
      if nx and not out[ny * 4096 + nx] then
        out[ny * 4096 + nx] = true
        q[#q + 1] = { nx, ny }
      end
    end
  end
  return out
end

-- ================================================================ field moves
-- World:partyMoveUser is the field-move menu's own "who knows it", and
-- FieldMoves.hasBadge the badge gate useFieldMove checks (bot.lua A.surfUser).
function A.fieldMoveUser(g, move)
  local w = g and g.world
  local FieldMoves = try("src.world.gen2.FieldMoves")
  if not (w and w.partyMoveUser and FieldMoves) then return nil end
  local badge = FieldMoves.BADGE[move]
  if badge and not FieldMoves.hasBadge(g.save, badge) then return nil, "badge" end
  local ok, user = pcall(w.partyMoveUser, w, move)
  if ok and user then return user end
  return nil, "nobody_knows"
end

function A.useFieldMove(g, move)
  local w = g.world
  local user, why = A.fieldMoveUser(g, move)
  if not user then return false, why end
  local ok, result = pcall(w.useFieldMove, w, move, user)
  if not ok then return false, tostring(result) end
  return result and result.ok or false, result and result.text
end

-- Fly. FlyFunction.TryFly (FieldMoves.flyFromMenu) wants the STORM badge
-- and an outdoor map (environment ROUTE or TOWN: a Pokemon Center is
-- indoors); who flies is World:partyMoveUser's answer, which the mod gives
-- under hm_free when HM_FLY is in the bag. Returns the user, or nil and why
-- ("badge", "nobody_knows", "indoors").
function A.canFly(g)
  local user, why = A.fieldMoveUser(g, "FLY")
  if not user then return nil, why end
  local map = A.map(g)
  local env = map and map.def and map.def.environment
  if env ~= "ROUTE" and env ~= "TOWN" then return nil, "indoors" end
  return user
end

-- The picker's rows (World:flyPoints: this region's visited flypoints,
-- data/maps/flypoints.asm, as _FlyMap lets the cursor stop on them), each
-- with its landing cell (landmarks.spawns, where World:flyTo puts you).
function A.flyPoints(g)
  local w = g and g.world
  local out = {}
  if not (w and w.flyPoints) then return out end
  local ok, pts = pcall(w.flyPoints, w)
  local spawns = (w.landmarks and w.landmarks.spawns) or {}
  for i, p in ipairs(ok and type(pts) == "table" and pts or {}) do
    local sp = spawns[p.spawn]
    if type(sp) == "table" and sp.map then
      -- (a landmark name wraps over two lines on the town map: "CIANWOOD\nCITY")
      local name = tostring(p.name or p.landmark):gsub("%s+", " ")
      out[#out + 1] = { spawn = p.spawn, name = name, map = sp.map, x = sp.x, y = sp.y, row = i }
    end
  end
  return out
end

-- Start Fly the way the party menu's FLY row does (World:useFieldMove ->
-- FieldMoves.fromMenu queues it; World:runQueuedFieldMove opens _FlyMap).
function A.startFly(g, user)
  local w = g and g.world
  if not (w and w.useFieldMove) then return false, "no field moves" end
  local ok, res = pcall(w.useFieldMove, w, "FLY", user)
  if not ok then return false, tostring(res) end
  return res and res.ok or false, res and res.text
end

-- The fly picker (src/ui/gen2/Pokegear.lua opened by World:openFlyMap with
-- `fly` rows), or nil. Point its cursor at a row: A on it flies there
-- (Pokegear:updateFlyMap -> onFly(row.spawn)).
function A.flyPicker(g)
  local top = A.top(g)
  if top and type(top.fly) == "table" and A.screenName(top) == "src.ui.gen2.Pokegear" then return top end
  return nil
end
function A.flyPickerPoint(picker, spawn)
  for i, row in ipairs(picker.fly or {}) do
    if row.spawn == spawn then picker.flyIndex = i return true end
  end
  return false
end

-- Party slots whose species can learn `move` (by TM/HM: BASE_TMHM), and
-- whether they already know it.
function A.learners(g, move)
  local out = {}
  local pokemon = g.data and g.data.pokemon or {}
  for i, mon in ipairs((g.save and g.save.party) or {}) do
    if not mon.isEgg then
      local def = pokemon[mon.species]
      local can = false
      for _, id in ipairs((def and def.tmhm) or {}) do if id == move then can = true end end
      local knows = false
      for _, mv in ipairs(mon.moves or {}) do if mv.id == move then knows = true end end
      if can or knows then
        out[#out + 1] = { slot = i, name = mon.nickname or mon.name or mon.species, knows = knows }
      end
    end
  end
  return out
end

-- ================================================================ teaching
-- PackMenu:openTeachParty's choose arm (engine/items/tmhm.asm): the species'
-- BASE_TMHM list, "already knows", then Game2:learnMoveOn, and on success
-- a TM is spent (HMs are not) with HAPPINESS LEARNMOVE.
function A.teach(g, itemId, slot, onDone)
  local def = g.data and g.data.items and g.data.items[itemId]
  local moveId = def and def.teaches
  if not moveId then return false, itemId .. " is not a TM or HM" end
  if A.inventoryCount(g, itemId) <= 0 then return false, "the bag has no " .. itemId end
  local mon = g.save and g.save.party and g.save.party[slot]
  if not mon then return false, "no Pokemon in slot " .. tostring(slot) end
  local can = false
  local species = g.data.pokemon and g.data.pokemon[mon.species]
  for _, id in ipairs((species and species.tmhm) or {}) do if id == moveId then can = true end end
  if not can then return false, ("%s can't learn %s"):format(tostring(mon.species), moveId) end
  for _, mv in ipairs(mon.moves or {}) do
    if mv.id == moveId then return false, ("%s already knows %s"):format(tostring(mon.species), moveId) end
  end
  if not g.learnMoveOn then return false, "this game has no learnMoveOn" end
  g:learnMoveOn(mon, moveId, function(learned)
    if learned and tostring(itemId):sub(1, 3) ~= "HM_" then
      local H = try("src.core.gen2.Happiness")
      if H then pcall(H.change, mon, "LEARNMOVE") end
      if g.consumeItem then pcall(g.consumeItem, g, itemId) end
    end
    if onDone then onDone(learned) end
  end)
  return true, moveId
end

-- Boulders on the current map (STRENGTH objects, SPRITE_BOULDER) and the
-- pits a boulder can drop into (warp tiles whose collision is a pit,
-- 0x60/0x68 as in pret's constants/collision_constants.asm).
function A.boulders(g)
  local out = {}
  for _, npc in ipairs((g.world and g.world.npcs) or {}) do
    if npc.def and npc.def.sprite == "SPRITE_BOULDER" and not npc.hidden then
      out[#out + 1] = { x = npc.cellX, y = npc.cellY, flag = npc.def.eventFlag,
        home_x = npc.def.x, home_y = npc.def.y }
    end
  end
  return out
end

function A.pits(g)
  local map = A.map(g)
  local out = {}
  for _, w in ipairs((map and map.warps) or {}) do
    local c = map:cellCollision(w.x, w.y)
    if c == 0x60 or c == 0x68 then out[#out + 1] = { x = w.x, y = w.y } end
  end
  return out
end

function A.debugMap(g)
  local map = A.map(g)
  if not map then return { rows = {} } end
  local P2 = permissions()
  local px, py = A.pos(g)
  local rows, other = {}, {}
  for y = 0, map.heightCells - 1 do
    local row = {}
    for x = 0, map.widthCells - 1 do
      local c = map:cellCollision(x, y)
      local npc = A.npcAt(g, x, y)
      local ch
      if x == px and y == py then ch = "@"
      elseif npc then ch = (npc.def and npc.def.sprite == "SPRITE_BOULDER") and "B" or "N"
      elseif A.isWarpTile(map, x, y) then ch = "W"
      elseif P2.isWaterfall and P2.isWaterfall(c) then ch = "|"
      elseif P2.isWater(c) then ch = "~"
      elseif P2.isWalkable(c) then ch = "."
      elseif c == 0x07 then ch = "#"
      else ch = "?"; other[("%d,%d"):format(x, y)] = c end
      row[#row + 1] = ch
    end
    rows[#rows + 1] = table.concat(row)
  end
  return { map = map.id, rows = rows, other = other }
end

-- (x, y) when a player can stand there, else the first free floor cell
-- next to it (below, left, right, above): a person's or a sign's cell is
-- never a walk target for a solver.
function A.standableNear(g, x, y)
  if A.floor(g, x, y) and not A.npcAt(g, x, y) then return x, y end
  for _, d in ipairs({ { 0, 1 }, { -1, 0 }, { 1, 0 }, { 0, -1 } }) do
    local nx, ny = x + d[1], y + d[2]
    if A.floor(g, nx, ny) and not A.npcAt(g, nx, ny) then return nx, ny end
  end
  return x, y
end

-- Plain floor a boulder or the player can be on (no warp tile, no person).
function A.floor(g, x, y)
  local map = A.map(g)
  if not (map and map:inBounds(x, y)) then return false end
  local P2 = permissions()
  return P2.isWalkable(map:cellCollision(x, y)) and not A.isWarpTile(map, x, y)
end

-- A script's own menu (src/ui/gen2/ScriptMenu.lua: the Dragon Shrine quiz,
-- `verticalmenu`/`2dmenu`): its labels, and how to pick a row (finish(index)
-- is what A on that row does).
function A.scriptMenu(g)
  local top = A.top(g)
  local M = try("src.ui.gen2.ScriptMenu")
  if top and M and getmetatable(top) == M then return top end
  return nil
end

function A.menuLabels(menu)
  local out = {}
  for i, label in ipairs(menu.items or {}) do out[i] = type(label) == "string" and label or tostring(label) end
  return out
end

function A.pickScriptMenu(menu, index)
  if not (menu and menu.finish) then return false end
  menu:finish(index)
  return true
end

-- ================================================================ Bill's PC
-- src/core/gen2/Boxes.lua: what the PC's DEPOSIT / WITHDRAW rows call.
function A.pcDeposit(g, partySlot)
  local Boxes = try("src.core.gen2.Boxes")
  if not Boxes then return false, "no Boxes module" end
  local save = g.save
  local box = save.currentBox or 1
  if Boxes.canDeposit then
    local ok, why = call(Boxes.canDeposit, save, partySlot, box)
    if ok == false then return false, Boxes.reasonText and call(Boxes.reasonText, why, g.data) or tostring(why) end
  end
  local ok, a, b = pcall(Boxes.deposit, save, partySlot, box, g.data)
  if not ok then return false, tostring(a) end
  if a == false then return false, tostring(b) end
  return true, box
end

function A.pcWithdraw(g, slot, box)
  local Boxes = try("src.core.gen2.Boxes")
  if not Boxes then return false, "no Boxes module" end
  local save = g.save
  box = box or save.currentBox or 1
  if Boxes.canWithdraw then
    local ok, why = call(Boxes.canWithdraw, save, box, slot)
    if ok == false then return false, Boxes.reasonText and call(Boxes.reasonText, why, g.data) or tostring(why) end
  end
  local ok, a, b = pcall(Boxes.withdraw, save, box, slot)
  if not ok then return false, tostring(a) end
  if a == false then return false, tostring(b) end
  return true, box
end

function A.pcBox(g, box)
  local Boxes = try("src.core.gen2.Boxes")
  local save = g.save
  box = box or save.currentBox or 1
  local list = Boxes and call(Boxes.box, save, box) or {}
  local out = {}
  for i, mon in ipairs(list or {}) do
    out[i] = { slot = i, species = mon.species, name = mon.nickname or mon.name, level = mon.level }
  end
  return out, box
end

-- The forget-a-move list (src/ui/gen2/MoveDeleter.lua, layout "forget").
function A.forgetList(g)
  local top = A.top(g)
  local M = try("src.ui.gen2.MoveDeleter")
  if top and M and getmetatable(top) == M then return top end
  return nil
end

-- What sits on a cell, for walk_to's blocker report.
function A.describeCell(g, x, y)
  local map = A.map(g)
  if not map then return json.null end
  if not map:inBounds(x, y) then return { x = x, y = y, kind = "out_of_bounds" } end
  local P = permissions()
  local coll = map:cellCollision(x, y)
  local kind = "floor"
  if A.npcAt(g, x, y) then kind = "npc"
  elseif A.isWarpTile(map, x, y) then kind = "warp"
  elseif P.isWater(coll) then kind = "water"
  elseif not P.isWalkable(coll) then kind = "wall" end
  return { x = x, y = y, kind = kind, collision = coll }
end


-- ================================================================ battles
-- src/ui/gen2/BattleState.lua. The battle reads input only when nothing else
-- owns the frame (BattleState:update returns early for the intro slide, the
-- typewriter, an animation, the HP drain, the exp bar...), so "what is it
-- waiting for" mirrors that early-return ladder. Choices go through the
-- semantic entry points the native menu and mod.battle intents share
-- (chooseMenu, chooseMove, useItem) or through the yes/no index fields plus
-- an A press, never through cursor steering.

local YES_NO = {
  ["ask-nickname"] = { what = "nickname", field = "nicknameIndex" },
  ["ask-shift"] = { what = "switch_offer", field = "shiftIndex" },
  ["ask-next-mon"] = { what = "use_next_mon", field = "nextMonIndex" },
  ["ask-forget"] = { what = "forget_a_move", field = "forgetChoice" },
  ["stop-learning"] = { what = "stop_learning", field = "forgetChoice" },
}

local function isClass(st, module)
  local M = try(module)
  return M ~= nil and st ~= nil and getmetatable(st) == M
end

function A.battleState(g)
  local BS = try("src.ui.gen2.BattleState")
  if not BS then return nil end
  local states = (g and g.stack and g.stack.states) or {}
  for i = #states, 1, -1 do
    if getmetatable(states[i]) == BS then return states[i] end
  end
  return nil
end

-- The swirl World:pushBattleTransition puts up before the battle screen.
function A.battleStarting(g)
  return A.screenName(A.top(g)) == "src.ui.gen2.BattleTransition"
end

function A.partyMenu(g)
  local top = A.top(g)
  if isClass(top, "src.ui.gen2.PartyMenu") then return top end
  return nil
end

-- waiting_for: action (the FIGHT/PKMN/PACK/RUN menu takes a choice),
-- move (the move list), button (a line or the stats box waits for A),
-- yes_no (prompt names which), forget_slot, party, pack, dialogue,
-- evolution, animation (nothing to press yet), ending.
function A.battleWaiting(g, st)
  st = st or A.battleState(g)
  if not st then return "none" end
  local top = A.top(g)
  local ph = st.phase
  if ph == "done" or ph == "fadeout" then return "ending" end
  if top ~= st then
    if isTextBox(top) then return "dialogue" end
    if isClass(top, "src.ui.gen2.PartyMenu") then
      -- an item's result line (HP bar, "recovered 20 HP") waits for A
      if top.itemResult then return "button", "item_result" end
      -- the menu keeps the prompt's string key ("WhichPKMNString" for the
      -- forced list, BattleState.lua:3362), not the "which" option it was given
      -- Both the forced list (your Pokemon fainted) and the shift list
      -- (BattleState:openShiftParty, after YES to "Will you change
      -- POKEMON?") use it; the forced one is the one whose active Pokemon is
      -- down.
      local which = top.prompt == "WhichPKMNString" or top.prompt == "which"
      local me = st.battle and st.battle.player
      if which and me and (me.hp or 0) > 0 then return "party", "shift" end
      return "party", which and "forced" or "choose"
    end
    if isClass(top, "src.ui.gen2.PackMenu") then return "pack" end
    if isClass(top, "src.ui.gen2.EvolutionAnim") then
      local p = top.phase
      if p == "stopped" or p == "congrats" or p == "learn" then return "button", "evolution" end
      return "evolution"
    end
    if top and type(top.labels) == "table" then return "yes_no", "choice_box" end
    return "screen", A.screenName(top)
  end
  if ph == "evolving" then return "evolution" end
  local BAV = try("src.ui.gen2.BattleAnimView")
  local slide = BAV and BAV.SLIDE_FRAMES or 72
  if st.captureFade or (st.slideFrame or slide) < slide or st.winSliding
      or st.trainerSlide or st.backpicSlide or st.faintSlide then
    return "animation"
  end
  if st.message ~= st.typedText then return "animation", "typing" end
  if st.typer and st.typer.done and not call(st.typer.done, st.typer) then
    return "animation", "typing"
  end
  if st.anim and not (call(st.anim.done, st.anim) and st.anim.keepSprites) then
    return "animation"
  end
  if st.hpAnim then return "animation", "hp" end
  local timer = st.messageTimer or 0
  if ph == "resolving" or ph == "intro" then
    if st.waitSfx or (st.messageDelay or 0) > 0 then return "animation" end
    if timer > 0 then return "button" end
    return "animation"
  end
  if ph == "stats-box" then return "button", "stats" end
  if ph == "menu" then return "action" end
  if ph == "moves" then return "move" end
  local yn = YES_NO[ph]
  if yn then
    if timer > 0 then return "button" end
    return "yes_no", yn.what
  end
  if ph == "choose-forget" then
    if timer > 0 then return "button" end
    return "forget_slot"
  end
  if timer > 0 then return "button" end
  return "animation", ph
end

function A.battleChooseMenu(st, choice)
  return st:chooseMenu(choice)
end

function A.battleMoves(st)
  local b = st.battle
  return (b and b.player and b.player.moves) or {}
end

function A.battleChooseMove(st, index)
  if st.phase == "menu" then st:chooseMenu("fight") end
  if st.phase ~= "moves" then return nil, "the move list did not open (phase " .. tostring(st.phase) .. ")" end
  return st:chooseMove(index)
end

function A.battleUseItem(st, itemId)
  st:useItem(itemId)
  return true
end

-- Point a yes/no prompt's cursor; the caller presses A.
function A.battleSetYesNo(st, yes)
  local yn = YES_NO[st.phase]
  if not yn then return false end
  st[yn.field] = yes and 1 or 2
  return true
end

function A.battleSetForget(st, slot)
  if st.phase ~= "choose-forget" then return false end
  st.forgetIndex = slot
  return true
end

-- The pending "learn a new move" (BattleState.pendingLearn).
function A.battleLearning(st)
  local l = st and st.pendingLearn
  if not l then return nil end
  return { move = l.moveName or (l.move and (l.move.id or l.move)) or "?", party_slot = l.index }
end

-- Pick a party slot on the party list (battle switch, forced switch, item
-- target, shift offer): PartyMenu.onChoose is what A on the row (or SWITCH
-- in the battle submenu) calls.
function A.partyMenuChoose(menu, slot)
  if not (menu and menu.onChoose) then return false, "this party list takes no choice" end
  local mon = menu.party and menu.party[slot]
  if not mon then return false, "no Pokemon in slot " .. tostring(slot) end
  menu.index = slot
  menu.onChoose(slot, mon)
  return true
end

function A.partyMenuBusy(menu)
  return menu ~= nil and (menu.itemResult ~= nil or menu.submenu ~= nil)
end

function A.partyMenuCancel(menu)
  if menu and menu.onCancel then menu.onCancel() return true end
  return false
end

-- Data-side names, for matching "Ember" / "EMBER" / "ember".
function A.moveName(g, id)
  local def = g and g.data and g.data.moves and g.data.moves[id]
  return (def and def.name) or id
end

function A.itemName(g, id)
  local def = g and g.data and g.data.items and g.data.items[id]
  return (def and def.name) or id
end

function A.itemPocket(g, id)
  local def = g and g.data and g.data.items and g.data.items[id]
  return def and def.pocket or nil
end

function A.inventoryCount(g, id)
  local inv = g and g.save and g.save.inventory
  return (type(inv) == "table" and tonumber(inv[id])) or 0
end

-- A compact party line for every reply: "CYNDAQUIL L6 21/21".
function A.partyBrief(g)
  local out = {}
  local capped = A.atCap(g)
  for i, mon in ipairs((g and g.save and g.save.party) or {}) do
    local name = mon.nickname or mon.name or mon.species
    out[i] = ("%s L%s %s/%s%s%s"):format(tostring(name), tostring(mon.level), tostring(mon.hp),
      tostring(mon.maxHp or (mon.stats and mon.stats.hp)), mon.status and (" " .. mon.status) or "",
      capped[i] and " (cap)" or "")
  end
  return out
end

-- Field use of a party item (potions and the like): Game2:usePartyItem, the
-- PACK's USE path, which opens the party list for a target.
function A.fieldUseItem(g, itemId)
  if not (g and g.usePartyItem) then return false, "this game has no usePartyItem" end
  local ok, err = pcall(g.usePartyItem, g, itemId)
  if not ok then return false, tostring(err) end
  return true
end

-- ================================================================ trainers
-- World:checkTrainerBattle: an unbeaten trainer object (npc.def.trainer)
-- facing the player along a row or column within npc.def.sight cells sees
-- him (src/world/gen2/Trainers.lua Trainers.sees). The cells listed are the
-- ones it can see from its current facing; walls do not stop it (the cart's
-- FacingPlayerDistance does not check them either).

function A.trainers(g)
  local w = g and g.world
  local out, infos = {}, {}
  if not (w and w.npcs) then return out, infos end
  for _, npc in ipairs(w.npcs) do
    local rec = npc.def and npc.def.trainer
    if rec and not npc.hidden then
      local beaten = w.trainerBeaten and call(w.trainerBeaten, w, rec) and true or false
      local info = A.trainerInfo(g, rec.class, rec.member)
      local levels = info and info.levels or {}
      local sight = npc.def.sight or 0
      local cells = {}
      local d = DELTA[npc.facing or "down"]
      if d and not beaten then
        for k = 1, sight do cells[#cells + 1] = { npc.cellX + d[1] * k, npc.cellY + d[2] * k } end
      end
      out[#out + 1] = {
        name = info and info.name or json.null,
        x = npc.cellX, y = npc.cellY, facing = npc.facing or json.null, sight = sight,
        beaten = beaten, party_levels = levels,
        movement = npc.def.movement or json.null,
        sight_cells = cells,
      }
      infos[#out] = info or false
    end
  end
  return out, infos
end

-- A trainer's display name and party levels (Trainers.lookup on the
-- class constant and member number of an object's `trainer` struct).
function A.trainerInfo(g, class, member)
  local Trainers = try("src.world.gen2.Trainers")
  local tdata = g and g.data and (g.data.trainers or g.data.gen2Trainers)
  local info = Trainers and tdata and call(Trainers.lookup, tdata, class, member)
  if not info then return nil end
  local levels = {}
  for _, row in ipairs(info.roster or {}) do levels[#levels + 1] = row.level end
  return { name = (info.className or "") .. " " .. (info.name or ""), levels = levels,
    roster = info.roster, classId = info.classId }
end

-- Is a map object present? Events:objectVisible: an object whose event flag
-- is set is hidden (0xFFFF = always there).
function A.objectVisible(g, flag)
  local w = g and g.world
  if not (w and w.events and w.events.objectVisible) then return true end
  local ok, v = pcall(w.events.objectVisible, w.events, flag)
  return not ok or v
end

-- Cells on the current map with a coord_event (a scene that fires when you
-- step there), as a set keyed y*4096+x.
function A.coordCells(g)
  local map = A.map(g)
  local out = {}
  for _, ev in ipairs((map and map.def and map.def.coordEvents) or {}) do
    if ev.x and ev.y then out[ev.y * 4096 + ev.x] = true end
  end
  return out
end

-- An event flag by its numeric id (a trainer struct's beaten flag).
function A.eventById(g, id)
  local w = g and g.world
  if not (w and w.events and id) then return false end
  return call(w.events.get, w.events, id) and true or false
end

-- The facing an object's movement type gives it (src/world/gen2/Npc.lua
-- MOVE): the four STANDING_* face one way; anything that turns or walks
-- can face any way.
function A.moveFacing(movement)
  local NPC = try("src.world.gen2.Npc")
  local MOVE = NPC and NPC.MOVE or {}
  if movement == MOVE.STANDING_DOWN then return "down" end
  if movement == MOVE.STANDING_UP then return "up" end
  if movement == MOVE.STANDING_LEFT then return "left" end
  if movement == MOVE.STANDING_RIGHT then return "right" end
  return "any"
end

-- Cells an unbeaten trainer currently sees, as a set keyed y*4096+x. A
-- trainer that turns or walks (A.moveFacing "any": SPINRANDOM_*, WANDER,
-- WALK_*) can face any way by the time you pass, so all four of its lines
-- count, as route.lua's trainersOnWalk already assumed for plans (the walk
-- used to steer round its facing of the moment only, e.g. the spinning
-- sailor on Olivine Lighthouse 5F, SPINRANDOM_FAST at (8,11)).
function A.sightSet(g)
  local set = {}
  for _, t in ipairs(A.trainers(g)) do
    for _, c in ipairs(t.sight_cells) do set[c[2] * 4096 + c[1]] = true end
    if #t.sight_cells > 0 and A.moveFacing(t.movement) == "any" then
      for _, d in pairs(DELTA) do
        for k = 1, t.sight do set[(t.y + d[2] * k) * 4096 + (t.x + d[1] * k)] = true end
      end
    end
  end
  return set
end

-- ================================================================ map objects

-- The live NPC whose object row (map def) uses `sprite`, or nil.
function A.findNpc(g, pred)
  local w = g and g.world
  for _, npc in ipairs((w and w.npcs) or {}) do
    if npc.def and not npc.hidden and pred(npc.def) then return npc end
  end
  return nil
end

-- The live NPC whose object row puts it at (x, y) (NPC.new's homeX/homeY,
-- the cell trainers_left and the map's objects list), wherever it stands
-- now: a person who walks about has left that cell.
function A.npcByHome(g, x, y)
  local w = g and g.world
  for _, npc in ipairs((w and w.npcs) or {}) do
    if not npc.hidden and npc.homeX == x and npc.homeY == y then return npc end
  end
  return nil
end

function A.npcBySprite(g, sprite)
  return A.findNpc(g, function(def) return def.sprite == sprite end)
end

function A.isCounter(map, x, y)
  local P = permissions()
  return map:inBounds(x, y) and P.isCounter and P.isCounter(map:cellCollision(x, y)) or false
end

function A.carpetDir(map, x, y)
  local P = permissions()
  if not map:inBounds(x, y) then return nil end
  return P.carpetDirection(map:cellCollision(x, y))
end

function A.standable(g, x, y)
  local map = A.map(g)
  return map ~= nil and walkable(g, map, x, y) and not A.npcAt(g, x, y) and not A.isWarpTile(map, x, y)
end

-- ================================================================ screens
-- Readable contents of menus that draw their own text: marts
-- (src/ui/gen2/MartMenu.lua entries), the PACK and item PCs (rows), the clock
-- setter (src/ui/gen2/InitClock.lua pageText/display) and anything else with
-- a `rows` / `entries` list of { id, name, count?, price? }.

local function rowList(rows)
  if type(rows) ~= "table" then return nil end
  local out = {}
  for i, r in ipairs(rows) do
    if type(r) ~= "table" then return nil end
    out[i] = { id = r.id, name = r.name, count = r.count, price = r.price,
      sold_out = r.soldOut or nil }
  end
  return out
end

function A.describeScreen(g, top, out)
  local entries = rowList(top.entries) or rowList(top.rows)
  if entries then out.entries = entries end
  if isClass(top, "src.ui.gen2.MartMenu") then
    out.kind = "mart"
    out.money = A.money(g)
    out.mart_type = top.martType
    out.quantity = top.qty
    if top.qtyItem then out.buying = top.qtyItem.id end
    if top.message then out.text = top.message.pages and top.message.pages[top.message.page] end
    if top.confirm then
      out.text = top.confirm.pages and top.confirm.pages[top.confirm.page]
      out.confirm = { choice = top.confirm.choice }
    end
  elseif isClass(top, "src.ui.gen2.UnownPuzzle") then
    for k, v in pairs(A.puzzleInfo(top)) do out[k] = v end
  elseif isClass(top, "src.ui.gen2.ElevatorMenu") then
    out.kind = "elevator"
    out.floors = A.elevatorFloors(top)
  elseif isClass(top, "src.ui.gen2.PackMenu") then
    out.kind = "pack"
    local p = top.pocket and call(top.pocket, top)
    out.pocket = p and p.id or json.null
  end
  if type(top.pageText) == "function" then
    out.text = call(top.pageText, top)
  end
  if type(top.display) == "function" then
    local v = call(top.display, top)
    if v ~= nil then out.value = v end
  end
  if type(out.text) == "table" then out.text = table.concat(stringList(out.text) or {}, "\n") end
end

-- Dev aid: the plain (number/string/boolean) fields of a stack state and one
-- level of its table fields, for working out what a new screen waits for.
function A.debugScreen(g, depth)
  local states = (g and g.stack and g.stack.states) or {}
  local st = states[#states - (depth or 0)]
  if not st then return json.null end
  local function plain(t)
    local out = json.object({})
    for k, v in pairs(t) do
      local tv = type(v)
      if tv == "number" or tv == "string" or tv == "boolean" then out[tostring(k)] = v end
    end
    return out
  end
  local out = { name = A.screenName(st), fields = plain(st), tables = json.object({}) }
  for k, v in pairs(st) do
    if type(v) == "table" and k ~= "game" and getmetatable(v) == nil then out.tables[tostring(k)] = plain(v) end
  end
  return out
end

-- Dev/test only: set a party Pokemon's HP, status and PP, or make an Egg
-- hatch on the next step (save.party rows).
function A.debugParty(g, slot, hp, status, pp, hatch)
  local mon = g and g.save and g.save.party and g.save.party[slot]
  if not mon then return false, "no Pokemon in slot " .. tostring(slot) end
  if hatch then
    -- the Egg hatches on the next step: one cycle left, and the step counter
    -- one short of the tick (Breeding.step)
    local Breeding = require("src.core.gen2.Breeding")
    if not Breeding.isEgg(mon) then return false, "slot " .. tostring(slot) .. " is not an Egg" end
    mon.eggSteps = 1
    g.save.stepCount = (Breeding.EGG_STEP_PHASE - 1) % Breeding.STEP_CYCLE
  end
  if pp then
    for i, mv in ipairs(mon.moves or {}) do
      local v
      if type(pp) == "table" then v = pp[i] else v = pp end
      if v then mv.pp = math.max(0, math.min(v, mv.maxPp or v)) end
    end
  end
  if hp then mon.hp = math.max(0, math.min(hp, mon.maxHp or hp)) end
  if status ~= nil then mon.status = status ~= "none" and status or nil end
  return true
end

-- ================================================================ phone
-- A phone call is a script (World:receivePhoneCall -> PhoneRing rows) run
-- with vm.curPhoneCaller set; the caller box (src/ui/gen2/CallerBox.lua)
-- sits under its text pages and reads no input.
-- vm.curPhoneCaller is never cleared after a call, so it alone would mark
-- every later script (a trainer's intro) as a call: a call is on only while
-- the caller box is up or its "RING!" page shows.
function A.phoneCall(g)
  local w = g and g.world
  local vm = w and w.vm
  if not (vm and vm.running and call(vm.running, vm)) then return nil end
  local ringing = false
  for _, st in ipairs((g.stack and g.stack.states) or {}) do
    if A.screenName(st) == "src.ui.gen2.CallerBox" then ringing = true end
  end
  if not ringing then
    local d = A.dialogue(g)
    local page = d and (d.page or table.concat(d.lines or {}, " ")) or ""
    if page:find("^RING!") then ringing = true end
  end
  if not ringing then return nil end
  local Phone = try("src.core.gen2.Phone")
  local name = Phone and Phone.contactName and call(Phone.contactName, vm.curPhoneCaller, g.data and g.data.trainers)
  return { caller = name or tostring(vm.curPhoneCaller), contact = vm.curPhoneCaller }
end

function A.isCallerBox(state)
  return A.screenName(state) == "src.ui.gen2.CallerBox"
end

-- ================================================================ elevators
-- src/ui/gen2/ElevatorMenu.lua: floors = { { floorId, destMap, destWarp } },
-- index (cursor), origin (the floor you got in on); A on a row finishes it.
function A.elevatorMenu(g)
  local top = A.top(g)
  if isClass(top, "src.ui.gen2.ElevatorMenu") then return top end
  return nil
end

function A.elevatorFloors(menu)
  local EM = try("src.ui.gen2.ElevatorMenu")
  local out = {}
  for i, row in ipairs(menu.floors or {}) do
    local name = EM and call(EM.floorName, menu.floorNames, row.floorId) or tostring(row.floorId)
    out[i] = { index = i, floor = name, map = row.destMap, here = i == menu.origin }
  end
  return out
end

function A.battleCancelMove(st)
  if st and st.phase == "moves" and st.cancelMove then st:cancelMove() return true end
  return false
end

-- ================================================================ Unown puzzle
-- src/ui/gen2/UnownPuzzle.lua: a 6x6 board (cells 0..35, `pieces[cell+1]`,
-- 0 = empty) whose ring holds the 16 dealt panels; solved when the interior
-- 4x4 matches UnownPuzzle.SOLVED. The cursor walks UnownPuzzle.moveCursor's
-- non-rectangular moves; A picks up / puts down; START quits.

function A.puzzle(g)
  local top = A.top(g)
  if isClass(top, "src.ui.gen2.UnownPuzzle") then return top end
  return nil
end

function A.puzzleInfo(p)
  local grid = {}
  for r = 0, 5 do
    local row = {}
    for c = 0, 5 do row[c + 1] = p.pieces[r * 6 + c + 1] or 0 end
    grid[r + 1] = row
  end
  return { kind = "unown_puzzle", grid = grid, cursor = p.cursor,
    cursor_cell = { row = math.floor(p.cursor / 6), col = p.cursor % 6 },
    holding = p.holding == true, held = p.held or 0, solved = p.solved == true,
    waiting = p.waiting == true, puzzle_id = p.puzzle,
    note = "grid rows top to bottom, 0 = empty; solved when rows 2-5, columns 2-5 read 1..16 left to right" }
end

function A.puzzleMove(pos, dir)
  local UP = try("src.ui.gen2.UnownPuzzle")
  return UP and UP.moveCursor(pos, dir) or nil
end

-- cell (0..35) -> the piece that belongs there when solved (0 = none)
function A.puzzleSolved()
  local UP = try("src.ui.gen2.UnownPuzzle")
  return UP and UP.SOLVED or {}
end

-- ================================================================ encounters
-- Cells on the current map where a step rolls a wild encounter: an
-- encounter collision (grass, CheckGrassCollision) or, in a cave or dungeon,
-- any floor (CanEncounterWildMon skips the grass check there).
-- With opts.water, encounter water (COLL_WATER, surfing encounters) counts
-- too: Route 42's west and middle sections have only ponds.
function A.encounterCells(g, opts)
  local map = A.map(g)
  local out = {}
  if not map then return out end
  local P2 = permissions()
  local env = map.def and map.def.environment
  local anyFloor = env == "CAVE" or env == "DUNGEON"
  local water = opts and opts.water
  for y = 0, map.heightCells - 1 do
    for x = 0, map.widthCells - 1 do
      local coll = map:cellCollision(x, y)
      local enc = P2.isEncounterCollision and P2.isEncounterCollision(coll)
      local land = P2.isWalkable(coll)
      if not A.isWarpTile(map, x, y)
          and ((land and (anyFloor or enc)) or (water and enc and P2.isWater(coll))) then
        out[#out + 1] = { x = x, y = y }
      end
    end
  end
  return out
end

function A.mart(g)
  local top = A.top(g)
  if isClass(top, "src.ui.gen2.MartMenu") then return top end
  return nil
end

-- ================================================================ levels
-- The mod's level band for the badges held (exports.levelFor[k], ADR 0008),
-- or nil when the mod does not publish one.
function A.levelBand(g)
  local loader = g and g.mods
  local exports = loader and type(loader.exports) == "table" and loader.exports[MOD_ID] or nil
  local lf = type(exports) == "table" and exports.levelFor or nil
  if type(lf) ~= "table" then return nil end
  local k = A.badges(g).count
  -- Medium or Hard (ADR 0017): the band the mod's window puts wild rolls in
  local s = exports.scaling
  local w = type(s) == "table" and type(s.window) == "table" and s.window or nil
  if w and lf[k] and type(s.band) == "table" then
    local b = s.band
    return { center = b.center, min = b.min, max = b.max, gymAce = lf[k].gymAce, difficulty = s.difficulty }, k
  end
  return lf[k], k
end

-- Where the NEXT whiteout lands. With the mod (ADR 0009): its last SAFE
-- Pokemon Center 1F (mod.save "lastCenter", kept only when it is one of
-- exports.safeCenters), on that Center's first warp (the exit mat), else
-- home (the save's spawn row, SPAWN_HOME before any). Without the mod: the
-- engine's own World:healPoint. { map, x, y, source }.
function A.nextRespawn(g)
  local w = g and g.world
  if not w then return nil end
  local loader = g.mods
  local e = loader and type(loader.exports) == "table" and loader.exports[MOD_ID] or nil
  if type(e) == "table" and type(e.safeCenters) == "table" then
    local bucket = loader.modSave and loader.modSave[MOD_ID]
    local md = g.save and g.save.modData and g.save.modData[MOD_ID]
    local last = (type(bucket) == "table" and bucket.lastCenter) or (type(md) == "table" and md.lastCenter) or nil
    local safe = false
    for k, v in pairs(e.safeCenters) do
      if v == last or (k == last and v == true) then safe = true end
    end
    if last and safe and w.maps and w.maps[last] then
      local warp = w.maps[last].warps and w.maps[last].warps[1]
      return { map = last, x = warp and warp.x or 0, y = warp and warp.y or 0, source = "last safe Center" }
    end
    local spawnId = (g.save and g.save.spawn) or "SPAWN_HOME"
    local row = w.landmarks and w.landmarks.spawns and w.landmarks.spawns[spawnId]
    if row and row.map then return { map = row.map, x = row.x, y = row.y, source = "home" } end
    return { map = "home", source = "home" }
  end
  local ok, hp = pcall(w.healPoint, w)
  if ok and type(hp) == "table" then return { map = hp.map, x = hp.x, y = hp.y, source = "engine" } end
  return nil
end

-- The mod's level cap (exports.levelCap, exports.levelCapOn), read the way
-- the other exports are: a number, or a function of the game returning one.
-- Returns cap, on; cap is nil when the mod publishes none (older mod), and on
-- is then nil too. The cap applies when on is true (or unset with a cap).
local function exportsOf(g)
  local loader = g and g.mods
  local e = loader and type(loader.exports) == "table" and loader.exports[MOD_ID] or nil
  return type(e) == "table" and e or nil
end
A.exportsOf = exportsOf

function A.levelCap(g)
  local e = exportsOf(g)
  if not e then return nil end
  local cap = e.levelCap
  if type(cap) == "function" then
    local ok, v = pcall(cap, g)
    cap = ok and v or nil
  end
  cap = tonumber(cap)
  local on = e.levelCapOn
  if type(on) == "function" then
    local ok, v = pcall(on, g)
    on = ok and v or nil
  end
  -- levelCapOn is reported on its own: the mod publishes levelCap = nil
  -- while the cap is off, and `false` must not read as "no mod".
  if on == nil then
    if not cap then return nil, nil end
    on = true
  end
  return cap, on == true
end

-- Party slots at the cap (level >= cap), when the cap is on.
function A.atCap(g)
  local cap, on = A.levelCap(g)
  local out = {}
  if not (cap and on) then return out, cap, on end
  for i, mon in ipairs((g and g.save and g.save.party) or {}) do
    if not mon.isEgg and (mon.level or 0) >= cap then out[i] = true end
  end
  return out, cap, on
end

-- The mod's "!" markers for the current map (exports.markers): a list of
-- { x, y, kind, label }, a table keyed by map id, or a function(mapId).
-- Returns a clean list ([] when the mod publishes none).
function A.markers(g)
  local e = exportsOf(g)
  local m = e and e.markers
  local map = A.mapId(g)
  if type(m) == "function" then
    local ok, v = pcall(m, map, g)
    m = ok and v or nil
  end
  if type(m) == "table" and m[1] == nil and map and type(m[map]) == "table" then m = m[map] end
  local out = {}
  for _, k in ipairs(type(m) == "table" and m or {}) do
    if type(k) == "table" and tonumber(k.x) and tonumber(k.y) and (k.map == nil or k.map == map) then
      out[#out + 1] = { x = tonumber(k.x), y = tonumber(k.y), kind = k.kind and tostring(k.kind) or json.null,
        label = k.label and tostring(k.label) or json.null }
    end
  end
  return out, m ~= nil
end

-- ================================================================ route inputs

-- What the running game gives the route planner: the native map tables, the
-- mod's layout and scope, and the save's own seed (mod.save -> modData).
function A.routeInputs(g)
  local data = g and g.data or {}
  local loader = g and g.mods
  local exports = loader and type(loader.exports) == "table" and loader.exports[MOD_ID] or nil
  local modData = g and g.save and g.save.modData and g.save.modData[MOD_ID]
  return {
    maps = data.gen2Maps, tilesets = data.gen2Tilesets,
    pokemon = data.pokemon, encounters = data.gen2Encounters,
    exports = type(exports) == "table" and exports or nil,
    savedSeed = type(modData) == "table" and tonumber(modData.inputSeed) or nil,
    savedScope = type(modData) == "table" and modData.scope or nil,
  }
end

-- The party's field-move knowledge (move id -> true).
function A.partyMoves(g)
  local out = {}
  for _, mon in ipairs((g and g.save and g.save.party) or {}) do
    if not mon.isEgg then
      for _, mv in ipairs(mon.moves or {}) do out[mv.id] = true end
    end
  end
  return out
end

function A.inventory(g)
  local inv = g and g.save and g.save.inventory
  local out = {}
  for id, n in pairs(type(inv) == "table" and inv or {}) do
    if (tonumber(n) or 0) > 0 then out[id] = true end
  end
  return out
end

-- Probe a flag by name without the unknown-name noise: true/false, or nil
-- when the game has no such flag.
function A.flag(g, name)
  local events, engine = flagTables(g)
  local v = flagValue(g, events, engine, name)
  if v == json.null then return nil end
  return v
end

return A
