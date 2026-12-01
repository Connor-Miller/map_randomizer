-- The bridge's read-only window onto mod/logic/ (dev-only, like `progress`
-- reading completion.lua): one module loader shared by route.lua and
-- play.lua, plus the level-scaling preview.
--
-- Loaded by play.lua as `loadfile(logic.lua)(P)`.

local P = ...
local A, json = P.A, P.json

local L = {}

local root = P.here .. "/../../mod/"
local loaded = {}

-- require-style loader the mod/logic files accept as their chunk argument
-- (`local req = ...`); nil when the file is missing.
function L.require(name, optional)
  local hit = loaded[name]
  if hit ~= nil then return hit or nil end
  local path = root .. name:gsub("%.", "/") .. ".lua"
  local chunk, err = loadfile(path)
  if not chunk then
    if optional then loaded[name] = false return nil end
    P.reject("internal", "cannot load " .. path .. ": " .. tostring(err))
  end
  local ok, v = pcall(chunk, function(n) return L.require(n) end)
  if not ok then
    if optional then loaded[name] = false return nil end
    P.reject("internal", "cannot run " .. path .. ": " .. tostring(v))
  end
  loaded[name] = v
  return v
end

-- ------------------------------------------------------------------ scaling

-- Badges held as the mod counts them (Scaling.BADGE_FLAGS: the 16
-- EVENT_BEAT_<leader> flags).
local function badgeCount(Scaling)
  local g = P.game()
  local n = 0
  for _, f in ipairs(Scaling.BADGE_FLAGS or {}) do
    if A.flag(g, f) then n = n + 1 end
  end
  return n
end

-- Is the mod scaling battles right now? exports.scaling.on (ADR 0008); no
-- export at all means an older mod without scaling.
-- The mod's difficulty window (exports.scaling.window, ADR 0017): nil on
-- Easy. Previews take it, so Medium and Hard levels are what they show
-- (Hard's extra members are not in a trainer preview).
function L.window()
  local inp = A.routeInputs(P.game())
  local s = inp.exports and inp.exports.scaling
  return type(s) == "table" and type(s.window) == "table" and s.window or nil
end

local function scalingOn()
  local inp = A.routeInputs(P.game())
  local s = inp.exports and inp.exports.scaling
  return type(s) == "table" and s.on ~= false
end

-- What a trainer will field: { levels, species } after scaling (or vanilla
-- when scaling is off), plus vanilla_levels. info is A.trainerInfo(...).
--
-- Uses Scaling.preview("trainer", classId, party, badges, pokemon) (the
-- mod's read-only preview); with an older scaling.lua that lacks it, runs
-- Scaling.party (what the trainer.party hook applies) on a copy. Either way a
-- gym leader's own badge does not count against him.
function L.trainerPreview(info)
  local vanilla = info and info.levels or {}
  local out = { vanilla_levels = vanilla, levels = vanilla, scaled = false }
  if not info or not scalingOn() then return out end
  local Scaling = L.require("logic.scaling", true)
  if not Scaling then return out end
  local g = P.game()
  local plain = {}
  for i, row in ipairs(info.roster or {}) do
    local moves = {}
    for _, mv in ipairs(row.moves or {}) do moves[#moves + 1] = type(mv) == "table" and mv.id or mv end
    plain[i] = { species = row.species, level = row.level, moves = moves }
  end
  local k = badgeCount(Scaling)
  local classId = info.classId
  local result
  local own = Scaling.GYM_LEADERS and Scaling.GYM_LEADERS[classId]
  if own and A.flag(g, own) then k = math.max(0, k - 1) end  -- his own badge never counts
  if type(Scaling.preview) == "function" then
    local ok, r = pcall(Scaling.preview, "trainer", classId, plain, k, g.data and g.data.pokemon, L.window())
    if ok and type(r) == "table" then result = r end
  end
  if not result and type(Scaling.party) == "function" then
    local ok, r = pcall(Scaling.party, classId, plain, k, g.data and g.data.pokemon)
    if ok and type(r) == "table" then result = r end
  end
  if not result then return out end
  local levels, species = {}, {}
  for i, m in ipairs(result) do
    levels[i] = m.level
    species[i] = m.species
  end
  out.levels, out.species, out.scaled = levels, species, true
  return out
end

-- The level a forced static battle (a scene's loadwildmon) will have: the
-- data's own scaled level when it carries one, else Scaling.preview("static",
-- ...) when the mod offers it, else the vanilla level.
function L.staticLevel(row)
  if type(row.scaledLevel) == "number" then return row.scaledLevel end
  local Scaling = L.require("logic.scaling", true)
  if Scaling and type(Scaling.preview) == "function" and scalingOn() then
    local g = P.game()
    local ok, r = pcall(Scaling.preview, "static", nil, { { species = row.species, level = row.level } },
      badgeCount(Scaling), g.data and g.data.pokemon, L.window())
    if ok and type(r) == "table" and r[1] and r[1].level then return r[1].level end
  end
  return row.level
end

-- The expected wild band now (exports.levelFor[badges]) for summaries.
function L.wildBand()
  local band = A.levelBand(P.game())
  return band or json.null
end

return L
