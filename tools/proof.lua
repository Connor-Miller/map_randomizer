-- Dev-only: write the proof for a seed (ADR 0002): the region and door graph
-- colored by sphere, plus the playthrough as JSON.
--
--   luajit tools/proof.lua [seed] [--scope full|johto] [--vanilla] [--out DIR] [--needs-learner]
--
-- Writes to out/ (gitignored):
--   proof-<seed>.dot   region graph (Graphviz): regions that hold a door, a
--                      connection or a key area; walk paths between them on
--                      one map are contracted into one edge labelled with the
--                      first requirement on the way
--   proof-<seed>.json  spheres, key areas with their first sphere, the layout,
--                      door counts, the anti-strand check (strandings = 0,
--                      the forced moves and every one-way edge in use, all
--                      covered by the region check), completion spheres
--   proof-<seed>.html  self-contained SVG: one node per map, laid out in
--                      columns by the sphere it is first reached in, door edges
--                      between maps; open in any browser (no Graphviz needed)
-- If `dot` is on PATH it also renders proof-<seed>.svg from the DOT file.

local Cache = dofile((debug.getinfo(1, "S").source:sub(2):match("^(.*)/") or ".") .. "/lib/cache.lua")
local ROOT = Cache.setup()
local Seed = require("logic.seed")
local World = require("logic.world")
local Logic = require("logic.logic")
local Doors = require("logic.doors")
local Req = require("logic.req")
local Strand = require("logic.strand")
local Completion = require("logic.completion")

local needsLearner
local input, vanilla, outDir, scope = nil, nil, nil, "full"
local i = 1
while i <= #arg do
  local a = arg[i]
  if a == "--vanilla" then vanilla = true
  elseif a == "--out" then i = i + 1; outDir = arg[i]
  elseif a == "--scope" then i = i + 1; scope = arg[i]
  elseif a == "--needs-learner" then needsLearner = true
  elseif tonumber(a) then input = tonumber(a)
  else io.stderr:write("unknown argument " .. a .. "\n"); os.exit(2) end
  i = i + 1
end
input = input or (os.time() % 4294967296)
outDir = outDir or (ROOT .. "/out")
os.execute(("mkdir -p '%s'"):format(outDir))

if scope ~= "full" and scope ~= "johto" then io.stderr:write("--scope must be full or johto\n"); os.exit(2) end
local wd = Cache.worldData()
wd.scope = scope
wd.hmFree = not needsLearner
local world = Seed.world(Cache.load("maps"), Cache.load("tilesets"), wd)
local derived, layout, result
if vanilla then
  layout = World.vanillaLayout(world)
  result = Logic.run(world, layout)
  result.strand = Strand.check(world, result)
  derived = "vanilla"
else
  derived, layout, result = Seed.beatable(world, input)
end
local name = "proof-" .. (scope == "full" and "" or (scope .. "-")) .. tostring(derived)

-- ---------------------------------------------------------------- colors
local PALETTE = { "#1f77b4", "#2ca02c", "#ff7f0e", "#9467bd", "#8c564b", "#e377c2", "#17becf",
  "#bcbd22", "#d62728", "#7f7f7f", "#393b79", "#637939", "#8c6d31", "#843c39", "#7b4173" }
local UNREACHED = "#dddddd"
local function color(s)
  if s == nil then return UNREACHED end
  return PALETTE[(s % #PALETTE) + 1]
end

-- ---------------------------------------------------------------- JSON
local function jsonString(s)
  return '"' .. tostring(s):gsub('[%c"\\]', function(c)
    if c == '"' then return '\\"' elseif c == "\\" then return "\\\\" end
    return string.format("\\u%04x", c:byte())
  end) .. '"'
end
local function json(v, indent)
  indent = indent or ""
  local t = type(v)
  if t == "nil" then return "null" end
  if t == "boolean" or t == "number" then return tostring(v) end
  if t == "string" then return jsonString(v) end
  local inner = indent .. "  "
  if #v > 0 or next(v) == nil then
    local parts = {}
    for _, x in ipairs(v) do parts[#parts + 1] = inner .. json(x, inner) end
    if #parts == 0 then return "[]" end
    return "[\n" .. table.concat(parts, ",\n") .. "\n" .. indent .. "]"
  end
  local keys = {}
  for k in pairs(v) do keys[#keys + 1] = tostring(k) end
  table.sort(keys)
  local parts = {}
  for _, k in ipairs(keys) do parts[#parts + 1] = inner .. jsonString(k) .. ": " .. json(v[k], inner) end
  return "{\n" .. table.concat(parts, ",\n") .. "\n" .. indent .. "}"
end

local counts = Doors.counts(world.doors)
local pairs_ = {}
do
  local seen = {}
  for _, d in ipairs(world.doors.list) do
    local b = layout[d.id]
    if b and not seen[d.id] then
      seen[d.id], seen[b] = true, true
      pairs_[#pairs_ + 1] = { d.id, b }
    end
  end
end
local keyList = {}
for _, k in ipairs(world.keyAreas) do
  if not k.optional then keyList[#keyList + 1] = { id = k.id, map = k.map, x = k.x, y = k.y, sphere = result.firstSphere[k.id],
    requires = Req.show(k.req), grants = k.grants } end
end
local sphereList = {}
for idx, s in ipairs(result.spheres) do
  sphereList[#sphereList + 1] = { index = idx - 1, keyAreas = s.keyAreas, regionsReached = s.regions, newRegions = s.newRegions }
end
local fixedReasons = {}
for k, v in pairs(counts.reasons) do fixedReasons[k] = v end
local proof = {
  scope = scope, inputSeed = not vanilla and input or nil, seed = derived, attempts = result.attempts,
  beatable = result.beatable, goal = world.goal, goalReached = result.goalReached,
  spheres = sphereList, keyAreas = keyList, layout = pairs_,
  doors = { total = counts.total, pairable = counts.pairable, fixed = counts.fixed, fixedByReason = fixedReasons },
  strandings = result.strand.strandings,
  strandCheck = {
    rule = "every reached region gets back to the start (walk, black out or fly) under the names any player there must hold; see logic/strand.lua",
    regionsChecked = result.strand.checkedRegions,
    forcedMoves = (function()
      local out = {}
      for _, f in ipairs(result.strand.forced) do
        out[#out + 1] = { id = f.id, from = Strand.node(world, f.from), to = Strand.node(world, f.to), ok = f.ok }
      end
      return out
    end)(),
    failures = (function()
      local out = {}
      for _, f in ipairs(result.strand.failures) do out[#out + 1] = Strand.describe(world, f) end
      return out
    end)(),
    oneWayEdges = (function()
      local out = {}
      for _, e in ipairs(Strand.oneWayEdges(world, result)) do
        out[#out + 1] = { from = Strand.node(world, e.from), to = Strand.node(world, e.to), req = e.req, kind = e.kind, note = e.note }
      end
      return out
    end)(),
  },
  completion = Completion.spheres(result, scope),
  missing = result.missing,
}
local f = assert(io.open(outDir .. "/" .. name .. ".json", "w"))
f:write(json(proof), "\n")
f:close()

-- ---------------------------------------------------------------- DOT
-- interesting regions: door exits/arrivals, connection borders, key areas
local interesting = {}
for _, d in ipairs(world.doors.list) do
  for _, n in ipairs(d.exitNodes) do interesting[n] = true end
  for _, n in ipairs(d.arrivalNodes) do interesting[n] = true end
end
for _, e in ipairs(world.edges) do
  if e.kind ~= "walk" then interesting[e.from] = true; interesting[e.to] = true end
end
local keyAt = {}
for _, k in ipairs(world.keyAreas) do
  if k.optional then goto nextKey end
  for _, n in ipairs(k.nodes) do
    interesting[n] = true
    keyAt[n] = keyAt[n] and (keyAt[n] .. "\\n" .. k.id) or k.id
  end
  ::nextKey::
end
for _, s in ipairs(world.start) do interesting[s] = true end

local adj = result.adj
local walkAdj = {}
for _, e in ipairs(world.edges) do
  if e.kind == "walk" then
    local l = walkAdj[e.from]
    if not l then l = {}; walkAdj[e.from] = l end
    l[#l + 1] = e
  end
end

local lines = { "digraph proof {", '  graph [rankdir=LR, overlap=false, fontname="Helvetica"];',
  '  node [shape=box, style="rounded,filled", fontname="Helvetica", fontsize=9];',
  '  edge [fontname="Helvetica", fontsize=7];' }
local ids = {}
for n in pairs(interesting) do ids[#ids + 1] = n end
table.sort(ids)
for _, n in ipairs(ids) do
  local node = world.nodes[n]
  local s = result.nodeSphere[n]
  local label = ("%s r%d\\nsphere %s"):format(node.map, node.region, s and tostring(s) or "-")
  if keyAt[n] then label = label .. "\\n" .. keyAt[n] end
  lines[#lines + 1] = ('  n%d [label="%s", fillcolor="%s"%s];'):format(n, label, color(s),
    keyAt[n] and ", penwidth=2" or "")
end
-- contracted walk edges between interesting regions on one map
for _, n in ipairs(ids) do
  local seen, queue, head = { [n] = true }, { { n, nil } }, 1
  local found = {}
  while head <= #queue do
    local cur, firstReq = queue[head][1], queue[head][2]
    head = head + 1
    for _, e in ipairs(walkAdj[cur] or {}) do
      if not seen[e.to] then
        seen[e.to] = true
        local r = firstReq or e.req
        if interesting[e.to] then
          found[#found + 1] = { e.to, r }
        else
          queue[#queue + 1] = { e.to, r }
        end
      end
    end
  end
  for _, fe in ipairs(found) do
    local r = fe[2]
    lines[#lines + 1] = ('  n%d -> n%d [color="#999999"%s];'):format(n, fe[1], r and (', label="' .. Req.show(r) .. '"') or "")
  end
end
for _, n in ipairs(ids) do
  for _, e in ipairs(adj[n] or {}) do
    if e.kind ~= "walk" and interesting[e.to] then
      local style = e.kind == "door" and 'color="#d62728", penwidth=1.5' or 'color="#555555"'
      local label = e.req and Req.show(e.req) or (e.kind ~= "door" and e.kind or nil)
      lines[#lines + 1] = ("  n%d -> n%d [%s%s];"):format(n, e.to, style, label and (', label="' .. label .. '"') or "")
    end
  end
end
lines[#lines + 1] = "}"
f = assert(io.open(outDir .. "/" .. name .. ".dot", "w"))
f:write(table.concat(lines, "\n"), "\n")
f:close()

-- ---------------------------------------------------------------- HTML/SVG
-- one node per map, column = first sphere any of its regions is reached
local mapSphere, mapKeys = {}, {}
for n, s in pairs(result.nodeSphere) do
  local m = world.nodes[n].map
  if mapSphere[m] == nil or s < mapSphere[m] then mapSphere[m] = s end
end
for _, k in ipairs(world.keyAreas) do
  if k.optional then goto skip end
  mapKeys[k.map] = mapKeys[k.map] or {}
  local l = mapKeys[k.map]
  l[#l + 1] = k.id .. (result.firstSphere[k.id] and (" (" .. result.firstSphere[k.id] .. ")") or " (-)")
  ::skip::
end
local columns, maxRow = {}, 0
local mapIds = {}
for _, m in ipairs(world.ids) do mapIds[#mapIds + 1] = m end
for _, m in ipairs(mapIds) do
  local c = mapSphere[m] == nil and -1 or mapSphere[m]
  columns[c] = columns[c] or {}
  local col = columns[c]
  col[#col + 1] = m
  if #col > maxRow then maxRow = #col end
end
local colKeys = {}
for c in pairs(columns) do colKeys[#colKeys + 1] = c end
table.sort(colKeys, function(a, b)
  if a == -1 then return false elseif b == -1 then return true end
  return a < b
end)
local COLW, ROWH, W0, H0 = 230, 16, 20, 60
local pos = {}
for ci, c in ipairs(colKeys) do
  for ri, m in ipairs(columns[c]) do pos[m] = { x = W0 + (ci - 1) * COLW, y = H0 + (ri - 1) * ROWH } end
end
local width = W0 * 2 + #colKeys * COLW
local height = H0 + maxRow * ROWH + 40
local function esc(s) return (tostring(s):gsub("&", "&amp;"):gsub("<", "&lt;"):gsub(">", "&gt;"):gsub('"', "&quot;")) end
local svg = {}
svg[#svg + 1] = ('<svg xmlns="http://www.w3.org/2000/svg" width="%d" height="%d" font-family="Helvetica,Arial,sans-serif" font-size="10">')
  :format(width, height)
for ci, c in ipairs(colKeys) do
  svg[#svg + 1] = ('<text x="%d" y="40" font-size="13" font-weight="bold">%s</text>'):format(W0 + (ci - 1) * COLW,
    c == -1 and "unreached" or ("sphere " .. c))
end
-- door edges between maps (each pair once)
local drawn = {}
for _, p in ipairs(pairs_) do
  local a, b = world.doors.byId[p[1]].map, world.doors.byId[p[2]].map
  local k = a < b and (a .. ">" .. b) or (b .. ">" .. a)
  if a ~= b and not drawn[k] and pos[a] and pos[b] then
    drawn[k] = true
    svg[#svg + 1] = ('<line x1="%d" y1="%d" x2="%d" y2="%d" stroke="#d62728" stroke-opacity="0.18"/>')
      :format(pos[a].x + 4, pos[a].y - 3, pos[b].x + 4, pos[b].y - 3)
  end
end
for _, m in ipairs(mapIds) do
  local p = pos[m]
  local s = mapSphere[m]
  local keys = mapKeys[m]
  local title = m .. (keys and ("\nkey areas: " .. table.concat(keys, ", ")) or "")
  svg[#svg + 1] = ('<g><title>%s</title><rect x="%d" y="%d" width="%d" height="%d" rx="3" fill="%s" fill-opacity="0.85"/>' ..
    '<text x="%d" y="%d" fill="%s"%s>%s</text></g>'):format(esc(title), p.x, p.y - 11, COLW - 12, ROWH - 3, color(s),
    p.x + 4, p.y, s == nil and "#555" or "#fff", keys and ' font-weight="bold"' or "", esc(m:sub(1, 34) .. (keys and " *" or "")))
end
svg[#svg + 1] = "</svg>"

local spheresHtml = {}
for _, s in ipairs(sphereList) do
  spheresHtml[#spheresHtml + 1] = ('<li><b style="color:%s">sphere %d</b>: %s</li>'):format(color(s.index), s.index,
    esc(table.concat(s.keyAreas, ", ")))
end
local html = {
  "<!doctype html><html><head><meta charset=\"utf-8\"><title>map_randomizer " .. esc(name) .. "</title>",
  "<style>body{font-family:Helvetica,Arial,sans-serif;margin:16px} .wrap{overflow:auto;border:1px solid #ccc}</style></head><body>",
  ("<h1>map_randomizer proof, seed %s, scope %s</h1>"):format(esc(derived), esc(scope)),
  ("<p>beatable: <b>%s</b>; goal %s reached: %s; %d spheres; %d of %d key areas; %d pairable doors (%d pairs), %d fixed; strandings: %d (%d one-way edges in use, all checked)</p>")
    :format(tostring(result.beatable), esc(world.goal), tostring(result.goalReached), #sphereList,
      #keyList - #result.missing, #keyList, counts.pairable, counts.pairable / 2, counts.fixed, proof.strandings,
      #proof.strandCheck.oneWayEdges),
  "<ol start=\"0\">" .. table.concat(spheresHtml) .. "</ol>",
  "<p>Maps are placed in the column of the first sphere any of their regions is reached in; bold maps (*) hold key areas (hover for details). Red lines are paired doors.</p>",
  '<div class="wrap">' .. table.concat(svg, "\n") .. "</div>",
  "</body></html>",
}
f = assert(io.open(outDir .. "/" .. name .. ".html", "w"))
f:write(table.concat(html, "\n"), "\n")
f:close()

local rendered = false
if os.execute("command -v dot >/dev/null 2>&1") == 0 or os.execute("command -v dot >/dev/null 2>&1") == true then
  rendered = os.execute(("dot -Tsvg '%s/%s.dot' -o '%s/%s.svg'"):format(outDir, name, outDir, name))
end
print(("wrote %s/%s.{json,dot,html}%s"):format(outDir, name, rendered and " and .svg" or " (no dot on PATH: HTML is the rendered view)"))
print(("scope %s, seed %s: beatable %s, %d spheres, %d/%d key areas, strandings %d (%d one-way edges checked), %d interesting regions in the DOT graph")
  :format(scope, tostring(derived), tostring(result.beatable), #sphereList, #keyList - #result.missing, #keyList,
    proof.strandings, #proof.strandCheck.oneWayEdges, #ids))
