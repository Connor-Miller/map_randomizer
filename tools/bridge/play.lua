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

P.logic = assert(loadfile(P.here .. "/logic.lua"))(P)

-- ------------------------------------------------------------------ HP guard

-- A poisoned Pokemon loses 1 HP every fourth step outside battle
-- (DoPoisonStep) and can faint from it, so walking a poisoned party far is
-- how two playtest runs lost theirs. Returns the first poisoned Pokemon at or
-- under `guard` HP (default 5; 0 = off), else nil.
function P.hpLow(guard)
  guard = guard or 5
  if guard <= 0 then return nil end
  for i, mon in ipairs((game().save and game().save.party) or {}) do
    local st = tostring(mon.status or "")
    if not mon.isEgg and (mon.hp or 0) > 0 and (st == "poison" or st == "toxic") and mon.hp <= guard then
      return { slot = i, name = mon.nickname or mon.name or mon.species, hp = mon.hp, status = st,
        guard = guard, advice = "heal now: use_item a POTION/ANTIDOTE, or heal({go:true}) to the nearest Pokemon Center" }
    end
  end
  return nil
end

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
  local list, infos = A.trainers(g)
  for i, t in ipairs(list) do
    for _, c in ipairs(t.sight_cells) do
      if c[1] == x and c[2] == y then
        local pv = P.logic.trainerPreview(infos[i] or nil)
        t.party_levels, t.vanilla_levels = pv.levels, pv.vanilla_levels
        return t
      end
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
  local encounters, calls, messages = {}, {}, {}
  local money0 = A.money(g)
  local function result(ok, reason, extra)
    local r = P.brief()
    r.ok, r.reason = ok, reason
    r.goal = { x = gx, y = gy }
    r.start = { x = sx, y = sy, map = map0 }
    r.steps, r.frames = steps, frame() - start
    if #encounters > 0 then r.encounters = encounters end
    if #calls > 0 then r.calls = calls end
    if #messages > 0 then r.messages = messages end
    local m1 = A.money(game())
    if money0 and m1 and m1 ~= money0 then r.money_change = m1 - money0 end
    for k, v in pairs(extra or {}) do r[k] = v end
    return r
  end
  -- Something took the controls. A battle is waited into, then either
  -- reported or (on_encounter = run, wild only) run from; true = keep walking.
  local function handleBusy()
    g = game()
    -- a phone call rings mid-walk: read it out (declining any "register?")
    local call = A.phoneCall(g)
    if call and not battleComing(g) then
      local d = P.advanceDialogue({ max_presses = 40 })
      calls[#calls + 1] = { caller = call.caller, pages = d.pages }
      P.settle(120, 6)
      if not A.busy(game()) then return true end
    end
    -- a step's own message ("REPEL's effect wore off."): read it, walk on
    local d = not battleComing(g) and A.dialogue(g)
    if d and tostring(d.page or table.concat(d.lines or {}, " ")):lower():find("effect wore off", 1, true) then
      local r = P.advanceDialogue({ max_presses = 6 })
      for _, pg in ipairs(r.pages or {}) do messages[#messages + 1] = pg end
      P.settle(60, 6)
      if not A.busy(game()) then return true end
    end
    if battleComing(g) then
      P.awaitBattle()
      local st = A.battleState(game())
      if not st then return false, result(false, "interrupted", { busy_reason = A.busyReason(game()) or json.null }) end
      local wild = st.battle and st.battle.wild
      if opts.on_encounter == "run" and wild then
        local enemy = A.battle(game()).enemy
        local r = P.runAway({ attempts = opts.run_attempts or 5, guard = true })
        encounters[#encounters + 1] = { species = enemy and enemy.species, level = enemy and enemy.level,
          outcome = r.outcome, guard_switch = r.guard_switch }
        if r.outcome == "run" or r.outcome == "fled" then
          P.settle(300, 8)
          start = frame()  -- an encounter run from does not eat the walk's budget
          if A.busy(game()) then
            return false, result(false, "interrupted", { busy_reason = A.busyReason(game()) or json.null })
          end
          return true
        end
        return false, result(false, r.stopped == "trapped" and "trapped" or "battle",
          { battle = A.battle(game()), run = r,
            note = (r.stopped == "trapped" or r.stopped == "lethal_risk") and r.note or nil })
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
      -- a warp whose destination is this same map (GOLDENROD_UNDERGROUND #4
      -- -> #3): the map id never changes, the position jumps
      local nx, ny = A.pos(game())
      if goalIsWarp and (math.abs(nx - gx) + math.abs(ny - gy)) > 1 then
        return result(true, "warped", { same_map = true })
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
    local low = not A.busy(g) and P.hpLow(opts.hp_guard)
    if low then return result(false, "hp_low", { hp_low = low }) end
    if A.busy(g) then
      local go, r = handleBusy()
      if not go then return r end
      stuck, lastX, lastY = 0, nil, nil
    elseif frame() - start >= budget then
      return result(false, "timeout", { blocker = blocker or json.null })
    elseif P.timeUp() then
      return result(false, "time_budget")
    else
      px, py = A.pos(g)
      local avoid = opts.avoid_trainers ~= false and A.sightSet(g) or {}
      -- coord_event cells start scenes (Route 32's "Wait up!"): walk round
      -- them when there is a way
      for k in pairs(A.coordCells(g)) do avoid[k] = true end
      local fm = A.fieldMoveOpts(g)
      local path = A.planPath(g, gx, gy, { avoid = avoid, noHop = opts.no_hop,
        surf = fm.surf, waterfall = fm.waterfall, cut = fm.cut, whirlpool = fm.whirlpool })
      if not path then
        -- a sliding floor: the logic's ice planner knows the stop cells
        local ok, dirs = pcall(function() return P.route().iceRoute(map0, { x = px, y = py }, { x = gx, y = gy }) end)
        if ok and dirs and #dirs > 0 then
          for _, dir in ipairs(dirs) do
            if A.busy(game()) or A.mapId(game()) ~= map0 then break end
            P.stepDir(dir)
            steps = steps + 1
          end
          local ix, iy = A.pos(game())
          if A.mapId(game()) == map0 and ix == gx and iy == gy then return result(true, "arrived", { ice = dirs }) end
          if A.mapId(game()) ~= map0 then
            P.settle(400, 12)
            return result(goalIsWarp, goalIsWarp and "warped" or "map_changed", { ice = dirs })
          end
          goto replan
        end
        local around = {}
        for _, dir in ipairs(A.DIRS) do
          local d = A.DELTA[dir]
          around[dir] = A.describeCell(g, px + d[1], py + d[2])
        end
        return result(false, "no_path", { goal_cell = A.describeCell(g, gx, gy), around = around,
          blocked_by_npc = P.npcOnWay(gx, gy) })
      end
      if #path == 0 then
        -- standing on the goal while busy was handled above; loop again
        wait(1)
      else
        if px == lastX and py == lastY then
          stuck = stuck + 1
          if stuck >= 3 then
            return result(false, "blocked", { blocker = blocker or json.null, refusals = refusals,
              blocked_by_npc = P.npcOnWay(gx, gy) })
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
    ::replan::
  end
end

-- When a walk fails, the person standing in the way, if any: plan as if
-- nobody stood anywhere and name the first NPC on that path. A standing NPC
-- in a one-cell passage (Eusine at Burned Tower B1F (10,12)) usually moves
-- once talked to.
function P.npcOnWay(gx, gy)
  local g = game()
  local path = A.planPath(g, gx, gy, { ignoreNpcs = true })
  if not path then return nil end
  local x, y = A.pos(g)
  for _, dir in ipairs(path) do
    local d = A.DELTA[dir]
    for k = 1, 2 do
      local info = A.npcInfo(g, x + d[1] * k, y + d[2] * k)
      if info then
        local sx, sy = A.standableNear(g, gx, gy)
        info.hint = info.sprite == "SPRITE_BOULDER"
          and ("solve_puzzle({x=%d,y=%d})"):format(sx, sy) or "talk_to"
        return info
      end
      if k == 1 and not A.npcAt(g, x + d[1], y + d[2]) then break end
    end
    x, y = x + d[1], y + d[2]
  end
  return nil
end

-- A goal someone stands on (a leader, a nurse) on a floor where you can't
-- step into it to face it (ice: a slide only stops at its rest cells): walk
-- to a free cell next to it instead, nearest first, and face the goal.
local walkCell = P.walkTo
function P.walkTo(gx, gy, opts)
  local r = walkCell(gx, gy, opts)
  if r.reason ~= "no_path" then return r end
  local g = game()
  local occupied = A.npcAt(g, gx, gy) or not A.floor(g, gx, gy)
  if not occupied then return r end
  local best, bestLen, bestDir
  for dir, d in pairs(A.DELTA) do
    local nx, ny = gx - d[1], gy - d[2]   -- stand here, face `dir`
    if A.floor(g, nx, ny) and not A.npcAt(g, nx, ny) then
      local path = A.planPath(g, nx, ny, { surf = A.fieldMoveUser(g, "SURF") ~= nil,
        waterfall = A.fieldMoveUser(g, "WATERFALL") ~= nil })
      if path and (not bestLen or #path < bestLen) then best, bestLen, bestDir = { nx, ny }, #path, dir end
    end
  end
  if not best then return r end
  local w = walkCell(best[1], best[2], opts)
  if w.reason ~= "arrived" then return w end
  P.face(bestDir)
  w.ok, w.reason, w.goal, w.via = true, "facing_goal", { x = gx, y = gy }, { x = best[1], y = best[2] }
  return w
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
    hp_guard = req.hp_guard and int(req.hp_guard, 5, 0, 999, "hp_guard") or nil,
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
  -- standing on the door already (arrived on it, or a scene left us there):
  -- a door fires on the step onto it, so step off and back on
  local px, py = A.pos(g)
  if px == x and py == y and not carpet then
    for _, dir in ipairs(A.DIRS) do
      local d = A.DELTA[dir]
      if A.standable(g, x + d[1], y + d[2]) then
        P.stepDir(dir)
        break
      end
    end
  end
  local r = P.walkTo(x, y, opts)
  if r.reason == "warped" or not carpet then return r end
  if r.reason ~= "arrived" then return r end
  local function jumped()
    local px, py = A.pos(game())
    return A.mapId(game()) ~= map0 or (math.abs(px - x) + math.abs(py - y)) > 1
  end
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
    if A.mapId(game()) ~= map0 or A.mapLoading(game()) or jumped() then break end
  end
  P.settle(400, 12)
  local out = P.brief()
  out.ok = jumped()
  out.same_map = out.ok and A.mapId(game()) == map0 or nil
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
  local inCall = A.phoneCall(game()) ~= nil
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
        if page:find("^RING!") then inCall = true end
      end
    end
    if A.battleState(g) or A.battleStarting(g) then return result("battle") end
    if not A.busy(g) then return result("done") end
    if presses >= maxPresses then return result("max_presses") end
    if frame() - start >= budget then return result("timeout") end
    if P.timeUp() then return result("time_budget") end
    local choice = d and d.choice ~= json.null and not d.choice.pending and d.choice or nil
    if choice then
      local ans = table.remove(answers, 1)
      -- "register my number?" / "want my phone number?": no, unless asked
      if ans == nil and not opts.no_auto_no then
        local q = (lastPage or ""):lower()
        -- safe defaults: no nickname (an Egg hatching mid-grind asks), no
        -- phone number
        if q:find("nickname") or q:find("number") or q:find("phone") or q:find("register") then ans = "no" end
        -- any question inside a phone call (Mom's "save some money?") gets
        -- no: a call never needs a yes to end
        if ans == nil and (A.phoneCall(g) or inCall) then ans = "no" end
      end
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
    elseif A.forgetList(g) and #answers > 0 then
      -- the forget-a-move list ("Which move should be forgotten?"): a row
      -- number answer picks that move slot; "no" backs out (keeps them)
      local fl = A.forgetList(g)
      local ans = table.remove(answers, 1)
      local row = tonumber(ans)
      wait(2)
      if row and (fl.list or {})[row] then
        answered[#answered + 1] = { question = "forget which move", answer = (fl.list[row].id or row) }
        fl:finish(row)
      else
        answered[#answered + 1] = { question = "forget which move", answer = "cancel" }
        fl:finish(nil)
      end
      presses = presses + 1
      wait(6)
    elseif A.scriptMenu(g) then
      -- a script's own menu (the Dragon Shrine quiz): answer from `answers`
      -- by row number or label text
      local menu = A.scriptMenu(g)
      local labels = A.menuLabels(menu)
      local ans = table.remove(answers, 1)
      if ans == nil then
        local r = result("choice")
        r.menu = labels
        return r
      end
      local row = tonumber(ans)
      if not row then
        -- the label, or its start ("FRESH WATER" for "FRESH WATER  ¥200")
        local want = tostring(ans):upper():gsub("[^%w]", "")
        local prefix
        for i, l in ipairs(labels) do
          local norm = tostring(l):upper():gsub("[^%w]", "")
          if norm == want then row = i end
          if want ~= "" and norm:sub(1, #want) == want and not prefix then prefix = i end
        end
        row = row or prefix
      end
      if not row then
        local r = result("choice")
        r.menu, r.note = labels, "no menu row matches " .. tostring(ans)
        return r
      end
      answered[#answered + 1] = { question = lastPage, answer = labels[row] or row }
      A.pickScriptMenu(menu, row)
      presses = presses + 1
      wait(4)
    elseif top ~= nil and not d and (A.isCallerBox(top) or A.screenName(top) == "src.ui.gen2.EggHatchAnim") then
      if A.isCallerBox(top) then inCall = true end
      -- a phone call's caller box between pages, an Egg's hatch animation:
      -- no input, wait
      wait(2)
    elseif top ~= nil and not d then
      return result("screen")
    elseif d and not d.on_top and top ~= nil and not A.isCallerBox(top) then
      -- a screen over the text (the forget-a-move list, a party list, a
      -- mart): it takes input of its own, so a stall press here would pick
      -- its first row. Wait out an animation; hand anything else back.
      if A.screenName(top) == "src.ui.gen2.EggHatchAnim" then wait(2) else return result("screen") end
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
  if what == "use_next_mon" then
    if opts.on_faint == "stop" then return nil end  -- the player chooses
    return opts.on_faint ~= "run"
  end
  return nil
end

-- The move a battle's full-moveset question is about: BattleState's
-- pendingLearn = { index, move = { id, pp, maxPp }, moveName }.
local function pendingMoveId(st)
  local pl = st and st.pendingLearn
  if not pl then return nil end
  if type(pl.move) == "table" and pl.move.id then return pl.move.id end
  if type(pl.move) == "string" then return pl.move end
  return P.moveIdOf(pl.moveName or "")
end

-- The answer a learn spec (P.learnSpec) gives for the move `id` now asking
-- for a slot: a slot 1-4, "no", or nil (stop and ask). A list is consumed
-- in place, one entry per question.
local function learnAnswer(spec, id)
  if spec == "no" then return "no" end
  if type(spec) ~= "table" then return nil end
  if spec.byId then return id and spec.byId[id] or nil end
  return table.remove(spec, 1)
end

-- The stop at a full-moveset question nothing answered: what is being
-- learned, by whom (slot, name, the four moves) and how to answer.
local function learnStop(spec, id, mon, slot, cmd)
  local moves = {}
  for _, mv in ipairs((mon and mon.moves) or {}) do moves[#moves + 1] = mv.id or mv end
  local note
  if type(spec) == "table" and spec.byId then
    note = ("%s is not in the learn table: "):format(tostring(id))
  elseif type(spec) == "table" then
    note = "no learn answer left for this move: "
  else
    note = "a move wants a slot and the four are full (Gen 2 has no move relearner): "
  end
  note = note .. ("call %s again with learn {%s: <slot 1-4 to drop> or \"no\"} (it answers this open question)")
    :format(cmd or "battle_continue", tostring(id or "MOVE"))
  return { learning = id or json.null,
    mon = mon and { slot = slot or json.null, name = mon.nickname or mon.name or mon.species, moves = moves } or json.null,
    note = note }
end

-- Drive the battle until it needs a turn decision (back at the menu) or is
-- over. Taps through lines and the stats box, answers the yes/no prompts per
-- opts (nickname: no; switch offer: no; next mon after a faint: yes), picks
-- the first healthy mon on a forced switch (or opts.next_mon), and never
-- presses B during an evolution. A level-up's new move with a free slot is
-- learned by the battle itself; at a full moveset ("Delete an older move to
-- make room for X?") opts.learn (P.learnSpec) answers, and with no answer
-- for that move it stops with "choice" and the question left open, as
-- level_to_cap does: Gen 2 has no move relearner, and the old default (no,
-- stop learning) dropped moves like Cross Chop for good (johto 606).
-- Returns stop reason, the battle text seen, the last battle, whether it is
-- wild, and for "choice" the learn info (learnStop).
function P.battleLoop(opts)
  opts = opts or {}
  local start = frame()
  local budget = opts.max_frames or 8000
  local log, last, lastLines = {}, nil, nil
  local battle, wild = nil, nil
  -- the slot chosen for the move being learned (nil: declined)
  local forgetSlot
  -- the field learn flow (an evolution's new move after the battle):
  -- "...make room for X?" / "Stop learning X?" in a text box with a choice,
  -- answered like the battle's own. Returns yes, or nil and the learn stop
  -- (nil, nil: not a learn question)
  local function fieldLearn(g)
    local d = A.dialogue(g)
    local text = tostring(d and d.page or ""):gsub("%s+", " ")
    local low = text:lower()
    if low:find("stop learning") then return forgetSlot == nil end
    if low:find("make room") or low:find("forget") or low:find("delete") then
      local id = P.moveIdOf(text:match("[Mm]ake room for (.-)%?") or "")
      local a = learnAnswer(opts.learn, id)
      if a == nil then
        local who, mon, slot = text:match("^(%S+)"), nil, nil
        for i, m in ipairs((g.save and g.save.party) or {}) do
          if who and (m.nickname or m.species) == who then mon, slot = m, i break end
        end
        return nil, learnStop(opts.learn, id, mon, slot, opts.cmd)
      end
      forgetSlot = tonumber(a)
      return forgetSlot ~= nil
    end
    return nil
  end
  -- A long line pages on with its last row carried to the top of the next
  -- page (BattleState:showPages / foldPages), so a new page whose first row
  -- is the previous page's last row continues that line instead of starting
  -- a new one.
  local function note(text)
    if type(text) ~= "string" or text == "" or text == last then return end
    local lines = {}
    for l in (text .. "\n"):gmatch("(.-)\n") do if l ~= "" then lines[#lines + 1] = l end end
    if lastLines and #log > 0 and lines[1] == lastLines[#lastLines] then
      if #lines > 1 then log[#log] = log[#log] .. " " .. table.concat(lines, " ", 2) end
    else
      log[#log + 1] = table.concat(lines, " ")
    end
    last, lastLines = text, lines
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
      if P.timeUp() then return "time_budget", log, battle, wild end
      if w == "action" then
        return "action", log, battle, wild
      elseif w == "move" then
        return "move", log, battle, wild
      elseif w == "button" then
        tap("a", 2, 3)
      elseif w == "yes_no" and (detail == "forget_a_move" or detail == "stop_learning") then
        local pl = st.pendingLearn
        local yes
        if detail == "forget_a_move" then
          local id = pendingMoveId(st)
          local a = learnAnswer(opts.learn, id)
          if a == nil then
            local party = st.battle and st.battle.party or {}
            return "choice", log, battle, wild,
              learnStop(opts.learn, id, pl and party[pl.index], pl and pl.index, opts.cmd)
          end
          forgetSlot = tonumber(a)
          yes = forgetSlot ~= nil
        else
          -- "Stop learning X?": yes when it was declined
          yes = forgetSlot == nil
        end
        A.battleSetYesNo(st, yes)
        tap("a", 2, 3)
      elseif w == "yes_no" then
        local yes, learnInfo
        if detail == "choice_box" then yes, learnInfo = fieldLearn(g) else yes = decide(detail, opts, g) end
        if learnInfo then return "choice", log, battle, wild, learnInfo end
        if yes == nil then
          return detail == "use_next_mon" and "fainted" or "yes_no", log, battle, wild
        end
        -- "Will you change POKEMON?" with shift=true and no next_mon: the
        -- player picks (switch(slot) answers it); it is not a faint
        if detail == "switch_offer" and yes and not opts.next_mon then
          return "switch_offer", log, battle, wild
        end
        if detail == "choice_box" then
          A.top(g).index = yes and 1 or 2
        else
          A.battleSetYesNo(st, yes)
        end
        tap("a", 2, 3)
      elseif w == "forget_slot" then
        -- (a follow-up call with the list already open answers from its
        -- own learn)
        if not forgetSlot then
          forgetSlot = tonumber(learnAnswer(opts.learn, pendingMoveId(st)))
        end
        if forgetSlot then
          A.battleSetForget(st, forgetSlot)
          tap("a", 2, 3)
        else
          tap("b", 2, 3)
        end
        forgetSlot = nil
      elseif w == "party" and detail == "shift" then
        -- the shift list (YES to the switch offer): next_mon, else back out,
        -- which answers like NO
        local menu = A.partyMenu(g)
        if opts.next_mon and menu then
          local ok = A.partyMenuChoose(menu, opts.next_mon)
          if not ok then return "party", log, battle, wild end
        elseif menu then
          A.partyMenuCancel(menu)
        else
          return "party", log, battle, wild
        end
        wait(2)
      elseif w == "party" then
        local menu = A.partyMenu(g)
        -- your Pokemon fainted: with on_faint = "stop" the player picks
        if detail == "forced" and opts.on_faint == "stop" and not opts.next_mon then
          return "fainted", log, battle, wild
        end
        local slot = opts.next_mon or firstHealthy(menu and menu.party, st.battle and st.battle.player)
        if not (menu and slot) then return "party", log, battle, wild end
        local ok = A.partyMenuChoose(menu, slot)
        if not ok then return "party", log, battle, wild end
        wait(2)
      elseif w == "dialogue" then
        if d and d.choice ~= json.null and not d.choice.pending then
          local yes, learnInfo = fieldLearn(g)
          if learnInfo then return "choice", log, battle, wild, learnInfo end
          if yes == nil then return "yes_no", log, battle, wild end
          A.top(g).index = yes and 1 or 2
        end
        tap("a", 2, 3)
      elseif w == "screen" and detail == "src.ui.gen2.PokedexMenu" and A.top(g).newEntry then
        -- a catch's new Pokedex entry (BattleState:openDexEntry): two pages,
        -- each closed by A or B (new_pokedex_entry.asm), then a fade
        local top = A.top(g)
        if not top.__bridgeNoted then
          top.__bridgeNoted = true
          note("[new Pokedex entry]")
        end
        tap("a", 2, 8)
      elseif w == "screen" and A.forgetList(g) then
        -- the field forget list (an evolution's new move, after YES)
        local fl = A.forgetList(g)
        if not forgetSlot then forgetSlot = tonumber(learnAnswer(opts.learn, nil)) end
        if forgetSlot and (fl.list or {})[forgetSlot] then fl:finish(forgetSlot) else fl:finish(nil) end
        forgetSlot = nil
        wait(6)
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

-- The battle, waited into: a trainer's "!" walk-up and intro text, then the
-- transition, are read out here (returned as intro pages) rather than
-- refused, so fight/run/battle_continue work straight after a trainer spots
-- you or you talk to one.
local function needBattle()
  local st = A.battleState(game())
  local intro
  if not st then
    if not A.battleStarting(game()) and A.busy(game()) and not A.battleState(game()) then
      local d = P.advanceDialogue({ max_presses = 30, max_frames = 4000 })
      intro = d.pages
    end
    if A.battleStarting(game()) then P.awaitBattle() end
    for _ = 1, 120 do
      st = A.battleState(game())
      if st or not A.busy(game()) then break end
      wait(1)
    end
    if not st then reject("not_in_battle", "no battle is running" ..
      (intro and #intro > 0 and (" (read: " .. table.concat(intro, " / ") .. ")") or "")) end
  end
  return st, intro
end

local function battleOpts(req)
  return {
    -- a full moveset's question (P.battleLoop): P.learnSpec, or the spec a
    -- fight repeat made once for all its turns (learn_spec)
    learn = req.learn_spec or P.learnSpec(req.learn),
    cmd = req.cmd,
    nickname = req.nickname == true,
    shift = req.shift == true,
    -- after your Pokemon faints: "stop" (default: return stopped "fainted"
    -- at the switch prompt; answer it with switch(slot)), "next" (send the
    -- first healthy one) or "run" (wild: try to flee)
    on_faint = req.on_faint or "stop",
    next_mon = req.next_mon and int(req.next_mon, nil, 1, 6, "next_mon") or nil,
    max_frames = int(req.max_frames, 8000, 1, MAX, "max_frames"),
  }
end

-- Run the battle to its next decision point first (intro lines, the enemy's
-- send-out...), so every action starts at a menu that really takes input.
local function toMenu(opts)
  return P.battleLoop(opts)
end

-- The damage your active Pokemon's move `def` at `power` should do to the
-- enemy by the battle's own formula (Damage.calc on both battlers' stats,
-- stages, types and Battle:matchupsAgainst's rows; no crit) at damage roll
-- `variation` (217..255: 236 the mean, 217 the lowest), as P.threat does
-- for the enemy's moves; nil without the stats for it.
function P.moveDamage(st, def, power, variation)
  local b = st and st.battle
  local me, enemy = b and b.player, b and b.enemy
  local okD, Damage = pcall(require, "src.battle.gen2.Damage")
  if not (okD and Damage and Damage.calc and me and enemy and me.stats and enemy.stats) then return nil end
  local g = game()
  local chart = g.data and g.data.type_chart or {}
  local rows = b.matchupsAgainst and b:matchupsAgainst(enemy) or chart.matchups
  local vol = b.volatile and b:volatile(me) or {}
  local eVol = b.volatile and b:volatile(enemy) or {}
  local ok, d = pcall(Damage.calc, {
    level = me.level or 1, power = power, moveType = def.type,
    attacker = { attack = me.stats.attack, specialAttack = me.stats.specialAttack,
      types = b.battlerTypes and b:battlerTypes(me) or me.types or {}, stages = vol.stages },
    defender = { defense = enemy.stats.defense, specialDefense = enemy.stats.specialDefense,
      types = b.battlerTypes and b:battlerTypes(enemy) or enemy.types or {}, stages = eVol.stages },
    types = chart.types, matchups = rows, critical = false, variation = variation or 236,
  })
  return ok and tonumber(d) or nil
end

local moveIndex
-- noFallback: a named move with no PP left rejects with move_unavailable
-- instead of switching to another move (fight repeat: a player trying to
-- lose, or to use one move, must not get a different one)
function moveIndex(st, want, noFallback)
  local moves = A.battleMoves(st)
  if want == nil then
    -- default: the move with PP that should do the most damage to this enemy:
    -- the battle's damage formula (Damage.calc with both battlers' stats,
    -- Battle:matchupsAgainst's type rows, STAB) at an average power
    -- (Magnitude, Present, Return, multi-hits), or the fixed damage of
    -- Seismic Toss, Night Shade, Sonic Boom, Dragon Rage, Super Fang and
    -- Psywave, capped at the HP the target has left, x accuracy. Never a
    -- move it is immune to, a Disabled one, Selfdestruct/Explosion, an OHKO
    -- move, or Dream Eater on a target that is awake.
    local g, best, bestScore = game(), nil, 0
    local b = st and st.battle
    local okD, Damage = pcall(require, "src.battle.gen2.Damage")
    if not okD then Damage = nil end
    local enemy, me = b and b.enemy, b and b.player
    local enemyTypes = enemy and b.battlerTypes and b:battlerTypes(enemy) or (enemy and enemy.types) or {}
    local myTypes = me and b.battlerTypes and b:battlerTypes(me) or (me and me.types) or {}
    local rows = b and b.matchupsAgainst and b:matchupsAgainst(enemy)
      or (g.data and g.data.type_chart and g.data.type_chart.matchups)
    local vol = me and b.volatile and b:volatile(me) or {}
    local dmgOf
    if Damage and Damage.calc and me and enemy and me.stats and enemy.stats then
      dmgOf = function(def, power) return P.moveDamage(st, def, power, 236) end
    end
    local SKIP = { EFFECT_SELFDESTRUCT = true, EFFECT_OHKO = true }
    local immune, statusMoves, anyPp = {}, {}, false
    for i, mv in ipairs(moves) do
      local def = g.data and g.data.moves and g.data.moves[mv.id]
      local usable = (mv.pp or 0) > 0 and vol.disabled ~= mv.id
      if usable and def then
        local e = def.effect or ""
        local power = def.power or 0
        if e == "EFFECT_MAGNITUDE" then power = 71            -- 10..150, Gen 2 odds
        elseif e == "EFFECT_PRESENT" then power = 52          -- 40/80/120, or a heal
        elseif e == "EFFECT_RETURN" then power = math.floor((me and me.happiness or 70) * 10 / 25)
        elseif e == "EFFECT_FRUSTRATION" then power = math.floor((255 - (me and me.happiness or 70)) * 10 / 25)
        elseif e == "EFFECT_HIDDEN_POWER" then power = 70
        elseif e == "EFFECT_MULTI_HIT" then power = power * 3  -- 2-5 hits
        elseif e == "EFFECT_DOUBLE_HIT" or e == "EFFECT_TWINEEDLE" then power = power * 2
        elseif e == "EFFECT_TRIPLE_KICK" then power = power * 6
        end
        if SKIP[e] then power = 0 end
        if e == "EFFECT_DREAM_EATER" and not (enemy and enemy.status == "sleep") then power = 0 end
        if e == "EFFECT_SNORE" and not (me and me.status == "sleep") then power = 0 end
        -- fixed damage (BattleCommand_ConstantDamage, Effects.fixedDamage):
        -- Seismic Toss and Night Shade do the user's level, Sonic Boom and
        -- Dragon Rage their stored power (20, 40), Super Fang half the
        -- target's HP, Psywave 1..level*1.5-1. No STAB, no type rows; only an
        -- immune target stops them. Their power byte (1 for the level moves)
        -- is no formula input, so they are scored by that damage
        local fixed
        if e == "EFFECT_LEVEL_DAMAGE" then fixed = me and me.level
        elseif e == "EFFECT_STATIC_DAMAGE" then fixed = def.power
        elseif e == "EFFECT_SUPER_FANG" then fixed = enemy and enemy.hp and math.floor(enemy.hp / 2)
        elseif e == "EFFECT_PSYWAVE" then fixed = me and me.level and math.floor(me.level * 3 / 4)
        end
        if fixed then power = (fixed > 0) and 1 or 0 end
        local score = 0
        if power > 0 and def.type then
          local mult = Damage and rows and Damage.typeMultiplier(def.type, enemyTypes, rows) or 10
          if mult == 0 then immune[#immune + 1] = mv.id end
          -- the damage it should do: the battle's own formula (Damage.calc,
          -- mid roll, no crit) on both battlers' stats and stages, so a
          -- fixed-damage move compares in HP; capped at the HP the target
          -- has left (two moves that both knock it out tie on accuracy)
          local dmg
          if mult == 0 then dmg = 0
          elseif fixed then dmg = fixed
          elseif dmgOf then dmg = dmgOf(def, power) end
          if dmg then
            score = (enemy and enemy.hp and enemy.hp > 0) and math.min(dmg, enemy.hp) or dmg
          elseif not fixed then
            -- no stats to work with: power x matchup x STAB
            score = power * mult / 10
            for _, t in ipairs(myTypes) do if t == def.type then score = score * 1.5 break end end
          end
          local acc = def.accuracy
          if acc == nil and def.accuracyRaw then acc = def.accuracyRaw * 100 / 255 end
          if e ~= "EFFECT_ALWAYS_HIT" and acc and acc > 0 then score = score * math.min(acc, 100) / 100 end
        end
        if score > bestScore then best, bestScore = i, score end
        if (def.power or 0) == 0 and not SKIP[e] then statusMoves[#statusMoves + 1] = mv.id end
        anyPp = true
      end
    end
    if best then return best end
    if not anyPp then return 1 end  -- every move dry: fightOnce submits STRUGGLE
    -- no move with PP can hurt this enemy (Normal moves into a Ghost):
    -- don't swing anyway; say why, and what is left
    local total = 0
    for _, mv in ipairs(moves) do total = total + (mv.pp or 0) end
    reject("no_effective_move", ("no move with PP can damage %s (%s)%s%s; STRUGGLE comes only once every move "
      .. "is at 0 PP (%d PP left)"):format(tostring(enemy and enemy.species), table.concat(enemyTypes, "/"),
      #immune > 0 and (": it is immune to " .. table.concat(immune, ", ")) or "",
      #statusMoves > 0 and ("; status moves left: " .. table.concat(statusMoves, ", ")) or "",
      total))
  end
  local n = tonumber(want)
  if n then
    if not moves[n] then reject("bad_request", "no move in slot " .. n) end
    if (moves[n].pp or 0) <= 0 then
      if noFallback then reject("move_unavailable", "no PP left for " .. tostring(moves[n].id)) end
      return moveIndex(st, nil), "no PP left for " .. tostring(moves[n].id)
    end
    return n
  end
  local key = tostring(want):upper():gsub("[^%w]", "")
  for i, mv in ipairs(moves) do
    local id = tostring(mv.id):upper():gsub("[^%w]", "")
    local name = tostring(A.moveName(game(), mv.id)):upper():gsub("[^%w]", "")
    if key == id or key == name then
      if (mv.pp or 0) <= 0 then
        if noFallback then reject("move_unavailable", "no PP left for " .. tostring(mv.id)) end
        return moveIndex(st, nil), "no PP left for " .. tostring(mv.id)
      end
      return i
    end
  end
  local known = {}
  for _, mv in ipairs(moves) do known[#known + 1] = mv.id end
  reject("move_unavailable", "the active Pokemon has no move " .. tostring(want) .. " (has " .. table.concat(known, ", ") .. ")")
end

P.moveIndex = function(...) return moveIndex(...) end

-- One action, then play the turn out to the next decision.
local function act(req, doIt)
  local _, intro = needBattle()
  local opts = battleOpts(req)
  -- a move list left open by a refused choice (0 PP, disabled): back out
  A.battleCancelMove(A.battleState(game()))
  local stop, log, battle, wild, info = toMenu(opts)
  -- standing at the trainer's "Will you change POKEMON?" (stopped
  -- switch_offer): an action other than switch means "no, carry on with
  -- this", so decline the offer and go on to the action menu
  if stop == "switch_offer" then
    local st0 = A.battleState(game())
    if st0 then A.battleSetYesNo(st0, false) end
    tap("a", 2, 3)
    local opts2 = {}
    for k, v in pairs(opts) do opts2[k] = v end
    opts2.shift = false
    local s2, l2, b2, w2, i2 = toMenu(opts2)
    for _, line in ipairs(l2) do log[#log + 1] = line end
    stop, battle, wild, info = s2, b2 or battle, w2 or wild, i2
  end
  if stop == "move" then
    A.battleCancelMove(A.battleState(game()))
    wait(2)
    stop, log, battle, wild, info = toMenu(opts)
  end
  if intro and #intro > 0 then
    local all = {}
    for _, l in ipairs(intro) do all[#all + 1] = l end
    for _, l in ipairs(log) do all[#all + 1] = l end
    log = all
  end
  if stop ~= "action" then
    local extra = { acted = false,
      note = "the battle stopped before the action menu (" .. stop .. "); nothing was chosen" }
    for k, v in pairs(info or {}) do extra[k] = v end
    return battleResult(stop, log, battle, wild, extra)
  end
  local st = A.battleState(game())
  -- remember the hit this turn deals (P.threat uses it next time, also
  -- across calls: a potion turn's Fire Blast)
  local meRef = st and st.battle and st.battle.player
  local hpRef = meRef and meRef.hp
  local okDo, chosen = pcall(doIt, st)
  if not okDo then
    local e = chosen
    if type(e) == "table" and e.bridge and e.code == "move_unavailable" then
      -- the named move is not on the Pokemon now out (a faint brought in
      -- another): keep this turn's text and say so
      return battleResult("move_unavailable", log, battle, wild, { acted = false, note = e.message })
    end
    if type(e) == "table" and e.bridge and e.code == "no_effective_move" then
      -- the default move found nothing that can hurt the enemy: nothing
      -- chosen, the menu is as it was (switch, run, an item, or name a move)
      return battleResult("no_effective_move", log, battle, wild, { acted = false, note = e.message })
    end
    if type(e) == "table" and e.bridge and e.code == "trapped" then
      -- Wrap / Bind / Mean Look: no switch, no run (Battle:switchLocked);
      -- nothing was chosen, the menu is as it was
      return battleResult("trapped", log, battle, wild, { acted = false, note = e.message })
    end
    error(e, 0)
  end
  wait(1)
  -- refused (No PP left, disabled): the list reopens; leave it for the menu
  local st2 = A.battleState(game())
  if st2 and (st2.phase == "refuse-move" or st2.phase == "moves") then
    for _ = 1, 120 do
      local w = A.battleWaiting(game(), st2)
      if w == "move" then break end
      if w == "button" then tap("a", 2, 3) else wait(1) end
    end
    A.battleCancelMove(st2)
    chosen.refused = true
  end
  local stop2, log2, battle2, wild2, info2 = P.battleLoop(opts)
  for _, line in ipairs(log2) do log[#log + 1] = line end
  local st3 = A.battleState(game())
  local crit = P.enemyCrit(log2)
  if st3 and meRef and st3.battle and st3.battle.player == meRef and hpRef and (meRef.hp or 0) < hpRef then
    P.noteHit(st3, hpRef - (meRef.hp or 0), { crit = crit })
  end
  local extra = { acted = true, chose = chosen, crit_taken = crit or nil }
  for k, v in pairs(info2 or {}) do extra[k] = v end
  return battleResult(stop2, log, battle2 or battle, wild2 or wild, extra)
end

function C.battle_continue(req)
  local _, intro = needBattle()
  req.cmd = req.cmd or "battle_continue"
  local opts = battleOpts(req)
  local stop, log, battle, wild, info = P.battleLoop(opts)
  if intro and #intro > 0 then
    for i = #intro, 1, -1 do table.insert(log, 1, intro[i]) end
  end
  return battleResult(stop, log, battle, wild, info)
end

local function fightOnce(req)
  return act(req, function(st)
    local i, fallback = moveIndex(st, req.move, req.no_fallback == true)
    local anyPp = false
    for _, mv in ipairs(A.battleMoves(st)) do if (mv.pp or 0) > 0 then anyPp = true end end
    if not anyPp then
      -- every move is dry: FIGHT itself submits STRUGGLE (BattleState:chooseMenu)
      A.battleChooseMenu(st, "fight")
      return { move = "STRUGGLE", note = "no PP left on any move" }
    end
    local ok, why = A.battleChooseMove(st, i)
    if not ok then reject("battle_refused", tostring(why)) end
    return { move = A.battleMoves(st)[i] and A.battleMoves(st)[i].id, slot = i, fallback = fallback }
  end)
end

-- until: "end" | "hp_below:N" | "hp_below:N%" | "status"
local function parseUntil(u)
  u = u or "end"
  if u == "end" or u == "status" then return { kind = u } end
  local n, pct = tostring(u):match("^hp_below:(%d+)(%%?)$")
  if n then return { kind = "hp", n = tonumber(n), pct = pct == "%" } end
  reject("bad_request", "until must be end, status, hp_below:N or hp_below:N%")
end

local function hpText(mon)
  if type(mon) ~= "table" then return json.null end
  return ("%s/%s"):format(tostring(mon.hp), tostring(mon.max_hp))
end

-- The worst the next enemy turn can do to the Pokemon out now, before any
-- move is made: the largest of its damaging moves with PP at the top damage
-- roll (Damage.calc, no crit), fixed-damage moves at their value, plus this
-- turn's damage over time (poison and burn 1/8, Toxic n/16, Curse 1/4,
-- Leech Seed 1/8, Nightmare 1/4). Dream Eater counts only against a
-- sleeping target and Snore only from a sleeping enemy (the cart's
-- EFFECT_DREAM_EATER / EFFECT_SNORE fail otherwise). A hit seen earlier from
-- this enemy on this same Pokemon with the same move raises that move's
-- figure (a stat stage, Rollout, an item the calc misses), but never a
-- critical hit: a crit is a 1-in-16 roll, not the next turn, and keying on
-- the biggest hit ever seen stopped fights a normal hit would not finish.
-- A newly sent-out enemy's first hit is covered this way. Returns total,
-- { move, hit, dot }. `mon` asks the same for a Pokemon on the bench (fresh
-- stat stages, no hit seen).
local seenHits = setmetatable({}, { __mode = "k" })  -- enemy -> me -> move id -> largest non-crit hit
local function dotOf(me, mVol)
  local maxHp = me.maxHp or (me.stats and me.stats.hp) or 0
  local dot = 0
  if me.status == "poison" or me.status == "burn" then dot = dot + math.max(1, math.floor(maxHp / 8)) end
  if me.status == "toxic" then dot = dot + math.max(1, math.floor(maxHp * (me.toxicCounter or 1) / 16)) end
  if mVol.cursed or mVol.curse then dot = dot + math.max(1, math.floor(maxHp / 4)) end
  if mVol.leechSeed or mVol.seeded then dot = dot + math.max(1, math.floor(maxHp / 8)) end
  if mVol.nightmare and me.status == "sleep" then dot = dot + math.max(1, math.floor(maxHp / 4)) end
  return dot
end
function P.threat(st, mon)
  local b = st and st.battle
  local me, enemy = mon or (b and b.player), b and b.enemy
  if not (me and enemy) then return 0, {} end
  local g = game()
  local okD, Damage = pcall(require, "src.battle.gen2.Damage")
  local chart = g.data and g.data.type_chart or {}
  local rows = b.matchupsAgainst and b:matchupsAgainst(me) or chart.matchups
  local eTypes = b.battlerTypes and b:battlerTypes(enemy) or enemy.types or {}
  local mTypes = b.battlerTypes and b:battlerTypes(me) or me.types or {}
  local eVol = b.volatile and b:volatile(enemy) or {}
  local mVol = (not mon and b.volatile) and b:volatile(me) or {}
  local seen = (not mon) and seenHits[enemy] and seenHits[enemy][me] or {}
  local best, bestMove = 0, nil
  for _, mv in ipairs(enemy.moves or {}) do
    local def = g.data.moves and g.data.moves[mv.id]
    if def and (mv.pp == nil or mv.pp > 0) then
      local e = def.effect or ""
      local dmg = 0
      local fails = (e == "EFFECT_DREAM_EATER" and me.status ~= "sleep")
        or (e == "EFFECT_SNORE" and enemy.status ~= "sleep")
      if fails then dmg = 0
      elseif e == "EFFECT_LEVEL_DAMAGE" then dmg = enemy.level or 0
      elseif e == "EFFECT_STATIC_DAMAGE" then dmg = def.power or 0
      elseif e == "EFFECT_SUPER_FANG" then dmg = math.floor((me.hp or 0) / 2)
      elseif (def.power or 0) > 0 and okD and Damage.calc then
        local ok, d = pcall(Damage.calc, {
          level = enemy.level or 1, power = e == "EFFECT_MAGNITUDE" and 150 or def.power, moveType = def.type,
          attacker = { attack = (enemy.stats or {}).attack, specialAttack = (enemy.stats or {}).specialAttack,
            types = eTypes, stages = eVol.stages },
          defender = { defense = (me.stats or {}).defense, specialDefense = (me.stats or {}).specialDefense,
            types = mTypes, stages = mVol.stages },
          types = chart.types, matchups = rows, critical = false,
          random = function(n) return (n or 1) - 1 end,
        })
        dmg = ok and tonumber(d) or 0
        if e == "EFFECT_MULTI_HIT" then dmg = dmg * 3
        elseif e == "EFFECT_DOUBLE_HIT" or e == "EFFECT_TWINEEDLE" then dmg = dmg * 2 end
      end
      local how = mv.id
      if not fails and (seen[mv.id] or 0) > dmg then dmg, how = seen[mv.id], mv.id .. " (seen)" end
      if dmg > best then best, bestMove = dmg, how end
    end
  end
  local dot = dotOf(me, mVol)
  return best + dot, { move = bestMove or json.null, hit = best, dot = dot }
end

-- Did the enemy land a critical hit in this turn's text? Lines run in turn
-- order: "Enemy X used Y!" / "Wild X used Y!" then "A critical hit!" belongs
-- to that user (CriticalHitText follows the damage it rode on).
function P.enemyCrit(lines)
  local actor
  for _, l in ipairs(lines or {}) do
    local u = tostring(l):upper()
    if u:find(" USED ", 1, true) or u:find("%sUSED%s") then
      actor = (u:find("^ENEMY ") or u:find("^WILD ")) and "enemy" or "me"
    end
    if u:find("CRITICAL HIT", 1, true) and actor == "enemy" then return true end
  end
  return false
end

-- Remember the hit the enemy's last move did to the Pokemon out now: per
-- enemy, per Pokemon, per move, and never a critical hit or a turn with
-- damage over time mixed in (`dot` is taken off). opts: crit, move.
function P.noteHit(st, hit, opts)
  opts = opts or {}
  local b = st and st.battle
  local enemy, me = b and b.enemy, b and b.player
  if not (enemy and me and hit and hit > 0) or opts.crit then return end
  local move = opts.move or (b.volatile and (b:volatile(enemy) or {}).lastMove)
  if not move then return end
  hit = hit - dotOf(me, b.volatile and b:volatile(me) or {})
  if hit <= 0 then return end
  local byMe = seenHits[enemy]
  if not byMe then byMe = setmetatable({}, { __mode = "k" }); seenHits[enemy] = byMe end
  local t = byMe[me]
  if not t then t = {}; byMe[me] = t end
  if hit > (t[move] or 0) then t[move] = hit end
end

-- Can the move in `slot` hurt the enemy out now? False only for a type
-- immunity (Damage.typeMultiplier 0: Normal into a Ghost); status moves and
-- anything unknown count as usable.
local function moveHurts(st, slot)
  local b = st and st.battle
  local mv = A.battleMoves(st)[slot]
  local g = game()
  local def = mv and g.data and g.data.moves and g.data.moves[mv.id]
  if not (b and b.enemy and def and (def.power or 0) > 0 and def.type) then return true end
  local okD, Damage = pcall(require, "src.battle.gen2.Damage")
  local rows = b.matchupsAgainst and b:matchupsAgainst(b.enemy) or (g.data.type_chart and g.data.type_chart.matchups)
  if not (okD and Damage.typeMultiplier and rows) then return true end
  local types = b.battlerTypes and b:battlerTypes(b.enemy) or b.enemy.types or {}
  return Damage.typeMultiplier(def.type, types, rows) ~= 0
end

-- fight, or with repeat=true fight turn after turn until the battle ends or
-- the `until` guard trips (your active Pokemon under N HP / N%, or it got a
-- status). Each turn is one line in `turns`.
function C.fight(req)
  req.cmd = req.cmd or "fight"
  if req["repeat"] ~= true then return fightOnce(req) end
  -- one learn spec for every turn (a list is consumed across them)
  req.learn_spec = req.learn_spec or P.learnSpec(req.learn)
  local guard = parseUntil(req["until"])
  local maxTurns = int(req.max_turns, 30, 1, 200, "max_turns")
  local turns, text = {}, {}
  local last, stoppedBy
  local lethalGuard = req.lethal_risk ~= false
  local threatInfo
  for i = 1, maxTurns do
    if P.timeUp() then stoppedBy = "time_budget" break end
    local before = A.battle(game())
    local hpBefore = before ~= json.null and before.player and before.player.hp or nil
    local monBefore = before ~= json.null and before.player and before.player.species or nil
    -- the enemy out now, by party slot and table identity (two Dragonair
    -- share a species)
    local enemyBefore = before ~= json.null and before.enemy and before.enemy.species or nil
    local slotBefore = before ~= json.null and before.enemy_slot or nil
    local stBefore = A.battleState(game())
    local monBeforeRef = stBefore and stBefore.battle and stBefore.battle.enemy
    -- the until guard is checked BEFORE acting too: already under the line
    -- (or already statused) means stop now, not after one more move
    -- lethal risk before acting: what the enemy out now can do this turn
    -- (its best move at the top roll, a hit seen earlier, damage over time)
    if lethalGuard and stBefore and before ~= json.null and before.player then
      local t, why = P.threat(stBefore)
      if t >= (before.player.hp or 0) and (before.player.hp or 0) > 0 then
        stoppedBy, threatInfo = "lethal_risk", why
        threatInfo.total = t
        break
      end
    end
    if before ~= json.null and before.player then
      local me0 = before.player
      if guard.kind == "hp" then
        local limit = guard.pct and (guard.n / 100) * (me0.max_hp or 0) or guard.n
        if (me0.hp or 0) < limit then stoppedBy = "hp_below" break end
      elseif guard.kind == "status" and me0.status ~= json.null and me0.status ~= nil then
        stoppedBy = "status" break
      end
    end
    local req1 = {}
    for k, v in pairs(req) do req1[k] = v end
    req1.no_fallback = req.move ~= nil
    local r = fightOnce(req1)
    last = r
    for _, line in ipairs(r.text or {}) do text[#text + 1] = line end
    local b = r.battle ~= json.null and r.battle or nil
    turns[#turns + 1] = { turn = i, move = r.chose and r.chose.move or json.null,
      you = b and hpText(b.player) or json.null, enemy = b and hpText(b.enemy) or json.null,
      text = table.concat(r.text or {}, " / ") }
    if r.stopped ~= "action" then stoppedBy = r.stopped break end
    local me = b and b.player
    -- a named move was chosen for the Pokemon that was out. The trainer's
    -- next Pokemon after a faint (the old one's table at 0 HP) is a plain
    -- send-out: carry on with the same move (the "change POKeMON?" offer is
    -- answered by `shift` in the battle loop, and stops only when asked),
    -- unless the new one is immune to it. A switch while the old one still
    -- stood is the trainer's choice: stop and choose again.
    local enemyNow = b and b.enemy and b.enemy.species
    local stNow = A.battleState(game())
    local refNow = stNow and stNow.battle and stNow.battle.enemy
    local switched = (enemyBefore and enemyNow and enemyNow ~= enemyBefore)
      or (slotBefore ~= nil and b and b.enemy_slot ~= nil and b.enemy_slot ~= json.null and b.enemy_slot ~= slotBefore)
      or (monBeforeRef ~= nil and refNow ~= nil and refNow ~= monBeforeRef)
    if req.move ~= nil and switched and b and b.enemy and (b.enemy.hp or 0) > 0 then
      local sentOut = monBeforeRef ~= nil and (monBeforeRef.hp or 0) <= 0
      local okI, slot = pcall(moveIndex, stNow, req.move, true)
      if not okI then slot = nil end  -- 0 PP or not on this Pokemon: the next turn says so
      if not sentOut then
        stoppedBy = "enemy_switched" break
      elseif slot and not moveHurts(stNow, slot) then
        stoppedBy = "enemy_switched"
        turns[#turns].note = ("%s cannot hurt %s (immune): choose again"):format(tostring(req.move), tostring(enemyNow))
        break
      end
      turns[#turns].sent_out = enemyNow
    end
    -- the damage your Pokemon took this turn (same Pokemon still out; act
    -- remembered it for P.threat, crits aside)
    local hit = (me and hpBefore and me.species == monBefore and hpBefore - (me.hp or 0)) or 0
    turns[#turns].hit_taken = hit > 0 and hit or 0
    if r.crit_taken then turns[#turns].crit_taken = true end
    if guard.kind == "status" and me and me.status ~= json.null and me.status ~= nil then
      stoppedBy = "status" break
    elseif guard.kind == "hp" and me then
      local limit = guard.pct and (guard.n / 100) * (me.max_hp or 0) or guard.n
      if (me.hp or 0) < limit then stoppedBy = "hp_below" break end
      -- one more hit like the last one would take you well past the line
      -- (under half of it): stop now. Chip damage that only just crosses it
      -- is left to the line itself, checked before the next move.
      if hit > 0 and not r.crit_taken and (me.hp or 0) - hit < limit / 2 then stoppedBy = "hp_below_next" break end
    end
    -- the next turn is judged by P.threat before acting (above): a normal
    -- hit at the top roll, not this turn's crit
    if i == maxTurns then stoppedBy = "max_turns" end
  end
  if not last then
    local r = P.brief()
    r.stopped_by, r.turns = stoppedBy, turns
    if threatInfo then r.threat = threatInfo end
    r.battle = A.battle(game())
    r.acted = false
    return r
  end
  last.turns = turns
  last.text = nil  -- every line is in turns[].text
  last.stopped_by = stoppedBy
  if threatInfo then last.threat = threatInfo end
  return last
end

-- RUN until it works or attempts run out (each failure costs a turn).
function P.runAway(opts)
  opts = opts or {}
  -- at the wild "Use next POKEMON?" after a faint, NO is the run
  -- (BattleState:answerUseNextMon(false) -> Battle:tryRun, core.asm:2614);
  -- a failed one says "Can't escape!" and opens the forced party list
  local st0 = A.battleState(game())
  if st0 then
    local w, detail = A.battleWaiting(game(), st0)
    if w == "yes_no" and detail == "use_next_mon" then
      A.battleSetYesNo(st0, false)
      tap("a", 2, 3)
      local stop, log, battle, wild = P.battleLoop({ on_faint = "stop", max_frames = opts.max_frames })
      return battleResult(stop, log, battle, wild, { acted = true,
        chose = { action = "run", at = "use_next_mon",
          escaped = stop == "ended" } })
    end
  end
  local attempts = opts.attempts or 1
  local all = {}
  local last
  for _ = 1, attempts do
    -- opts.guard (walks that run from wild battles): an escape that isn't
    -- sure (slower, e.g. paralyzed) gives the enemy a free hit when it
    -- fails. If that hit could knock the lead out, switch to the bench
    -- Pokemon that best survives it first, or stop with lethal_risk.
    if opts.guard then
      local st = A.battleState(game())
      local b = st and st.battle
      if b and b.player and b.enemy and b.wild then
        local okP, pSpd = pcall(b.effectiveSpeed, b, b.player)
        local okE, eSpd = pcall(b.effectiveSpeed, b, b.enemy)
        local sure = okP and okE and pSpd >= eSpd
        local t, info = P.threat(st)
        if not sure and t >= (b.player.hp or 0) then
          local pick, margin
          if not (b.switchLocked and b:switchLocked()) then
            for i, mon in ipairs(b.party or {}) do
              if i ~= b.playerIndex and not mon.isEgg and (mon.hp or 0) > 0 then
                local tt = P.threat(st, mon)
                -- the switch itself gives the enemy a free hit, and the run
                -- after it can fail too: one that survives only one hit is
                -- at the same risk a turn later (johto 505: Quilava, switched
                -- into a Raticate's Hyper Fang, fainted on the next failed run)
                if 2 * tt < mon.hp and (not margin or mon.hp - 2 * tt > margin) then pick, margin = i, mon.hp - 2 * tt end
              end
            end
          end
          local who = b.player.nickname or b.player.name or b.player.species
          if not pick then
            local r = battleResult("lethal_risk", all, nil, true, { acted = #all > 0, threat = info,
              note = ("%s (%s HP) could faint to the next hit (%s) if the run fails, and no one on the bench is safer: fight, use an item, or run"):format(
                tostring(who), tostring(b.player.hp), tostring(t)) })
            return r
          end
          local sw = C.switch({ slot = pick, max_frames = opts.max_frames })
          for _, line in ipairs(sw.text or {}) do all[#all + 1] = line end
          if sw.stopped ~= "action" then sw.text = all; return sw end
          last = sw
          last.guard_switch = { from = who, to = pick, threat = t }
        end
      end
    end
    local r = act({ max_frames = opts.max_frames }, function(st)
      if not (st.battle and st.battle.wild) then reject("battle_refused", "you can't run from a trainer battle") end
      if st.battle.switchLocked and st.battle:switchLocked() then
        reject("trapped", "you are trapped (Wrap, Bind, Mean Look...): running would only say \"Can't escape!\"; fight until it ends")
      end
      A.battleChooseMenu(st, "run")
      return { action = "run" }
    end)
    for _, line in ipairs(r.text or {}) do all[#all + 1] = line end
    if last and last.guard_switch then r.guard_switch = last.guard_switch end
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
  -- at the prompt after a faint ("Use next POKEMON?" / the forced list),
  -- answer it with this slot, then play on
  local st = A.battleState(game())
  if st then
    local w, detail = A.battleWaiting(game(), st)
    if (w == "yes_no" and (detail == "use_next_mon" or detail == "switch_offer"))
        or (w == "party" and (detail == "forced" or detail == "shift")) then
      if w == "yes_no" then
        A.battleSetYesNo(st, true)
        tap("a", 2, 3)
        for _ = 1, 60 do
          if A.partyMenu(game()) then break end
          wait(1)
        end
      end
      local menu = A.partyMenu(game())
      if not menu then reject("battle_refused", "the party list did not open") end
      local ok, why = A.partyMenuChoose(menu, slot)
      if not ok then reject("battle_refused", why) end
      wait(2)
      local opts = battleOpts(req)
      local stop, log, battle, wild, info = P.battleLoop(opts)
      local after = (detail == "switch_offer" or detail == "shift") and { after_offer = true } or { after_faint = true }
      after.switch_to = slot
      local extra = { acted = true, chose = after }
      for k, v in pairs(info or {}) do extra[k] = v end
      return battleResult(stop, log, battle, wild, extra)
    end
  end
  return act(req, function(st)
    if st.battle and st.battle.switchLocked and st.battle:switchLocked() then
      reject("trapped", "your Pokemon can't be recalled (Wrap, Bind, Mean Look...): fight, or use an item")
    end
    A.battleChooseMenu(st, "party")
    for _ = 1, 30 do
      if A.partyMenu(game()) then break end
      wait(1)
    end
    local menu = A.partyMenu(game())
    if not menu then reject("battle_refused", "the party list did not open") end
    local ok, why = A.partyMenuChoose(menu, slot)
    if not ok then reject("battle_refused", why) end
    -- a refusal ("can't be recalled", "already out") leaves the list up with
    -- its message: close it and say so, never leave it open
    wait(4)
    local still = A.partyMenu(game())
    if still then
      for _ = 1, 6 do
        local m = A.partyMenu(game())
        if not m then break end
        tap("b", 2, 6)
      end
      reject("battle_refused", "the switch was refused (the party list said no); the menu was closed")
    end
    return { switch_to = slot }
  end)
end

-- Use a bag item: in battle through the PACK's own path (a ball is thrown,
-- a potion asks for its target), outside battle through the field PACK
-- (Game2:usePartyItem) with the target chosen on the party list.
-- Move names as the text prints them ("PSYCHIC") and the game's move ids
-- ("PSYCHIC_M") are one move: both are matched on letters and digits only,
-- against the game's own move table (data.moves[id].name).
local function moveKey(s) return (tostring(s or ""):upper():gsub("[^%w]", "")) end
function P.moveIdOf(name)
  local key = moveKey(name)
  if key == "" then return nil end
  local moves = game().data and game().data.moves or {}
  for id, def in pairs(moves) do
    -- (the table also holds non-move entries: only id -> def rows count)
    if type(id) == "string" and type(def) == "table" and (moveKey(id) == key or moveKey(def.name) == key) then
      return id
    end
  end
  return nil
end

-- The party Pokemon a learn prompt is about, from its "X is trying to learn
-- Y." line (one candy use can level the whole party): slot, name and moves.
local function learnerOf(nick)
  if not nick then return nil end
  for i, mon in ipairs((game().save and game().save.party) or {}) do
    local name = mon.nickname or mon.name or mon.species
    if not mon.isEgg and moveKey(name) == moveKey(nick) then
      local moves = {}
      for _, mv in ipairs(mon.moves or {}) do moves[#moves + 1] = mv.id end
      return { slot = i, name = name, moves = moves }
    end
  end
  return nil
end

-- After a field level-up (a Rare Candy, the mod's cap candy): the stats box
-- and "learned X" lines, "delete an older move to make room for X?" (an
-- answer that is a move slot 1-4 says yes and drops that slot; "no" says no,
-- then yes to "stop learning X?"), the forget list, an evolution, and the
-- party list left open. A move with a free slot is learned by the game
-- itself (LearnMove: no question). Returns reason ("done", or "choice" with
-- the question when nothing answers it) and the pages read.
function P.playThroughLevelUps(learn)
  -- learn (from P.learnSpec): nil (stop at every "make room?" question: Gen
  -- 2 has no move relearner, so a declined move is gone for good), "no"
  -- (keep the four moves at every prompt), a list of answers used in order
  -- (slot or "no"; a slot 1-4 alone is a one-answer list), or { byId =
  -- { MOVE_ID = slot | "no" } } keyed by the move being learned. A list that
  -- runs out, or a move the table doesn't name, stops there (choice).
  local list, byId
  if type(learn) == "table" and learn.byId then byId = learn.byId
  elseif type(learn) == "table" then list = learn end  -- consumed in place
  local given = learn ~= nil
  local learning, nick, forgetSlot
  local pages = {}
  local function flat(t) return (tostring(t or ""):gsub("%s+", " ")) end
  local function noteLearning(p)
    local t = flat(p)
    local who, m = t:match("(%S+) is trying to learn (.-)%.")
    if m then learning, nick = m, who end
    m = t:match("[Mm]ake room for (.-)%?")
    if m then learning = m end
  end
  local function add(lst)
    for _, p in ipairs(lst or {}) do
      -- the question page comes back from both reads: keep it once
      if pages[#pages] ~= p then pages[#pages + 1] = p end
      noteLearning(p)
    end
  end
  -- the answer for the move being learned: a slot, "no", or nil (ask)
  local function answerFor()
    if learn == "no" then return "no" end
    if byId then
      local id = P.moveIdOf(learning)
      return id and byId[id] or nil
    end
    if list then return table.remove(list, 1) end
    return nil
  end
  local start = frame()
  while frame() - start < 6000 do
    if P.timeUp() then return "time_budget", pages end
    local g = game()
    if not A.busy(g) then return "done", pages end
    local top = A.top(g)
    local name = A.screenName(top)
    local d = A.dialogue(g)
    if d and d.page then noteLearning(d.page) end
    if A.forgetList(g) then
      local fl = A.forgetList(g)
      wait(2)
      -- a follow-up call with the forget list already open: its answer
      -- for the move being learned
      if not forgetSlot and given then
        local a = answerFor()
        forgetSlot = tonumber(a)
      end
      if forgetSlot and (fl.list or {})[forgetSlot] then fl:finish(forgetSlot) else fl:finish(nil) end
      forgetSlot = nil
      wait(6)
    elseif name == "src.ui.gen2.EvolutionAnim" then
      local ph = top.phase
      -- the animation draws its own lines: say what evolved
      if top.nick and top.newName and not top.__bridgeNoted then
        top.__bridgeNoted = true
        pages[#pages + 1] = ("%s is evolving into %s"):format(tostring(top.nick), tostring(top.newName))
      end
      if ph == "congrats" and not top.__bridgeDone then
        top.__bridgeDone = true
        pages[#pages + 1] = ("%s evolved into %s!"):format(tostring(top.nick), tostring(top.newName))
      elseif ph == "stopped" and not top.__bridgeDone then
        top.__bridgeDone = true
        pages[#pages + 1] = ("%s stopped evolving."):format(tostring(top.nick))
      end
      if ph == "stopped" or ph == "congrats" or ph == "learn" then tap("a", 2, 4) else wait(4) end
    elseif A.partyMenu(g) then
      local m = A.partyMenu(g)
      if m.itemResult then tap("a", 2, 4) else A.partyMenuCancel(m); wait(4) end
    elseif d and d.choice ~= json.null and d.choice and not d.choice.pending then
      local q = (d.page or table.concat(d.lines or {}, " ")):lower()
      local yes
      if q:find("make room") or q:find("forget") or q:find("delete") then
        local a = answerFor()
        if a == nil then
          if pages[#pages] ~= d.page then pages[#pages + 1] = d.page end
          local who = learnerOf(nick)
          local id = P.moveIdOf(learning)
          local note
          if byId and id then
            note = ("%s is not in the learn table: "):format(id)
          elseif list then
            note = "no learn answer left for this move: "
          else
            note = "a move wants a slot and the four are full (Gen 2 has no move relearner): "
          end
          note = note .. ("call level_to_cap again with learn {%s: <slot 1-4 to drop> or \"no\"} "
            .. "(it answers this open question), or answer it with advance_dialogue"):format(tostring(id or learning or "MOVE"))
          return "choice", pages, { learning = id or learning or json.null, mon = who or json.null, note = note }
        end
        local slot = tonumber(a)
        yes = slot ~= nil
        forgetSlot = slot
      elseif q:find("stop learning") then
        yes = forgetSlot == nil
      elseif q:find("nickname") then yes = false end
      if yes == nil then
        pages[#pages + 1] = d.page
        return "choice", pages
      end
      local r = P.advanceDialogue({ answers = { yes and "yes" or "no" }, max_presses = 4 })
      add(r.pages)
    elseif d then
      local r = P.advanceDialogue({ max_presses = 12 })
      add(r.pages)
      if r.reason == "done" then P.settle(60, 6) end
    else
      wait(2)
    end
  end
  return A.busy(game()) and "busy" or "done", pages
end

-- learn for a field level-up: nil (stop at a full-moveset question), "no",
-- a slot 1-4 (the first prompt only), a list of those (one per prompt, in
-- order), or {MOVE: slot | "no"} keyed by move id or name. A table key that
-- is no move rejects the call before anything is used (a typo used to
-- decline the move silently). A list is copied so a whole level_to_cap call
-- consumes one spec; use_item may be handed the spec itself (learn_spec).
function P.learnSpec(learn)
  if learn == nil or learn == json.null then return nil end
  if learn == false or (type(learn) == "string" and learn:lower() == "no") then return "no" end
  local function answer(v, what)
    if type(v) == "string" and v:lower() == "no" then return "no" end
    local n = tonumber(v)
    if n and n >= 1 and n <= 4 and n % 1 == 0 then return n end
    reject("bad_request", what .. " must be \"no\" or a move slot 1-4 (got " .. tostring(v) .. ")")
  end
  if type(learn) == "table" then
    if learn[1] ~= nil then
      local out = {}
      for i, v in ipairs(learn) do out[i] = answer(v, "learn list entries") end
      return out
    end
    local byId, unknown = {}, {}
    for k, v in pairs(learn) do
      local id = P.moveIdOf(k)
      if id then byId[id] = answer(v, "learn." .. tostring(k)) else unknown[#unknown + 1] = tostring(k) end
    end
    if #unknown > 0 then
      table.sort(unknown)
      reject("bad_request", "learn names no such move: " .. table.concat(unknown, ", ")
        .. " (keys are move ids or names as the game prints them, e.g. PSYCHIC_M or PSYCHIC)")
    end
    return { byId = byId }
  end
  local n = tonumber(learn)
  if not (n and n >= 1 and n <= 4) then reject("bad_request", "learn must be \"no\", a move slot 1-4, a list of those, or {MOVE: slot}") end
  -- one slot answers the first prompt only
  return { n }
end

function C.use_item(req)
  local item = type(req.item) == "string" and req.item:upper():gsub("[^%w_]", "_") or nil
  if not item then reject("bad_request", "use_item needs item (an item id like POTION or POKE_BALL)") end
  local target = req.target and int(req.target, nil, 1, 6, "target") or nil
  local g = game()
  if A.inventoryCount(g, item) <= 0 then
    reject("bad_request", "the bag has no " .. item)
  end
  -- a trainer that has spotted you: its walk-up and intro are read out by
  -- act (needBattle), then the item is used on the first turn
  if A.battleState(g) or A.battleStarting(g) or (A.busy(g) and spottedBy(g)) then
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
  local levelsBefore = {}
  for i, mon in ipairs(g.save.party or {}) do levelsBefore[i] = mon.level end
  -- the PACK's field arm first (World:useFieldItem: Escape Rope, Repel,
  -- Bicycle, Squirtbottle, Itemfinder, rods...); nil = not a field item
  local w = g.world
  if w and w.useFieldItem then
    local map0 = A.mapId(g)
    local okF, res = pcall(w.useFieldItem, w, item)
    if okF and res ~= nil then
      local out
      if res == "nowhere" then
        out = P.brief()
        out.item, out.used, out.ok, out.reason = item, 0, false, "refused"
        local env = w.map and w.map.def and w.map.def.environment
        if item == "ESCAPE_ROPE" then
          if env ~= "CAVE" and env ~= "DUNGEON" then
            out.note = ("an Escape Rope works only in a cave or dungeon; %s is %s"):format(tostring(map0), tostring(env))
          else
            out.note = "the Escape Rope has nowhere to go: no exit is remembered for this cave (the game has no last outdoor map or backup warp)"
          end
        else
          out.note = "\"OAK: This isn't the time to use that!\" (" .. item .. " can't be used here)"
        end
        return out
      end
      -- a queued field effect (the rope's warp, a repel's line): let it run
      local text = {}
      for _ = 1, 60 do
        if A.busy(game()) or A.mapId(game()) ~= map0 then break end
        wait(1)
      end
      for _ = 1, 4 do
        if not A.busy(game()) then break end
        local d = P.advanceDialogue({ max_presses = 10 })
        for _, p in ipairs(d.pages or {}) do text[#text + 1] = p end
        P.settle(300, 10)
      end
      out = P.brief()
      -- used: the item took effect (1); consumed: how many left the bag
      -- (0 for a key item such as the Bicycle)
      out.item, out.ok, out.text = item, true, text
      out.consumed = before - A.inventoryCount(game(), item)
      out.used = 1
      out.effect = type(res) == "string" and res or json.null
      if A.mapId(game()) ~= map0 then out.from_map = map0 end
      return out
    end
  end
  local mapBefore = A.mapId(g)
  local ok, why = A.fieldUseItem(g, item)
  if not ok then reject("item_refused", why or "the item cannot be used here") end
  -- an effect that queues its script or text (the RETURN WING's teleport,
  -- a refusal line) starts a few frames later: wait for it to begin
  for _ = 1, 45 do
    if A.busy(game()) or A.partyMenu(game()) or A.mapId(game()) ~= mapBefore then break end
    wait(1)
  end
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
  local why2, more, info2 = P.playThroughLevelUps(req.learn_spec or P.learnSpec(req.learn))
  for _, p in ipairs(more) do text[#text + 1] = p end
  P.settle(120, 6)
  local out = P.brief()
  out.item = item
  out.consumed = before - A.inventoryCount(game(), item)
  out.used = out.consumed
  if why2 ~= "done" then
    out.stopped = why2
    for k, v in pairs(info2 or {}) do out[k] = v end
  end
  out.text = text
  out.party = A.partyBrief(game())
  -- levels that moved (a Rare Candy, the mod's cap candy, which is a key
  -- item: used stays 0)
  local changed = {}
  for i, mon in ipairs(game().save.party or {}) do
    if levelsBefore[i] and mon.level ~= levelsBefore[i] then
      changed[#changed + 1] = { slot = i, from = levelsBefore[i], to = mon.level }
    end
  end
  if #changed > 0 then out.levels = changed end
  -- a key item that moves you (the mod's RETURN WING teleports to the safe
  -- respawn Center): let the warp land, and count the move as the effect
  for _ = 1, 600 do
    local g2 = game()
    if A.mapId(g2) ~= mapBefore and not A.mapLoading(g2) and not A.busy(g2) then break end
    if A.mapId(g2) == mapBefore and not A.busy(g2) and not A.moving(g2) then break end
    wait(1)
  end
  P.settle(200, 10)
  if A.mapId(game()) ~= mapBefore then
    out = P.brief()
    -- a key item that moved you (the RETURN WING): used, nothing consumed
    out.item, out.text, out.ok = item, text, true
    out.consumed = before - A.inventoryCount(game(), item)
    out.used = 1
    out.from_map = mapBefore
    out.party = A.partyBrief(game())
  elseif #changed > 0 and out.used == 0 then
    out.used = 1  -- a key item that levelled the party (the Super Candy)
  elseif out.used == 0 and A.exportsOf(game()) and item == A.exportsOf(game()).permarepelItem then
    -- the PERMAREPEL (ADR 0018) is a switch: used, nothing consumed
    out.used, out.ok, out.reason = 1, true, nil
    out.permarepel = A.exportsOf(game()).permarepel == true
  elseif out.used == 0 and #changed == 0 then
    out.ok = false
    if #text > 0 then
      -- the item said no (RETURN WING before a safe Center exists): its
      -- own words are in text
      out.reason = "refused"
    else
      out.note = item .. " did nothing here: it has no use outside battle on the field or on this Pokemon"
    end
  end
  local cap, on = A.levelCap(game())
  if cap then out.level_cap, out.level_cap_on = cap, on end
  return out
end

-- Swap two party slots through the real menus: START, POKEMON, the first
-- Pokemon, SWITCH, the second (PartyMenu:beginSwitch / finishSwitch, the
-- cart's SwitchPartyMons). Each cursor is set on the menu's own index and
-- confirmed with A, so the start menu's remembered row and MenuFade's dropped
-- inputs don't matter.
function C.swap_party(req)
  P.needReady()
  local a = int(req.a, nil, 1, 6, "a")
  local b = int(req.b, nil, 1, 6, "b")
  if not (a and b) then reject("bad_request", "swap_party needs a and b (party slots 1-6)") end
  local party = game().save.party or {}
  if not (party[a] and party[b]) then reject("bad_request", ("no Pokemon in slot %d or %d"):format(a, b)) end
  local monA, monB = party[a], party[b]
  if A.busy(game()) then reject("busy", "the game is busy (" .. tostring(A.busyReason(game())) .. ")") end
  local before = A.partyBrief(game())
  if a == b then local r = P.brief(); r.ok, r.party = true, before return r end
  local function waitFor(pred, n)
    for _ = 1, n or 90 do
      if pred() then return true end
      wait(1)
    end
    return pred()
  end
  local function topIs(name) return A.screenName(A.top(game())) == name end
  local function closeAll()
    for _ = 1, 8 do
      if not A.busy(game()) and not A.top(game()) then return end
      tap("b", 2, 10)
    end
  end
  tap("start", 2, 4)
  if not waitFor(function() return topIs("src.ui.gen2.StartMenu") end) then
    closeAll()
    reject("menu_failed", "the start menu did not open")
  end
  local sm = A.top(game())
  local row
  for i, it in ipairs(sm.items or {}) do if it.value == "pokemon" then row = i end end
  if not (row and sm.list) then closeAll(); reject("menu_failed", "no POKEMON row in the start menu") end
  waitFor(function() return false end, 12)  -- the menu's fade-in drops input
  sm.list.index = row
  tap("a", 2, 6)
  if not waitFor(function() return A.partyMenu(game()) ~= nil end, 120) then
    closeAll()
    reject("menu_failed", "the party list did not open")
  end
  local pm = A.partyMenu(game())
  waitFor(function() return false end, 12)
  pm.index = a
  tap("a", 2, 8)
  if not waitFor(function() return pm.submenu ~= nil end, 60) then closeAll(); reject("menu_failed", "no submenu for slot " .. a) end
  local srow
  for i, it in ipairs(pm.submenu.items or {}) do if it.id == "SWITCH" then srow = i end end
  if not srow then closeAll(); reject("menu_failed", "no SWITCH row") end
  pm.submenu.index = srow
  tap("a", 2, 8)
  if not waitFor(function() return pm.switchFrom ~= nil end, 60) then closeAll(); reject("menu_failed", "SWITCH did not start") end
  pm.index = b
  tap("a", 2, 10)
  waitFor(function() return pm.switchFrom == nil end, 60)
  wait(20)
  closeAll()
  P.settle(60, 6)
  local r = P.brief()
  r.party_before, r.party = before, A.partyBrief(game())
  local now = game().save.party or {}
  r.ok = now[a] == monB and now[b] == monA
  if not r.ok then r.note = "the slots did not swap; the menus were closed (try again, or press through the party list)" end
  return r
end

-- The mod's RETURN WING (exports.returnItem, ADR 0015): a key item that
-- Teleports to the mod's safe respawn Center, no heal, no money lost. It
-- refuses, with its own text, before a safe Center exists or when you are
-- already there.
function C.return_home(req)
  P.needReady()
  local e = A.exportsOf(game())
  local item = e and type(e.returnItem) == "string" and e.returnItem or "RETURN_WING"
  if A.inventoryCount(game(), item) <= 0 then
    reject("no_item", "the bag has no " .. item .. " (the mod gives one per save when the RETURN WING is on)")
  end
  local before = A.nextRespawn(game())
  local r = C.use_item({ item = item })
  r.to = before and before.map or json.null
  return r
end

-- The mod's level-cap candy (a reusable key item that levels the party to
-- the cap): its id is exports.levelCapItem when the mod names it, else the
-- bag item whose id has SUPER_RARE_CANDY in it.
local function capItem(g)
  local e = A.exportsOf(g)
  local named = e and type(e.levelCapItem) == "string" and e.levelCapItem or nil
  if named and A.inventoryCount(g, named) > 0 then return named end
  for id in pairs(A.inventory(g)) do
    if tostring(id):find("SUPER_RARE_CANDY", 1, true) then return id end
  end
  return named
end

-- Level the party to the cap with the mod's candy: use it (on each Pokemon
-- under the cap, if it asks for a target) until nobody below the cap is
-- left or it stops changing anything.
function C.level_to_cap(req)
  P.needReady()
  local g = game()
  local cap, on = A.levelCap(g)
  if not cap then reject("no_level_cap", "the mod publishes no level cap (exports.levelCap)") end
  if not on then reject("level_cap_off", "the level cap option is off") end
  local item = capItem(g)
  if not item or A.inventoryCount(g, item) <= 0 then
    reject("no_item", "the bag has no level-cap candy" .. (item and (" (" .. item .. ")") or ""))
  end
  local uses, text = {}, {}
  local stopped, stopInfo
  -- one answer spec for the whole call: a list is consumed prompt by prompt
  local learnSpec = P.learnSpec(req.learn)
  for _ = 1, 8 do
    -- a learn prompt or an evolution left open (by the last use, or by an
    -- earlier call that stopped on a question): answer it from this call's
    -- learn first, even when nobody is under the cap any more
    if A.busy(game()) then
      local why, more, info = P.playThroughLevelUps(learnSpec)
      for _, t in ipairs(more) do text[#text + 1] = t end
      if why ~= "done" then stopped, stopInfo = why, info break end
    end
    local below
    for i, mon in ipairs(game().save.party or {}) do
      if not below and not mon.isEgg and (mon.level or 0) < cap then below = i end
    end
    if not below then break end
    local r = C.use_item({ item = item, target = below, learn_spec = learnSpec })
    for _, t in ipairs(r.text or {}) do text[#text + 1] = t end
    uses[#uses + 1] = { target = below, levels = r.levels or json.null }
    if r.stopped then stopped, stopInfo = r.stopped, { learning = r.learning, mon = r.mon, note = r.note } break end
    if not r.levels then break end
  end
  local out = P.brief()
  out.item, out.uses, out.text, out.level_cap = item, uses, text, cap
  if stopped then
    out.stopped = stopped
    if stopInfo then out.learning, out.mon = stopInfo.learning, stopInfo.mon end
    if stopped == "choice" then
      out.note = (stopInfo and stopInfo.note) or
        "a question it has no answer for is up: answer it with advance_dialogue, then call level_to_cap again"
    end
  end
  local left = {}
  for i, mon in ipairs(game().save.party or {}) do
    if not mon.isEgg and (mon.level or 0) < cap then left[#left + 1] = i end
  end
  out.below_cap = left
  -- a question still open is not done, even with everyone at the cap
  out.ok = #left == 0 and not stopped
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
  local px0, py0 = px, py
  local startMap = A.mapId(g)
  -- a person who walks about (WANDER, WALK_*: the Rocket Hideout B2F
  -- password grunts, johto 505 and 606) is listed at their object row's
  -- cell (trainers_left, the map's objects) but stands wherever their last
  -- step took them: with nobody on (x, y), aim at the live cell of the
  -- object whose home cell it is, and follow them if they step away while
  -- you walk up (talk_to on the listed cell used to press A at thin air)
  local target = A.npcAt(g, x, y) or A.npcByHome(g, x, y)
  local listed = { x = x, y = y }
  local best, walked
  local noHop = not opts.allow_one_way
  for attempt = 1, 4 do
    if target and target.cellX then x, y = target.cellX, target.cellY end
    px, py = A.pos(game())
    local candidates = {}
    for _, dir in ipairs(A.DIRS) do
      -- opts.dirs: only these facings (a script that reads VAR_FACING, like
      -- Ilex Forest's Farfetch'd)
      if not opts.dirs or opts.dirs[dir] then
        local d = A.DELTA[dir]
        local ax, ay = x - d[1], y - d[2]
        candidates[#candidates + 1] = { x = ax, y = ay, dir = dir }
        if A.isCounter(map, ax, ay) then
          candidates[#candidates + 1] = { x = x - 2 * d[1], y = y - 2 * d[2], dir = dir, counter = true }
        end
      end
    end
    best = nil
    local oneWayOnly = false
    -- the walk's own field moves: with SURF usable, a cell on the water next
    -- to the target counts and the path may surf (Lake of Rage's Gyarados at
    -- (18,22) gave no_path while walk_to surfed there, johto 202)
    local fm = A.fieldMoveOpts(g)
    local function reachOpts(hop)
      return { noHop = hop, surf = fm.surf, waterfall = fm.waterfall, cut = fm.cut, whirlpool = fm.whirlpool }
    end
    for _, c in ipairs(candidates) do
      local here = c.x == px and c.y == py
      local onWater = (fm.surf or A.surfing(g)) and map:inBounds(c.x, c.y) and A.isWater(map, c.x, c.y)
        and not A.npcAt(g, c.x, c.y)
      if here or A.standable(g, c.x, c.y) or onWater then
        local path = here and {} or A.planPath(g, c.x, c.y, reachOpts(noHop))
        if not path and noHop and A.planPath(g, c.x, c.y, reachOpts(false)) then oneWayOnly = true end
        if path and (not best or #path < best.len) then
          best = { x = c.x, y = c.y, dir = c.dir, len = #path, counter = c.counter }
        end
      end
    end
    if not best then
      local r = P.brief()
      r.ok, r.reason, r.target = false, "no_path", { x = x, y = y }
      r.note = oneWayOnly
        and "the only way there drops down a one-way ledge; pass allow_one_way: true if you mean it"
        or "no reachable cell next to the target (or across a counter from it)"
      if oneWayOnly then r.reason = "one_way_only" end
      return r
    end
    if best.x ~= px or best.y ~= py then
      walked = P.walkTo(best.x, best.y, { on_encounter = opts.on_encounter, max_frames = opts.max_frames,
        no_hop = noHop, hp_guard = opts.hp_guard })
      local moved = target and (target.cellX ~= x or target.cellY ~= y) and not A.busy(game())
      if (not walked.ok or walked.reason ~= "arrived") and not (moved and attempt < 4
          and (walked.reason == "blocked" or walked.reason == "no_path" or walked.reason == "timeout")) then
        walked.talked = false
        return walked
      end
    end
    -- they stepped away while you walked up: go after them again
    if not (target and (target.cellX ~= x or target.cellY ~= y) and attempt < 4) then break end
  end
  P.face(best.dir)
  if A.phoneCall(game()) then P.advanceDialogue({ max_presses = 40 }) P.settle(120, 6) end
  local money0 = A.money(game())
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
  local money1 = A.money(game())
  if money0 and money1 and money1 ~= money0 then r.money_change = money1 - money0 end
  if opts.allow_one_way then
    local okh, can, after = pcall(function() local fx, fy = A.pos(game()) return P.route().healReachableAt(A.mapId(game()), fx, fy) end)
    local _, _, before = pcall(function() return P.route().healReachableAt(startMap, px0, py0) end)
    if okh and can == false then
      r.warn = { "after this walk no heal point is reachable without blacking out (a one-way drop was taken)" }
    elseif okh and after and before and after - before >= 4 then
      r.warn = { ("a one-way drop was taken: the nearest heal went from %d to %d hops"):format(
        math.floor(before + 0.5), math.floor(after + 0.5)) }
    end
  end
  r.talked_to = { x = x, y = y, from = { x = best.x, y = best.y }, facing = best.dir, across_counter = best.counter or false }
  if listed.x ~= x or listed.y ~= y then r.talked_to.listed = listed end
  return r
end

function C.talk_to(req)
  local x = int(req.x, nil, 0, 4095, "x")
  local y = int(req.y, nil, 0, 4095, "y")
  if x == nil or y == nil then reject("bad_request", "talk_to needs x and y") end
  if req.answers ~= nil and type(req.answers) ~= "table" then reject("bad_request", "answers must be a list") end
  return P.talkTo(x, y, { answers = req.answers, on_encounter = req.on_encounter,
    allow_one_way = req.allow_one_way == true,
    max_presses = req.max_presses and int(req.max_presses, 40, 1, 500, "max_presses") })
end

-- ------------------------------------------------------------------ services

-- Full heal at this map's heal point (a Pokemon Center nurse, Elm's lab
-- machine, the Route 26 heal house): talk to it, answer YES, read the flow.
function C.heal(req)
  P.needReady()
  local g = game()
  -- the heal point here: a nurse, Elm's machine or the Route 26 heal house
  local function spotHere()
    local n = A.npcBySprite(game(), "SPRITE_NURSE")
    if n then return { x = n.cellX, y = n.cellY, kind = "nurse" } end
    local ok, h = pcall(function() return P.route().healSpotOn(A.mapId(game())) end)
    if ok and h then
      if h.kind == "heal_house" then
        local npc = A.npcAt(game(), h.x, h.y)
        if npc then return { x = npc.cellX, y = npc.cellY, kind = h.kind } end
      end
      return { x = h.x, y = h.y, kind = h.kind }
    end
    return nil
  end
  local nurse = spotHere()
  local trip
  local cured = {}
  if not nurse and req and req.go == true then
    -- travel to the nearest Pokemon Center first (route.lua, nearest). When
    -- poison is about to faint someone on the way, spend a cure or a potion
    -- from the bag and go on; with none, go on regardless (standing still
    -- does not cure it either).
    -- first: does healing strand you? (no heal point you can come back to
    -- this map from) Stop and say so, unless anyway = true
    local okp, plan0 = pcall(P.route().plan, { nearest = req.centers_only and "POKECENTER" or "HEAL" }, { brief = false })
    if okp and plan0 and plan0.reason == "in_league" then
      -- a member's room: the door behind is sealed and leaving ends the
      -- league run, so no trip and no RETURN WING hint (route.lua)
      local r = P.brief()
      r.healed, r.ok, r.reason, r.note = false, false, "in_league", plan0.note
      return r
    end
    if okp and plan0 and plan0.no_return and req.anyway ~= true then
      local r = P.brief()
      r.healed, r.ok, r.reason = false, false, "no_return"
      r.note = tostring(plan0.note_heal) .. ". Call heal({go:true, anyway:true}) to go there regardless."
      r.heal_point = plan0.to_map
      r.respawn_returns = plan0.respawn_returns
      return r
    end
    -- an unbeaten trainer whose sight the walk cannot steer round (the
    -- plan's per-hop `trainers`, route.lua trainersOnWalk) means a battle
    -- on the way to the heal: say so before going (johto 505 blacked out
    -- to Sailor Kent on a heal walk from Olivine Lighthouse 5F), unless
    -- anyway = true
    if okp and plan0 and plan0.ok and req.anyway ~= true then
      local seen = {}
      for i, st in ipairs(plan0.steps or {}) do
        for _, t in ipairs(st.trainers or {}) do
          seen[#seen + 1] = { map = st.from_map, x = t.x, y = t.y, name = t.name, party_levels = t.party_levels,
            facing = t.facing, hop = i }
        end
      end
      if #seen > 0 then
        local r = P.brief()
        r.healed, r.ok, r.reason = false, false, "trainers_on_way"
        r.trainers = seen
        r.heal_point = plan0.to_map
        local names = {}
        for _, t in ipairs(seen) do names[#names + 1] = ("%s (%s %d,%d)"):format(tostring(t.name), t.map, t.x, t.y) end
        r.note = "the walk to " .. tostring(plan0.to_map) .. " cannot avoid the sight of " .. table.concat(names, ", ")
          .. ": heal with items first, beat them, or call heal({go:true, anyway:true}) to go regardless"
        return r
      end
    end
    local guard = 5
    for _ = 1, 8 do
      trip = P.route().travel({ nearest = req.centers_only and "POKECENTER" or "HEAL" }, {
        on_encounter = req.on_encounter or "run", hp_guard = guard, max_hops = 60 })
      if trip.reason ~= "hp_low" then break end
      local slot = trip.hp_low.slot
      local used
      -- close enough to make it on the HP left (poison takes 1 HP every 4
      -- steps)? Then spend nothing and go on without the guard
      local hpLeft = trip.hp_low.hp or 0
      -- the whole walk left, hop by hop, on the logic's cells (the old guess,
      -- the first exit + 12 and only within one hop, spent Potions next door)
      local okS, stepsLeft = pcall(P.route().stepsToHeal, req.centers_only and "POKECENTER" or "HEAL")
      if not okS then stepsLeft = nil end
      if stepsLeft and stepsLeft * 1 < (hpLeft - 1) * 4 then
        cured[#cured + 1] = "none needed (" .. stepsLeft .. " steps left on " .. hpLeft .. " HP)"
        guard = 0
        goto again
      end
      for _, item in ipairs({ "ANTIDOTE", "FULL_HEAL", "POTION", "SUPER_POTION", "HYPER_POTION", "FULL_RESTORE" }) do
        if A.inventoryCount(game(), item) > 0 then
          local ok = pcall(C.use_item, { item = item, target = slot })
          if ok then used = item break end
        end
      end
      cured[#cured + 1] = used or "none"
      if not used then guard = 0 end
      ::again::
    end
    if not trip.ok then
      trip.healed = false
      trip.note = "could not reach a Pokemon Center: " .. tostring(trip.reason)
      -- the RETURN WING goes to the safe Center (no battle, no money lost):
      -- the obvious way when the walk is blocked by a puzzle or a pocket
      local ex = A.exportsOf(game())
      local wing = ex and type(ex.returnItem) == "string" and ex.returnItem or nil
      local blocked = trip.reason ~= "battle" and trip.reason ~= "trainer" and trip.reason ~= "time_budget"
        and trip.reason ~= "interrupted" and trip.reason ~= "trapped"
      if blocked and wing and A.inventoryCount(game(), wing) > 0 then
        local nr = A.nextRespawn(game())
        if nr and nr.source == "last safe Center" and nr.map ~= A.mapId(game()) then
          trip.hint = "return_home"
          trip.note = trip.note .. "; the " .. wing .. " takes you to " .. tostring(nr.map) .. ": return_home, then heal"
        end
      end
      return trip
    end
    g = game()
    nurse = spotHere()
  end
  if not nurse then
    reject("no_nurse", "no heal point on " .. tostring(A.mapId(g))
      .. "; heal works at a Pokemon Center nurse, Elm's lab machine or the Route 26 heal house (or pass go=true)")
  end
  local before = A.partyBrief(g)
  -- the last steps to the counter never stop on the poison guard
  local r = P.talkTo(nurse.x, nurse.y, { answers = { "yes", "yes" }, max_presses = 30, allow_one_way = true, hp_guard = 0 })
  r.heal_point = nurse.kind
  if r.reason == "choice" or r.reason == "max_presses" or r.reason == "timeout" then
    -- more prompts than expected: keep going, still saying yes
    local more = P.advanceDialogue({ answers = { "yes", "yes" }, max_presses = 20 })
    for _, p in ipairs(more.pages or {}) do r.pages[#r.pages + 1] = p end
    r.reason = more.reason
  end
  local function allHealed()
    local party = (game().save and game().save.party) or {}
    local ok = #party > 0
    for _, mon in ipairs(party) do
      if not mon.isEgg and (mon.hp or 0) < (mon.maxHp or 0) then ok = false end
    end
    return ok
  end
  if not allHealed() and r.reason ~= "done" then
    -- something got in the way of the talk (a poison message, a call on the
    -- last step): clear it and try the heal point once more
    if A.busy(game()) then P.advanceDialogue({ max_presses = 20 }) end
    P.settle(120, 8)
    local r2 = P.talkTo(nurse.x, nurse.y, { answers = { "yes", "yes" }, max_presses = 30, allow_one_way = true, hp_guard = 0 })
    for _, p in ipairs(r2.pages or {}) do r.pages = r.pages or {}; r.pages[#r.pages + 1] = p end
    r.reason, r.retried = r2.reason, true
  end
  local healed = allHealed()
  r.healed = healed
  r.party_before, r.party = before, A.partyBrief(game())
  if trip then r.travel = { hops = #(trip.hops_done or {}), map = trip.map, used_on_the_way = cured } end
  -- whiteout respawn: the mod says which Centers a whiteout can land at
  -- (exports.safeCenters); healing elsewhere does not move the landing
  local ex = A.routeInputs(game()).exports
  if ex then
    local safe = ex.safeCenters or ex.safe_centers
    local here = A.mapId(game())
    if type(safe) == "table" and nurse.kind == "nurse" then
      local ok = safe[here] == true
      for _, m in ipairs(safe) do if m == here then ok = true end end
      if not ok then
        r.warn = r.warn or {}
        r.warn[#r.warn + 1] = ("healing at %s does not move your whiteout respawn (not one of the mod's safe Centers)")
          :format(here)
      end
    end
    -- where the NEXT whiteout lands (the last one is history)
    local nr = A.nextRespawn(game())
    if nr then r.respawn = nr.map; r.respawn_at = nr end
    if ex.lastWhiteout then r.last_whiteout = ex.lastWhiteout end
  end
  return r
end

-- Buy `count` of `item` from the clerk on this map (opens the mart if it is
-- not open yet). Drives src/ui/gen2/MartMenu.lua: top menu BUY, the row, the
-- quantity, YES on the price, then out.
-- buy with no clerk named, on a map with several (Goldenrod Dept Store
-- 2F): try each clerk, nearest first, until one sells the item.
local baseBuy
local function buyAnyClerk(req)
  local g = game()
  if A.mart(g) or (req.x ~= nil and req.y ~= nil) then return baseBuy(req) end
  local clerks = {}
  for _, npc in ipairs((g.world and g.world.npcs) or {}) do
    local sp = npc.def and npc.def.sprite
    if (sp == "SPRITE_CLERK" or sp == "SPRITE_PHARMACIST") and not npc.hidden then clerks[#clerks + 1] = npc end
  end
  if #clerks <= 1 then return baseBuy(req) end
  local px, py = A.pos(g)
  table.sort(clerks, function(a, b)
    return math.abs(a.cellX - px) + math.abs(a.cellY - py) < math.abs(b.cellX - px) + math.abs(b.cellY - py)
  end)
  local tried, last = {}, nil
  for _, c in ipairs(clerks) do
    local r2 = {}
    for k, v in pairs(req) do r2[k] = v end
    r2.x, r2.y = c.cellX, c.cellY
    last = baseBuy(r2)
    tried[#tried + 1] = { x = c.cellX, y = c.cellY, problem = last.problem or json.null }
    if not (last.problem and tostring(last.problem):find("does not sell")) then break end
    P.settle(120, 8)
  end
  last.clerks_tried = tried
  return last
end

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
P.route = route

local function routeTarget(req)
  if req.nearest ~= nil then
    if req.nearest ~= "POKECENTER" and req.nearest ~= "HEAL" then
      reject("bad_request", "nearest is POKECENTER (nurses) or HEAL (any heal point: Centers, Elm's machine, the Route 26 heal house)")
    end
    return { nearest = req.nearest }
  end
  if type(req.map) == "string" then
    return { map = req.map, x = req.x and int(req.x, nil, 0, 4095, "x"), y = req.y and int(req.y, nil, 0, 4095, "y") }
  end
  if type(req.key_area) == "string" then return { key_area = req.key_area } end
  reject("bad_request", "give map (a map id like AZALEA_TOWN) or key_area (a logic key area id like BUGSY)")
end

baseBuy = C.buy
C.buy = buyAnyClerk

-- The mod's "!" markers on this map (exports.markers holds the current
-- map's only), nearest first by walking steps; kind filters.
function P.nearestMarkers(kind)
  local g = game()
  local list, published = A.markers(g)
  local out = {}
  for _, m in ipairs(list) do
    if not kind or m.kind == kind then
      local path = A.planPath(g, m.x, m.y, { surf = A.fieldMoveUser(g, "SURF") ~= nil })
      m.steps = path and #path or json.null
      out[#out + 1] = m
    end
  end
  table.sort(out, function(a, b)
    local sa = a.steps == json.null and math.huge or a.steps
    local sb = b.steps == json.null and math.huge or b.steps
    return sa < sb
  end)
  return { map = A.mapId(g), markers = out, count = #out,
    published = published or false,
    note = not published and "the mod publishes no markers (exports.markers)" or json.null }
end

function C.route_to(req)
  P.needReady()
  if req.trainers_left == true then
    return route().trainersLeft({ assume = req.assume, limit = req.limit and int(req.limit, 40, 1, 500, "limit") or nil,
      map = type(req.map) == "string" and req.map or nil })
  end
  if req.catch ~= nil or req.learner ~= nil or req.wild_here == true then
    return route().catchFinder({ catch = req.catch, learner = req.learner, wild_here = req.wild_here == true,
      assume = req.assume, limit = req.limit and int(req.limit, 20, 1, 500, "limit") or nil })
  end
  if req.nearest == "MARKER" or req.marker ~= nil then
    return P.nearestMarkers(type(req.marker) == "string" and req.marker or nil)
  end
  if req.avoid ~= nil and type(req.avoid) ~= "table" then reject("bad_request", "avoid is a list of map ids") end
  local plan = route().plan(routeTarget(req), { assume = req.assume, avoid_wild = req.avoid_wild, brief = req.brief == true,
    avoid = req.avoid, fly = req.fly })
  -- the nearest heal point: the walk's length in steps too (what a poisoned
  -- Pokemon pays: 1 HP every 4 steps), as heal({go}) measures it
  if plan.ok and (req.nearest == "HEAL" or req.nearest == "POKECENTER") and not req.assume and not req.avoid then
    local ok, n = pcall(route().stepsToHeal, req.nearest)
    if ok and n then plan.walk_steps = n end
  end
  return plan
end

function C.travel_to(req)
  P.needReady()
  return route().travel(routeTarget(req), {
    assume = req.assume,
    avoid = type(req.avoid) == "table" and req.avoid or nil,
    on_encounter = req.on_encounter or "stop",
    max_hops = int(req.max_hops, 50, 1, 500, "max_hops"),
    hp_guard = req.hp_guard and int(req.hp_guard, 5, 0, 999, "hp_guard") or nil,
    ignore_puzzles = req.ignore_puzzles == true,
    auto_scenes = req.auto_scenes ~= false,
    fly = req.fly,
  })
end

-- ------------------------------------------------------------------ state

-- get_state's nearby_trainers with the levels the mod will really field
-- (logic.lua trainerPreview); vanilla_levels kept beside them.
local baseState = C.state
function C.state(req)
  local s = baseState(req)
  local list, infos = A.trainers(game())
  for i, t in ipairs(list) do
    local pv = P.logic.trainerPreview(infos[i] or nil)
    t.party_levels = pv.levels
    t.vanilla_levels = pv.vanilla_levels
    t.scaled = pv.scaled
    if pv.species then t.party_species = pv.species end
  end
  s.nearby_trainers = list
  return s
end

-- ------------------------------------------------------------------ puzzles

-- Solve the open Ruins of Alph slider (src/ui/gen2/UnownPuzzle.lua) through
-- its own inputs: cursor presses along UnownPuzzle.moveCursor's moves, A to
-- pick up and put down. Each panel goes to its solved cell in turn (the dealt
-- panels start on the ring, so their cells are free); a stray panel on a
-- target is parked on a free ring cell first. With the puzzle not open yet,
-- it talks to the panel at (x, y), default (3, 2) in a chamber
-- (RuinsOfAlph*Chamber.asm: bg_event 3, 2, BGEVENT_UP, the puzzle script).
function C.solve_puzzle(req)
  P.needReady()
  local presses = 0
  local opened
  if not A.puzzle(game()) then
    local x = req.x and int(req.x, nil, 0, 4095, "x")
    local y = req.y and int(req.y, nil, 0, 4095, "y")
    if not x and tostring(A.mapId(game())):match("^RUINS_OF_ALPH_.*_CHAMBER$") then x, y = 3, 2 end
    if not x then reject("no_puzzle", "no puzzle is open; talk_to its panel or pass x, y") end
    opened = P.talkTo(x, y, { max_presses = 10 })
    for _ = 1, 120 do
      if A.puzzle(game()) then break end
      wait(1)
    end
  end
  local pz = A.puzzle(game())
  if not pz then
    local r = opened or P.brief()
    r.ok, r.reason = false, "no_puzzle"
    return r
  end
  local solvedLayout = A.puzzleSolved()
  local target = {}
  for cell = 0, 35 do
    local p = solvedLayout[cell + 1]
    if p and p > 0 then target[p] = cell end
  end
  local function path(from, to)
    if from == to then return {} end
    local prev, q, head = { [from] = false }, { from }, 1
    while head <= #q do
      local c = q[head]
      head = head + 1
      for _, d in ipairs(A.DIRS) do
        local n = A.puzzleMove(c, d)
        if n and prev[n] == nil then
          prev[n] = { c, d }
          if n == to then
            local out, k = {}, n
            while prev[k] do table.insert(out, 1, prev[k][2]); k = prev[k][1] end
            return out
          end
          q[#q + 1] = n
        end
      end
    end
    return nil
  end
  local function goTo(cell)
    for _ = 1, 3 do
      if pz.cursor == cell then return true end
      for _, d in ipairs(path(pz.cursor, cell) or {}) do
        tap(d, 1, 3)
        presses = presses + 1
      end
    end
    return pz.cursor == cell
  end
  local function pressA()
    tap("a", 1, 4)
    presses = presses + 1
  end
  local isTarget = {}
  for _, c in pairs(target) do isTarget[c] = true end
  local function freeRing()
    for cell = 0, 35 do
      if not isTarget[cell] and (pz.pieces[cell + 1] or 0) == 0 and path(pz.cursor, cell) then return cell end
    end
  end
  if pz.holding then goTo(freeRing()); pressA() end
  for p = 1, 16 do
    if pz.solved then break end
    local t = target[p]
    if pz.pieces[t + 1] ~= p then
      if (pz.pieces[t + 1] or 0) ~= 0 then
        goTo(t); pressA(); goTo(freeRing()); pressA()
      end
      local c
      for cell = 0, 35 do if pz.pieces[cell + 1] == p then c = cell end end
      if c then goTo(c); pressA(); goTo(t); pressA() end
    end
  end
  local solved = pz.solved == true
  if solved then
    for _ = 1, 30 do
      if pz.waiting then break end
      wait(1)
    end
    pressA()  -- the solved fanfare waits for A/B, then the script runs on
  end
  wait(20)
  local after = A.busy(game()) and P.advanceDialogue({ max_presses = 20 }) or nil
  P.settle(300, 12)
  local r = P.brief()
  r.ok, r.solved, r.presses = solved, solved, presses
  r.pages = after and after.pages or {}
  return r
end

-- ------------------------------------------------------------------ grind

-- Two neighbouring encounter cells near the player on this map, or nil.
-- (Only cells reachable from here on foot count: a map like Route 42 has
-- grass in pockets the walk cannot get to.) kinds: { land, water } to keep
-- only grass / cave floor or only surfing water (pace after one species);
-- nil = both, water only when SURF is usable.
local function grindPair(kinds)
  local g = game()
  local surf = A.fieldMoveUser(g, "SURF") ~= nil or A.surfing(g)
  local reach = A.reachable(g, { surf = surf })
  local map = A.map(g)
  local cells, set = {}, {}
  for _, c in ipairs(A.encounterCells(g, { water = surf })) do
    local k = c.y * 4096 + c.x
    local wet = A.isWater(map, c.x, c.y)
    local keep = not kinds or (wet and kinds.water) or (not wet and kinds.land)
    if reach[k] and keep then cells[#cells + 1] = c; set[k] = c end
  end
  local px, py = A.pos(g)
  table.sort(cells, function(a, b)
    return math.abs(a.x - px) + math.abs(a.y - py) < math.abs(b.x - px) + math.abs(b.y - py)
  end)
  for _, c in ipairs(cells) do
    for _, d in ipairs({ { 1, 0 }, { 0, 1 }, { -1, 0 }, { 0, -1 } }) do
      local n = set[(c.y + d[2]) * 4096 + c.x + d[1]]
      if n and not A.npcAt(g, c.x, c.y) and not A.npcAt(g, n.x, n.y) then return c, n end
    end
  end
  return nil
end

-- Has the party any damaging move with PP left?
local function attackPpLeft()
  local g = game()
  local defs = g.data and g.data.moves or {}
  for _, mon in ipairs((g.save and g.save.party) or {}) do
    if not mon.isEgg and (mon.hp or 0) > 0 then
      for _, mv in ipairs(mon.moves or {}) do
        local def = defs[mv.id]
        -- a move the default picker would use: Selfdestruct / Explosion and
        -- OHKO moves never count (grind would only run from every battle)
        if (mv.pp or 0) > 0 and def and (def.power or 0) > 0
            and def.effect ~= "EFFECT_SELFDESTRUCT" and def.effect ~= "EFFECT_OHKO" then return true end
      end
    end
  end
  return false
end

local function lead()
  local party = (game().save and game().save.party) or {}
  for _, mon in ipairs(party) do
    if not mon.isEgg and (mon.hp or 0) > 0 then return mon end
  end
  return party[1]
end

-- Walk back and forth on encounter cells (on this map, else the nearest
-- encounter area), fight every wild battle (fight repeat; run when your
-- Pokemon drops under flee_below %), heal at the nearest Pokemon Center when
-- the lead drops under heal_below % (heal = false: stop instead), until the
-- lead reaches until_level or `battles` battles are done.
-- Every party Pokemon (Eggs aside) at the mod's level cap, with the cap on.
local function allAtCap()
  local capped, cap, on = A.atCap(game())
  if not (cap and on) then return false end
  local any = false
  for i, mon in ipairs(game().save.party or {}) do
    if not mon.isEgg then
      any = true
      if not capped[i] then return false end
    end
  end
  return any
end

function C.grind(req)
  P.needReady()
  local untilLevel = req.until_level and int(req.until_level, nil, 2, 100, "until_level") or nil
  local maxBattles = int(req.battles, untilLevel and 30 or 5, 1, 500, "battles")
  -- frame budget for the whole grind (60 per second of game time)
  local maxFrames = int(req.max_frames, 600000, 1000, 6000000, "max_frames")
  local healBelow = int(req.heal_below, 35, 0, 100, "heal_below") / 100
  local fleeBelow = int(req.flee_below, 25, 0, 100, "flee_below")
  -- one learn spec for the whole grind (a list answers prompts in order
  -- across battles); an unknown move key is refused before any walking
  local learnSpec = P.learnSpec(req.learn)
  local allowHeal = req.heal ~= false
  local startLevel = lead() and lead().level
  local battles, heals = {}, 0
  local area = A.mapId(game())
  local function finish(reason, extra)
    local r = P.brief()
    r.reason = reason
    r.battles = battles
    r.heals = heals
    r.area = area
    r.level_before, r.level_after = startLevel, lead() and lead().level
    r.level_band = P.logic.wildBand()
    for k, v in pairs(extra or {}) do r[k] = v end
    return r
  end
  local healFail
  local function healTrip()
    if not allowHeal then return false end
    local h = C.heal({ go = true })
    -- (a trip that would not go, trainers_on_way or no_return, says why)
    if not h.healed then healFail = { reason = h.reason, note = h.note, trainers = h.trainers } return false end
    heals = heals + 1
    local back = P.route().travel({ map = area }, { on_encounter = "run", hp_guard = 0 })
    return back.ok
  end
  if allAtCap() then return finish("at_cap", { level_cap = (A.levelCap(game())) }) end
  local a, b = grindPair()
  if not a then
    local t = P.route().travel({ nearest = "WILD" }, { on_encounter = "stop" })
    if not t.ok and t.reason ~= "battle" then return finish("no_area", { travel = t }) end
    area = A.mapId(game())
    a, b = grindPair()
    if not a and not A.battleState(game()) then return finish("no_area") end
  end
  local toggle = false
  local frames0 = frame()
  local stuck = 0
  while #battles < maxBattles do
    if P.timeUp() then return finish("time_budget") end
    if stuck > 6 then return finish("stuck", { busy_reason = A.busyReason(game()) or json.null }) end
    if untilLevel and lead() and lead().level >= untilLevel then return finish("level_reached") end
    -- the mod's level cap: nobody can gain a level, so battles are wasted
    if allAtCap() then return finish("at_cap", { level_cap = (A.levelCap(game())) }) end
    if frame() - frames0 > maxFrames then return finish("max_frames") end
    local mon = lead()
    if not mon then return finish("no_pokemon") end
    local noPp = not attackPpLeft()
    if (mon.hp or 0) < healBelow * (mon.maxHp or 1) or P.hpLow(5) or noPp then
      if not healTrip() then return finish(noPp and "pp_empty" or "hp_low", { heal = healFail }) end
      a, b = grindPair()
      if not a then return finish("lost_area") end
    end
    if A.battleState(game()) or A.battleStarting(game()) then
      P.awaitBattle()
      local st = A.battleState(game())
      local enemy = A.battle(game()).enemy
      local wild = st and st.battle and st.battle.wild
      local r = C.fight({ ["repeat"] = true, ["until"] = "hp_below:" .. fleeBelow .. "%", learn_spec = learnSpec,
        on_faint = "next", cmd = "grind" })
      local entry = { species = enemy and enemy.species, level = enemy and enemy.level, wild = wild == true,
        turns = #(r.turns or {}), outcome = r.outcome }
      local ranFrom = false
      if (r.stopped == "action" or r.stopped == "no_effective_move") and wild then
        -- low on HP (the until guard), or nothing that can hurt it (a Ghost
        -- against Normal moves, or only Selfdestruct left with PP)
        local why = r.stopped == "no_effective_move" and "nothing can hurt it" or
          (r.stopped_by == "hp_below" or r.stopped_by == "hp_below_next") and "low HP"
          or r.stopped_by == "lethal_risk" and "its next hit could faint you"
          or tostring(r.stopped_by or r.stopped)
        local run = P.runAway({ attempts = 5, guard = true })
        entry.outcome = run.outcome == "run" and ("ran (" .. why .. ")") or run.outcome
        entry.note = r.stopped == "no_effective_move" and r.note or run.note
        entry.guard_switch = run.guard_switch
        ranFrom = run.outcome == "run" or run.stopped == "ended"
      end
      battles[#battles + 1] = entry
      if entry.outcome == "lose" then return finish("lost") end
      if r.stopped == "time_budget" or r.stopped_by == "time_budget" then
        return finish("time_budget", { battle = A.battle(game()) })
      end
      if r.stopped == "choice" and r.learning then
        -- a full moveset's question nothing in learn answers (P.battleLoop)
        return finish("choice", { battle = A.battle(game()), stopped = r.stopped, learning = r.learning,
          mon = r.mon, note = r.note })
      end
      if r.stopped ~= "action" and r.stopped ~= "ended" and not ranFrom then
        return finish("battle_needs_you", { battle = A.battle(game()), stopped = r.stopped, note = r.note or json.null })
      end
      P.settle(300, 8)
      if A.busy(game()) and not A.battleState(game()) then
        local d = P.advanceDialogue({ max_presses = 20 })
        if d.reason == "choice" or d.reason == "screen" then
          return finish(d.reason, { dialogue = d.pages, screen = A.screen(game()) })
        end
      end
    else
      toggle = not toggle
      local goal = toggle and a or b
      local w = P.walkTo(goal.x, goal.y, { max_frames = 600, hp_guard = 0 })
      if w.reason == "trainer" or w.reason == "interrupted" then
        if A.busy(game()) and not A.battleState(game()) then
          -- an Egg hatching, a phone call, a scene: read it (safe answers);
          -- a question with no safe answer ends the grind, never loops
          local d = P.advanceDialogue({ max_presses = 30 })
          if d.reason == "choice" or d.reason == "screen" then
            return finish(d.reason, { dialogue = d.pages, screen = A.screen(game()) })
          end
          if A.busy(game()) and not A.battleState(game()) then stuck = stuck + 1 else stuck = 0 end
        end
      elseif w.reason == "no_path" or w.reason == "blocked" or w.reason == "map_changed" then
        a, b = grindPair()
        if not a then return finish("lost_area", { walk = w }) end
      end
    end
  end
  return finish("battles_done")
end

-- Which encounter cells can hold the species wanted on `map`, from the
-- game's own tables (data.gen2Encounters: `grass` per time of day, which
-- covers cave floors too, and `water` for surfing): { land, water }, or nil
-- when no species is named or the tables don't list it here (then any
-- cell). Route 27 lists Dodrio in grass only, so pacing its water once SURF
-- was usable ran 20 Tentacruel (johto 303).
function P.encounterKinds(enc, map, want)
  if not (want and next(want) and enc) then return nil end
  local function lists(slots)
    for _, sl in ipairs(slots or {}) do
      if type(sl) == "table" and sl.species and want[tostring(sl.species):upper()] then return true end
    end
    return false
  end
  local land, water = false, false
  local grass = enc.grass and enc.grass[map]
  for _, slots in pairs((grass and grass.slots) or {}) do
    if lists(slots) then land = true end
  end
  local sea = enc.water and enc.water[map]
  if sea and lists(sea.slots) then water = true end
  if not land and not water then return nil end
  return { land = land, water = water }
end

-- What pace stops for, under level scaling. A wild Pokemon is rolled in the
-- band and fitted to that level (Scaling.wild -> Scaling.fitSpecies: it
-- evolves while one level-up evolution is due), so on Route 38 at 6 badges
-- every Magnemite the table lists is a Magneton L35-37, and
-- pace({species: "MAGNEMITE"}) ran from four of them (johto 606).
-- want: { SPECIES = true }; band: { min, max } (A.levelBand), or nil with
-- scaling off; tables: the species this map's encounter tables list.
-- Returns match (want plus the forms each wanted species takes in the
-- band), cells (match plus the table species that grow into a wanted one:
-- MAGNETON asked, MAGNEMITE's cells) and scaled ({ MAGNEMITE = {"MAGNETON"} }
-- for each wanted species that shows up as something else).
function P.paceMatch(want, band, pokemon, Scaling, tables)
  if not want then return nil, nil, nil end
  local match, cells, scaled = {}, {}, {}
  for sp in pairs(want) do match[sp] = true; cells[sp] = true end
  if not (band and band.min and band.max and pokemon and Scaling and Scaling.fitSpecies) then return match, cells, scaled end
  local function forms(sp)
    local out, seen = {}, {}
    for lv = band.min, band.max do
      local f = tostring(Scaling.fitSpecies(sp, lv, pokemon) or sp):upper()
      if not seen[f] then seen[f] = true; out[#out + 1] = f end
    end
    return out
  end
  for sp in pairs(want) do
    local f = forms(sp)
    for _, x in ipairs(f) do match[x] = true; cells[x] = true end
    if #f > 1 or f[1] ~= sp then scaled[sp] = f end
  end
  for _, t in ipairs(tables or {}) do
    for _, x in ipairs(forms(t)) do if want[x] then cells[t] = true end end
  end
  return match, cells, scaled
end

-- Every species this map's encounter tables list (data.gen2Encounters).
local function tableSpecies(enc, map)
  local out, seen = {}, {}
  local function add(slots)
    for _, sl in ipairs(slots or {}) do
      local sp = type(sl) == "table" and sl.species and tostring(sl.species):upper()
      if sp and not seen[sp] then seen[sp] = true; out[#out + 1] = sp end
    end
  end
  local grass = enc and enc.grass and enc.grass[map]
  for _, slots in pairs((grass and grass.slots) or {}) do add(slots) end
  local sea = enc and enc.water and enc.water[map]
  if sea then add(sea.slots) end
  return out
end

-- Run, or knock it out? (pace, leaving a species it isn't after). A failed
-- run gives the wild Pokemon a free hit (Battle:tryRun's .cant_escape_2),
-- and over 20 encounters the chip adds up: johto 505's Pidgeotto went
-- 69 -> 4 before a Machop showed. Escape is sure when you are at least as
-- fast (Battle:runRollVanilla); otherwise try k succeeds with
-- (pSpd*32 / (eSpd/4) + 30*k) / 256, so the run costs the sum over its
-- tries of the chance every try so far failed, in hits taken. A move that
-- knocks it out at the lowest damage roll costs no hit when it goes first
-- (priority, Battle:movePriority: Quick Attack; or you are faster) and one
-- when it goes second, plus a miss's worth. Returns { slot, move, hits,
-- run_hits } when that is fewer hits than running, else nil.
-- moves whose one hit is not their power at the lowest roll: a turn to
-- charge, a power that varies, one that can't knock out (False Swipe, Super
-- Fang), one that fails unless asleep, or that ends the battle its own way
local NO_SURE_KO = {}
for e in ([[EFFECT_SOLARBEAM EFFECT_FLY EFFECT_RAZOR_WIND EFFECT_SKY_ATTACK EFFECT_SKULL_BASH
  EFFECT_SELFDESTRUCT EFFECT_OHKO EFFECT_DREAM_EATER EFFECT_SNORE EFFECT_MAGNITUDE EFFECT_PRESENT
  EFFECT_RETURN EFFECT_FRUSTRATION EFFECT_HIDDEN_POWER EFFECT_FALSE_SWIPE EFFECT_SUPER_FANG
  EFFECT_PSYWAVE EFFECT_REVERSAL EFFECT_COUNTER EFFECT_MIRROR_COAT EFFECT_BIDE
  EFFECT_FORCE_SWITCH EFFECT_TELEPORT]]):gmatch("%S+") do NO_SURE_KO[e] = true end

function P.koInsteadOfRun(st, tries)
  local b = st and st.battle
  local me, enemy = b and b.player, b and b.enemy
  if not (b and me and enemy and b.wild and b.effectiveSpeed) then return nil end
  local okP, pSpd = pcall(b.effectiveSpeed, b, me)
  local okE, eSpd = pcall(b.effectiveSpeed, b, enemy)
  if not (okP and okE and pSpd and eSpd) or pSpd >= eSpd then return nil end
  local base = math.floor(pSpd * 32 / math.max(1, math.floor(eSpd / 4)))
  local done = b.runAttempts or 0
  local runHits, allFail = 0, 1
  for k = 1, tries or 5 do
    local odds = math.min(1, (base + 30 * (done + k)) / 256)
    allFail = allFail * (1 - odds)
    runHits = runHits + allFail
  end
  local g = game()
  local vol = b.volatile and b:volatile(me) or {}
  local best
  for i, mv in ipairs(A.battleMoves(st) or {}) do
    local def = g.data and g.data.moves and g.data.moves[mv.id]
    if def and (mv.pp or 0) > 0 and vol.disabled ~= mv.id and (def.power or 0) > 0 then
      local e = def.effect or ""
      local dmg
      if e == "EFFECT_LEVEL_DAMAGE" then dmg = me.level
      elseif e == "EFFECT_STATIC_DAMAGE" then dmg = def.power
      elseif not NO_SURE_KO[e] then
        dmg = P.moveDamage(st, def, def.power, 217)
      end
      local okM, mult = pcall(function()
        local Damage = require("src.battle.gen2.Damage")
        local rows = b.matchupsAgainst and b:matchupsAgainst(enemy) or (g.data.type_chart or {}).matchups
        return Damage.typeMultiplier(def.type, b.battlerTypes and b:battlerTypes(enemy) or enemy.types or {}, rows)
      end)
      if okM and mult == 0 then dmg = nil end
      if dmg and dmg >= (enemy.hp or math.huge) then
        local acc = e == "EFFECT_ALWAYS_HIT" and 100 or def.accuracy
          or (def.accuracyRaw and def.accuracyRaw * 100 / 255) or 100
        local okQ, prio = pcall(b.movePriority, b, mv.id)
        local first = okQ and type(prio) == "number" and prio > 0 or false
        local miss = 1 - math.min(acc, 100) / 100
        local hits = (first and 0 or 1) + miss
        if not best or hits < best.hits then best = { slot = i, move = mv.id, hits = hits } end
      end
    end
  end
  if best and best.hits < runHits then
    best.run_hits = math.floor(runHits * 100 + 0.5) / 100
    best.hits = math.floor(best.hits * 100 + 0.5) / 100
    return best
  end
  return nil
end

-- The first Pokemon able to battle (the one a wild battle sends out), when
-- it is under `pct` % of its max HP: { slot, name, hp, max_hp }.
local function leadLow(pct)
  if not pct or pct <= 0 then return nil end
  for i, mon in ipairs((game().save and game().save.party) or {}) do
    if not mon.isEgg and (mon.hp or 0) > 0 then
      if (mon.hp or 0) < pct / 100 * (mon.maxHp or 0) then
        return { slot = i, name = mon.nickname or mon.name or mon.species, hp = mon.hp, max_hp = mon.maxHp,
          below = pct, advice = "heal (use_item a potion, or heal({go:true})), or swap_party a healthier lead, then pace again" }
      end
      return nil
    end
  end
  return nil
end

-- Walk back and forth on this map's encounter cells until a wild battle
-- starts, without fighting it: catching, or looking for one species.
-- species (a name or a list): run from any other and keep pacing, up to
-- `encounters` battles. Stops in the battle (reason battle), or with
-- encounters_done (in the last battle), hp_low, trainer, no_area,
-- battle_needs_you (a run failed), time_budget.
function C.pace(req)
  P.needReady()
  local want
  if type(req.species) == "string" then req.species = { req.species } end
  if type(req.species) == "table" then
    want = {}
    for _, sp in ipairs(req.species) do want[tostring(sp):upper():gsub("[^%w]", "_")] = true end
  end
  local maxEnc = int(req.encounters, want and 20 or 1, 1, 200, "encounters")
  -- the lead's HP line: failed runs let the wild Pokemon hit (Graveler at
  -- 1/48 after 25 Ilex Forest encounters, johto 303), as grind's flee_below
  local healBelow = int(req.heal_below, 25, 0, 100, "heal_below")
  local enc = A.routeInputs(game()).encounters
  -- under level scaling a wanted species may only ever show up evolved
  -- (P.paceMatch): stop for those forms too, and say so
  local match, cellWant, scaled = want, want, nil
  if want then
    local ex = A.exportsOf(game())
    local on = not (ex and type(ex.scaling) == "table" and ex.scaling.on == false)
    local band = on and A.levelBand(game()) or nil
    local Scaling = band and P.logic.require("logic.scaling", true)
    match, cellWant, scaled = P.paceMatch(want, band, game().data and game().data.pokemon, Scaling,
      tableSpecies(enc, A.mapId(game())))
    if scaled and not next(scaled) then scaled = nil end
    if scaled then
      local parts = {}
      for sp, forms in pairs(scaled) do parts[#parts + 1] = sp .. " as " .. table.concat(forms, "/") end
      table.sort(parts)
      scaled.note = ("under level scaling (wild L%d-%d now) these show up evolved: %s; pace stops for those forms too")
        :format(band.min, band.max, table.concat(parts, ", "))
    end
  end
  local kinds = P.encounterKinds(enc, A.mapId(game()), cellWant)
  local seen = {}
  local function finish(reason, extra)
    local r = P.brief()
    r.reason = reason
    r.ok = reason == "battle"
    r.encounters = seen
    r.battle = A.battle(game())
    if scaled then r.scaled, r.note = scaled, scaled.note; scaled.note = nil end
    if kinds then r.cells = (kinds.land and kinds.water) and "grass and water" or kinds.land and "grass" or "water" end
    for k, v in pairs(extra or {}) do r[k] = v end
    return r
  end
  local a, b = grindPair(kinds)
  if not a and not (A.battleState(game()) or A.battleStarting(game())) then
    local note = "no two neighbouring encounter cells you can walk to on this map: route_to({wild_here:true}) or {catch:...} names some"
    if kinds and kinds.water and not kinds.land then note = "the species is only in this map's surfing table: you need SURF to reach its water" end
    return finish("no_area", { note = note })
  end
  local toggle, stuck = false, 0
  while true do
    if P.timeUp() then return finish("time_budget") end
    if stuck > 6 then return finish("stuck", { busy_reason = A.busyReason(game()) or json.null }) end
    if A.battleState(game()) or A.battleStarting(game()) then
      P.awaitBattle()
      local st = A.battleState(game())
      if not (st and st.battle and st.battle.wild) then return finish("trainer") end
      local enemy = A.battle(game()).enemy
      local sp = enemy and enemy.species
      seen[#seen + 1] = { species = sp or json.null, level = enemy and enemy.level or json.null }
      if not want or (sp and match[tostring(sp):upper()]) then return finish("battle") end
      if #seen >= maxEnc then return finish("encounters_done") end
      -- a run that isn't sure costs hits when it fails: knock it out
      -- instead when that costs fewer (P.koInsteadOfRun)
      local ko = P.koInsteadOfRun(A.battleState(game()))
      local over = false
      if ko then
        local f = fightOnce({ move = ko.slot, no_fallback = true })
        seen[#seen].knocked_out = { move = ko.move, hits = ko.hits, run_hits = ko.run_hits,
          done = f.stopped == "ended" }
        if f.stopped == "ended" then
          over = true
        elseif f.stopped ~= "action" then
          return finish("battle_needs_you", { fight = f, note = f.note })
        end
      end
      if not over then
        local run = P.runAway({ attempts = 5, guard = true })
        seen[#seen].guard_switch = run.guard_switch
        if not (run.outcome == "run" or run.stopped == "ended") then
          return finish("battle_needs_you", { run = run, note = run.note })
        end
      end
      P.settle(300, 8)
    else
      local low = leadLow(healBelow)
      if low then return finish("hp_low", { hp_low = low }) end
      if not a then a, b = grindPair(kinds) end
      if not a then return finish("lost_area") end
      toggle = not toggle
      local goal = toggle and a or b
      local w = P.walkTo(goal.x, goal.y, { max_frames = 600, hp_guard = req.hp_guard })
      if w.reason == "hp_low" then return finish("hp_low", { hp_low = w.hp_low }) end
      if w.reason == "trainer" then return finish("trainer", { trainer = w.trainer }) end
      if w.reason == "interrupted" then
        if A.busy(game()) and not A.battleState(game()) then
          local d = P.advanceDialogue({ max_presses = 30 })
          if d.reason == "choice" or d.reason == "screen" then
            return finish(d.reason, { dialogue = d.pages, screen = A.screen(game()) })
          end
          if A.busy(game()) and not A.battleState(game()) then stuck = stuck + 1 else stuck = 0 end
        end
      elseif w.reason == "no_path" or w.reason == "blocked" or w.reason == "map_changed" then
        a, b = grindPair(kinds)
        if not a then return finish("lost_area", { walk = w }) end
      end
    end
  end
end


-- ------------------------------------------------------------------ black out

-- Moves that do no damage and don't end, stall or poison their way through
-- a battle: what black_out uses so the wild Pokemon does all the hitting.
local NOT_HARMLESS = {}
for e in ([[EFFECT_POISON EFFECT_TOXIC EFFECT_BURN EFFECT_LEECH_SEED EFFECT_SANDSTORM
  EFFECT_CURSE EFFECT_PERISH_SONG EFFECT_DESTINY_BOND EFFECT_SELFDESTRUCT EFFECT_HEAL
  EFFECT_MORNING_SUN EFFECT_SYNTHESIS EFFECT_MOONLIGHT EFFECT_REST EFFECT_PROTECT
  EFFECT_ENDURE EFFECT_FORCE_SWITCH EFFECT_TELEPORT EFFECT_SPIKES EFFECT_MIMIC
  EFFECT_METRONOME EFFECT_MIRROR_MOVE EFFECT_SLEEP_TALK EFFECT_TRANSFORM EFFECT_SUBSTITUTE
  EFFECT_CONVERSION EFFECT_COUNTER EFFECT_MIRROR_COAT EFFECT_BIDE EFFECT_PAIN_SPLIT
  EFFECT_PRESENT EFFECT_BATON_PASS EFFECT_SPLASH]]):gmatch("%S+") do NOT_HARMLESS[e] = true end

-- A move the battle will take now: PP left and not Disabled (choosing a
-- Disabled one is refused and spends no turn).
local function moveUsable(st, mv)
  local b = st and st.battle
  local vol = b and b.player and b.volatile and b:volatile(b.player) or {}
  return (mv.pp or 0) > 0 and vol.disabled ~= mv.id
end

local function harmlessMove(st)
  local g = game()
  local best, bestPp
  for i, mv in ipairs(A.battleMoves(st)) do
    local def = g.data and g.data.moves and g.data.moves[mv.id]
    if def and (def.power or 0) == 0 and moveUsable(st, mv) and not NOT_HARMLESS[def.effect or ""] then
      if not bestPp or mv.pp > bestPp then best, bestPp = i, mv.pp end
    end
  end
  return best
end

-- Black out on purpose, to leave a pocket whose only way out is a whiteout
-- (route_to hint "blackout_only"): walk the encounter cells here and, in each
-- wild battle, never attack (a harmless status move, else switch to another
-- healthy Pokemon) until the whole party has fainted. The whiteout warps to
-- the next respawn (state.respawn). A long job: call again on time_budget.
-- An unbeaten trainer on this map you can get to: a cell in their sight
-- you can stop on (walk there and they come; on ice that is how Mahogany
-- Gym's trainers are met), or a free cell next to them. The cells come from
-- A.reachable, which slides across ice the way the player does. Returns
-- trainer, { x, y }, how ("sight" / "talk"), or nil.
local function reachableTrainer()
  local g = game()
  local reach = A.reachable(g, { surf = A.fieldMoveUser(g, "SURF") ~= nil })
  local function ok(x, y) return reach[y * 4096 + x] == true end
  for _, t in ipairs((A.trainers(g))) do
    if not t.beaten then
      for _, c in ipairs(t.sight_cells or {}) do
        if ok(c[1], c[2]) then return t, { x = c[1], y = c[2] }, "sight" end
      end
      for _, d in pairs(A.DELTA) do
        local cx, cy = t.x + d[1], t.y + d[2]
        if ok(cx, cy) then return t, { x = cx, y = cy }, "talk" end
      end
    end
  end
  return nil
end

-- Can black_out lose a battle from here: reachable wild encounter cells, or
-- an unbeaten trainer you can walk up to. Returns how ("wild" / "trainer")
-- or nil.
function P.blackoutFeasible()
  if grindPair() then return "wild" end
  if reachableTrainer() then return "trainer" end
  return nil
end

function C.black_out(req)
  P.needReady()
  local before = A.nextRespawn(game())
  local battles, turns = 0, 0
  local function done(reason, extra)
    local r = P.brief()
    r.reason, r.battles, r.turns = reason, battles, turns
    r.respawn = before and before.map or json.null
    for k, v in pairs(extra or {}) do r[k] = v end
    return r
  end
  local a, b = grindPair()
  local foe = not a and reachableTrainer() or nil
  if not a and not foe and not A.battleState(game()) then
    return done("no_way_to_lose", { note = "no wild encounter cells and no unbeaten trainer you can walk to on this map: walk somewhere with grass, a cave floor, water or a trainer, or reload a checkpoint" })
  end
  local toggle = false
  local map0 = A.mapId(game())
  for _ = 1, 4000 do  -- the wall-clock budget is the real limit
    if P.timeUp() then return done("time_budget") end
    local g = game()
    if not A.battleState(g) and not A.battleStarting(g) then
      if not firstHealthy(g.save.party or {}) or A.mapId(g) ~= map0 then
        -- the whiteout: read it out, land at the respawn
        for _ = 1, 4 do
          if not A.busy(game()) then break end
          P.advanceDialogue({ max_presses = 20 })
          P.settle(300, 10)
        end
        if A.mapId(game()) ~= map0 or not firstHealthy(game().save.party or {}) then
          return done("blacked_out", { landed = A.mapId(game()) })
        end
      end
      if A.busy(g) then
        local d = P.advanceDialogue({ max_presses = 20 })
        if d.reason == "choice" or d.reason == "screen" then return done(d.reason, { dialogue = d.pages }) end
      elseif foe then
        -- no wild Pokemon here: lose to the trainer instead (walk into their
        -- sight, or up to them and talk)
        local t, cell, how = reachableTrainer()
        if not t then return done("no_way_to_lose") end
        local w = P.walkTo(cell.x, cell.y, { max_frames = 2000, hp_guard = 0, avoid_trainers = false })
        if how == "talk" and not (A.battleState(game()) or A.battleStarting(game()) or A.busy(game())) then
          local dx, dy = t.x - cell.x, t.y - cell.y
          P.face(dx > 0 and "right" or dx < 0 and "left" or dy > 0 and "down" or "up")
          tap("a", 2, 6)
        end
        for _ = 1, 240 do
          if A.battleState(game()) or A.battleStarting(game()) or (A.busy(game()) and A.dialogue(game())) then break end
          wait(1)
        end
        if A.busy(game()) and not A.battleState(game()) then P.advanceDialogue({ max_presses = 30 }) end
        P.awaitBattle(180)
        if not (A.battleState(game()) or A.battleStarting(game())) then
          return done("trainer_would_not_battle", { trainer = t.name })
        end
      else
        toggle = not toggle
        local goal = toggle and a or b
        if not goal then return done("no_way_to_lose") end
        P.walkTo(goal.x, goal.y, { max_frames = 600, hp_guard = 0 })
      end
    else
      P.awaitBattle()
      local st = A.battleState(game())
      battles = battles + 1
      for _ = 1, 200 do
        if P.timeUp() then return done("time_budget") end
        st = A.battleState(game())
        if not st then break end
        local w = A.battleWaiting(game(), st)
        if w == "action" then
          local slot = harmlessMove(st)
          local r
          if slot then
            r = fightOnce({ move = slot, on_faint = "next" })
          else
            local party = game().save.party or {}
            local other
            for i, mon in ipairs(party) do
              if not mon.isEgg and (mon.hp or 0) > 0 and mon ~= st.battle.player and not other then other = i end
            end
            if other then
              r = C.switch({ slot = other, on_faint = "next" })
            else
              -- nothing harmless left: the weakest damaging move (a fainted
              -- wild Pokemon just brings the next battle)
              local weakest, wp
              for i, mv in ipairs(A.battleMoves(st)) do
                local def = game().data.moves[mv.id]
                local pw = def and def.power or 0
                if moveUsable(st, mv) and pw > 0 and (not wp or pw < wp) then weakest, wp = i, pw end
              end
              -- (none usable: the default pick, Struggle when every move is dry)
              r = fightOnce({ move = weakest, on_faint = "next" })
            end
          end
          turns = turns + 1
          if r.stopped == "ended" then break end
        else
          local stop = P.battleLoop({ on_faint = "next" })
          if stop == "ended" then break end
          if stop ~= "action" then return done("battle_" .. tostring(stop)) end
        end
      end
    end
  end
  -- 400 rounds of walking and battles without a whiteout (a very
  -- over-levelled party against weak wilds): say so plainly; calling again
  -- carries on from here
  return done("not_yet", { note = "no whiteout yet after many battles; call black_out again to carry on" })
end

-- ------------------------------------------------------------------ elevators

-- Ride a department-store elevator to `floor` (a floor name like "3F" or
-- "B1F", or the floor's map id) and walk out. Opens the panel (bg_event 3, 0
-- in both cars: GoldenrodDeptStoreElevator.asm, CeladonDeptStoreElevator.asm)
-- when the menu is not up, picks the row (src/ui/gen2/ElevatorMenu.lua), lets
-- the ride run, then takes the car's door (1, 3), whose return warp the ride
-- pointed at the floor.
-- Fly to a visited town (a `fly` hop of a plan, route.lua): the FLY field
-- move the way the party menu's row starts it (A.startFly: World:useFieldMove
-- queues it, World:runQueuedFieldMove opens _FlyMap), then the picker's row
-- for `spawn` and A (Pokegear:updateFlyMap -> World:flyTo). A row the picker
-- doesn't offer (not visited, or the other region's map) backs out with B.
function P.flyTo(spawn)
  P.needReady()
  local function result(reason, extra)
    local r = P.brief()
    r.ok, r.reason = reason == "warped", reason
    for k, v in pairs(extra or {}) do r[k] = v end
    return r
  end
  local g = game()
  if A.busy(g) then return result("interrupted", { busy_reason = A.busyReason(g) or json.null }) end
  local user, why = A.canFly(g)
  if not user then return result("cant_fly", { note = "FLY can't be used here (" .. tostring(why) .. ")" }) end
  local map0 = A.mapId(g)
  local ok, text = A.startFly(g, user)
  if not ok then return result("cant_fly", { note = tostring(text or "FLY was refused") }) end
  local picker
  for _ = 1, 300 do
    picker = A.flyPicker(game())
    if picker then break end
    wait(1)
  end
  if not picker then
    return result("cant_fly", { note = "the fly map did not open", busy_reason = A.busyReason(game()) or json.null })
  end
  if not A.flyPickerPoint(picker, spawn) then
    tap("b", 2, 4)
    P.settle(300, 10)
    return result("cant_fly", { note = tostring(spawn) .. " is not on the fly map (not visited, or the other region's)" })
  end
  wait(2)
  tap("a", 2, 4)
  for _ = 1, 1500 do
    local g2 = game()
    if A.mapId(g2) ~= map0 and not A.mapLoading(g2) and not A.busy(g2) then break end
    wait(1)
  end
  P.settle(300, 10)
  if A.mapId(game()) == map0 then
    return result("fly_failed", { busy_reason = A.busyReason(game()) or json.null })
  end
  return result("warped", { flew_to = spawn })
end

function P.rideElevator(floor)
  P.needReady()
  local g = game()
  local start = A.mapId(g)
  if not A.elevatorMenu(g) then
    if not tostring(start):match("_ELEVATOR$") then
      reject("not_in_elevator", "ride_elevator works inside an elevator car (" .. tostring(start) .. ")")
    end
    P.talkTo(3, 0, { max_presses = 5 })
    for _ = 1, 90 do
      if A.elevatorMenu(game()) then break end
      wait(1)
    end
  end
  local menu = A.elevatorMenu(game())
  if not menu then reject("no_elevator_menu", "the elevator panel did not open") end
  local floors = A.elevatorFloors(menu)
  local want = tostring(floor):upper():gsub("%s", "")
  local pick
  for _, f in ipairs(floors) do
    if tostring(f.floor):upper():gsub("%s", "") == want or f.map == floor then pick = f end
  end
  if not pick then
    tap("b", 2, 4)
    local names = {}
    for _, f in ipairs(floors) do names[#names + 1] = f.floor .. "=" .. tostring(f.map) end
    reject("bad_request", "no floor " .. tostring(floor) .. " (floors: " .. table.concat(names, ", ") .. ")")
  end
  local ride = {}
  if pick.here then
    tap("b", 2, 4)
  else
    menu.index = pick.index
    tap("a", 2, 4)
    local d = P.advanceDialogue({ max_presses = 10 })
    ride = d.pages or {}
    P.settle(200, 8)
  end
  local out = P.takeWarp(1, 3)
  out.floor, out.floor_map, out.ride = pick.floor, pick.map, ride
  out.floors = floors
  out.ok = A.mapId(game()) == pick.map
  return out
end

function C.ride_elevator(req)
  if req.floor == nil then reject("bad_request", "ride_elevator needs floor (\"3F\", \"B1F\" or a map id)") end
  return P.rideElevator(req.floor)
end

-- ------------------------------------------------------------------ switch room

-- GoldenrodUndergroundSwitchRoomEntrances.asm: switches 1-3 at (16,1),
-- (10,1), (2,1); each toggles its EVENT_SWITCH_n and the doors through
-- ugdoor_def. From all off, 3 -> 2 -> 1 opens doors 3, 5, 8, 9, 11, the way
-- to the warehouse (the playtest's finding).
local SWITCHES = { { 16, 1 }, { 10, 1 }, { 2, 1 } }
local WAREHOUSE_DOORS = { 3, 5, 8, 9, 11 }

function P.switchesSolved()
  for _, n in ipairs(WAREHOUSE_DOORS) do
    if not A.flag(game(), "EVENT_DOOR_" .. n .. "_OPEN") then return false end
  end
  return true
end

local function solveSwitches()
  local pages, flips = {}, {}
  -- a flip counts only when its EVENT_SWITCH_n really changed; a switch you
  -- can't reach (the shutters, from the Route 38 side at (22,11)) stops it
  local failed
  local function flip(i)
    local flag = "EVENT_SWITCH_" .. i
    local before = A.flag(game(), flag)
    local sx, sy = SWITCHES[i][1], SWITCHES[i][2]
    local ok, r = pcall(P.talkTo, sx, sy, { answers = { "yes" }, max_presses = 10 })
    if not ok and type(r) == "table" and r.code == "time_budget" then error(r, 0) end
    if ok then
      for _, p in ipairs(r.pages or {}) do pages[#pages + 1] = p end
    end
    P.settle(60, 6)
    if A.flag(game(), flag) ~= before then
      flips[#flips + 1] = i
      return true
    end
    failed = { switch = i, x = sx, y = sy,
      why = ok and tostring(r.reason) or tostring(type(r) == "table" and r.message or r) }
    return false
  end
  -- from the warehouse side (Route 38's door at (22,11)) the three switches
  -- are behind the shutters: the emergency switch (bg_event (20,11), face up
  -- from (20,12); logic key area UG_EMERGENCY_SWITCH) opens the same set in
  -- one flip. Only ever flip it while EVENT_EMERGENCY_SWITCH is clear: a
  -- second flip closes every shutter.
  local emergency
  local function switchReachable(i)
    return A.planPath(game(), SWITCHES[i][1], SWITCHES[i][2] + 1, {}) ~= nil
  end
  if not P.switchesSolved() and not switchReachable(3) and not switchReachable(1) then
    if A.flag(game(), "EVENT_EMERGENCY_SWITCH") then
      emergency = "already_used"
    else
      local w = P.walkTo(20, 12, {})
      if w.reason == "arrived" then
        P.face("up")
        tap("a", 2, 6)
        local d = P.advanceDialogue({ answers = { "yes" }, max_presses = 12 })
        for _, p in ipairs(d.pages or {}) do pages[#pages + 1] = p end
        P.settle(120, 8)
        emergency = A.flag(game(), "EVENT_EMERGENCY_SWITCH") and "flipped" or "did_not_flip"
      else
        emergency = "unreachable"
      end
    end
  end
  if not P.switchesSolved() and emergency ~= "flipped" and emergency ~= "already_used" then
    for _, i in ipairs({ 3, 2, 1 }) do
      if not failed and A.flag(game(), "EVENT_SWITCH_" .. i) then flip(i) end
    end
    for _, i in ipairs({ 3, 2, 1 }) do
      if not failed then flip(i) end
    end
  end
  local doors = {}
  for n = 1, 11 do doors[n] = A.flag(game(), "EVENT_DOOR_" .. n .. "_OPEN") and true or false end
  local r = P.brief()
  r.ok = P.switchesSolved()
  r.solved, r.flips, r.doors_open, r.pages = r.ok, flips, doors, pages
  if emergency then r.emergency_switch = emergency end
  if emergency == "already_used" and not r.ok then
    r.reason = "emergency_switch_used"
    r.note = "the emergency switch was already flipped (EVENT_EMERGENCY_SWITCH is set) and the path is still shut; flipping it again would close every shutter, so it was left alone"
  elseif failed then
    r.reason = "switch_unreachable"
    r.failed = failed
    local reach = A.planPath(game(), failed.x, failed.y + 1, {}) ~= nil
    r.note = ("switch %d at (%d,%d) did not flip (%s)%s"):format(failed.switch, failed.x, failed.y, failed.why,
      reach and "" or "; you can't walk to it from here: the switches are behind the shutters, so come in from the other side of the room")
  end
  return r
end

local baseSolve = C.solve_puzzle
function C.solve_puzzle(req)
  if not A.puzzle(game()) and A.mapId(game()) == "GOLDENROD_UNDERGROUND_SWITCH_ROOM_ENTRANCES" then
    return solveSwitches()
  end
  return baseSolve(req)
end

-- ------------------------------------------------------------------ checkpoints

-- A phone call ringing is the usual reason a save is "busy": read it first.
local baseLoad = C.checkpoint_load
function C.checkpoint_load(req)
  local r = baseLoad(req)
  pcall(function() P.route().resetWarns() end)
  -- the mod sets exports.lastWhiteout on world.blacked_out and never clears
  -- it; the loaded save has not whited out this session (heal reports it)
  pcall(function()
    local ex = A.exportsOf(game())
    if type(ex) == "table" then ex.lastWhiteout = nil end
  end)
  return r
end

local baseSave = C.checkpoint_save
-- The Hall of Fame (World:hallOfFame): HallOfFame.induct saves the game
-- itself (SaveGameData, with spawnAfterChampion = SPAWN_LANCE) before the
-- ceremony screen goes up, and the ceremony and the credits keep the game busy
-- until it returns to the title. A checkpoint taken then is that same save:
-- it reloads, like CONTINUE after the credits, at the post-game spawn.
local function hallOfFameUp(g)
  for _, st in ipairs((g and g.stack and g.stack.states) or {}) do
    local n = A.screenName(st)
    if n == "src.ui.gen2.HallOfFame" or n == "src.ui.gen2.Credits" then return n end
  end
  return nil
end

P.hallOfFameUp = hallOfFameUp

-- get_state from the Hall of Fame on: the mod's dead-end hint is not
-- recomputed during the ceremony and the credits, so it kept naming Lance's
-- room as stuck (johto 505). Nothing is stuck there: the credits end at the
-- title and CONTINUE loads the Hall of Fame save at the post-game spawn.
local stateBeforeHof = C.state
function C.state(req)
  local s = stateBeforeHof(req)
  local g = game()
  if type(s.dead_end) == "table" and (hallOfFameUp(g) or A.mapId(g) == "HALL_OF_FAME") then
    s.dead_end = { stuck = false, respawn = json.null, respawn_label = json.null, reason = json.null,
      warning = json.null, map = A.mapId(g) or json.null, hall_of_fame = true,
      note = "the Hall of Fame: the credits end at the title, and CONTINUE loads at the post-game spawn" }
  end
  return s
end

function C.checkpoint_save(req)
  local g = game()
  -- in the Hall of Fame room before the ceremony: read Oak's lines up to it
  if A.mapId(g) == "HALL_OF_FAME" and A.busy(g) and not hallOfFameUp(g) then
    P.advanceDialogue({ max_presses = 60 })
    for _ = 1, 300 do
      if hallOfFameUp(game()) then break end
      wait(1)
    end
  end
  g = game()
  local hof = hallOfFameUp(g)
  if hof and g.save and g.save.spawnAfterChampion and g.save.spawnAfterChampion ~= 0 then
    local name = type(req.name) == "string" and req.name or ""
    if not name:match("^[%w_%-]+$") or #name > 64 then
      reject("bad_request", "checkpoint name must be 1-64 of [A-Za-z0-9_-]")
    end
    local ok, info = A.checkpointSave(g, name)
    if not ok then reject("checkpoint_failed", info) end
    local r = P.brief()
    r.name, r.path, r.hall_of_fame = name, info, true
    r.note = "the game's own Hall of Fame save: it loads at the post-game spawn (New Bark Town), as CONTINUE after the credits; the ceremony and credits are still playing"
    return r
  end
  if A.phoneCall(game()) then
    P.advanceDialogue({ max_presses = 40 })
    P.settle(120, 6)
  end
  return baseSave(req)
end


-- ------------------------------------------------------------------ surfing

-- One press onto water starts a SURF instead of a step: face the water, use
-- the field move (World:useFieldMove, the field-move menu's own path, which
-- checks FOGBADGE and finds the user), read its text answering yes, and let
-- the surf script carry the player onto the water (bot.lua Bot:stepDir).
local baseStep = P.stepDir
function P.stepDir(dir)
  local g = game()
  local map = A.map(g)
  local x, y = A.pos(g)
  local d = A.DELTA[dir]
  -- at a waterfall's foot facing up: HM07 (WaterfallFunction asks "climb?"),
  -- then the scripted climb carries the player to the top
  if map and x and dir == "up" and A.isWaterfall(map, x, y - 1) and A.fieldMoveUser(g, "WATERFALL") then
    P.face("up")
    local ok = A.useFieldMove(game(), "WATERFALL")
    if ok then
      for _ = 1, 30 do
        if A.busy(game()) then break end
        wait(1)
      end
      P.advanceDialogue({ answers = { "yes" }, max_presses = 10 })
      for _ = 1, 600 do
        local g2 = game()
        if not A.busy(g2) and not A.moving(g2) and not A.isWaterfall(A.map(g2), A.pos(g2)) then break end
        wait(1)
      end
      P.settle(60, 6)
      return "moved"
    end
  end
  -- a CUT tree or a WHIRLPOOL in the way: clear it with the field move (the
  -- menu path, World:useFieldMove: it reads the facing tile), then step
  local tx, ty = x and x + d[1], y and y + d[2]
  if map and x and ((A.isCutTree(map, tx, ty) and A.fieldMoveUser(g, "CUT"))
      or (A.isWhirlpool(map, tx, ty) and A.fieldMoveUser(g, "WHIRLPOOL"))) then
    local move = A.isCutTree(map, tx, ty) and "CUT" or "WHIRLPOOL"
    P.face(dir)
    if A.useFieldMove(game(), move) then
      for _ = 1, 30 do
        if A.busy(game()) then break end
        wait(1)
      end
      P.advanceDialogue({ answers = { "yes" }, max_presses = 10 })
      for _ = 1, 300 do
        if not A.busy(game()) and not A.moving(game()) then break end
        wait(1)
      end
    end
  end
  if map and x and not A.surfing(g) and A.isWater(map, x + d[1], y + d[2]) then
    P.face(dir)
    local ok = A.useFieldMove(game(), "SURF")
    if ok then
      for _ = 1, 30 do
        if A.busy(game()) then break end
        wait(1)
      end
      P.advanceDialogue({ answers = { "yes" }, max_presses = 10 })
      for _ = 1, 300 do
        if not A.moving(game()) and not A.busy(game()) then break end
        wait(1)
      end
      local nx, ny = A.pos(game())
      if nx ~= x or ny ~= y then return "moved" end
    end
  end
  return baseStep(dir)
end

-- ------------------------------------------------------------------ teach

-- Teach a TM or HM to party slot `slot` (the PACK's teach path), forgetting
-- move slot `forget` (1-4, or a move name) when the Pokemon already knows
-- four. HM moves cannot be forgotten.
function C.teach(req)
  P.needReady()
  local item = type(req.item) == "string" and req.item:upper():gsub("[^%w_]", "_") or nil
  if not item then reject("bad_request", "teach needs item (HM_SURF, TM_ROCK_SMASH, ...)") end
  local slot = int(req.slot, nil, 1, 6, "slot")
  if not slot then reject("bad_request", "teach needs slot (party slot 1-6)") end
  local g = game()
  if A.busy(g) then reject("busy", "the game is busy (" .. tostring(A.busyReason(g)) .. ")") end
  local mon = g.save and g.save.party and g.save.party[slot]
  local forget = req.forget
  local forgetId
  if forget ~= nil and mon then
    local n = tonumber(forget)
    if not n then
      local key = tostring(forget):upper():gsub("[^%w]", "")
      for i, mv in ipairs(mon.moves or {}) do
        if tostring(mv.id):upper():gsub("[^%w]", "") == key then n = i end
      end
      if not n then reject("bad_request", "slot " .. slot .. " has no move " .. tostring(forget)) end
    end
    forget = n
    if not (mon.moves or {})[n] then reject("bad_request", "slot " .. slot .. " has no move in slot " .. n) end
    forgetId = mon.moves[n].id
  end
  local movesBefore = {}
  for i, mv in ipairs((mon and mon.moves) or {}) do movesBefore[i] = mv.id end
  if mon and #(mon.moves or {}) >= 4 and not forget then
    local names = {}
    for _, mv in ipairs(mon.moves or {}) do names[#names + 1] = mv.id end
    reject("bad_request", "it already knows four moves (" .. table.concat(names, ", ") .. "): pass forget = the slot (1-4) or the move to drop")
  end
  local learned
  local ok, info = A.teach(g, item, slot, function(l) learned = l end)
  if not ok then reject("teach_refused", info) end
  local pages = {}
  for _ = 1, 40 do
    if learned ~= nil and not A.busy(game()) then break end
    local list = A.forgetList(game())
    if list then
      -- pick the row holding the move asked for (by id, not position) with
      -- the list's own finish(index), the A press on that row
      local row
      for i, entry in ipairs(list.list or {}) do
        if forgetId and entry.id == forgetId then row = i end
      end
      if not row then
        list:finish(nil)  -- B: keep the old moves
        wait(6)
        reject("teach_refused", "the forget list has no " .. tostring(forgetId) .. "; nothing was forgotten")
      end
      wait(2)
      list:finish(row)
      wait(6)
    else
      local d = P.advanceDialogue({ answers = { "yes" }, max_presses = 12 })
      for _, p in ipairs(d.pages or {}) do pages[#pages + 1] = p end
      if d.reason == "done" and learned ~= nil then break end
      if d.reason ~= "screen" and d.reason ~= "choice" then wait(2) end
    end
  end
  local r = P.brief()
  r.ok = learned == true
  r.learned = learned == true and info or json.null
  r.pages = pages
  r.moves = {}
  for i, mv in ipairs((game().save.party[slot] or {}).moves or {}) do r.moves[i] = mv.id end
  -- the move asked to go must be the one that went
  if forgetId and learned == true then
    r.forgot = forgetId
    for _, id in ipairs(r.moves) do
      if id == forgetId then
        local lost = {}
        for _, id0 in ipairs(movesBefore) do
          local still = false
          for _, id1 in ipairs(r.moves) do if id1 == id0 then still = true end end
          if not still then lost[#lost + 1] = id0 end
        end
        r.ok = false
        r.forgot = lost[1] or json.null
        r.problem = ("asked to forget %s, but %s went; reload a checkpoint"):format(forgetId, tostring(lost[1]))
      end
    end
  end
  return r
end


-- ------------------------------------------------------------------ boulders

-- Push a boulder into a pit (Blackthorn Gym 2F's three, which drop to make
-- 1F's bridges: BlackthornGym2F.asm, EVENT_BOULDER_IN_BLACKTHORN_GYM_1..3).
-- Solved as a whole by tools/bridge/sokoban.lua (other boulders may have to
-- be moved first: one blocks the way to the first pit), then carried out
-- with real walks and STRENGTH pushes, each checked; re-solved on a surprise.
-- target ({x, y}, optional): a "path" puzzle, solved when the player can
-- walk to target; without it, a "hole" puzzle (flagged boulders into pits).
function P.solveBoulders(target, onEncounter)
  local Sokoban = dofile(P.here .. "/sokoban.lua")
  local log, pushes, resolves = {}, 0, 0
  local surf = A.fieldMoveUser(game(), "SURF") ~= nil or A.surfing(game())
  local function spec()
    local g = game()
    local bs = {}
    local holes = P.route().boulderHoles(A.mapId(g))
    for _, b in ipairs(A.boulders(g)) do
      bs[#bs + 1] = { x = b.x, y = b.y,
        want = b.flag ~= nil and b.flag ~= 0xFFFF and not A.eventById(g, b.flag),
        hole = holes[tostring(b.home_x) .. "," .. tostring(b.home_y)] }
    end
    local pits = {}
    for _, p in ipairs(A.pits(g)) do pits[#pits + 1] = { p.x, p.y } end
    local px, py = A.pos(g)
    -- the floor is fixed for one search: read each cell from the engine once
    local cache, moves = {}, {}
    return {
      floor = function(x, y)
        local ck = y * 4096 + x
        local v = cache[ck]
        if v == nil then
          v = A.floor(g, x, y) and true or false
          if v then
            local npc = A.npcAt(g, x, y)
            v = not npc or (npc.def and npc.def.sprite == "SPRITE_BOULDER") or false
          end
          cache[ck] = v
        end
        return v
      end,
      -- with SURF the player crosses water to reach a boulder (Union Cave
      -- B1F); a boulder never goes on water
      -- the player walks by the planner's rules (SURF across water, Union
      -- Cave B1F; ledges; the target may be a ladder); a boulder moves on
      -- plain floor only
      move = function(x, y, dir)
        local mk = (y * 4096 + x) * 4 + (dir == "up" and 0 or dir == "down" and 1 or dir == "left" and 2 or 3)
        local m = moves[mk]
        if m == nil then
          local nx, ny = A.moveFrom(g, x, y, dir, { surf = surf, gx = target and target.x, gy = target and target.y })
          -- people stay where they are (a gym trainer); boulders are the
          -- solver's own business
          local npc = nx and A.npcAt(g, nx, ny)
          if npc and not (npc.def and npc.def.sprite == "SPRITE_BOULDER") then nx = nil end
          m = nx and { nx, ny } or false
          moves[mk] = m
        end
        if m then return m[1], m[2] end
        return nil
      end,
      pits = pits, boulders = bs, player = { x = px, y = py }, target = target,
      -- the search runs inside the driver: give the game a frame now and
      -- then, and stop when the command's wall-clock budget runs low
      tick = function() wait(1); return P.timeUp() end,
    }
  end
  local function wanted()
    if target then
      -- planPath, not reachable(): the target may be a ladder or a door
      return A.planPath(game(), target.x, target.y, { surf = surf, noHop = false }) and 0 or 1
    end
    local n = 0
    for _, b in ipairs(spec().boulders) do if b.want then n = n + 1 end end
    return n
  end
  -- the field move is queued (World.queuedFieldMove) and its text opens a
  -- few frames later: wait for it, then read it
  if A.useFieldMove(game(), "STRENGTH") then
    for _ = 1, 30 do
      if A.busy(game()) then break end
      wait(1)
    end
    for _ = 1, 3 do
      if not A.busy(game()) then break end
      local d = P.advanceDialogue({ answers = { "yes" }, max_presses = 10 })
      for _, p in ipairs(d.pages or {}) do log[#log + 1] = p end
      P.settle(60, 6)
    end
  end
  if A.busy(game()) and A.dialogue(game()) then P.advanceDialogue({ max_presses = 10 }) end
  -- a boulder dropping into a pit runs a short script ("...fell
  -- through!"): let it finish before walking on or reading the floor
  local function calm()
    for _ = 1, 4 do
      P.settle(90, 10)
      if not A.busy(game()) then return end
      local d = P.advanceDialogue({ max_presses = 10 })
      for _, p in ipairs(d.pages or {}) do log[#log + 1] = p end
    end
  end
  local maxResolves = wanted() + 4
  local unsolved
  while wanted() > 0 and resolves < maxResolves do
    resolves = resolves + 1
    -- a hole puzzle a boulder at a time (Ice Path B1F's four are separate
    -- drops), then the whole puzzle when that finds nothing
    calm()
    local s1 = spec()
    local plan, why
    if not target then
      -- each boulder on its own first, the others left where they are (a
      -- detour that shoves another boulder can strand it), then any one
      -- drop with all of them free
      s1.one = true
      for i, b in ipairs(s1.boulders) do
        if b.want and not plan and why ~= "stopped" then
          s1.only = i
          plan, why = Sokoban.solve(s1, 20000)
        end
      end
      s1.only = nil
      if not plan and why ~= "stopped" then plan, why = Sokoban.solve(s1, 20000) end
      s1.one = nil
    end
    if not plan and why ~= "stopped" then plan, why = Sokoban.solve(s1) end
    if why == "stopped" then
      local r = P.brief()
      r.ok, r.solved, r.reason, r.pushes, r.pages = false, false, "time_budget", pushes, log
      return r
    end
    if not plan then
      log[#log + 1] = why == "limit" and "the search gave up (too many positions) from here"
        or "no push sequence found from here"
      -- which boulders are left, and whether you can get beside them at all
      -- from here (another entrance of the floor may be the way)
      local reach = A.reachable(game(), { surf = surf })
      local left = {}
      for _, b in ipairs(s1.boulders) do
        if b.want or target then
          local sides = 0
          for _, d in pairs(A.DELTA) do
            if reach[(b.y + d[2]) * 4096 + (b.x + d[1])] then sides = sides + 1 end
          end
          left[#left + 1] = { x = b.x, y = b.y, hole = b.hole and { x = b.hole.x, y = b.hole.y } or json.null,
            sides_reachable = sides }
        end
      end
      unsolved = left
      break
    end
    local ok = true
    for _, push in ipairs(plan) do
      if P.timeUp() then
        local r = P.brief()
        r.ok, r.solved, r.reason, r.pushes, r.pages = false, false, "time_budget", pushes, log
        return r
      end
      calm()
      local w = P.walkTo(push.x, push.y, { max_frames = 2000, avoid_trainers = false, on_encounter = onEncounter })
      if w.reason == "interrupted" then
        calm()
        w = P.walkTo(push.x, push.y, { max_frames = 2000, avoid_trainers = false, on_encounter = onEncounter })
      end
      local cx, cy = A.pos(game())
      -- arriving can put us in a trainer's sight (Cody at 4,1 beside 5,1)
      for _ = 1, 6 do
        if A.busy(game()) then break end
        wait(1)
      end
      if A.battleState(game()) or A.battleStarting(game()) or (A.busy(game()) and spottedBy(game())) then
        local who = spottedBy(game())
        w = { reason = who and "trainer" or "battle", trainer = who }
        cx = nil
      end
      if not (cx == push.x and cy == push.y) then
        if w.reason == "trainer" or w.reason == "battle" then
          -- a gym trainer saw us: that is the player's fight, not the solver's
          local r = P.brief()
          r.ok, r.solved, r.reason, r.pushes, r.pages = false, false, w.reason, pushes, log
          r.trainer = w.trainer
          r.note = w.reason == "trainer"
            and "a trainer stopped the walk: fight (it reads the intro), then call solve_puzzle again"
            or "a battle (a wild Pokemon) stopped the walk: fight or run, then call solve_puzzle again"
          return r
        end
        log[#log + 1] = ("could not reach %d,%d to push (%s)"):format(push.x, push.y, tostring(w.reason))
        ok = false
        break
      end
      local before = #A.boulders(game())
      P.face(push.dir)
      A.press(game(), push.dir)
      wait(2)
      A.releaseDirs(game())
      for _ = 1, 180 do
        if A.dialogue(game()) then
          local d = P.advanceDialogue({ answers = { "yes" }, max_presses = 8 })
          for _, p in ipairs(d.pages or {}) do log[#log + 1] = p end
        end
        if not A.busy(game()) and not A.moving(game()) then break end
        wait(1)
      end
      wait(24)
      pushes = pushes + 1
      -- the boulder should now be one cell on, or gone into the pit
      local d = A.DELTA[push.dir]
      local moved = false
      for _, b in ipairs(A.boulders(game())) do
        if b.x == push.from[1] + d[1] and b.y == push.from[2] + d[2] then moved = true end
      end
      if not moved and #A.boulders(game()) >= before then
        local still = false
        for _, b in ipairs(A.boulders(game())) do
          if b.x == push.from[1] and b.y == push.from[2] then still = true end
        end
        if still then
          log[#log + 1] = ("the boulder at %d,%d did not move"):format(push.from[1], push.from[2])
          ok = false
          break
        end
      end
    end
    if ok and wanted() == 0 then break end
  end
  calm()
  local left = wanted()
  local r = P.brief()
  r.ok, r.solved, r.pushes, r.boulders_left, r.pages = left == 0, left == 0, pushes, left, log
  if left > 0 and unsolved then
    r.unsolved = unsolved
    local cut = false
    for _, b in ipairs(unsolved) do if b.sides_reachable == 0 then cut = true end end
    if cut then r.note = "a boulder you cannot get next to from here: come in by another entrance of this floor, then solve_puzzle again" end
  end
  return r
end

local baseSolve2 = C.solve_puzzle
function C.solve_puzzle(req)
  local g = game()
  -- a path puzzle: push boulders until (x, y) can be walked to (Cianwood
  -- Gym's row, Union Cave B1F, Mt. Mortar, ...)
  if not A.puzzle(g) and req.x ~= nil and req.y ~= nil and #A.boulders(g) > 0 then
    local tx, ty = int(req.x, nil, 0, 4095, "x"), int(req.y, nil, 0, 4095, "y")
    local surf = A.fieldMoveUser(g, "SURF") ~= nil or A.surfing(g)
    local here = { A.pos(g) }
    if (here[1] == tx and here[2] == ty) or A.planPath(g, tx, ty, { surf = surf }) then
      local r = P.brief()
      r.ok, r.solved, r.note = true, true, "already reachable"
      return r
    end
    return P.solveBoulders({ x = tx, y = ty }, req.on_encounter)
  end
  if not A.puzzle(g) and A.mapId(g) == "BLACKTHORN_GYM_1F" then
    -- the boulders are upstairs: go up, solve, come back to the ladder
    local t = P.route().travel({ map = "BLACKTHORN_GYM_2F" }, { on_encounter = "stop", ignore_puzzles = true })
    if not t.ok then t.note = "could not reach BLACKTHORN_GYM_2F for the boulders"; return t end
  end
  g = game()
  if not A.puzzle(g) and #A.pits(g) > 0 and #A.boulders(g) > 0 then
    local pending = false
    for _, b in ipairs(A.boulders(g)) do
      if b.flag and b.flag ~= 0xFFFF and not A.eventById(g, b.flag) then pending = true end
    end
    if pending then return P.solveBoulders(nil, req.on_encounter) end
  end
  if not A.puzzle(g) and #A.boulders(g) > 0 and A.mapId(g) ~= "GOLDENROD_UNDERGROUND_SWITCH_ROOM_ENTRANCES" then
    reject("bad_request", "boulders stand in the way here: pass x, y (the cell you need to reach) and solve_puzzle "
      .. "pushes them aside with STRENGTH")
  end
  return baseSolve2(req)
end


-- ------------------------------------------------------------------ Ilex Forest

-- The Farfetch'd herding (IlexForest.asm). Its spot is wFarfetchdPosition
-- 1-10 (the bird's cell says which: IlexForestFarfetchdCallback's
-- moveobject rows), and each talk moves it by the way the PLAYER faces
-- (.CryAndCheckFacing reads VAR_FACING after faceplayer). Facings that move
-- it one spot nearer home (10, which sets EVENT_HERDED_FARFETCHD):
-- 1 any -> 2; 2 down -> 8; 3 left -> 2; 4 up -> 3; 5 left -> 7; 6 not
-- right -> 7; 7 up or right -> 8; 8 down -> 9; 9 up or left -> 10.
local FARFETCHD = {
  ["14,31"] = { pos = 1 }, ["15,25"] = { pos = 2, dirs = { down = true } },
  ["20,24"] = { pos = 3, dirs = { left = true } }, ["29,22"] = { pos = 4, dirs = { up = true } },
  ["28,31"] = { pos = 5, dirs = { left = true } }, ["24,35"] = { pos = 6, dirs = { up = true, down = true, left = true } },
  ["22,31"] = { pos = 7, dirs = { up = true, right = true } }, ["15,29"] = { pos = 8, dirs = { down = true } },
  ["10,35"] = { pos = 9, dirs = { up = true, left = true } },
}
function P.herdFarfetchd(onEncounter)
  P.needReady()
  local talks = {}
  local function finish(reason, extra)
    local r = P.brief()
    r.reason, r.talks = reason, talks
    r.herded = A.flag(game(), "EVENT_HERDED_FARFETCHD") == true
    r.got_hm01 = A.flag(game(), "EVENT_GOT_HM01_CUT") == true
    r.ok = r.herded
    for k, v in pairs(extra or {}) do r[k] = v end
    return r
  end
  for _ = 1, 16 do
    if P.timeUp() then return finish("time_budget") end
    if A.flag(game(), "EVENT_HERDED_FARFETCHD") then break end
    local bird = A.npcBySprite(game(), "SPRITE_BIRD")
    if not bird then
      return finish("no_farfetchd", { note = "the Farfetch'd is not here (it appears once the Slowpoke Well is cleared)" })
    end
    local spot = FARFETCHD[bird.cellX .. "," .. bird.cellY]
    if not spot then
      -- still walking to its next spot: let it land
      P.settle(120, 8)
      bird = A.npcBySprite(game(), "SPRITE_BIRD") or bird
      spot = FARFETCHD[bird.cellX .. "," .. bird.cellY]
      if not spot then return finish("lost_farfetchd", { at = { x = bird.cellX, y = bird.cellY } }) end
    end
    local bx, by = bird.cellX, bird.cellY
    -- the forest's wild Pokemon are run from on the way (on_encounter)
    local t = P.talkTo(bx, by, { dirs = spot.dirs, max_presses = 12, on_encounter = onEncounter or "run" })
    talks[#talks + 1] = { at = { x = bx, y = by }, spot = spot.pos, from = t.talked_to and t.talked_to.from or json.null,
      reason = t.reason }
    if not t.talked_to then
      local battle = t.reason == "battle" or t.reason == "trainer"
      return finish(t.reason or "walk_failed", { walk = t, note = battle
        and "a battle stopped the walk: fight or run, then solve_puzzle again (it goes on from the bird's spot)"
        or "could not get to the side this spot needs; talk to it by hand (see travel_to's manual_step how)" })
    end
    P.settle(400, 12)
  end
  if not A.flag(game(), "EVENT_HERDED_FARFETCHD") then return finish("not_herded") end
  -- the charcoal master (5,28) appears and gives HM01 when talked to
  if not A.flag(game(), "EVENT_GOT_HM01_CUT") then
    local t = P.talkTo(5, 28, { max_presses = 30 })
    talks[#talks + 1] = { at = { x = 5, y = 28 }, who = "charcoal master", pages = t.pages or {}, reason = t.reason }
  end
  return finish("herded")
end

local baseSolve3 = C.solve_puzzle
function C.solve_puzzle(req)
  local g = game()
  if not A.puzzle(g) and A.mapId(g) == "ILEX_FOREST" and req.x == nil
      and not (A.flag(g, "EVENT_HERDED_FARFETCHD") and A.flag(g, "EVENT_GOT_HM01_CUT")) then
    return P.herdFarfetchd(req.on_encounter)
  end
  return baseSolve3(req)
end

-- ------------------------------------------------------------------ league

-- The Elite Four chain (fixed rooms, doors opened by script after each win;
-- WillsRoom.asm .. LancesRoom.asm): from the Indigo Plateau Center or any
-- room, go to the next member and talk to them (the battle starts; `fight`
-- reads it). A beaten member's room is left by its north door.
local LEAGUE = {
  { map = "WILLS_ROOM", flag = "EVENT_BEAT_ELITE_4_WILL", member = { 5, 7 }, exit = { 4, 2 } },
  { map = "KOGAS_ROOM", flag = "EVENT_BEAT_ELITE_4_KOGA", member = { 5, 7 }, exit = { 4, 2 } },
  { map = "BRUNOS_ROOM", flag = "EVENT_BEAT_ELITE_4_BRUNO", member = { 5, 7 }, exit = { 4, 2 } },
  { map = "KARENS_ROOM", flag = "EVENT_BEAT_ELITE_4_KAREN", member = { 5, 7 }, exit = { 4, 2 } },
  { map = "LANCES_ROOM", flag = "EVENT_BEAT_CHAMPION_LANCE", member = { 5, 3 }, exit = { 4, 1 } },
}
local LEAGUE_ENTRY = { map = "INDIGO_PLATEAU_POKECENTER_1F", door = { 14, 3 } }

function P.inLeague(mapId)
  if mapId == LEAGUE_ENTRY.map then return true end
  for _, room in ipairs(LEAGUE) do if room.map == mapId then return true end end
  return false
end

function P.leagueNext()
  P.needReady()
  local log = {}
  for _ = 1, 8 do
    if P.timeUp() then break end
    -- a room's walk-up scene (Lance's room walks you to him and he talks):
    -- let the scripted movement finish and its text come up first
    P.settle(300, 10)
    for _ = 1, 240 do
      local g0 = game()
      if not A.busy(g0) or A.dialogue(g0) or A.battleState(g0) or A.battleStarting(g0) then break end
      wait(1)
    end
    local g = game()
    if A.busy(g) and not A.battleState(g) then
      local d = P.advanceDialogue({ max_presses = 40 })
      for _, p in ipairs(d.pages or {}) do log[#log + 1] = p end
      if d.reason == "battle" then break end
      if d.reason == "choice" then
        local r = P.brief(); r.reason, r.pages = "choice", log; return r
      end
    end
    if A.battleState(game()) or A.battleStarting(game()) then break end
    local map = A.mapId(game())
    local room
    for _, rm in ipairs(LEAGUE) do if rm.map == map then room = rm end end
    if map == LEAGUE_ENTRY.map then
      local w = P.takeWarp(LEAGUE_ENTRY.door[1], LEAGUE_ENTRY.door[2])
      if A.mapId(game()) == map then
        local r = P.brief(); r.reason, r.walk, r.pages = "entry_failed", w, log; return r
      end
    elseif room and not A.flag(game(), room.flag) then
      local t = P.talkTo(room.member[1], room.member[2], { max_presses = 40 })
      for _, p in ipairs(t.pages or {}) do log[#log + 1] = p end
      P.awaitBattle(120)
      -- a scene that took over mid-walk: go round again (it is read above)
      if A.battleState(game()) or A.battleStarting(game()) then break end
    elseif room then
      if room.map == "LANCES_ROOM" then
        local r = P.brief(); r.reason, r.pages = "champion", log; return r
      end
      local w = P.takeWarp(room.exit[1], room.exit[2])
      if A.mapId(game()) == map then
        local r = P.brief(); r.reason, r.walk, r.pages = "exit_failed", w, log; return r
      end
    else
      reject("not_in_league", "league_next works at the Indigo Plateau Center or in the Elite Four rooms (travel_to INDIGO_PLATEAU_POKECENTER_1F first)")
    end
  end
  local r = P.brief()
  r.ok = A.battleState(game()) ~= nil or A.battleStarting(game())
  r.reason = r.ok and "battle" or "stopped"
  r.pages = log
  local status = {}
  for _, rm in ipairs(LEAGUE) do status[#status + 1] = { room = rm.map, beaten = A.flag(game(), rm.flag) == true } end
  r.league = status
  return r
end

function C.league_next() return P.leagueNext() end

-- travel_to ELITE_FOUR / a league room from inside the chain: the rooms are
-- outside the shuffle and their doors open by script, so walk the chain
local baseTravel = C.travel_to
function C.travel_to(req)
  local here = A.mapId(game())
  local leagueTarget = req.key_area == "ELITE_FOUR" or (type(req.map) == "string" and P.inLeague(req.map)
    and req.map ~= LEAGUE_ENTRY.map)
  if leagueTarget and P.inLeague(here) then return P.leagueNext() end
  local r = baseTravel(req)
  if leagueTarget and r.ok and P.inLeague(A.mapId(game())) and A.mapId(game()) == LEAGUE_ENTRY.map then
    return P.leagueNext()
  end
  return r
end

-- ------------------------------------------------------------------ Bill's PC

-- Deposit / withdraw through the PC's own box code (src/core/gen2/Boxes.lua),
-- at a Pokemon Center or the player's room, where a PC stands.
local function atPc()
  local map = tostring(A.mapId(game()))
  return A.npcBySprite(game(), "SPRITE_NURSE") ~= nil or map == "PLAYERS_HOUSE_2F"
end

function C.pc_deposit(req)
  P.needReady()
  if not atPc() then reject("no_pc", "go to a Pokemon Center (or your room) first") end
  local slot = int(req.slot, nil, 1, 6, "slot")
  if not slot then reject("bad_request", "pc_deposit needs slot (party slot 1-6)") end
  local ok, info = A.pcDeposit(game(), slot)
  if not ok then reject("pc_refused", tostring(info)) end
  local r = P.brief()
  r.ok, r.box = true, info
  r.box_contents = A.pcBox(game(), info)
  return r
end

function C.pc_withdraw(req)
  P.needReady()
  if not atPc() then reject("no_pc", "go to a Pokemon Center (or your room) first") end
  local slot = int(req.slot, nil, 1, 20, "slot")
  if not slot then reject("bad_request", "pc_withdraw needs slot (box slot); pc_box lists the box") end
  local box = req.box and int(req.box, nil, 1, 14, "box") or nil
  local ok, info = A.pcWithdraw(game(), slot, box)
  if not ok then reject("pc_refused", tostring(info)) end
  local r = P.brief()
  r.ok, r.box = true, info
  r.box_contents = A.pcBox(game(), info)
  return r
end

function C.pc_box(req)
  local box = req.box and int(req.box, nil, 1, 14, "box") or nil
  local list, b = A.pcBox(game(), box)
  return { box = b, contents = list }
end

-- ------------------------------------------------------------------ grant audit

-- Every grant in the logic's catalog and how the bridge tells whether the
-- player holds it (route.lua STORY flags, items, badges, ...); `unmapped`
-- lists the ones it cannot read.
function C.grant_audit() return P.route().grantAudit() end
