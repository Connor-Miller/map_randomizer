-- map_randomizer bridge: a gen1recomp POKEPORT_DRIVER that serves the running
-- game over newline-delimited JSON on 127.0.0.1 (ADR 0003, docs/bridge.md).
--
-- main.lua loads this file, runs it as a coroutine and resumes it once per
-- Game:update(1/60), so every coroutine.yield() is one game frame. The socket
-- is polled with zero timeouts on every one of those frames: the game keeps
-- running between commands, and a command that needs frames (step, walk_to,
-- screenshot...) yields them itself.
--
-- Every engine-internal read lives in adapter.lua. This file is protocol,
-- timing and command flow only.
--
-- Env: BRIDGE_PORT (default 8765), BRIDGE_SHOT_DIR (default
-- <save dir>/map_randomizer_bridge/shots), BRIDGE_LOG=1 echoes commands.

-- This file's own directory, from its chunk name (main.lua loadfile()s the
-- absolute POKEPORT_DRIVER path), so json.lua and adapter.lua load from
-- beside it whatever the working directory is.
local here = (debug.getinfo(1, "S").source or ""):gsub("^@", ""):match("^(.*)[/\\][^/\\]+$") or "."
local json = dofile(here .. "/json.lua")
local A = assert(loadfile(here .. "/adapter.lua"))(json)

local HOST = "127.0.0.1"
local PORT = tonumber(os.getenv("BRIDGE_PORT") or "") or 8765
local LOG = os.getenv("BRIDGE_LOG") == "1"
local MAX_STEP_FRAMES = 60 * 60 * 10  -- ten minutes of game time per call

local function say(...)
  local parts = {}
  for i = 1, select("#", ...) do parts[#parts + 1] = tostring((select(i, ...))) end
  io.stdout:write("[bridge] " .. table.concat(parts, " ") .. "\n")
  io.stdout:flush()
end

-- A command failure that is the caller's fault, not the engine's.
local function reject(code, message)
  error({ bridge = true, code = code, message = message }, 0)
end

return function(game)
  pcall(function() io.stdout:setvbuf("line") end)

  local socket = A.socket()
  local server, bindErr = socket.bind(HOST, PORT)
  if not server then
    error(("bridge: cannot listen on %s:%d: %s"):format(HOST, PORT, tostring(bindErr)))
  end
  server:settimeout(0)
  say(("listening on %s:%d (version %s, map %s)"):format(
    HOST, PORT, tostring(A.version()), tostring(A.mapId(game))))

  local frame = 0
  local clients = {}
  local queue = {}
  local held = {}        -- buttons latched by `hold` with no frame count
  local quitting = false

  local shotDir = os.getenv("BRIDGE_SHOT_DIR")

  -- -------------------------------------------------------------- socket

  local function flush(c)
    while #c.out > 0 do
      local last, err, partial = c.sock:send(c.out)
      local sent = last or partial or 0
      if sent > 0 then c.out = c.out:sub(sent + 1) end
      if err == "closed" then c.dead = true return end
      if not last then return end  -- would block; try next frame
    end
  end

  local function poll()
    while true do
      local sock = server:accept()
      if not sock then break end
      sock:settimeout(0)
      pcall(sock.setoption, sock, "tcp-nodelay", true)
      clients[#clients + 1] = { sock = sock, inbuf = "", out = "" }
      if LOG then say("client connected") end
    end
    for _, c in ipairs(clients) do
      if not c.dead then
        local data, err, partial = c.sock:receive("*a")
        local chunk = data or partial
        if chunk and #chunk > 0 then c.inbuf = c.inbuf .. chunk end
        if err == "closed" then c.dead = true end
        while true do
          local nl = c.inbuf:find("\n", 1, true)
          if not nl then break end
          local line = c.inbuf:sub(1, nl - 1):gsub("\r$", "")
          c.inbuf = c.inbuf:sub(nl + 1)
          if line:match("%S") then queue[#queue + 1] = { client = c, line = line } end
        end
        flush(c)
      end
    end
    for i = #clients, 1, -1 do
      local c = clients[i]
      if c.dead and #c.out == 0 then
        pcall(c.sock.close, c.sock)
        table.remove(clients, i)
        if LOG then say("client gone") end
      end
    end
  end

  local function reply(c, msg)
    if c.dead then return end
    c.out = c.out .. json.encode(msg) .. "\n"
    flush(c)
  end

  -- One game frame. Latched holds are re-asserted so nothing upstream can
  -- quietly drop them, and the socket is serviced so replies drain and new
  -- connections are accepted even in the middle of a long command.
  -- Wall-clock budget for the command being run (seconds, from the
  -- request's `budget_s`; the MCP server sends one a little under its own
  -- timeout). Long commands check P.timeUp() and return gracefully; as a
  -- backstop, waiting past the hard deadline throws `time_budget`, so no
  -- loop can outlive the client.
  local deadline, hardDeadline = nil, nil
  local function wait(n)
    for _ = 1, (n or 1) do
      for b in pairs(held) do game.input.state[b] = true end
      frame = frame + 1
      game = coroutine.yield() or game
      poll()
      if hardDeadline and A.now() > hardDeadline then
        hardDeadline = nil
        A.releaseAll(game)
        reject("time_budget", "the command ran out of its wall-clock budget; the game is left where it stopped")
      end
    end
  end

  -- -------------------------------------------------------------- helpers

  local function needReady()
    if not A.ready(game) then
      reject("not_ready", "the overworld is not up (phase " .. tostring(game.phase) .. ")")
    end
  end

  local function button(name)
    name = type(name) == "string" and name:lower() or name
    if not A.BUTTONS[name] then
      reject("bad_request", "unknown button " .. tostring(name)
        .. " (use a, b, start, select, up, down, left, right)")
    end
    return name
  end

  local function int(v, default, lo, hi, what)
    if v == nil then return default end
    v = tonumber(v)
    if not v or v % 1 ~= 0 then reject("bad_request", what .. " must be an integer") end
    if v < lo or v > hi then
      reject("bad_request", ("%s must be between %d and %d"):format(what, lo, hi))
    end
    return v
  end

  local function checkpointName(v)
    if type(v) ~= "string" or not v:match("^[%w_%-]+$") or #v > 64 then
      reject("bad_request", "checkpoint name must be 1-64 of [A-Za-z0-9_-]")
    end
    return v
  end

  local function brief()
    local b = A.brief(game)
    b.frame = frame
    b.party = A.partyBrief(game)
    return b
  end

  -- Tap: edge + hold for `frames`, release, then let `after` frames run.
  local function tap(btn, frames, after)
    A.press(game, btn)
    wait(frames)
    if not held[btn] then A.setHeld(game, btn, false) end
    wait(after)
  end

  -- Turn in place (bot.lua Bot:face): a press toward a new facing turns and
  -- does not step; turnArmed only re-arms on a frame with no direction held.
  local function face(dir)
    if A.facing(game) == dir then return end
    A.releaseDirs(game)
    A.press(game, dir)
    wait(2)
    A.releaseDirs(game)
    wait(A.TURN_FRAMES + 4)
  end

  -- One press of dir (bot.lua Bot:stepDir): hold just long enough for one
  -- movePlayer, release, let the step (or ice slide) finish.
  local function stepDir(dir)
    local map0 = A.mapId(game)
    face(dir)
    if A.busy(game) or A.mapId(game) ~= map0 then return "interrupted" end
    local x0, y0 = A.pos(game)
    A.press(game, dir)
    wait(2)
    A.releaseDirs(game)
    for _ = 1, 700 do
      if A.busy(game) or A.mapId(game) ~= map0 or not A.moving(game) then break end
      wait(1)
    end
    wait(1)
    local x1, y1 = A.pos(game)
    if A.mapId(game) ~= map0 or x1 ~= x0 or y1 ~= y0 then return "moved" end
    return "refused"
  end

  -- -------------------------------------------------------------- commands

  local C = {}

  function C.ping() return { pong = true, frame = frame } end

  function C.help()
    local names = {}
    for k in pairs(C) do names[#names + 1] = k end
    table.sort(names)
    return { commands = names }
  end

  function C.state(req)
    local s = A.state(game, { flags = req.flags, seed_detail = req.seed_detail == true })
    s.frame = frame
    s.party_brief = A.partyBrief(game)
    s.nearby_trainers = A.trainers(game)
    local band, badgeCount = A.levelBand(game)
    s.level_band = band or json.null
    s.level_band_badges = badgeCount or json.null
    -- the mod's level cap (exports.levelCap / levelCapOn; null on a mod
    -- without one) and its "!" markers on this map (exports.markers)
    local cap, capOn = A.levelCap(game)
    s.level_cap = cap or json.null
    s.level_cap_on = capOn == nil and json.null or capOn
    s.markers = A.markers(game)
    -- where the next whiteout lands (the mod's last safe Center, else home)
    s.respawn = A.nextRespawn(game) or json.null
    -- top level too: a warning an agent must not miss
    s.layout_warning = s.seed and s.seed ~= json.null and s.seed.layout_warning or json.null
    s.hm_free = s.seed and s.seed ~= json.null and s.seed.hm_free or false
    -- the mod's dead-end hint (exports.deadEnd: stuck, respawn, reason,
    -- warning = a gym whose win starts the takeover) and its door log count
    local ex = A.exportsOf(game)
    local de = ex and ex.deadEnd
    s.dead_end = type(de) == "table" and {
      stuck = de.stuck == true, respawn = de.respawn or json.null, respawn_label = de.respawnLabel or json.null,
      reason = de.reason or json.null, warning = de.warning or json.null, map = de.map or json.null,
    } or json.null
    local dl = ex and ex.doorLog
    s.door_log = type(dl) == "table" and { found = dl.found or 0, total = dl.total or 0 } or json.null
    s.return_item = ex and ex.returnItem or json.null
    s.held = {}
    for b in pairs(held) do s.held[#s.held + 1] = b end
    table.sort(s.held)
    return s
  end

  -- Completion: every gym leader, the Elite Four, Champion Lance and Red,
  -- in any order (mod/logic/completion.lua; ADR 0006).
  local Completion
  function C.progress()
    needReady()
    if not Completion then
      local ok, mod = pcall(dofile, here .. "/../../mod/logic/completion.lua")
      if not ok or type(mod) ~= "table" or type(mod.evaluate) ~= "function" then
        reject("internal", "cannot load mod/logic/completion.lua: " .. tostring(mod))
      end
      Completion = mod
    end
    return A.progress(game, Completion)
  end

  function C.flags(req)
    local names = req.names or req.flags
    if type(names) ~= "string" and type(names) ~= "table" then
      reject("bad_request", "flags needs names: a flag name or a list of them")
    end
    return A.flags(game, names)
  end

  function C.press(req)
    local list = req.buttons or { req.button }
    if type(list) == "string" then list = { list } end
    if type(list) ~= "table" or #list == 0 then
      reject("bad_request", "press needs button or buttons")
    end
    if #list > 64 then reject("bad_request", "at most 64 buttons per press") end
    local frames = int(req.frames, 2, 1, 600, "frames")
    local after = int(req.wait, 4, 0, 600, "wait")
    local names = {}
    for i, b in ipairs(list) do names[i] = button(b) end
    for _, b in ipairs(names) do tap(b, frames, after) end
    return brief()
  end

  function C.hold(req)
    local b = button(req.button)
    if req.frames ~= nil then
      local frames = int(req.frames, 1, 1, MAX_STEP_FRAMES, "frames")
      A.press(game, b)
      for _ = 1, frames do A.setHeld(game, b, true) wait(1) end
      if not held[b] then A.setHeld(game, b, false) end
    else
      held[b] = true
      A.press(game, b)
      wait(1)
    end
    return brief()
  end

  function C.release(req)
    if req.button == nil or req.button == "all" then
      held = {}
      A.releaseAll(game)
    else
      local b = button(req.button)
      held[b] = nil
      A.setHeld(game, b, false)
    end
    wait(1)
    return brief()
  end

  function C.step(req)
    wait(int(req.frames, 1, 0, MAX_STEP_FRAMES, "frames"))
    return brief()
  end

  -- Dev-only: jump to (map, x, y) without the warp.destination hook. For
  -- tests that need to stand next to a door; never part of a proof run.
  function C.debug_teleport(req)
    needReady()
    if type(req.map) ~= "string" then reject("bad_request", "debug_teleport needs map") end
    local x = int(req.x, nil, 0, 4095, "x")
    local y = int(req.y, nil, 0, 4095, "y")
    if x == nil or y == nil then reject("bad_request", "debug_teleport needs x and y") end
    local ok, why = A.teleport(game, req.map, x, y, req.facing)
    if not ok then reject("teleport_failed", why or "warpToMapId refused") end
    local budget = 600
    while budget > 0 and (A.mapLoading(game) or A.mapId(game) ~= req.map) do wait(1) budget = budget - 1 end
    wait(8)
    return brief()
  end

  function C.screenshot(req)
    local path = req.path
    if path ~= nil and type(path) ~= "string" then reject("bad_request", "path must be a string") end
    if not path then
      local dir = shotDir or A.ensureDir("map_randomizer_bridge/shots")
      os.execute('mkdir -p "' .. dir .. '" 2>/dev/null')
      path = ("%s/shot-%08d.png"):format(dir, frame)
    else
      local dir = path:match("^(.*)[/\\][^/\\]+$")
      if dir and dir ~= "" then os.execute('mkdir -p "' .. dir .. '" 2>/dev/null') end
    end
    A.requestCapture(game, path)
    for _ = 1, 600 do
      if not A.capturePending(game) then break end
      wait(1)
    end
    for _ = 1, 600 do
      local f = io.open(path, "rb")
      if f then
        local size = f:seek("end")
        f:close()
        if size and size > 0 then
          local r = brief()
          r.path, r.bytes = path, size
          return r
        end
      end
      wait(1)
    end
    reject("capture_failed", "the screenshot never reached disk at " .. path)
  end

  function C.checkpoint_save(req)
    needReady()
    local name = checkpointName(req.name)
    -- The save format holds the world, not a running script, text box or
    -- battle: a checkpoint taken mid-conversation reloads with the
    -- conversation gone (the same as SAVE/CONTINUE on the cart).
    if A.busy(game) and req.force ~= true then
      reject("busy", "the game is busy (" .. tostring(A.busyReason(game))
        .. "); finish the dialogue/battle first, or pass force=true")
    end
    local ok, info = A.checkpointSave(game, name)
    if not ok then reject("checkpoint_failed", info) end
    local r = brief()
    r.name, r.path = name, info
    return r
  end

  function C.checkpoint_load(req)
    local name = checkpointName(req.name)
    A.releaseAll(game)
    held = {}
    local ok, info = A.checkpointLoad(game, name)
    if not ok then reject("checkpoint_failed", info) end
    -- continueGame rebuilds the world; let the map setup settle
    for _ = 1, 600 do
      wait(1)
      if A.ready(game) and not A.busy(game) then break end
    end
    local restored = A.restoreBoulders(game)
    local r = brief()
    r.name, r.path = name, info
    if restored > 0 then r.boulders_restored = restored end
    return r
  end

  function C.checkpoints() return { names = A.checkpointList() } end

  -- Dev/test only: set a party Pokemon's HP and status, to set up a test
  -- (a poisoned walk, a low-HP battle). Never part of a proof run.
  function C.debug_party(req)
    local slot = int(req.slot, 1, 1, 6, "slot")
    if req.status ~= nil and type(req.status) ~= "string" then reject("bad_request", "status is a string (poison, sleep, ..., none)") end
    if req.pp ~= nil and type(req.pp) ~= "number" and type(req.pp) ~= "table" then
      reject("bad_request", "pp is a number (every move) or a list per move slot")
    end
    local ok, why = A.debugParty(game, slot, req.hp and int(req.hp, nil, 0, 999, "hp"), req.status, req.pp, req.hatch == true)
    if not ok then reject("bad_request", why) end
    return brief()
  end

  -- Dev aid: dump a stack state's plain fields (depth 0 = top).
  function C.debug_screen(req)
    return A.debugScreen(game, int(req.depth, 0, 0, 20, "depth"))
  end

  -- Dev/test only: put items in the bag and badges on the trainer card, to
  -- set up a fixture (an HM without a learner for hm_free). Never part of
  -- a proof run.
  function C.debug_give(req)
    local save = game.save
    if not save then reject("not_ready", "no save") end
    local given = {}
    for item, n in pairs(type(req.items) == "table" and req.items or {}) do
      local count = tonumber(n)
      if not count or count < 0 or count > 999 then reject("bad_request", "item counts are 0-999") end
      if not (game.data and game.data.items and game.data.items[item]) then reject("bad_request", "no item " .. tostring(item)) end
      save.inventory = save.inventory or {}
      save.inventory[item] = count > 0 and count or nil
      given[#given + 1] = item .. "=" .. count
    end
    for _, badge in ipairs(type(req.badges) == "table" and req.badges or {}) do
      save.player = save.player or {}
      save.player.badges = save.player.badges or {}
      save.player.badges[tostring(badge):upper()] = true
      given[#given + 1] = tostring(badge):upper() .. " badge"
    end
    local r = brief()
    r.given = given
    return r
  end

  -- Dev/test only: set keys on the mod's exports table (levelCap,
  -- levelCapOn, markers, ...) to try the bridge's handling of a mod export
  -- before the mod publishes it. The mod may overwrite them at any time.
  function C.debug_exports(req)
    local e = A.exportsOf(game)
    if not e then reject("no_exports", "the mod has published no exports table") end
    if type(req.set) ~= "table" then reject("bad_request", "set is an object of export keys") end
    local keys = {}
    for k, v in pairs(req.set) do
      if v == json.null then v = nil end
      e[k] = v
      keys[#keys + 1] = k
    end
    table.sort(keys)
    return { set = keys }
  end

  -- Dev/test only: the battle RNG, checked headless. BattleState passes no
  -- `random` in normal play, so Battle rolls love.math.random(n) - 1 (the
  -- cart's BattleRandom range 0..n-1). Returns the move's cached effect
  -- chance byte and the level-0 critical threshold from the game data, and
  -- the rates n love.math draws give against them (the RNG state is put
  -- back afterwards, so play is not disturbed).
  function C.debug_rng(req)
    local n = int(req.n, 100000, 100, 5000000, "n")
    local moveId = type(req.move) == "string" and req.move:upper() or "STOMP"
    local data = game.data or {}
    local def = data.moves and data.moves[moveId]
    local chart = data.type_chart and data.type_chart.battleRules
    local critChance = chart and chart.criticalChances and chart.criticalChances[0]
    local effect = def and def.effectChanceRaw
    local getS, setS = love.math.getRandomState, love.math.setRandomState
    local saved = getS and getS()
    local hitsEffect, hitsCrit, sum = 0, 0, 0
    for _ = 1, n do
      local r = love.math.random(256) - 1
      sum = sum + r
      if effect and r < effect then hitsEffect = hitsEffect + 1 end
      if critChance and r < critChance then hitsCrit = hitsCrit + 1 end
    end
    if saved and setS then setS(saved) end
    return {
      move = moveId, effect = def and def.effect or json.null, effect_chance_raw = effect or json.null,
      effect_expected = effect and effect / 256 or json.null, effect_measured = effect and hitsEffect / n or json.null,
      crit_threshold = critChance or json.null, crit_expected = critChance and critChance / 256 or json.null,
      crit_measured = critChance and hitsCrit / n or json.null, mean_byte = sum / n, n = n,
      rng_state = saved or json.null,
    }
  end

  -- The mod's door log (exports.doorLog, the GOALS screen's DOORS page):
  -- every door this save has used, paired with where it leads in the layout.
  function C.door_log(req)
    local ex = A.exportsOf(game)
    local dl = ex and ex.doorLog
    if type(dl) ~= "table" then reject("unsupported", "the mod publishes no door log (exports.doorLog)") end
    local doors = {}
    local mapFilter = type(req.map) == "string" and req.map or nil
    for _, d in ipairs(dl.doors or {}) do
      if not mapFilter or d.fromMap == mapFilter or d.toMap == mapFilter then
        doors[#doors + 1] = { from = d.from, to = d.to, from_map = d.fromMap or json.null, to_map = d.toMap or json.null }
      end
    end
    return { found = dl.found or #doors, total = dl.total or json.null, doors = doors }
  end

  -- Dev aid: the current map as text rows, one char a cell: @ you, . floor,
  -- ~ water, | waterfall, # wall, W warp, B boulder, N person, ? anything else
  -- (a ledge, a counter), with the collision byte of each "?" in `other`.
  function C.debug_map()
    return A.debugMap(game)
  end

  function C.set_speed(req)
    local n = tonumber(req.speed)
    if not n or n < 1 then reject("bad_request", "speed must be a number >= 1") end
    return { speed = A.setSpeed(game, n) }
  end

  function C.quit()
    quitting = true
    return { quitting = true, frame = frame }
  end

  -- -------------------------------------------------------------- composites

  -- play.lua (walking, dialogue, battles, talking, services, routes) builds
  -- on these primitives; it reaches the game only through the adapter.
  local P = {
    A = A, json = json, here = here, MAX_STEP_FRAMES = MAX_STEP_FRAMES,
    game = function() return game end,
    frame = function() return frame end,
    wait = wait, tap = tap, reject = reject, int = int, brief = brief,
    needReady = needReady, face = face, stepDir = stepDir,
    releaseHeldDirs = function()
      for _, d in ipairs(A.DIRS) do held[d] = nil end
      A.releaseDirs(game)
    end,
    releaseA = function() if not held.a then A.setHeld(game, "a", false) end end,
    -- the soft deadline: long loops stop here with reason "time_budget"
    timeUp = function() return deadline ~= nil and A.now() > deadline end,
  }
  assert(loadfile(here .. "/play.lua"))(P, C)

  -- -------------------------------------------------------------- dispatch

  local function handle(item)
    local req, decodeErr = json.decode(item.line)
    if type(req) ~= "table" then
      reply(item.client, { ok = false, id = json.null,
        error = { code = "bad_json", message = tostring(decodeErr or "request must be an object") } })
      return
    end
    local id = req.id
    if id == nil then id = json.null end
    local name = req.cmd
    local fn = type(name) == "string" and rawget(C, name) or nil
    if not fn then
      reply(item.client, { ok = false, id = id, error = { code = "unknown_command",
        message = "unknown cmd " .. tostring(name) .. "; send {\"cmd\":\"help\"}" } })
      return
    end
    if LOG then say("cmd", name) end
    local budget = tonumber(req.budget_s) or 600
    deadline = A.now() + budget * 0.9
    hardDeadline = A.now() + budget
    local ok, res = xpcall(fn, function(e)
      if type(e) == "table" and e.bridge then return e end
      return { code = "internal", message = tostring(e), trace = debug.traceback("", 2) }
    end, req)
    deadline, hardDeadline = nil, nil
    if ok then
      reply(item.client, { ok = true, id = id, cmd = name, result = res })
    else
      if res.code == "internal" then say("error in", name, res.message) end
      reply(item.client, { ok = false, id = id, cmd = name,
        error = { code = res.code, message = res.message, trace = res.trace } })
    end
  end

  -- -------------------------------------------------------------- main loop

  while not quitting do
    poll()
    while #queue > 0 and not quitting do
      handle(table.remove(queue, 1))
    end
    if not quitting then wait(1) end
  end

  -- Drain replies (the quit ack included), then end the coroutine, which
  -- main.lua turns into love.event.quit().
  for _, c in ipairs(clients) do
    pcall(c.sock.settimeout, c.sock, 2)
    pcall(flush, c)
    pcall(c.sock.close, c.sock)
  end
  pcall(server.close, server)
  say("quit at frame", frame)
end
