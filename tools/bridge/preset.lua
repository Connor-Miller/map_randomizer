-- Preset mod state in an identity's options.lua for one bridge launch, and
-- put it back afterwards.
--
--   luajit tools/bridge/preset.lua apply <engine_root> <options.lua> <version> <restore_file> <pid> [flags]
--     --mods on|off|keep     enable or disable map_randomizer for <version>
--     --seed N               mod option `seed` (0 = random)
--     --scope full|johto     mod option `scope` (ADR 0007)
--     --option key=value     any mod option (scaling=on, level_cap=on, hm_free=off, ...);
--                            repeatable; true/false become booleans, integers numbers
--   luajit tools/bridge/preset.lua restore <engine_root> <options.lua> <restore_file>
--
-- Why on disk: the engine runs mod entry chunks inside Game:load, before
-- main.lua loads POKEPORT_DRIVER, so the bridge driver is too late to change
-- an option the mod reads at load. The loader reads options.lua's
-- `modOptions[<id>]` and `modsByVersion[<version>][<id>]`
-- (src/mods/Loader.lua Loader:_loadState, src/core/SaveData.lua modEnabled).
-- The file is the engine's restricted Lua-literal format, so it is read and
-- written with the engine's own src/core/SaveSerializer.lua.
--
-- A launch never leaves options.lua changed: `apply` records every value it
-- replaces (or that was absent) in <restore_file>, tagged with the game's
-- pid; `restore` (stop_game, run.sh --restore) puts them back and deletes the
-- record. A value someone changed since is left alone. `apply` first restores
-- any record whose pid is no longer running (a crash), so the next launch
-- cleans up after one that never got to stop.

local MOD_ID = "map_randomizer"

local cmd = arg[1]
local function usage()
  io.stderr:write("usage: preset.lua apply <engine_root> <options.lua> <version> <restore_file> <pid> [flags]\n"
    .. "       preset.lua restore <engine_root> <options.lua> <restore_file>\n")
  os.exit(2)
end
if cmd ~= "apply" and cmd ~= "restore" then usage() end
local root, path = arg[2], arg[3]
if not (root and path) then usage() end
package.path = root .. "/?.lua;" .. package.path
local Serializer = require("src.core.SaveSerializer")

local function readTable(p)
  local f = io.open(p, "rb")
  if not f then return nil end
  local body = f:read("*a")
  f:close()
  local decoded, err = Serializer.decode(body)
  if type(decoded) ~= "table" then
    io.stderr:write("preset: cannot parse " .. p .. ": " .. tostring(err) .. "\n")
    os.exit(1)
  end
  return decoded
end

local function writeTable(p, t)
  local tmp = p .. ".bridge-tmp"
  local out = assert(io.open(tmp, "wb"))
  out:write(Serializer.encode(t))
  out:close()
  local ok, err = os.rename(tmp, p)
  if not ok then
    os.remove(tmp)
    io.stderr:write("preset: cannot replace " .. p .. ": " .. tostring(err) .. "\n")
    os.exit(1)
  end
end

-- a value at a key path ({ "modOptions", "map_randomizer", "seed" })
local function getAt(t, keys)
  local cur = t
  for i = 1, #keys do
    if type(cur) ~= "table" then return nil end
    cur = cur[keys[i]]
  end
  return cur
end
local function setAt(t, keys, value)
  local cur = t
  for i = 1, #keys - 1 do
    if type(cur[keys[i]]) ~= "table" then cur[keys[i]] = {} end
    cur = cur[keys[i]]
  end
  cur[keys[#keys]] = value
end

local function same(a, b) return a == b end

-- put a record back; returns the names restored
local function restoreRecord(options, rec)
  local done = {}
  for _, e in ipairs(rec.entries or {}) do
    -- only when the value is still what this launch set
    if same(getAt(options, e.keys), e.set) then
      local back
      if e.had then back = e.value end
      setAt(options, e.keys, back)
      done[#done + 1] = table.concat(e.keys, ".") .. "=" .. tostring(back)
    end
  end
  return done
end

local function pidAlive(pid)
  if not pid then return false end
  local ok = os.execute("kill -0 " .. tostring(math.floor(pid)) .. " 2>/dev/null")
  return ok == true or ok == 0
end

-- every restore record next to options.lua (one per port)
local function records()
  local dir, base = path:match("^(.*)/([^/]+)$")
  dir, base = dir or ".", base or path
  local out = {}
  local p = io.popen('ls -1 "' .. dir .. '" 2>/dev/null')
  if p then
    for name in p:lines() do
      if name:sub(1, #base + 16) == base .. ".bridge-restore-" then out[#out + 1] = dir .. "/" .. name end
    end
    p:close()
  end
  return out
end

if cmd == "restore" then
  local file = arg[4]
  if not file then usage() end
  local rec = readTable(file)
  if not rec then print("preset: nothing to restore") os.exit(0) end
  local options = readTable(path) or {}
  local done = restoreRecord(options, rec)
  if #done > 0 then writeTable(path, options) end
  os.remove(file)
  print("preset: restored " .. (#done > 0 and table.concat(done, ", ") or "nothing (values changed since)"))
  os.exit(0)
end

-- apply
local version, restoreFile, pid = arg[4], arg[5], tonumber(arg[6])
if not (version and restoreFile) then usage() end
local mods, seed, scope = "keep", nil, nil
local opts = {}
local i = 7
while arg[i] do
  local flag, v = arg[i], arg[i + 1]
  if flag == "--mods" then mods = v
  elseif flag == "--seed" then seed = v
  elseif flag == "--scope" then scope = v
  elseif flag == "--option" then
    local k, val = tostring(v):match("^([%w_]+)=(.*)$")
    if not k then io.stderr:write("preset: --option wants key=value, got " .. tostring(v) .. "\n") os.exit(2) end
    if val == "true" then val = true elseif val == "false" then val = false
    elseif val:match("^%-?%d+$") then val = tonumber(val) end
    opts[#opts + 1] = { k, val }
  else
    io.stderr:write("preset: unknown flag " .. tostring(flag) .. "\n") os.exit(2)
  end
  i = i + 2
end

local options = readTable(path) or {}
local changedFile = false

-- crash recovery: records left by games that are gone
for _, file in ipairs(records()) do
  local rec = readTable(file)
  if rec and not pidAlive(rec.pid) then
    local done = restoreRecord(options, rec)
    if #done > 0 then
      changedFile = true
      print("preset: restored after an earlier launch: " .. table.concat(done, ", "))
    end
    os.remove(file)
  end
end

local sets = {}
if mods == "on" or mods == "off" then
  sets[#sets + 1] = { keys = { "modsByVersion", version, MOD_ID }, value = mods == "on" }
elseif mods ~= "keep" then
  io.stderr:write("preset: mods must be on, off or keep\n") os.exit(2)
end
if seed and seed ~= "" then
  local n = tonumber(seed)
  if not n or n % 1 ~= 0 or n < 0 then io.stderr:write("preset: seed must be a non-negative integer\n") os.exit(2) end
  sets[#sets + 1] = { keys = { "modOptions", MOD_ID, "seed" }, value = n }
end
if scope and scope ~= "" then
  if scope ~= "full" and scope ~= "johto" then io.stderr:write("preset: scope must be full or johto\n") os.exit(2) end
  sets[#sets + 1] = { keys = { "modOptions", MOD_ID, "scope" }, value = scope }
end
for _, kv in ipairs(opts) do
  sets[#sets + 1] = { keys = { "modOptions", MOD_ID, kv[1] }, value = kv[2] }
end

local rec = { pid = pid, entries = {} }
local changed = {}
for _, st in ipairs(sets) do
  local before = getAt(options, st.keys)
  if before ~= st.value then
    rec.entries[#rec.entries + 1] = { keys = st.keys, had = before ~= nil, value = before, set = st.value }
    setAt(options, st.keys, st.value)
    changed[#changed + 1] = table.concat(st.keys, ".") .. "=" .. tostring(st.value)
    changedFile = true
  end
end

if changedFile then writeTable(path, options) end
if #rec.entries > 0 then
  writeTable(restoreFile, rec)
  print("preset: " .. table.concat(changed, ", ") .. " (restored on stop: " .. restoreFile .. ")")
elseif #changed == 0 then
  print("preset: nothing to change")
end
