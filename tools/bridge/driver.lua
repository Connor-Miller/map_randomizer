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
  local function wait(n)
    for _ = 1, (n or 1) do
      for b in pairs(held) do game.input.state[b] = true end
      frame = frame + 1
      game = coroutine.yield() or game
      poll()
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

  function C.walk_to(req)
    needReady()
    local gx = int(req.x, nil, -1, 4095, "x")
    local gy = int(req.y, nil, -1, 4095, "y")
    if gx == nil or gy == nil then reject("bad_request", "walk_to needs x and y") end
    local budget = int(req.max_frames, 3000, 1, MAX_STEP_FRAMES, "max_frames")
    for b in pairs(held) do if b == "up" or b == "down" or b == "left" or b == "right" then held[b] = nil end end
    A.releaseDirs(game)

    local start, map0 = frame, A.mapId(game)
    local map = A.map(game)
    local goalIsWarp = map and map:inBounds(gx, gy) and A.isWarpTile(map, gx, gy)
    local sx, sy = A.pos(game)
    local steps, refusals = 0, 0
    local lastX, lastY, stuck, blocker = nil, nil, 0, nil
    local function result(ok, reason, extra)
      local r = brief()
      r.ok, r.reason = ok, reason
      r.goal = { x = gx, y = gy }
      r.start = { x = sx, y = sy, map = map0 }
      r.steps, r.frames = steps, frame - start
      for k, v in pairs(extra or {}) do r[k] = v end
      return r
    end
    -- A warp's map load (World.mapSetup: fade out, load, fade in) runs for
    -- a few dozen frames after the step lands; report the map it ends on.
    -- Settled = loaded, not mid-step (stairs walk you one cell off), and
    -- either free or showing a screen (a script's text box is the caller's
    -- business, not something to wait out).
    local function settleWarp()
      local calm = 0
      for _ = 1, 400 do
        if not A.mapLoading(game) and not A.moving(game)
            and (A.top(game) ~= nil or not A.busy(game)) then
          calm = calm + 1
          if calm >= 12 then break end
        else
          calm = 0
        end
        wait(1)
      end
    end
    while true do
      if A.mapId(game) ~= map0 or A.mapLoading(game) then
        settleWarp()
        if A.mapId(game) ~= map0 then
          if goalIsWarp then return result(true, "warped") end
          return result(false, "map_changed")
        end
      end
      local px, py = A.pos(game)
      if px == gx and py == gy then
        if goalIsWarp then wait(2) settleWarp() end
        if A.mapId(game) ~= map0 then return result(true, "warped") end
        return result(true, "arrived")
      end
      if A.busy(game) then
        return result(false, "interrupted", { busy_reason = A.busyReason(game) or json.null })
      end
      if frame - start >= budget then return result(false, "timeout", { blocker = blocker or json.null }) end
      local path = A.planPath(game, gx, gy)
      if not path then
        local around = {}
        for _, dir in ipairs(A.DIRS) do
          local d = A.DELTA[dir]
          around[dir] = A.describeCell(game, px + d[1], py + d[2])
        end
        return result(false, "no_path", { goal_cell = A.describeCell(game, gx, gy),
                                          around = around })
      end
      if px == lastX and py == lastY then
        stuck = stuck + 1
        if stuck >= 3 then
          return result(false, "blocked", { blocker = blocker or json.null, refusals = refusals })
        end
      else
        stuck = 0
      end
      lastX, lastY = px, py
      local dir = path[1]
      local outcome = stepDir(dir)
      if outcome == "moved" then
        steps = steps + 1
      elseif outcome == "refused" then
        refusals = refusals + 1
        local d = A.DELTA[dir]
        blocker = A.describeCell(game, px + d[1], py + d[2])
        blocker.dir = dir
        -- The goal itself is occupied (an NPC, a counter, a sign): we are
        -- next to it and facing it, which is what talking to it needs.
        if px + d[1] == gx and py + d[2] == gy then
          return result(true, "facing_goal", { blocker = blocker })
        end
        -- a wandering NPC: give it a moment before re-planning
        if blocker.kind == "npc" then wait(30) end
      end
    end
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
    local r = brief()
    r.name, r.path = name, info
    return r
  end

  function C.checkpoints() return { names = A.checkpointList() } end

  -- Mash A through dialogue (bot.lua Bot:clearDialogue, minus its policy).
  -- Stops at a YES/NO or other choice, a battle, a non-dialogue screen
  -- (menus need a decision), or when the world is free again. Returns every
  -- page it saw.
  function C.advance_dialogue(req)
    local maxPresses = int(req.max_presses, 40, 1, 500, "max_presses")
    local budget = int(req.max_frames, 3000, 1, MAX_STEP_FRAMES, "max_frames")
    local start, presses, pages, lastPage = frame, 0, {}, nil
    local function result(reason)
      if not held.a then A.setHeld(game, "a", false) end
      local r = brief()
      r.reason, r.presses, r.pages, r.frames = reason, presses, pages, frame - start
      return r
    end
    while true do
      local d = A.dialogue(game)
      if d then
        local page = d.page or table.concat(d.lines, " ")
        if page ~= lastPage and page ~= "" then
          pages[#pages + 1] = page
          lastPage = page
        end
      end
      if A.battle(game) ~= json.null then return result("battle") end
      if not A.busy(game) then return result("done") end
      if d and d.choice ~= json.null and not d.choice.pending then return result("choice") end
      local top = A.top(game)
      if top ~= nil and not d then return result("screen") end
      if presses >= maxPresses then return result("max_presses") end
      if frame - start >= budget then return result("timeout") end
      if d and d.on_top and d.waiting_for_button then
        A.setHeld(game, "a", false)
        tap("a", 2, 2)
        presses = presses + 1
      elseif d and d.on_top and d.typing then
        A.setHeld(game, "a", true)  -- a held A types every frame, like the cart
        wait(1)
      else
        A.setHeld(game, "a", false)
        wait(2)  -- a script, cutscene or page clear is running; nothing to press yet
      end
    end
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
    local ok, res = xpcall(fn, function(e)
      if type(e) == "table" and e.bridge then return e end
      return { code = "internal", message = tostring(e), trace = debug.traceback("", 2) }
    end, req)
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
