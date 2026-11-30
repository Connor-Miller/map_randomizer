-- Scene markers (ADR 0013 amendment, 2026-11-29): gifts and battles that a
-- map's scene script or coord event starts, not a person's own script. Mr.
-- Pokemon's Mystery Egg, the Burned Tower rival, the Route 32 Miracle Seed.
-- Pure Lua over the map row and data.gen2Scripts, like logic/interest.lua,
-- whose walker (Interest.analyze) reads each script.
--
-- An entry is pending while the map's scene is the event's scene (a coord
-- event fires only then; a scene script runs only then) and one of its
-- grants is live under the flags (Interest's test rules). It is drawn over
-- the first map object the script moves, turns or emotes over (script object
-- n is map object n - 1; 0 is the player), else over a coord event's own
-- cell. A scene script with neither is not drawn.
--
-- `sdefer` (a scene script that runs its body after the map fades in, Mr.
-- Pokemon's) is not a branch to the walker, so its target is walked too.

local req = ...
if type(req) ~= "function" then req = require end
local Interest = req("logic.interest")

local Scenes = {}

local KINDS = { gift = true, trainer = true, battle = true, trade = true }

-- the root key plus what it defers (the walker follows calls and jumps
-- itself, but not sdefer)
local function keysOf(root, scripts)
  local keys, seen = { root }, { [root] = true }
  for _, r in ipairs(scripts[root] or {}) do
    if r.op == "sdefer" and r.script and not seen[r.script] and type(scripts[r.script]) == "table" then
      seen[r.script] = true
      keys[#keys + 1] = r.script
    end
  end
  return keys
end

-- the first map object (1-based list index) the scripts act on
local function objectOf(keys, scripts, def)
  for _, k in ipairs(keys) do
    for _, r in ipairs(scripts[k] or {}) do
      local n = tonumber(r.object)
      if n and n >= 2 and def.objects and def.objects[n - 1] then return n - 1 end
    end
  end
  return nil
end

-- entries = { { scene = true, sceneId, kind = "coord"|"scene", x?, y?, object?
--   (the object's entry index: obj.index or list index), key, sites } }
function Scenes.classify(mapId, def, scripts, opts)
  opts = opts or {}
  local names = opts.names or Interest.names({})
  local memo = opts.memo or {}
  local out = {}
  if not (def and scripts) then return out end
  local function add(kind, ev)
    local key = ev.scriptKey
    if type(key) ~= "string" or type(scripts[key]) ~= "table" then return end
    local keys = keysOf(key, scripts)
    local sites = {}
    for _, k in ipairs(keys) do
      local hit = memo[k]
      if not hit then
        local s, cut = Interest.analyze(k, scripts)
        hit = { sites = s, truncated = cut }
        memo[k] = hit
      end
      for _, s in ipairs(hit.sites) do
        if KINDS[s.kind] then
          sites[#sites + 1] = { kind = s.kind, conds = s.conds, label = Interest.siteLabel(names, s) }
        end
      end
    end
    if #sites == 0 then return end
    local objIndex = objectOf(keys, scripts, def)
    local obj = objIndex and def.objects[objIndex]
    out[#out + 1] = { scene = true, kind = kind, sceneId = tonumber(ev.sceneId) or 0, key = key,
      x = kind == "coord" and ev.x or nil, y = kind == "coord" and ev.y or nil,
      object = obj and (obj.index or objIndex) or nil, sites = sites }
  end
  for _, ev in ipairs(def.coordEvents or {}) do add("coord", ev) end
  -- scenes may sit at [0] (scene 0) as well as 1..n
  local list = {}
  for i, ev in pairs(def.sceneScripts or {}) do
    if type(i) == "number" and type(ev) == "table" then list[#list + 1] = { i = i, ev = ev } end
  end
  table.sort(list, function(a, b) return a.i < b.i end)
  for _, e in ipairs(list) do add("scene", e.ev) end
  return out
end

-- kind, label while the entry is pending, or nil. `scene` is the map's
-- current scene number.
function Scenes.evaluate(entry, check, scene)
  if (tonumber(scene) or 0) ~= entry.sceneId then return nil end
  return Interest.evaluate({ sites = entry.sites }, check)
end

return Scenes
