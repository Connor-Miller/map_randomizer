-- Which map objects still have something for the player (ADR 0013).
--
-- Pure Lua over the player's own imported data: the map's object rows and the
-- decoded script rows (data.gen2Scripts, keyed "bank:addr"; branch rows name
-- another key). Nothing here is ROM-derived; the only hand-written input is
-- the catalog's key areas, which name where the story NPCs stand.
--
-- An object's script is walked once per map load. The walk follows every
-- branch and remembers, per path, the flag tests it passed (checkevent X then
-- iftrue/iffalse, checkflag for engine flags, checkitem for the bag). Wherever a path reaches a
-- grant it records a SITE: the grant plus the tests on the way to it.
--
--   gift    giveitem / verbosegiveitem / verbosegiveitemvar / givepoke /
--           giveegg / givepokemail
--   trade   trade N (done = the save's wTradeFlags bit N, not an event flag)
--   trainer loadtrainer ... startbattle (gym leaders, rivals, executives)
--   battle  loadwildmon ... startbattle (Sudowoodo, the Electrodes, ...)
--   event   setevent X: live while X is clear. Only counted for the story
--           NPC of a key area (catalog.keyAreas), where it is the scene the
--           key area grants (Kurt's first talk, Jasmine at the lighthouse).
--
-- A path through checkmoney / checkcoins / takemoney / takecoins is a
-- purchase (the Game Corner prize vendors, Moomoo milk), not a gift: its
-- sites are dropped.
--
-- A site is live when every test on its path holds now. A test the walk
-- cannot read (yesorno, checkpoke, checkmoney, random, readvar, ...) is not a
-- test at all: both branches stay open. So the answer is "some path that the
-- flags allow still reaches a grant". Trainer objects (type 2) are live while
-- their beaten flag is clear; item balls (type 1) while they are on the map.
--
-- Misses and false hits are listed in ADR 0013.

local I = {}

-- ops that leave wScriptVar alone, so a checkevent still governs a later
-- iftrue past them
local NEUTRAL = {}
for op in ([[opentext closetext writetext farwritetext waitbutton promptbutton
  faceplayer playsound waitsfx playmusic pause turnobject applymovement
  applymovementlasttalked showemote cry setevent clearevent setflag clearflag
  setscene setmapscene appear disappear moveobject refreshmap winlosstext
  setlasttalked closewindow itemnotify follow stopfollow faceobject
  dontrestartmapmusic musicfadeout playmapmusic waitbutton loadtrainer
  loadwildmon]]):gmatch("%S+") do NEUTRAL[op] = true end

-- ops that end the current script (or return to the scall that reached it)
local ENDS = {}
for op in ([[end endcallback jumptext jumptextfaceplayer farjumptext jumpstd
  reloadmap warp warpcheck newloadmap credits halloffame]]):gmatch("%S+") do ENDS[op] = true end

local GIFTS = { giveitem = true, verbosegiveitem = true, verbosegiveitemvar = true,
  givepoke = true, giveegg = true, givepokemail = true }

local NO_FLAG = { [65535] = true, [-1] = true }

local SHOP = { checkmoney = true, checkcoins = true, takemoney = true, takecoins = true, pokemart = true }

local MAX_STEPS = 6000

local function condKey(conds)
  local parts = {}
  for i, c in ipairs(conds) do parts[i] = c.t .. c.id .. (c.want and "+" or "-") end
  table.sort(parts)
  return table.concat(parts, ",")
end

local function knownKey(known)
  local parts = {}
  for k, v in pairs(known) do parts[#parts + 1] = k .. (v and "+" or "-") end
  table.sort(parts)
  return table.concat(parts, ",")
end

local function copy(t)
  local out = {}
  for k, v in pairs(t) do out[k] = v end
  return out
end

-- The sites one script reaches. `scripts` is data.gen2Scripts. Returns a
-- list of { kind, conds = { { t = "event"|"engine"|"trade", id, want } },
-- detail } and whether the walk was cut short (steps > MAX_STEPS).
function I.analyze(rootKey, scripts)
  local sites, seenSite = {}, {}
  local visited = {}
  local steps, truncated = 0, false

  local function addSite(kind, conds, detail, shop)
    if shop then return end
    local sig = kind .. "|" .. tostring(detail.item or detail.species or detail.trade or detail.flag
      or (detail.class and detail.class .. ":" .. tostring(detail.member)) or "") .. "|" .. condKey(conds)
    if seenSite[sig] then return end
    seenSite[sig] = true
    local c = {}
    for i, v in ipairs(conds) do c[i] = { t = v.t, id = v.id, want = v.want } end
    sites[#sites + 1] = { kind = kind, conds = c, detail = detail }
  end

  -- a path: script key, row index, tests passed, flags known on this path,
  -- the register (what the last check tested), the battle being loaded, the
  -- scall return stack
  local stack = { { key = rootKey, idx = 1, conds = {}, known = {}, reg = nil, load = nil, ret = {} } }
  while #stack > 0 do
    local p = table.remove(stack)
    local rows = scripts[p.key]
    local vkey = p.key .. "#" .. p.idx .. "#" .. knownKey(p.known) .. "#" .. #p.ret
    if type(rows) ~= "table" or visited[vkey] then
      -- an unknown key or a loop: drop the path
    else
      visited[vkey] = true
      local alive = true
      while alive do
        steps = steps + 1
        if steps > MAX_STEPS then truncated = true; alive = false; stack = {}; break end
        local r = rows[p.idx]
        if r == nil then
          -- ran off the end of the rows: treat as `end`
          r = { op = "end" }
        end
        local op = r.op
        p.idx = p.idx + 1
        local function branch(target, want)
          -- the path that takes `target` when the register's flag == want
          local reg = p.reg
          local takeOk, fallOk = true, true
          local takeConds, fallConds = p.conds, p.conds
          local takeKnown, fallKnown = p.known, p.known
          if reg then
            local kid = reg.t .. reg.id
            local k = p.known[kid]
            if k ~= nil then
              takeOk, fallOk = (k == want), (k ~= want)
            else
              takeConds = copy(p.conds); takeConds[#takeConds + 1] = { t = reg.t, id = reg.id, want = want }
              fallConds = copy(p.conds); fallConds[#fallConds + 1] = { t = reg.t, id = reg.id, want = not want }
              takeKnown = copy(p.known); takeKnown[kid] = want
              fallKnown = copy(p.known); fallKnown[kid] = not want
            end
          end
          if takeOk and target then
            stack[#stack + 1] = { key = target, idx = 1, conds = takeConds, known = takeKnown,
              reg = p.reg, load = p.load, ret = p.ret, shop = p.shop }
          end
          if fallOk then
            p.conds, p.known = fallConds, fallKnown
          else
            alive = false
          end
        end

        if op == "checkevent" then
          p.reg = { t = "event", id = r.event }
        elseif op == "checkflag" then
          p.reg = { t = "engine", id = r.flag }
        elseif op == "checkitem" then
          local item = r.item or (r.args and r.args[1])
          p.reg = item and { t = "item", id = item } or nil
        elseif op == "iftrue" then
          branch(r.script, true)
        elseif op == "iffalse" then
          branch(r.script, false)
        elseif op == "ifequal" or op == "ifnotequal" or op == "ifgreater" or op == "ifless" then
          -- a value test the walk cannot read: both ways
          if r.script then
            stack[#stack + 1] = { key = r.script, idx = 1, conds = p.conds, known = p.known,
              reg = nil, load = p.load, ret = p.ret, shop = p.shop }
          end
        elseif op == "sjump" or op == "farsjump" then
          if r.script then p.key, p.idx, rows = r.script, 1, scripts[r.script] end
          if type(rows) ~= "table" then alive = false end
        elseif op == "scall" or op == "farscall" then
          if r.script and type(scripts[r.script]) == "table" then
            local ret = copy(p.ret)
            ret[#ret + 1] = { key = p.key, idx = p.idx }
            p.ret = ret
            p.key, p.idx, rows = r.script, 1, scripts[r.script]
          end
        elseif ENDS[op] then
          local n = #p.ret
          if n == 0 then
            alive = false
          else
            local top = p.ret[n]
            local ret = copy(p.ret)
            ret[n] = nil
            p.ret = ret
            p.key, p.idx, rows = top.key, top.idx, scripts[top.key]
          end
        elseif GIFTS[op] then
          local detail = { op = op }
          if op == "givepoke" then detail.species = r.species
          elseif op == "giveegg" then detail.species = r.args and r.args[1]; detail.egg = true
          elseif op == "verbosegiveitemvar" then detail.item = r.args and r.args[1]
          else detail.item = r.item end
          addSite("gift", p.conds, detail, p.shop)
          p.reg = nil
        elseif op == "trade" then
          local id = r.trade
          local conds = copy(p.conds)
          conds[#conds + 1] = { t = "trade", id = id, want = false }
          addSite("trade", conds, { trade = id }, p.shop)
          p.reg = nil
        elseif op == "startbattle" then
          local load = p.load
          if load and load.class then
            addSite("trainer", p.conds, { class = load.class, member = load.member }, p.shop)
          elseif load and load.species then
            addSite("battle", p.conds, { species = load.species }, p.shop)
          end
          p.reg = nil
        elseif op == "setevent" then
          local kid = "event" .. tostring(r.event)
          if p.known[kid] == nil then
            local conds = copy(p.conds)
            conds[#conds + 1] = { t = "event", id = r.event, want = false }
            addSite("event", conds, { flag = r.event }, p.shop)
          elseif p.known[kid] == false then
            addSite("event", p.conds, { flag = r.event }, p.shop)
          end
          local known = copy(p.known)
          known[kid] = true
          p.known = known
        elseif op == "clearevent" then
          local known = copy(p.known)
          known["event" .. tostring(r.event)] = false
          p.known = known
        elseif not NEUTRAL[op] then
          p.reg = nil
        end
        if SHOP[op] then p.shop = true end
        if op == "loadtrainer" then p.load = { class = r.class, member = r.member }
        elseif op == "loadwildmon" then p.load = { species = r.species } end
      end
    end
  end
  return sites, truncated
end

-- ---- names, from the player's own data -------------------------------------

-- Index tables for labels: items by index, species by index, trainer classes
-- by index, trades by id. Everything optional; a missing name is a number.
function I.names(data)
  data = data or {}
  local n = { items = {}, species = {}, classes = {}, trades = {} }
  for id, def in pairs(data.items or {}) do
    if type(def) == "table" and def.index then n.items[def.index] = id end
  end
  for id, def in pairs(data.pokemon or {}) do
    if type(def) == "table" and def.index then n.species[def.index] = id end
  end
  local tr = data.gen2Trainers or data.trainers
  for id, def in pairs(type(tr) == "table" and tr.classes or {}) do
    if type(def) == "table" and def.index then n.classes[def.index] = def end
  end
  local ev = data.gen2EventTables or data.events
  for _, t in ipairs(type(ev) == "table" and ev.trades or {}) do
    if type(t) == "table" and t.id then n.trades[t.id] = t end
  end
  return n
end

local function pretty(id)
  return (tostring(id):gsub("_", " "))
end

local function trainerLabel(names, class, member)
  local c = names.classes[class]
  if not c then return "TRAINER" end
  local t = c.trainers and c.trainers[member]
  local who = t and t.name
  if who and who ~= c.name then return pretty(c.name) .. " " .. pretty(who) end
  return pretty(c.name)
end

local function siteLabel(names, site)
  local d = site.detail
  if site.kind == "trainer" then return trainerLabel(names, d.class, d.member) end
  if site.kind == "battle" then return pretty(names.species[tonumber(d.species)] or "WILD") end
  if site.kind == "trade" then
    local t = names.trades[d.trade]
    if t then return ("TRADE %s FOR %s"):format(pretty(t.give), pretty(t.get)) end
    return "TRADE"
  end
  if site.kind == "gift" then
    if d.egg then return "EGG" end
    if d.species then return pretty(names.species[tonumber(d.species)] or "POKEMON") end
    return pretty(names.items[tonumber(d.item)] or "ITEM")
  end
  return "EVENT"
end
-- read-only: the label a site shows (mod/markers.lua's scene markers)
I.siteLabel = siteLabel

-- ---- per map ---------------------------------------------------------------

-- The story NPC of each key area on this map: the scripted object nearest
-- its cell (a key area's cell is where the player stands to talk, or the
-- NPC's own cell), within 2 cells. One object per key area, so the people
-- around Elm keep their own kinds.
-- `home` (optional): index -> { x, y }, where each object stood before any
-- script moved it. The engine's moveobject writes into the map's own object
-- rows (Elm walks from (5,2) to (3,4) during his intro), so reading the live
-- rows could hand Elm's key area to the ball beside his desk.
local function storyObjects(keyAreas, mapId, def, home)
  local out = {}
  for _, ka in ipairs(keyAreas or {}) do
    if ka.map == mapId and not ka.anywhere and not ka.optional and ka.x and ka.y then
      local best, bestD
      for i, obj in ipairs(def.objects or {}) do
        if obj.type == 0 and obj.scriptKey then
          local h = home and home[obj.index or i]
          local ox, oy = h and h[1] or obj.x, h and h[2] or obj.y
          local d = math.max(math.abs(ka.x - ox), math.abs(ka.y - oy))
          if d <= 2 and (not bestD or d < bestD) then best, bestD = i, d end
        end
      end
      if best and not out[best] then out[best] = ka.label or ka.id end
    end
  end
  return out
end

-- One entry per object that could ever be marked:
--   { index, x, y, hideFlag, trainerFlag?, item?, sites, story?, labelFor }
-- `memo` (optional) caches I.analyze by script key across maps.
function I.classifyMap(mapId, def, scripts, opts)
  opts = opts or {}
  local names = opts.names or I.names({})
  local memo = opts.memo or {}
  local out = { mapId = mapId, entries = {}, truncated = {} }
  local story = storyObjects(opts.keyAreas, mapId, def or {}, opts.home)
  for i, obj in ipairs(def and def.objects or {}) do
    local e = { index = obj.index or i, x = obj.x, y = obj.y,
      hideFlag = (obj.eventFlag and not NO_FLAG[obj.eventFlag]) and obj.eventFlag or nil, sites = {} }
    if obj.type == 1 and obj.itemball then
      e.item = obj.itemball.item
      e.itemLabel = pretty(names.items[tonumber(obj.itemball.item)] or "ITEM")
    end
    if obj.type == 2 and obj.trainer and obj.trainer.event then
      e.trainerFlag = obj.trainer.event
      e.trainerLabel = trainerLabel(names, obj.trainer.class, obj.trainer.member)
    end
    local key = obj.scriptKey
    if key and scripts and obj.type ~= 1 then
      local hit = memo[key]
      if not hit then
        local sites, cut = I.analyze(key, scripts)
        hit = { sites = sites, truncated = cut }
        memo[key] = hit
      end
      if hit.truncated then out.truncated[#out.truncated + 1] = e.index end
      e.story = story[i]
      for _, s in ipairs(hit.sites) do
        -- a one-shot scene counts only for a story NPC
        if s.kind ~= "event" or e.story then
          e.sites[#e.sites + 1] = { kind = s.kind, conds = s.conds, label = siteLabel(names, s) }
        end
      end
    end
    if e.item or e.trainerFlag or #e.sites > 0 then out.entries[#out.entries + 1] = e end
  end
  return out
end

-- ---- evaluation ------------------------------------------------------------

-- `check` = { event = fn(id) -> bool, engine = fn(id) -> bool|nil,
-- trade = fn(id) -> bool|nil, item = fn(itemIndex) -> bool|nil }. A test that answers nil cannot be read and
-- holds either way.
local function holds(c, check)
  local fn = check[c.t]
  if not fn then return true end
  local v = fn(c.id)
  if v == nil then return true end
  return (v == true) == c.want
end

local function live(site, check)
  for _, c in ipairs(site.conds) do
    if not holds(c, check) then return false end
  end
  return true
end

-- Gym leaders whose badge or TM comes after the battle (Whitney cries
-- first; Clair sends you to the Dragon's Den): after the fight the leader
-- keeps a story marker until the TM is given (pret maps/*Gym*.asm setevent).
-- Keyed by the gym key area id; the value is the event flag NAME.
I.LEADER_TM = {
  FALKNER = "EVENT_GOT_TM31_MUD_SLAP", BUGSY = "EVENT_GOT_TM49_FURY_CUTTER",
  WHITNEY = "EVENT_GOT_TM45_ATTRACT", MORTY = "EVENT_GOT_TM30_SHADOW_BALL",
  CHUCK = "EVENT_GOT_TM01_DYNAMICPUNCH", JASMINE = "EVENT_GOT_TM23_IRON_TAIL",
  PRYCE = "EVENT_GOT_TM16_ICY_WIND", CLAIR = "EVENT_GOT_TM24_DRAGONBREATH",
}

-- the kind shown when an object has several things pending
I.PRIORITY = { trainer = 1, battle = 2, story = 3, trade = 4, gift = 5, item = 6 }

-- kind, label for one entry now, or nil. Hidden objects (their event flag
-- set) are never marked.
function I.evaluate(e, check)
  if e.hideFlag and check.event(e.hideFlag) == true then return nil end
  if e.item then return "item", e.itemLabel end
  local best, label
  local function offer(kind, l)
    if not best or I.PRIORITY[kind] < I.PRIORITY[best] then best, label = kind, l end
  end
  if e.trainerFlag and check.event(e.trainerFlag) ~= true then offer("trainer", e.trainerLabel) end
  for _, s in ipairs(e.sites) do
    if live(s, check) then
      local kind = s.kind
      -- at a key area anything pending but a fight is the story beat
      if e.story and kind ~= "trainer" and kind ~= "battle" then kind = "story" end
      offer(kind, kind == "story" and e.story or s.label)
    end
  end
  -- a gym leader beaten but not done (badge or TM still to come): story
  if e.story and I.LEADER_TM[e.story] and check.event(I.LEADER_TM[e.story]) ~= true then
    offer("story", e.story)
  end
  return best, label
end

-- Counts per kind for a classified map under `check` (tests and tools).
function I.count(classified, check)
  local counts = {}
  for _, e in ipairs(classified.entries) do
    local kind = I.evaluate(e, check)
    if kind then counts[kind] = (counts[kind] or 0) + 1 end
  end
  return counts
end

return I
