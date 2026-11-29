-- Requirement expressions, shared by the catalog, the graph and the sweep.
--
--   nil                      free
--   "NAME"                   the player has NAME (an item, badge, flag or capability)
--   { "A", "B" }             all of them
--   { any = { r1, r2 } }     any of them (each a requirement)
--   { count = {...}, n = 7 } at least n of the listed names
--   { none = "NAME" }        the player does NOT have NAME. Only for gates that
--                            close for a while (the Goldenrod Rockets during the
--                            Radio Tower takeover); the sweep recomputes reach
--                            every sphere, so a temporarily closed cell is fine

local Req = {}

-- noneMode (optional): "relax" makes every { none = X } true, "strict" makes
-- it false; logic/strand.lua uses them to over- and under-approximate reach
local function eval(r, has, noneMode)
  if r == nil then return true end
  local t = type(r)
  if t == "string" then return has[r] == true end
  if r.none then
    if noneMode == "relax" then return true elseif noneMode == "strict" then return false end
    return has[r.none] ~= true
  end
  if r.any then
    for _, s in ipairs(r.any) do
      if eval(s, has, noneMode) then return true end
    end
    return false
  end
  if r.count then
    local n = 0
    for _, name in ipairs(r.count) do
      if has[name] then n = n + 1 end
    end
    return n >= (r.n or #r.count)
  end
  for _, s in ipairs(r) do
    if not eval(s, has, noneMode) then return false end
  end
  return true
end
Req.eval = eval

-- Names a requirement definitely needs: plain names and the members of
-- all-of lists, recursively. any / count / none contribute nothing.
local function definite(r, out)
  out = out or {}
  if r == nil then return out end
  if type(r) == "string" then out[#out + 1] = r; return out end
  if r.any or r.count or r.none then return out end
  for _, s in ipairs(r) do definite(s, out) end
  return out
end
Req.definite = definite

-- Names a requirement mentions, for missing-requirement reports.
local function names(r, out, seen)
  out, seen = out or {}, seen or {}
  if r == nil then return out end
  if type(r) == "string" then
    if not seen[r] then seen[r] = true; out[#out + 1] = r end
    return out
  end
  if r.none then return out end
  for _, s in ipairs(r.any or r.count or r) do names(s, out, seen) end
  return out
end
Req.names = names

-- Human-readable form, for spoilers and the proof.
local function show(r)
  if r == nil then return "-" end
  if type(r) == "string" then return r end
  local parts = {}
  if r.none then return "not " .. r.none end
  if r.any then
    for _, s in ipairs(r.any) do parts[#parts + 1] = show(s) end
    return "(" .. table.concat(parts, " | ") .. ")"
  end
  if r.count then
    return ("%d of [%s]"):format(r.n or #r.count, table.concat(r.count, " "))
  end
  for _, s in ipairs(r) do parts[#parts + 1] = show(s) end
  return table.concat(parts, " + ")
end
Req.show = show

-- Apply derived capabilities (CUT = HM_CUT + HIVE, ...) to a fixpoint.
-- forbid (optional): a name that must not be derived
function Req.derive(has, derived, order, forbid)
  local changed = true
  while changed do
    changed = false
    for _, name in ipairs(order) do
      if not has[name] and name ~= forbid and eval(derived[name], has) then
        has[name] = true
        changed = true
      end
    end
  end
  return has
end

return Req
