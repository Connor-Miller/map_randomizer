-- Composite commands for an AI player: walking, dialogue, battles, talking,
-- Pokemon Center and mart services, and route travel.
--
-- Loaded by driver.lua as `dofile(play.lua)(P, C)`. P is the driver's
-- context (frame primitives and the adapter); C is the command table this
-- adds to. Everything here is timing and policy: engine reads and writes go
-- through P.A (adapter.lua). Functions shared between commands live on P so
-- they can call each other in any order.

local P, C = ...
local A, json = P.A, P.json
local wait, tap, reject, int = P.wait, P.tap, P.reject, P.int
local MAX = P.MAX_STEP_FRAMES

local function game() return P.game() end
local function frame() return P.frame() end

-- ------------------------------------------------------------------ settle

-- Wait until the world is calm: no map load, the player standing still, and
-- either free or showing a screen (a text box is the caller's business).
function P.settle(maxFrames, calmNeeded)
  local calm = 0
  for _ = 1, maxFrames or 400 do
    local g = game()
    if not A.mapLoading(g) and not A.moving(g) and (A.top(g) ~= nil or not A.busy(g)) then
      calm = calm + 1
      if calm >= (calmNeeded or 12) then return true end
    else
      calm = 0
    end
    wait(1)
  end
  return false
end

-- A wild encounter or a trainer battle on its way in: the transition swirl,
-- then the battle screen. Waits for the screen; false if none comes.
function P.awaitBattle(maxFrames)
  for _ = 1, maxFrames or 300 do
    if A.battleState(game()) then return true end
    if not A.battleStarting(game()) then return false end
    wait(1)
  end
  return A.battleState(game()) ~= nil
end

local function battleComing(g)
  return A.battleState(g) ~= nil or A.battleStarting(g)
end

-- A trainer whose sight line holds the player: the reason a walk stopped.
local function spottedBy(g)
  local x, y = A.pos(g)
  if not x then return nil end
  for _, t in ipairs(A.trainers(g)) do
    for _, c in ipairs(t.sight_cells) do
      if c[1] == x and c[2] == y then return t end
    end
  end
  return nil
end

-- ------------------------------------------------------------------ walking

-- Walk to (gx, gy) on the current map (in-map BFS, re-planned every step).
-- opts: max_frames, on_encounter ("stop" | "run"), avoid_trainers (default
-- true: prefer paths outside unbeaten trainers' sight lines).
function P.walkTo(gx, gy, opts)
  opts = opts or {}
  P.needReady()
  local budget = opts.max_frames or 3000
  P.releaseHeldDirs()
  local g = game()
  local start, map0 = frame(), A.mapId(g)
  local map = A.map(g)
  local goalIsWarp = map and map:inBounds(gx, gy) and A.isWarpTile(map, gx, gy)
  local sx, sy = A.pos(g)
  local steps, refusals = 0, 0
  local lastX, lastY, stuck, blocker = nil, nil, 0, nil
  local encounters = {}
  local function result(ok, reason, extra)
    local r = P.brief()
    r.ok, r.reason = ok, reason
    r.goal = { x = gx, y = gy }
    r.start = { x = sx, y = sy, map = map0 }
    r.steps, r.frames = steps, frame() - start
    if #encounters > 0 then r.encounters = encounters end
    for k, v in pairs(extra or {}) do r[k] = v end
    return r
  end
  -- Something took the controls. A battle is waited into, then either
  -- reported or (on_encounter = run, wild only) run from; true = keep walking.
  local function handleBusy()
    g = game()
    if battleComing(g) then
      P.awaitBattle()
      local st = A.battleState(game())
      if not st then return false, result(false, "interrupted", { busy_reason = A.busyReason(game()) or json.null }) end
      local wild = st.battle and st.battle.wild
      if opts.on_encounter == "run" and wild then
        local enemy = A.battle(game()).enemy
        local r = P.runAway({ attempts = opts.run_attempts or 5 })
        encounters[#encounters + 1] = { species = enemy and enemy.species, level = enemy and enemy.level,
          outcome = r.outcome }
        if r.outcome == "run" or r.outcome == "fled" then
          P.settle(300, 8)
          if A.busy(game()) then
            return false, result(false, "interrupted", { busy_reason = A.busyReason(game()) or json.null })
          end
          return true
        end
        return false, result(false, "battle", { battle = A.battle(game()), run = r })
      end
      return false, result(false, "battle", { battle = A.battle(game()) })
    end
    local t = spottedBy(g)
    return false, result(false, t and "trainer" or "interrupted",
      { busy_reason = A.busyReason(g) or json.null, trainer = t or nil })
  end
  local function settleWarp()
    P.settle(400, 12)
  end
  while true do
    g = game()
    if A.mapId(g) ~= map0 or A.mapLoading(g) then
      settleWarp()
      if A.mapId(game()) ~= map0 then
        if goalIsWarp then return result(true, "warped") end
        return result(false, "map_changed")
      end
    end
    g = game()
    local px, py = A.pos(g)
    if px == gx and py == gy and not A.busy(g) then
      if goalIsWarp then wait(2) settleWarp() end
      if A.mapId(game()) ~= map0 then return result(true, "warped") end
      -- a grass step rolls its encounter as it lands: look before reporting
      for _ = 1, 4 do
        if battleComing(game()) then break end
        wait(1)
      end
      if battleComing(game()) then
        local go, r = handleBusy()
        if not go then return r end
      else
        return result(true, "arrived")
      end
    end
    g = game()
    if A.busy(g) then
      local go, r = handleBusy()
      if not go then return r end
      stuck, lastX, lastY = 0, nil, nil
    elseif frame() - start >= budget then
      return result(false, "timeout", { blocker = blocker or json.null })
    else
      px, py = A.pos(g)
      local avoid = opts.avoid_trainers ~= false and A.sightSet(g) or nil
      local path = A.planPath(g, gx, gy, { avoid = avoid })
      if not path then
        local around = {}
        for _, dir in ipairs(A.DIRS) do
          local d = A.DELTA[dir]
          around[dir] = A.describeCell(g, px + d[1], py + d[2])
        end
        return result(false, "no_path", { goal_cell = A.describeCell(g, gx, gy), around = around })
      end
      if #path == 0 then
        -- standing on the goal while busy was handled above; loop again
        wait(1)
      else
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
        local outcome = P.stepDir(dir)
        if outcome == "moved" then
          steps = steps + 1
        elseif outcome == "refused" then
          refusals = refusals + 1
          local d = A.DELTA[dir]
          blocker = A.describeCell(game(), px + d[1], py + d[2])
          blocker.dir = dir
          if px + d[1] == gx and py + d[2] == gy then
            return result(true, "facing_goal", { blocker = blocker })
          end
          if blocker.kind == "npc" then wait(30) end
        end
      end
    end
  end
end

function C.walk_to(req)
  local gx = int(req.x, nil, -1, 4095, "x")
  local gy = int(req.y, nil, -1, 4095, "y")
  if gx == nil or gy == nil then reject("bad_request", "walk_to needs x and y") end
  local onEnc = req.on_encounter or "stop"
  if onEnc ~= "stop" and onEnc ~= "run" then reject("bad_request", "on_encounter must be stop or run") end
  return P.walkTo(gx, gy, {
    max_frames = int(req.max_frames, 3000, 1, MAX, "max_frames"),
    on_encounter = onEnc,
    avoid_trainers = req.avoid_trainers ~= false,
  })
end

-- Go through the warp at (x, y): walk onto it, and for a carpet (an exit mat
-- that fires only while you stand on it pressing toward the edge,
-- World:checkCarpetWhileStanding) hold that direction until the map changes.
-- Returns the walk result with reason warped / not_a_warp / ...
function P.takeWarp(x, y, opts)
  opts = opts or {}
  local g = game()
  local map = A.map(g)
  local map0 = A.mapId(g)
  local carpet = map and A.carpetDir(map, x, y)
  local r = P.walkTo(x, y, opts)
  if r.reason == "warped" or not carpet then return r end
  if r.reason ~= "arrived" then return r end
  -- on the mat: hold its direction
  P.releaseHeldDirs()
  for _ = 1, 3 do
    A.press(game(), carpet)
    for _ = 1, 30 do
      A.setHeld(game(), carpet, true)
      wait(1)
      if A.mapId(game()) ~= map0 or A.mapLoading(game()) then break end
    end
    A.releaseDirs(game())
    if A.mapId(game()) ~= map0 or A.mapLoading(game()) then break end
  end
  P.settle(400, 12)
  local out = P.brief()
  out.ok = A.mapId(game()) ~= map0
  out.reason = out.ok and "warped" or "mat_did_not_fire"
  out.goal = { x = x, y = y }
  out.mat = carpet
  return out
end

-- Leave the map across a connection: walk to the border cell (x, y), then
-- step `dir` off the edge.
function P.crossEdge(x, y, dir, opts)
  local map0 = A.mapId(game())
  local r = P.walkTo(x, y, opts)
  if r.reason ~= "arrived" then return r end
  for _ = 1, 3 do
    P.stepDir(dir)
    if A.mapId(game()) ~= map0 then break end
    if A.busy(game()) then break end
  end
  P.settle(300, 8)
  local out = P.brief()
  out.ok = A.mapId(game()) ~= map0
  out.reason = out.ok and "crossed" or "edge_refused"
  out.goal = { x = x, y = y, dir = dir }
  return out
end

function C.take_warp(req)
  local x = int(req.x, nil, 0, 4095, "x")
  local y = int(req.y, nil, 0, 4095, "y")
  if x == nil or y == nil then reject("bad_request", "take_warp needs x and y") end
  return P.takeWarp(x, y, { on_encounter = req.on_encounter or "stop" })
end

-- ------------------------------------------------------------------ dialogue

-- Read through text (bot.lua Bot:clearDialogue, minus its policy). Presses A
-- when a page waits, holds A while text types, and presses A when nothing at
-- all has changed for opts.stall frames (40): jingle pages ("received
-- CYNDAQUIL!") and picture boxes wait for a press without showing the page
-- arrow. Choices are answered from opts.answers in order ("yes" / "no" / a
-- 1-based row); with none left it stops there.
function P.advanceDialogue(opts)
  opts = opts or {}
  local maxPresses = opts.max_presses or 40
  local budget = opts.max_frames or 3000
  local stallFrames = opts.stall or 40
  local answers = {}
  for i, a in ipairs(opts.answers or {}) do answers[i] = a end
  local start, presses, pages, lastPage = frame(), 0, {}, nil
  local answered = {}
  local sig, still = nil, 0
  local function result(reason)
    P.releaseA()
    local r = P.brief()
    r.reason, r.presses, r.pages, r.frames = reason, presses, pages, frame() - start
    if #answered > 0 then r.answered = answered end
    return r
  end
  while true do
    local g = game()
    local d = A.dialogue(g)
    local top = A.top(g)
    if d then
      local page = d.page or table.concat(d.lines, " ")
      if page ~= lastPage and page ~= "" then
        pages[#pages + 1] = page
        lastPage = page
      end
    end
    if A.battleState(g) or A.battleStarting(g) then return result("battle") end
    if not A.busy(g) then return result("done") end
    if presses >= maxPresses then return result("max_presses") end
    if frame() - start >= budget then return result("timeout") end
    local choice = d and d.choice ~= json.null and not d.choice.pending and d.choice or nil
    if choice then
      local ans = table.remove(answers, 1)
      if ans == nil then return result("choice") end
      local row = ans == "yes" and 1 or ans == "no" and 2 or tonumber(ans)
      if not (row and top and top.index ~= nil) then return result("choice") end
      top.index = row
      answered[#answered + 1] = { question = lastPage, answer = ans }
      P.releaseA()
      tap("a", 2, 4)
      presses = presses + 1
      sig, still = nil, 0
      -- ChoiceBox holds 15 frames after the answer before it pops
      for _ = 1, 60 do
        if A.top(game()) ~= top then break end
        wait(1)
      end
    elseif top ~= nil and not d then
      return result("screen")
    elseif not d and top == nil and A.pictureWait(g) then
      local pic = A.pictureWait(g)
      pages[#pages + 1] = "[picture of " .. tostring(pic.species) .. "]"
      lastPage = pages[#pages]
      P.releaseA()
      tap("a", 2, 4)
      presses = presses + 1
    else
      local now = tostring(top) .. "|" .. tostring(d and d.page_index) .. "|"
        .. (d and table.concat(d.lines, "/") or "") .. "|" .. tostring(d and d.typing)
      if now == sig then still = still + 1 else sig, still = now, 0 end
      if d and d.jingle then
        -- wait the sound out on the wall clock; these frames count against
        -- neither the press cap nor the frame budget
        local t0 = A.now()
        while A.now() - t0 < 15 do
          local dd = A.dialogue(game())
          if not (dd and dd.jingle) then break end
          wait(1)
          start = start + 1
        end
        still = stallFrames  -- the box may want its press right away
      elseif d and d.on_top and d.waiting_for_button then
        P.releaseA()
        tap("a", 2, 2)
        presses = presses + 1
        still = 0
      elseif d and d.on_top and d.typing then
        A.setHeld(g, "a", true)  -- a held A types every frame, like the cart
        wait(1)
      elseif d and still >= stallFrames then
        P.releaseA()
        tap("a", 2, 2)
        presses = presses + 1
        still = 0
      else
        P.releaseA()
        wait(2)  -- a script, cutscene or page clear is running
        still = still + 1
      end
    end
  end
end

function C.advance_dialogue(req)
  local answers = req.answers
  if answers ~= nil and type(answers) ~= "table" then reject("bad_request", "answers must be a list") end
  return P.advanceDialogue({
    max_presses = int(req.max_presses, 40, 1, 500, "max_presses"),
    max_frames = int(req.max_frames, 3000, 1, MAX, "max_frames"),
    answers = answers,
  })
end

-- ------------------------------------------------------------------ battles

local function firstHealthy(party, exclude)
  for i, mon in ipairs(party or {}) do
    if not mon.isEgg and (mon.hp or 0) > 0 and mon ~= exclude then return i end
  end
  return nil
end

-- yes/no policy (opts from the battle command)
local function decide(what, opts, g)
  if what == "nickname" then return opts.nickname == true end
  if what == "switch_offer" then return opts.shift == true end
  if what == "use_next_mon" then return opts.on_faint ~= "run" end
  if what == "forget_a_move" then return type(opts.learn) == "number" end
  if what == "stop_learning" then return type(opts.learn) ~= "number" end
  if what == "choice_box" then
    -- the field learn flow (evolution): "...make room for X?" / "Stop learning X?"
    local d = A.dialogue(g)
    local text = (d and d.page or ""):lower()
    if text:find("stop learning") then return type(opts.learn) ~= "number" end
    if text:find("make room") or text:find("forget") or text:find("delete") then
      return type(opts.learn) == "number"
    end
    return nil
  end
  return nil
end

-- Drive the battle until it needs a turn decision (back at the menu) or is
-- over. Taps through lines and the stats box, answers the yes/no prompts per
-- opts (nickname: no; switch offer: no; next mon after a faint: yes; learn a
-- move: only with opts.learn = slot to replace), picks the first healthy mon
-- on a forced switch (or opts.next_mon), and never presses B during an
-- evolution. Returns stop reason, the battle text seen, and the last battle.
function P.battleLoop(opts)
  opts = opts or {}
  local start = frame()
  local budget = opts.max_frames or 8000
  local log, last = {}, nil
  local battle, wild = nil, nil
  local function note(text)
    if type(text) == "string" and text ~= "" and text ~= last then
      log[#log + 1] = (text:gsub("\n", " "))
      last = text
    end
  end
  while true do
    local g = game()
    local st = A.battleState(g)
    if not st then
      if A.battleStarting(g) then
        P.awaitBattle()
      else
        P.settle(300, 8)
        return "ended", log, battle, wild
      end
    else
      battle = st.battle or battle
      if wild == nil and st.battle then wild = st.battle.wild == true end
      note(st.message)
      local d = A.dialogue(g)
      if d then note(d.page) end
      local w, detail = A.battleWaiting(g, st)
      if frame() - start > budget then return "timeout", log, battle, wild end
      if w == "action" then
        return "action", log, battle, wild
      elseif w == "move" then
        return "move", log, battle, wild
      elseif w == "button" then
        tap("a", 2, 3)
      elseif w == "yes_no" then
        local yes = decide(detail, opts, g)
        if yes == nil then return "yes_no", log, battle, wild end
        if detail == "choice_box" then
          A.top(g).index = yes and 1 or 2
        else
          A.battleSetYesNo(st, yes)
        end
        tap("a", 2, 3)
      elseif w == "forget_slot" then
        if type(opts.learn) == "number" then
          A.battleSetForget(st, opts.learn)
          tap("a", 2, 3)
        else
          tap("b", 2, 3)
        end
      elseif w == "party" then
        local menu = A.partyMenu(g)
        local slot = opts.next_mon or firstHealthy(menu and menu.party, st.battle and st.battle.player)
        if not (menu and slot) then return "party", log, battle, wild end
        local ok = A.partyMenuChoose(menu, slot)
        if not ok then return "party", log, battle, wild end
        wait(2)
      elseif w == "dialogue" then
        if d and d.choice ~= json.null and not d.choice.pending then
          local yes = decide("choice_box", opts, g)
          if yes == nil then return "yes_no", log, battle, wild end
          A.top(g).index = yes and 1 or 2
        end
        tap("a", 2, 3)
      elseif w == "pack" or w == "screen" then
        return w, log, battle, wild
      else
        wait(1)  -- animation, evolution, ending
      end
    end
  end
end

local function battleResult(stop, log, battle, wild, extra)
  local g = game()
  local r = P.brief()
  r.stopped = stop
  r.text = log
  r.battle = A.battle(g)
  if stop == "ended" then
    local outcome = battle and battle.outcome or nil
    if not outcome then
      local party = (g.save and g.save.party) or {}
      outcome = firstHealthy(party) and "ended" or "lose"
    end
    r.outcome = outcome
  else
    r.outcome = "ongoing"
  end
  r.wild = wild == true
  r.party = A.partyBrief(g)
  for k, v in pairs(extra or {}) do r[k] = v end
  return r
end

local function needBattle()
  local st = A.battleState(game())
  if not st then
    if A.battleStarting(game()) then P.awaitBattle() st = A.battleState(game()) end
    if not st then reject("not_in_battle", "no battle is running") end
  end
  return st
end

local function battleOpts(req)
  local learn = req.learn
  if learn ~= nil and learn ~= "no" and not tonumber(learn) then
    reject("bad_request", "learn must be \"no\" or a move slot 1-4 to replace")
  end
  return {
    learn = tonumber(learn),
    nickname = req.nickname == true,
    shift = req.shift == true,
    on_faint = req.on_faint,
    next_mon = req.next_mon and int(req.next_mon, nil, 1, 6, "next_mon") or nil,
    max_frames = int(req.max_frames, 8000, 1, MAX, "max_frames"),
  }
end

-- Run the battle to its next decision point first (intro lines, the enemy's
-- send-out...), so every action starts at a menu that really takes input.
local function toMenu(opts)
  local stop, log, battle, wild = P.battleLoop(opts)
  return stop, log, battle, wild
end

local function moveIndex(st, want)
  local moves = A.battleMoves(st)
  if want == nil then
    -- default: the strongest move with PP left
    local g, best, bestPower = game(), nil, -1
    for i, mv in ipairs(moves) do
      local def = g.data and g.data.moves and g.data.moves[mv.id]
      local power = def and def.power or 0
      if (mv.pp or 0) > 0 and power > bestPower then best, bestPower = i, power end
    end
    return best or 1
  end
  local n = tonumber(want)
  if n then
    if not moves[n] then reject("bad_request", "no move in slot " .. n) end
    return n
  end
  local key = tostring(want):upper():gsub("[^%w]", "")
  for i, mv in ipairs(moves) do
    local id = tostring(mv.id):upper():gsub("[^%w]", "")
    local name = tostring(A.moveName(game(), mv.id)):upper():gsub("[^%w]", "")
    if key == id or key == name then return i end
  end
  local known = {}
  for _, mv in ipairs(moves) do known[#known + 1] = mv.id end
  reject("bad_request", "the active Pokemon has no move " .. tostring(want) .. " (has " .. table.concat(known, ", ") .. ")")
end

-- One action, then play the turn out to the next decision.
local function act(req, doIt)
  needBattle()
  local opts = battleOpts(req)
  local stop, log, battle, wild = toMenu(opts)
  if stop ~= "action" then
    return battleResult(stop, log, battle, wild, { acted = false,
      note = "the battle stopped before the action menu (" .. stop .. "); nothing was chosen" })
  end
  local st = A.battleState(game())
  local chosen = doIt(st)
  wait(1)
  local stop2, log2, battle2, wild2 = P.battleLoop(opts)
  for _, line in ipairs(log2) do log[#log + 1] = line end
  return battleResult(stop2, log, battle2 or battle, wild2 or wild, { acted = true, chose = chosen })
end

function C.battle_continue(req)
  needBattle()
  local opts = battleOpts(req)
  local stop, log, battle, wild = P.battleLoop(opts)
  return battleResult(stop, log, battle, wild)
end

function C.fight(req)
  return act(req, function(st)
    local i = moveIndex(st, req.move)
    local ok, why = A.battleChooseMove(st, i)
    if not ok then reject("battle_refused", tostring(why)) end
    return { move = A.battleMoves(st)[i] and A.battleMoves(st)[i].id, slot = i }
  end)
end

-- RUN until it works or attempts run out (each failure costs a turn).
function P.runAway(opts)
  opts = opts or {}
  local attempts = opts.attempts or 1
  local all = {}
  local last
  for _ = 1, attempts do
    local r = act({ max_frames = opts.max_frames }, function(st)
      if not (st.battle and st.battle.wild) then reject("battle_refused", "you can't run from a trainer battle") end
      A.battleChooseMenu(st, "run")
      return { action = "run" }
    end)
    for _, line in ipairs(r.text or {}) do all[#all + 1] = line end
    last = r
    if r.stopped ~= "action" then break end
  end
  last.text = all
  return last
end

function C.run(req)
  return P.runAway({ attempts = int(req.attempts, 1, 1, 20, "attempts"), max_frames = req.max_frames })
end

function C.switch(req)
  local slot = int(req.slot, nil, 1, 6, "slot")
  if not slot then reject("bad_request", "switch needs slot (1-6)") end
  return act(req, function(st)
    A.battleChooseMenu(st, "party")
    for _ = 1, 30 do
      if A.partyMenu(game()) then break end
      wait(1)
    end
    local menu = A.partyMenu(game())
    if not menu then reject("battle_refused", "the party list did not open") end
    local ok, why = A.partyMenuChoose(menu, slot)
    if not ok then reject("battle_refused", why) end
    return { switch_to = slot }
  end)
end

-- Use a bag item: in battle through the PACK's own path (a ball is thrown,
-- a potion asks for its target), outside battle through the field PACK
-- (Game2:usePartyItem) with the target chosen on the party list.
function C.use_item(req)
  local item = type(req.item) == "string" and req.item:upper():gsub("[^%w_]", "_") or nil
  if not item then reject("bad_request", "use_item needs item (an item id like POTION or POKE_BALL)") end
  local target = req.target and int(req.target, nil, 1, 6, "target") or nil
  local g = game()
  if A.inventoryCount(g, item) <= 0 then
    reject("bad_request", "the bag has no " .. item)
  end
  if A.battleState(g) or A.battleStarting(g) then
    return act(req, function(st)
      A.battleUseItem(st, item)
      for _ = 1, 20 do
        if A.partyMenu(game()) then break end
        wait(1)
      end
      local menu = A.partyMenu(game())
      if menu then
        local ok, why = A.partyMenuChoose(menu, target or firstHealthy(menu.party) or 1)
        if not ok then reject("battle_refused", why) end
      end
      return { item = item, target = target or json.null }
    end)
  end
  P.needReady()
  if A.busy(g) then reject("busy", "the game is busy (" .. tostring(A.busyReason(g)) .. ")") end
  local before = A.inventoryCount(g, item)
  local ok, why = A.fieldUseItem(g, item)
  if not ok then reject("item_refused", why or "the item cannot be used here") end
  for _ = 1, 30 do
    if A.partyMenu(game()) or not A.busy(game()) then break end
    wait(1)
  end
  local menu = A.partyMenu(game())
  if menu then
    local okc, whyc = A.partyMenuChoose(menu, target or 1)
    if not okc then reject("item_refused", whyc) end
  end
  -- the result line on the party list waits for A, then the list stays
  -- open: close it
  local text = {}
  for _ = 1, 40 do
    local m = A.partyMenu(game())
    if not m then break end
    if m.itemResult then
      tap("a", 2, 4)
    else
      A.partyMenuCancel(m)
      wait(4)
    end
  end
  local r = P.advanceDialogue({ max_presses = 10 })
  for _, p in ipairs(r.pages or {}) do text[#text + 1] = p end
  P.settle(120, 6)
  local out = P.brief()
  out.item, out.used = item, before - A.inventoryCount(game(), item)
  out.text = text
  out.party = A.partyBrief(game())
  return out
end

-- ------------------------------------------------------------------ talking

-- Stand next to (x, y), face it, press A, read the conversation. A counter
-- doubles the reach (CheckFacingObject), so a nurse or clerk behind one is
-- talked to from the far side of it (bot.lua Bot:approachAndFace).
function P.talkTo(x, y, opts)
  opts = opts or {}
  P.needReady()
  local g = game()
  local map = A.map(g)
  if not map:inBounds(x, y) then reject("bad_request", ("(%d,%d) is outside the map"):format(x, y)) end
  local px, py = A.pos(g)
  local candidates = {}
  for _, dir in ipairs(A.DIRS) do
    local d = A.DELTA[dir]
    local ax, ay = x - d[1], y - d[2]
    candidates[#candidates + 1] = { x = ax, y = ay, dir = dir }
    if A.isCounter(map, ax, ay) then
      candidates[#candidates + 1] = { x = x - 2 * d[1], y = y - 2 * d[2], dir = dir, counter = true }
    end
  end
  local best
  for _, c in ipairs(candidates) do
    local here = c.x == px and c.y == py
    if here or A.standable(g, c.x, c.y) then
      local path = here and {} or A.planPath(g, c.x, c.y)
      if path and (not best or #path < best.len) then
        best = { x = c.x, y = c.y, dir = c.dir, len = #path, counter = c.counter }
      end
    end
  end
  if not best then
    local r = P.brief()
    r.ok, r.reason, r.target = false, "no_path", { x = x, y = y }
    r.note = "no reachable cell next to the target (or across a counter from it)"
    return r
  end
  local walked
  if best.x ~= px or best.y ~= py then
    walked = P.walkTo(best.x, best.y, { on_encounter = opts.on_encounter, max_frames = opts.max_frames })
    if not walked.ok or walked.reason ~= "arrived" then
      walked.talked = false
      return walked
    end
  end
  P.face(best.dir)
  if A.busy(game()) then
    local r = P.brief()
    r.ok, r.reason, r.busy_reason = false, "interrupted", A.busyReason(game()) or json.null
    return r
  end
  tap("a", 2, 6)
  if not A.busy(game()) then
    wait(8)
  end
  local r
  if A.busy(game()) then
    r = P.advanceDialogue({ answers = opts.answers, max_presses = opts.max_presses or 40,
      max_frames = opts.max_frames_dialogue })
  else
    r = P.brief()
    r.reason = "nothing_there"
    r.pages = {}
  end
  r.ok = r.reason ~= "nothing_there"
  r.talked_to = { x = x, y = y, from = { x = best.x, y = best.y }, facing = best.dir, across_counter = best.counter or false }
  return r
end

function C.talk_to(req)
  local x = int(req.x, nil, 0, 4095, "x")
  local y = int(req.y, nil, 0, 4095, "y")
  if x == nil or y == nil then reject("bad_request", "talk_to needs x and y") end
  if req.answers ~= nil and type(req.answers) ~= "table" then reject("bad_request", "answers must be a list") end
  return P.talkTo(x, y, { answers = req.answers, on_encounter = req.on_encounter,
    max_presses = req.max_presses and int(req.max_presses, 40, 1, 500, "max_presses") })
end

-- ------------------------------------------------------------------ services

-- Full heal from the nurse on this map (a Pokemon Center 1F): talk to her,
-- answer YES, read the whole flow.
function C.heal()
  P.needReady()
  local g = game()
  local nurse = A.npcBySprite(g, "SPRITE_NURSE")
  if not nurse then
    reject("no_nurse", "no nurse on " .. tostring(A.mapId(g)) .. "; heal works inside a Pokemon Center")
  end
  local before = A.partyBrief(g)
  local r = P.talkTo(nurse.cellX, nurse.cellY, { answers = { "yes" }, max_presses = 30 })
  if r.reason == "choice" or r.reason == "max_presses" or r.reason == "timeout" then
    -- more prompts than expected: keep going, still saying yes
    local more = P.advanceDialogue({ answers = { "yes", "yes" }, max_presses = 20 })
    for _, p in ipairs(more.pages or {}) do r.pages[#r.pages + 1] = p end
    r.reason = more.reason
  end
  local party = (game().save and game().save.party) or {}
  local healed = #party > 0
  for _, mon in ipairs(party) do
    if not mon.isEgg and (mon.hp or 0) < (mon.maxHp or 0) then healed = false end
  end
  r.healed = healed
  r.party_before, r.party = before, A.partyBrief(game())
  return r
end

-- Buy `count` of `item` from the clerk on this map (opens the mart if it is
-- not open yet). Drives src/ui/gen2/MartMenu.lua: top menu BUY, the row, the
-- quantity, YES on the price, then out.
function C.buy(req)
  P.needReady()
  local item = type(req.item) == "string" and req.item:upper():gsub("[^%w_]", "_") or nil
  if not item then reject("bad_request", "buy needs item (an item id like POKE_BALL)") end
  local count = int(req.count, 1, 1, 99, "count")
  local g = game()
  local mart = A.mart(g)
  local opened
  if not mart then
    local cx, cy
    if req.x ~= nil and req.y ~= nil then
      cx, cy = int(req.x, nil, 0, 4095, "x"), int(req.y, nil, 0, 4095, "y")
    else
      -- the clerk sprite; the Rocket shopkeeper in Mahogany is a pharmacist
      local clerk = A.npcBySprite(g, "SPRITE_CLERK") or A.npcBySprite(g, "SPRITE_PHARMACIST")
      if not clerk then
        reject("no_clerk", "no clerk on " .. tostring(A.mapId(g)) .. "; buy works inside a mart (or pass the clerk's x, y)")
      end
      cx, cy = clerk.cellX, clerk.cellY
    end
    opened = P.talkTo(cx, cy, { max_presses = 10 })
    for _ = 1, 120 do
      if A.mart(game()) then break end
      wait(1)
    end
    mart = A.mart(game())
    if not mart then
      local r = opened
      r.ok, r.reason = false, "no_mart"
      return r
    end
  end
  local moneyBefore = A.money(game())
  local haveBefore = A.inventoryCount(game(), item)
  local stockList
  local bought, problem = false, nil
  local start = frame()
  while frame() - start < 6000 do
    mart = A.mart(game())
    if not mart then break end
    if not mart.entries and mart.buildEntries then pcall(mart.buildEntries, mart) end
    if mart.message or mart.phase == "intro" or mart.phase == "outro" then
      tap("a", 2, 4)
    elseif mart.confirm then
      local c = mart.confirm
      if c.page < #(c.pages or {}) then
        tap("a", 2, 4)
      else
        c.choice = 1
        tap("a", 2, 4)
        bought = true
      end
    elseif mart.phase == "top" then
      if bought or problem then
        mart.topIndex = 3  -- QUIT
      else
        mart.topIndex = 1  -- BUY
      end
      tap("a", 2, 4)
    elseif mart.phase == "buy" then
      if bought or problem then
        tap("b", 2, 4)
      else
        stockList = {}
        local idx
        for i, e in ipairs(mart.entries or {}) do
          stockList[#stockList + 1] = { id = e.id, name = e.name, price = e.price }
          if e.id == item then idx = i end
        end
        if not idx then
          problem = "this mart does not sell " .. item
          tap("b", 2, 4)
        else
          local price = mart.entries[idx].price or 0
          if price * count > (A.money(game()) or 0) then
            problem = ("not enough money: %d x %d = %d, have %d"):format(count, price, price * count, A.money(game()) or 0)
            tap("b", 2, 4)
          else
            mart.index = idx
            tap("a", 2, 4)
          end
        end
      end
    elseif mart.phase == "buyQuantity" then
      mart.qty = math.max(1, math.min(count, mart.qtyMax or count))
      tap("a", 2, 4)
    else
      tap("b", 2, 4)  -- sell or an unexpected phase: back out
    end
  end
  local leftover = P.advanceDialogue({ max_presses = 10 })
  local r = P.brief()
  r.item, r.requested = item, count
  r.bought = A.inventoryCount(game(), item) - haveBefore
  r.spent = (moneyBefore or 0) - (A.money(game()) or 0)
  r.money = A.money(game())
  r.stock = stockList or json.null
  r.ok = r.bought > 0 and problem == nil
  r.problem = problem or json.null
  r.text = leftover.pages
  return r
end

-- ------------------------------------------------------------------ routes

local Route
local function route()
  if not Route then
    local chunk = assert(loadfile(P.here .. "/route.lua"))
    Route = chunk(P)
  end
  return Route
end

local function routeTarget(req)
  if type(req.map) == "string" then
    return { map = req.map, x = req.x and int(req.x, nil, 0, 4095, "x"), y = req.y and int(req.y, nil, 0, 4095, "y") }
  end
  if type(req.key_area) == "string" then return { key_area = req.key_area } end
  reject("bad_request", "give map (a map id like AZALEA_TOWN) or key_area (a logic key area id like BUGSY)")
end

function C.route_to(req)
  P.needReady()
  return route().plan(routeTarget(req), { assume = req.assume, avoid_wild = req.avoid_wild })
end

function C.travel_to(req)
  P.needReady()
  return route().travel(routeTarget(req), {
    assume = req.assume,
    on_encounter = req.on_encounter or "stop",
    max_hops = int(req.max_hops, 50, 1, 500, "max_hops"),
  })
end
